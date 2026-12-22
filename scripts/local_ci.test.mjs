import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

const script = fileURLToPath(new URL("./local_ci.sh", import.meta.url));

// A gate with one step that records when its run is inside and holds until the
// test releases it: a run writes `<id>-start`, waits for the release file, then
// `<id>-end`. Holding on a file instead of a fixed sleep keeps the overlap
// tests independent of how long a gate takes to start on a loaded host.
const WORKFLOW = `name: CI
on: [pull_request]
jobs:
  gate:
    runs-on: ubuntu-latest
    steps:
      - name: hold the gate
        run: |
          echo "$RUN_ID-start" >> "$GATE_MARKERS"
          while [ ! -f "$GATE_RELEASE" ]; do sleep 0.05; done
          echo "$RUN_ID-end" >> "$GATE_MARKERS"
`;

async function setUp(t) {
	const root = await mkdtemp(join(tmpdir(), "pi-local-ci-"));
	t.after(() => rm(root, { recursive: true, force: true }));
	await mkdir(join(root, ".github", "workflows"), { recursive: true });
	await writeFile(join(root, ".github", "workflows", "ci.yml"), WORKFLOW);
	return root;
}

function startGate(t, root, id, { lock, timeout }) {
	const child = spawn("bash", [script], {
		env: {
			...process.env,
			LOCAL_CI_ROOT: root,
			LOCAL_CI_LOCK: lock,
			LOCAL_CI_LOCK_TIMEOUT: timeout ?? "",
			RUN_ID: id,
			GATE_MARKERS: join(root, "markers.txt"),
			GATE_RELEASE: join(root, "release"),
		},
		stdio: ["ignore", "pipe", "pipe"],
	});
	// A failed assertion must not leave a gate holding the lock: kill the run
	// (the kernel drops its lock) so node's event loop can drain.
	t.after(() => {
		if (child.exitCode === null) child.kill("SIGKILL");
	});
	let output = "";
	child.stdout.on("data", (chunk) => (output += chunk));
	child.stderr.on("data", (chunk) => (output += chunk));
	const done = new Promise((resolve) => {
		child.on("close", (code) => resolve({ code, output }));
	});
	return { child, done, output: () => output };
}

async function markers(root) {
	try {
		return (await readFile(join(root, "markers.txt"), "utf8")).trim().split("\n");
	} catch {
		return [];
	}
}

async function waitFor(what, probe) {
	for (let i = 0; i < 600; i++) {
		if (await probe()) return;
		await new Promise((resolve) => setTimeout(resolve, 25));
	}
	throw new Error(`timed out waiting for ${what}`);
}

test("a second gate waits for the host lock instead of running beside the first", { timeout: 30_000 }, async (t) => {
	const root = await setUp(t);
	const lock = join(root, "gate.lock");
	const first = startGate(t, root, "A", { lock });
	await waitFor("the first gate to start", async () => (await markers(root)).includes("A-start"));
	const second = startGate(t, root, "B", { lock });
	await waitFor("the second gate to block on the lock", () =>
		second.output().includes("another local gate"),
	);
	// B is blocked, so only A's step has entered.
	assert.deepEqual(await markers(root), ["A-start"]);

	await writeFile(join(root, "release"), "");
	const [a, b] = await Promise.all([first.done, second.done]);
	assert.equal(a.code, 0, a.output);
	assert.equal(b.code, 0, b.output);
	assert.deepEqual(await markers(root), ["A-start", "A-end", "B-start", "B-end"]);
});

test("a gate that cannot take the lock in time is host-blocked (exit 4), not a failure", { timeout: 30_000 }, async (t) => {
	const root = await setUp(t);
	const lock = join(root, "gate.lock");
	const first = startGate(t, root, "A", { lock });
	await waitFor("the first gate to start", async () => (await markers(root)).includes("A-start"));
	const second = startGate(t, root, "B", { lock, timeout: "1" });
	const b = await second.done;
	assert.equal(b.code, 4, b.output);
	assert.match(b.output, /host-blocked/);

	await writeFile(join(root, "release"), "");
	const a = await first.done;
	assert.equal(a.code, 0, a.output);
	// B never ran a step: the gate was host-blocked, not half-executed.
	assert.deepEqual(await markers(root), ["A-start", "A-end"]);
});
