# shellcheck shell=bash
# shellcheck disable=SC2154 # lib.sh's variables ($scratch): test-scripts.sh sources it first
# The p4-mac-build.yml "Report the contents" step must invoke scripts/contents.sh with the four arguments the
# script requires (<app> <dmg> <channel URL> <out>) and succeed. Before the fix the step passed three arguments
# (app, out, a name) and contents.sh exited 1 with a usage error, so the build job's report step never ran.
#
# Runs the command the workflow actually runs — extracted from the workflow file — against a stand-in
# contents.sh that records its arguments, so the invocation itself is what is checked: how many arguments the
# workflow passes and in what order. The script's own behaviour is covered by scripts/test/contents.sh (runs in
# CI on macOS) and by the build job's report step on a real app.

test_the_build_workflow_reports_contents_with_four_arguments() {
	local workflow root cmd stubdir recorded
	root="$(git rev-parse --show-toplevel)" || fail "not a git checkout"
	workflow="$root/.github/workflows/p4-mac-build.yml"
	[ -f "$workflow" ] || fail "workflow not found: $workflow"

	# The report step's command, exactly as the workflow runs it (no `run:` prefix, no YAML indent).
	cmd="$(grep -E 'run:.*contents\.sh' "$workflow" | head -1 | sed 's/^[[:space:]]*run:[[:space:]]*//')"
	[ -n "$cmd" ] || fail "no contents.sh invocation found in $workflow"

	# A stand-in contents.sh that records its arguments and succeeds: the invocation under test is how many
	# arguments the workflow passes and in what order, not the script's behaviour (covered separately).
	stubdir="$scratch/contents-workflow-invocation"
	mkdir -p "$stubdir/scripts"
	cat >"$stubdir/scripts/contents.sh" <<'STUB'
	#!/bin/bash
	printf '%s\n' "$@" >"$RECORDED"
	exit 0
STUB
	chmod +x "$stubdir/scripts/contents.sh"
	recorded="$stubdir/recorded"

	# Run the workflow's command from a cwd where ./scripts/contents.sh is the stand-in, with the workflow's
	# variables set to fixture paths. The stand-in records what the workflow passed.
	(cd "$stubdir" &&
		APP="$stubdir/app" RUNNER_TEMP="$stubdir/temp" DL_APP="https://dl.example/pi-mac-dev" GH_TOKEN=dummy \
			RECORDED="$recorded" bash -c "$cmd") >/dev/null 2>&1 ||
		fail "the workflow's report command exited non-zero: $cmd"

	# The script requires exactly four: app, dmg, channel URL, out.
	local -a args
	mapfile -t args <"$recorded"
	[ "${#args[@]}" -eq 4 ] ||
		fail "the report command passes ${#args[@]} arguments, contents.sh needs 4 (<app> <dmg> <channel URL> <out>): ${args[*]}"
	# arg 2 is the dmg (an app/dmg/zip path), arg 3 a channel URL, arg 4 the output dir.
	case "${args[1]}" in
		*.zip | *.app | *.dmg) ;;
		*) fail "arg 2 (dmg) is not an app/dmg/zip path: ${args[1]}" ;;
	esac
	case "${args[2]}" in
		*://*) ;;
		*) fail "arg 3 (channel URL) is not a URL: ${args[2]}" ;;
	esac
	[ -n "${args[3]}" ] || fail "arg 4 (out) is empty"
}
