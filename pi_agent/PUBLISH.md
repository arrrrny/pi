# Publishing `pi` (`pi_agent`)

This document details the local and CI release procedure for `pi` (`pi_agent`), the Dart port of pi's agent core and durable harness.

## Dart lane vs upstream TypeScript lane

This fork's deployment is two **separate** lanes that share only the `v*` release tag:

- **Dart lane** (this package) — `.github/workflows/release-dart.yml`. Builds the
  `pidart` executable with `dart compile exe` for macOS arm64/x64, Linux x64 and
  Windows x64, publishes those archives as GitHub Release assets, and publishes
  `pi_agent` to pub.dev. Driven entirely by Dart tooling; no Node/Bun/npm step.
- **Upstream TypeScript lane** — `.github/workflows/build-binaries.yml` and
  `release.yml`. Builds and ships the upstream Node/Bun `coding-agent` and its
  coverage/parity gate. It does not build or publish the Dart port.

Neither lane implies the other: a green TS release says nothing about the Dart
port, and a green Dart release says nothing about the TS packages. The Dart lane
is the first-class deploy path for the Dart port; the TS lane remains functional
for the TS packages it still builds.

## Automated release (CI)

Pushing a `v*` tag triggers `.github/workflows/release-dart.yml`, which:

1. Runs the Dart gate — `dart pub get`, `dart analyze`, `dart test -j 2`, and
   `dart pub publish --dry-run` (the dry-run must report **0 warnings**, so the
   package has to be in a clean, committable state).
2. Compiles `pidart` per target with `dart compile exe` and smoke-tests
   `--version` on each runner.
3. Publishes `pi_agent` to pub.dev through GitHub Actions OIDC (the `pub-dev`
   environment; no long-lived secret).
4. Stages a draft GitHub Release carrying the `pidart-<version>-<platform>`
   archives and a `SHA256SUMS` file.

The same gate runs locally with the steps under "Pre-Publish Verification" below.

## Prerequisites

- Dart SDK `^3.0.0` (Dart 3.13.x recommended)
- Authenticated `gh` CLI (account `arrrrny`)
- Access to pub.dev (for publishing)

## Pre-Publish Verification

Run from `pi_agent/`:

1. **Format and Analyze**:
   ```bash
   dart format .
   dart analyze
   ```

2. **Run Tests**:
   ```bash
   dart test -j 2
   ```

3. **Differential Parity Scenarios**:
   ```bash
   node ../scripts/coverage/differential/run-scenario.mjs --scenario ../coverage/differential/scenarios/tool-executes.json --sha <target_sha>
   ```

4. **Publish Dry-Run**:
   ```bash
   dart pub publish --dry-run
   ```
   Must exit successfully with `Package has 0 warnings`.

## Publishing Steps

1. Bump version in `pi_agent/pubspec.yaml` and update `pi_agent/CHANGELOG.md` under `## [Unreleased]` for breaking changes, additions, changes, or fixes.
2. Commit changes and push branch.
3. Run `dart pub publish` (or via CI / maintainer authorization).
4. Tag the release.

## Consumer Upgrade Guidance

Consumers pinning `pi` in `pubspec.yaml`:

```yaml
dependencies:
  pi: ^0.2.0
```

To install the CLI executable `pidart`:

```sh
dart pub global activate pi
export PATH="$HOME/.pub-cache/bin:$PATH"
pidart --version
```
