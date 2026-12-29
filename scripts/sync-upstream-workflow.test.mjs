// Regression for arrrrny/pi#148: step outputs must not be interpolated into github-script JavaScript.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import test from "node:test";

const workflowPath = fileURLToPath(new URL("../.github/workflows/sync-upstream.yml", import.meta.url));
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

function stepBlock(source, name) {
	const start = source.indexOf(`      - name: ${name}\n`);
	assert.notEqual(start, -1, `missing step ${name}`);
	const next = source.indexOf("      - name:", start + 1);
	return source.slice(start, next === -1 ? source.length : next);
}

function githubScript(block) {
	const match = block.match(/script: \|\n([\s\S]*)/);
	assert.ok(match, "missing github-script script block");
	return match[1].replace(/^ {12}/gm, "").replace(/\n\s*$/, "");
}

// Regression for arrrrny/pi#150: a large upstream sync overflowed GitHub's
// 65536-character issue-body limit and the whole port step failed with a 422.
test("sync workflow keeps issue bodies under GitHub's limit", async () => {
	const workflow = await readFile(workflowPath, "utf8");
	const portStep = stepBlock(workflow, "Open Dart port issues");
	const portScript = githubScript(portStep);

	const areas = ["schema", "telemetry", "chord", "ai", "agent", "durable", "codemode", "env", "mcp", "coding-agent", "tui", "evals"];
	const changed = [];
	for (const area of areas) {
		for (let i = 0; i < 400; i += 1) changed.push(`packages/${area}/src/file-${i}.ts`);
		changed.push(`packages/${area}/package.json`);
		changed.push(`packages/${area}/src/index.ts`);
		changed.push(`packages/${area}/src/extra.test.ts`);
		changed.push(`packages/${area}/spec/behaviour.spec.md`);
		changed.push(`packages/${area}/examples/demo/main.ts`);
		changed.push(`packages/${area}/migrations/0001-init.sql`);
	}
	for (let i = 0; i < 300; i += 1) changed.push(`apps/roam/src/file-${i}.ts`);
	const commits = Array.from(
		{ length: 310 },
		(_, i) => `- fix(p4): ${"a very long upstream commit subject ".repeat(12)} (${i.toString(16)})`,
	);

	const bodies = [];
	const github = {
		paginate: async () => [],
		rest: {
			issues: {
				listForRepo: async () => ({ data: [] }),
				create: async ({ body }) => {
					bodies.push(body);
					return { data: { number: bodies.length } };
				},
				createComment: async ({ body }) => {
					bodies.push(body);
					return { data: {} };
				},
			},
		},
	};
	const context = { repo: { owner: "arrrrny", repo: "pi" } };
	const core = { info: () => {} };
	const saved = {
		CHANGED_FILES: process.env.CHANGED_FILES,
		COMMIT_SUBJECTS: process.env.COMMIT_SUBJECTS,
		PRE_SYNC_SHA: process.env.PRE_SYNC_SHA,
		UPSTREAM_SHA: process.env.UPSTREAM_SHA,
	};
	process.env.CHANGED_FILES = changed.join("\n");
	process.env.COMMIT_SUBJECTS = commits.join("\n");
	process.env.PRE_SYNC_SHA = "0".repeat(40);
	process.env.UPSTREAM_SHA = "1".repeat(40);
	try {
		const run = new AsyncFunction("github", "context", "core", "process", portScript);
		await run(github, context, core, process);
	} finally {
		for (const [name, value] of Object.entries(saved)) {
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
		}
	}

	assert.equal(bodies.length, areas.length + 1, "one issue per area plus the apps bucket");
	for (const body of bodies) {
		assert.ok(body.length <= 65536, `issue body is ${body.length} characters, over GitHub's 65536 limit`);
		assert.match(body, /^- `.+`$/m, "capped body lost every file bullet");
	}
	assert.ok(bodies.some((b) => b.includes("more file(s) not shown")), "expected an overflow note");
	assert.ok(bodies.some((b) => b.includes("more commit(s) not shown")), "expected a commit overflow note");
});

// The conflict step is the same unbounded-list shape one step below the port
// step: 4000 conflicted files overflowed GitHub's limit and 422'd the step.
test("sync workflow keeps conflict issue bodies under GitHub's limit", async () => {
	const workflow = await readFile(workflowPath, "utf8");
	const conflictStep = stepBlock(workflow, "Open sync-conflict issue");
	const conflictScript = githubScript(conflictStep);

	const conflicts = Array.from(
		{ length: 4000 },
		(_, i) => `packages/shared/generated/deeply/nested/conflicted-file-${i}.ts`,
	);
	const bodies = [];
	const github = {
		rest: {
			issues: {
				listForRepo: async () => ({ data: [] }),
				create: async ({ body }) => {
					bodies.push(body);
					return { data: { number: bodies.length } };
				},
				createComment: async ({ body }) => {
					bodies.push(body);
					return { data: {} };
				},
			},
		},
	};
	const context = { repo: { owner: "arrrrny", repo: "pi" } };
	const saved = {
		CONFLICT_FILES: process.env.CONFLICT_FILES,
		PRE_SYNC_SHA: process.env.PRE_SYNC_SHA,
		UPSTREAM_SHA: process.env.UPSTREAM_SHA,
	};
	process.env.CONFLICT_FILES = conflicts.join("\n");
	process.env.PRE_SYNC_SHA = "0".repeat(40);
	process.env.UPSTREAM_SHA = "1".repeat(40);
	try {
		const run = new AsyncFunction("github", "context", "core", "process", conflictScript);
		await run(github, context, { info: () => {} }, process);
	} finally {
		for (const [name, value] of Object.entries(saved)) {
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
		}
	}

	assert.equal(bodies.length, 1, "one conflict issue");
	const body = bodies[0];
	assert.ok(body.length <= 65536, `conflict issue body is ${body.length} characters, over GitHub's 65536 limit`);
	assert.match(body, /^- `packages\/shared\/.+`$/m, "capped conflict body lost every file bullet");
	assert.match(body, /more file\(s\) not shown/, "expected a conflict overflow note");
});

test("sync workflow keeps step output data out of JavaScript source", async () => {
	const workflow = await readFile(workflowPath, "utf8");
	const portStep = stepBlock(workflow, "Open Dart port issues");
	const portScript = githubScript(portStep);
	assert.doesNotMatch(portScript, /\$\{\{\s*steps\.[^}]+\}\}/, "Dart port script interpolates a step output into JavaScript");
	assert.match(portStep, /CHANGED_FILES: \$\{\{ steps\.diff\.outputs\.changed \}\}/);
	assert.match(portStep, /COMMIT_SUBJECTS: \$\{\{ steps\.diff\.outputs\.commit_subjects \}\}/);
	assert.match(portStep, /PRE_SYNC_SHA: \$\{\{ steps\.check\.outputs\.local \}\}/);
	assert.match(portStep, /UPSTREAM_SHA: \$\{\{ steps\.check\.outputs\.upstream \}\}/);
	assert.match(portScript, /process\.env\.CHANGED_FILES/);
	assert.match(portScript, /process\.env\.COMMIT_SUBJECTS/);
	assert.doesNotThrow(() => {
		new AsyncFunction("github", "context", "core", "process", portScript);
	}, "Dart port script must parse as JavaScript");

	const conflictStep = stepBlock(workflow, "Open sync-conflict issue");
	const conflictScript = githubScript(conflictStep);
	assert.doesNotMatch(conflictScript, /\$\{\{\s*steps\.[^}]+\}\}/, "conflict script interpolates a step output into JavaScript");
	assert.match(conflictStep, /CONFLICT_FILES: \$\{\{ steps\.merge\.outputs\.conflicts \}\}/);
	assert.match(conflictStep, /PRE_SYNC_SHA: \$\{\{ steps\.check\.outputs\.local \}\}/);
	assert.match(conflictStep, /UPSTREAM_SHA: \$\{\{ steps\.check\.outputs\.upstream \}\}/);
	assert.match(conflictScript, /process\.env\.CONFLICT_FILES/);
	assert.doesNotThrow(() => {
		new AsyncFunction("github", "context", "core", "process", conflictScript);
	}, "conflict script must parse as JavaScript");
});

// Regression for the stale-master sync rejection (same mechanism as
// arrrrny/zorphy#1426 and arrrrny/herdr#113): a queued scheduled run is
// pinned to its creation SHA, so the sync must build on the live
// origin/master tip and reconcile a master that moves mid-job.
test("sync workflow builds on the live origin/master tip and reconciles a moved master without force", async () => {
	const workflow = await readFile(workflowPath, "utf8");
	const switchStep = stepBlock(workflow, "Switch to master");
	assert.match(switchStep, /git fetch origin "\+refs\/heads\/master:refs\/remotes\/origin\/master"/);
	assert.match(switchStep, /git checkout -B master origin\/master/);
	const pushStep = stepBlock(workflow, "Push");
	assert.match(pushStep, /for attempt in 1 2 3/);
	assert.match(pushStep, /git merge --no-edit origin\/master/);
	assert.doesNotMatch(pushStep, /git push\s+(?:-f|--force)\b/);
});
