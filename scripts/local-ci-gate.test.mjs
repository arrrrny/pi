import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const script = fileURLToPath(new URL("./local_ci.sh", import.meta.url));

function runGate(args, env = {}, timeoutMs = 90_000) {
	return new Promise((resolve) => {
		const child = spawn("bash", [script, ...args], {
			env: { ...process.env, ...env },
			stdio: ["ignore", "pipe", "pipe"],
		});
		let out = "";
		const timer = setTimeout(() => {
			child.kill("SIGKILL");
			resolve({ code: null, out, timedOut: true });
		}, timeoutMs);
		child.stdout.on("data", (d) => (out += d));
		child.stderr.on("data", (d) => (out += d));
		child.on("close", (code) => {
			clearTimeout(timer);
			resolve({ code, out, timedOut: false });
		});
	});
}

// The lock is per test run: a shared /tmp path would serialize against a real
// gate on the host (and the tests against each other).
function workflowWith(stepBody) {
	const root = mkdtempSync(join(tmpdir(), "pi-local-ci-test-"));
	const wf = join(root, "wf.yml");
	writeFileSync(
		wf,
		`name: Test\non:\n  push:\njobs:\n  one:\n    runs-on: ubuntu-latest\n    steps:\n      - run: ${JSON.stringify(stepBody)}\n`,
	);
	return { root, wf, lock: join(root, "gate.lock") };
}

// #217: a step SIGKILLed mid-gate is host load, not a red repository.
test("a step killed by a signal reads inconclusive (external-kill), exit 137", async (t) => {
	const { root, wf, lock } = workflowWith("kill -9 $$");
	t.after(() => rmSync(root, { recursive: true, force: true }));
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 137);
	assert.match(res.out, /GATE VERDICT: inconclusive \(external-kill\) exit=137/);
});

// #217: the shell wrapper survives its child (a compound step), so the kill
// arrives as 128+signum with the shell's own notice as the last output line.
test("a surviving wrapper's SIGKILL notice reads inconclusive, exit 137", async (t) => {
	const { root, wf, lock } = workflowWith("sh -c 'kill -9 $$'; echo unreachable");
	t.after(() => rmSync(root, { recursive: true, force: true }));
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 137);
	assert.match(res.out, /GATE VERDICT: inconclusive \(external-kill\) exit=137/);
});

// A bare 128+signum exit with no kill notice is conservative: still red.
test("a bare exit 143 with no kill notice stays a normal failure", async (t) => {
	const { root, wf, lock } = workflowWith("exit 143");
	t.after(() => rmSync(root, { recursive: true, force: true }));
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 1);
	assert.doesNotMatch(res.out, /external-kill/);
});

// SIGABRT is a real crash (Node heap-OOM abort), not host pressure.
test("a SIGABRT crash is a real failure, never external-kill", async (t) => {
	const { root, wf, lock } = workflowWith("kill -ABRT $$");
	t.after(() => rmSync(root, { recursive: true, force: true }));
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 1);
	assert.doesNotMatch(res.out, /external-kill/);
});

test("a step that fails normally still fails the gate", async (t) => {
	const { root, wf, lock } = workflowWith("exit 3");
	t.after(() => rmSync(root, { recursive: true, force: true }));
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 1);
	assert.match(res.out, /exit 3/);
});
