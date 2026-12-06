---
name: agent-verify
description: "Standalone, harness-universal runtime verification workflow for Claude Code, Codex, Antigravity, Pi, OpenClaw, OpenCode, Hermes, and other SKILL.md-compatible agents. Use when the user asks for Agent Verify, agent-verify, or wants to bootstrap a project-owned .verify/ (or .hive/verify/) verification harness (init), verify a change or bug fix against the running app with read-back persistence proof and surviving evidence (verify), audit verification docs and adapters against live behavior without masking product regressions (audit), or validate an adapter contract statically or end-to-end (doctor). Works standalone with zero dependency on Hive while transparently interoperating with Hive's .hive/verify/ v1 contract."
---

# Agent Verify

Prove that software works by running it like a user, reading persisted state
back independently, and keeping verifiable evidence after cleanup. Unit tests,
type checks, diffs, toasts, HTTP `200`, and exit code `0` are not runtime
proof.

Agent Verify works in **any repository** with **zero dependency on Hive or
Cursor**, across Claude Code, Codex, Antigravity (`agy`), Pi, OpenClaw,
OpenCode, Hermes, and other `SKILL.md`-compatible hosts.

## Attribution

The core methodology behind Agent Verify — a project-owned verification skill
written for a cold agent, user-point-of-view `features/` journey guides,
read-back persistence proof, baseline-vs-head bug-fix reproduction, maintenance
audits that separate doc drift from real product regressions, and
execution-proof / anti-gate-loosening discipline — was inspired by **Lauren Tan
(`poteto`)** and Cursor's
[`cursor/plugins/pstack`](https://github.com/cursor/plugins/tree/main/pstack).
Agent Verify is an independent, original, harness-universal implementation so
any coding agent can run this workflow without being tied to one IDE or
orchestrator.

## Bundled Resources

Resolve these files relative to this `SKILL.md` (inside the installed skill
folder — never assume a repository-root checkout or host-specific env var):

- [Adapter contract specification](references/adapter-contract.md) — v1
  `.verify/` and `.hive/verify/` machine protocol (`info`, `launch`, `doctor`,
  `cleanup`, optional `reset` / `restart` / `fuzz`), schemas, and hardening
  rules.
- [Evidence, read-back proof, and anti-sabotage rules](references/evidence-and-proof.md)
  — persistence read-back checks, baseline-vs-head bug-fix proof, fatal vs
  non-fatal error classification, `[unrun]` execution-proof rule, and
  anti-gate-loosening guardrails.
- [Cold-agent guide and journey authoring](references/journey-authoring.md) —
  how to author `SKILL.md`, `features/README.md`, `features/<journey>.md`,
  realistic fixtures, and maintenance audits.
- [Contract validator script](scripts/verify-doctor.py) — zero-dependency
  Python 3 validator for static contract checks and `--live` end-to-end
  lifecycle smoke tests.

## Choose the Mode

Select the mode from the user's request or explicit selector:

```text
doctor [--verify-dir <path>] [--live] [--json]
init   [--verify-dir <path>] [--layout standalone|hive]
verify [<target-or-journey>] [--verify-dir <path>] [--baseline <ref>] [--evidence-dir <path>]
audit  [--verify-dir <path>]
```

All hosts invoke this skill by name (`agent-verify` / `/agent-verify` /
`$agent-verify:agent-verify`) or natural language. Do not invent host-only
slash commands outside what the host provides.

## Repository Layout & Hive Interoperability

Agent Verify uses a project-owned directory committed to the target repository:

```text
.verify/                     # Default for standalone repos (or .hive/verify/ in Hive repos)
├── run                      # Executable: info | launch | doctor | cleanup (optional: reset, restart, fuzz)
├── SKILL.md                 # Cold-agent driving guide
└── features/
    ├── README.md            # Journey index
    └── <journey>.md         # User-POV journey: entry, steps, read-back proof, gotchas
```

Auto-discovery precedence (fail closed):

1. If `--verify-dir <path>` is passed, use that repo-relative directory.
2. Else if `.verify/run` exists and `.hive/verify/run` does not, use `.verify/`.
3. Else if `.hive/verify/run` exists and `.verify/run` does not, use
   `.hive/verify/` (transparently supporting Hive's v1 `hive-verify-*` schemas
   with zero Hive binary required).
4. Else if **both** `.verify/run` and `.hive/verify/run` exist, stop and ask
   the user to pass `--verify-dir` explicitly. Never guess.
5. Else (neither exists):
   - In `init`, default to `.verify/` (or `.hive/verify/` if `--layout hive`
     is requested).
   - In `verify`, `audit`, or `doctor`, fail closed (see Mode rules below).

Read [adapter-contract.md](references/adapter-contract.md) before authoring or
modifying any `run` adapter.

## Non-Negotiable Rules (Every Mode)

- **Fail closed on missing coverage.** If a change touches a runnable surface
  (`web`, `cli`, `api`, `worker`) and no verification adapter covers that
  surface, never claim a runtime pass from unit tests or code inspection.
  Report the missing surface and offer `init`, or stop until the user grants an
  explicit scope opt-out.
- **Toast, HTTP 200, and exit 0 are not proof.** For every write, mutation, or
  state transition, perform an independent read-back check (re-query API/CLI,
  reload page, or restart against the same `--data-dir` and re-read) proving
  the exact distinctive value persisted.
- **Evidence lives outside `--data-dir`.** Store screenshots, DOM/a11y
  snapshots, command logs, and read-back payloads in an `$EVIDENCE_DIR`
  separate from disposable `--data-dir`. Always run `cleanup` in a `finally` /
  `trap` path, then confirm proof files survived cleanup and the git checkout
  was not dirtied.
- **Never loosen gates to make checks pass.** Never add lint disables
  (`rubocop:disable`, `eslint-disable`, `# noqa`, `# type: ignore`), security
  ignores (`brakeman.ignore`, `.rubocop_todo.yml`), skipped tests, weakened
  assertions, or softened `<verify-dir>/` checks to manufacture a green run.
  Any gate relaxation requires explicit human countersign.
- **Execution proof for High findings.** Every High-severity bug or regression
  claim MUST include an executed reproduction command or journey plus observed
  output. Any unexecuted suspicion MUST be tagged `[unrun]` and escalated or
  demoted rather than reported as verified fact.
- **Never ship fake stubs.** An empty or non-runnable repository stays honestly
  unconfigured. A `doctor` that returns `ok: true` on an empty `--data-dir`, a
  `launch` that hardcodes `source_sha`, or a `cleanup` that wipes evidence or
  touches files outside `--data-dir` is invalid.

See [evidence-and-proof.md](references/evidence-and-proof.md) for the full
proof ladder, fatal vs non-fatal error classification, and reporting format.

## Mode 1: `doctor` — Validate the Verification Contract

Run the bundled validator from the target repository:

```bash
python3 <installed-skill-dir>/scripts/verify-doctor.py --repo . --json
```

- Default mode is **read-only static validation** (no app boot): verifies path
  confinement, non-symlink regular files, executable and non-world-writable
  permissions on `run`, required docs (`SKILL.md`, `features/README.md`, at
  least one `features/<journey>.md`), internal doc links, stub/placeholder
  checks, `info --json` v1 schema conformance, and zero checkout mutation.
- Add `--live` to run an end-to-end disposable lifecycle test: negative
  empty-dir `doctor` (`ok: false`) -> `launch` (`source_sha == HEAD`) ->
  positive `doctor` (`ok: true`) -> sentinel evidence survival outside
  `--data-dir` -> double idempotent `cleanup` -> post-cleanup `doctor`
  (`ok: false`) -> zero checkout mutation.
- Report every failed check verbatim with file path and remediation. Do not
  hand-wave a failing validator check.

## Mode 2: `init` — Bootstrap a Project-Owned Verification Harness

Read [adapter-contract.md](references/adapter-contract.md) and
[journey-authoring.md](references/journey-authoring.md) before writing files.

1. **Inspect the repository first.** Identify runnable surfaces (`web`, `cli`,
   `api`, `worker`), build/asset steps, databases/containers/services, test
   fixtures, auth mechanisms, and whether `.verify/` or `.hive/verify/` already
   exists.
2. **Respect empty or non-runnable repos.** If the repo has no runnable surface
   yet (docs-only, unbootable scaffold, pure library with no executable
   runtime), report that honestly and stop. **Never generate placeholder stubs.**
3. **Author `<verify-dir>/run` (executable, mode `0755`).** Implement
   `info --json`, `launch --data-dir <dir> [--port <port>]`,
   `doctor --data-dir <dir> [--port <port>] --json`, and
   `cleanup --data-dir <dir>` (plus optional `reset`, `restart`, or `fuzz` when
   useful). Ensure:
   - zero mutation of the source checkout (disposable DB, sockets, logs, PID
     files, and writable state stay strictly inside `--data-dir`);
   - realistic seeded fixtures with distinctive, deterministic records;
   - dynamic `source_sha` resolved from live `HEAD` (`git rev-parse HEAD`);
   - toolchain shims resolved cleanly even under stripped `PATH`;
   - `doctor` fails (`ok: false`, non-zero) on an empty/stopped `--data-dir`
     and verifies live ownership + `source_sha` + seeded preconditions when
     healthy;
   - idempotent `cleanup` stops only `launch`-owned processes/containers and
     deletes only named runtime files under `--data-dir`.
4. **Author cold-agent documentation.** Write `<verify-dir>/SKILL.md`,
   `<verify-dir>/features/README.md`, and one or more user-POV
   `<verify-dir>/features/<journey>.md` guides with stable handles, concrete
   read-back steps, fatal vs non-fatal error rules, and honest fixture
   boundaries.
5. **Mandatory self-proof before handoff.** Never hand off an untested harness:
   - Run `verify-doctor.py --repo . --live --json` and require exit `0`.
   - Execute at least one full user-POV journey from `features/<journey>.md`
     against a launched instance, perform independent read-back proof, capture
     evidence outside `--data-dir`, run `cleanup`, and verify both proof
     survival and a clean checkout.
6. **Report what was created and proved.** Summarize surfaces, capabilities,
   journeys proved, timings, evidence paths, and any explicit boundaries
   (e.g. offline external APIs or mocked mailers).

## Mode 3: `verify` — Prove a Change, Bug Fix, or PR Live

Read [evidence-and-proof.md](references/evidence-and-proof.md) for proof rules.

1. **Resolve scope and adapter.** Inspect the diff/target (PR, branch diff,
   working tree, or named journey) and identify affected runnable surfaces.
   Locate `<verify-dir>/run` via auto-discovery. Run static
   `verify-doctor.py --repo . --json`. If a touched runnable surface has no
   adapter or is absent from `info --json` `surfaces`, **fail closed** — do not
   claim runtime verification.
2. **Read the project's cold-agent guide.** Load `<verify-dir>/SKILL.md`,
   `<verify-dir>/features/README.md`, and every relevant
   `<verify-dir>/features/<journey>.md`.
3. **Prepare isolated directories.** Create:
   - `$DATA_DIR` (fresh disposable temp directory for `launch`), and
   - `$EVIDENCE_DIR` (separate directory **outside** `$DATA_DIR` for retained
     proof).
4. **Run the verification lifecycle (always clean up on exit).**
   - `run launch --data-dir "$DATA_DIR" [--port "$PORT"]`: parse readiness
     receipt and confirm `source_sha == HEAD`.
   - `run doctor --data-dir "$DATA_DIR" [--port "$PORT"] --json`: require
     `ok: true` and exit `0`.
   - **Drive user-POV journeys** from `features/<journey>.md` plus any new
     behavior in the change. Use real browser automation, HTTP requests, or CLI
     invocations as appropriate to each declared surface.
   - **Prove state via independent read-back:** after every mutation, verify
     the exact distinctive literal/record through an independent read (page
     reload, second API/CLI query, and — when durability matters and `restart`
     or re-launch against the same `$DATA_DIR` is supported — after a restart).
   - **Enforce error discipline:** treat any same-origin HTTP `5xx`, uncaught
     browser `pageerror`, unhandled exception, or broken core asset as a
     **FAIL**. Offline third-party CDN fonts/tiles may be logged as non-fatal
     only if core behavior and target proof remain completely observable.
   - **Capture surviving evidence** into `$EVIDENCE_DIR` (screenshots, DOM
     snapshots, exact CLI/HTTP transcripts, redacted of secrets).
   - `run cleanup --data-dir "$DATA_DIR"` (always execute even if a step fails).
   - **Confirm survival and cleanliness:** verify every claimed evidence file
     exists and is non-empty in `$EVIDENCE_DIR`, no leaked processes or
     containers remain, and the repo checkout was not dirtied by the run.
5. **Baseline-vs-head reproduction for bug fixes.** When verifying a bug fix
   (or when `--baseline <ref>` is supplied):
   - Reproduce the failure on the base commit (using an isolated temporary git
     worktree or `reset` without disturbing the user's working tree) and record
     observed failing output; then prove the exact same journey passes on
     `HEAD`.
   - If baseline reproduction is genuinely impossible (e.g. brand-new surface
     or unavailable historical dependency), state that boundary explicitly —
     never imply baseline repro ran.
6. **Emit an honest verification report.** State verdict (`PASS`, `FAIL`, or
   `BLOCKED` — never pass an inconclusive or wrong-surface run), `source_sha`,
   surfaces exercised, journeys driven, exact read-back observations, evidence
   file paths, and explicit boundaries (what was real vs disposable/mocked, and
   any `[unrun]` items).

## Mode 4: `audit` — Maintain Verification Docs & Adapter Against Live App

Read [journey-authoring.md](references/journey-authoring.md) before auditing.

1. **Keep scope strict.** Only `<verify-dir>/` (`run`, `SKILL.md`,
   `features/*.md`) may be edited during `audit`. Never silently patch product
   code during a verification audit, and **never weaken assertions or edit
   verification docs to hide a broken product**.
2. **Cross-check docs against source.** Compare routes, CLI flags, API
   contracts, UI labels, seed fixtures, and surface declarations against the
   current codebase (inspecting source files in parallel if supported).
3. **Run live proof serially.** Run `verify-doctor.py --repo . --live --json`,
   then launch once and serially drive every journey in `features/*.md` with
   read-back checks, finishing with `cleanup` and evidence/checkout checks.
4. **Classify every finding into one of three outcomes:**
   - **`clean`**: adapter, docs, and live app align; every journey passed with
     read-back proof. Make no edits.
   - **`docs_or_adapter_drift`**: the product intentionally evolved (renamed
     route, updated copy, new required flag) and `<verify-dir>/` fell behind.
     Update `<verify-dir>/`, re-run `verify-doctor.py --live` and the affected
     journeys end-to-end, and report the diff.
   - **`product_regression`**: the live application is broken (5xx, crash,
     missing data, lost persistence, broken workflow). Leave the failing check
     intact and report the bug separately with exact executed reproduction
     steps, observed output, and retained evidence paths.
