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
test("a step killed by a signal reads inconclusive (external-kill), exit 137", async () => {
	const { root, wf, lock } = workflowWith("kill -9 $$");
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 137);
	assert.match(res.out, /GATE VERDICT: inconclusive \(external-kill\) exit=137/);
	rmSync(root, { recursive: true, force: true });
});

test("a step that fails normally still fails the gate", async () => {
	const { root, wf, lock } = workflowWith("exit 3");
	const res = await runGate(["--workflow", wf, "--event", "push"], { LOCAL_CI_LOCK: lock });
	assert.equal(res.code, 1);
	assert.match(res.out, /exit 3/);
	rmSync(root, { recursive: true, force: true });
});
