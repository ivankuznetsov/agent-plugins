# Project Verification Adapter Contract (v1)

Agent Verify defines a tiny, language-agnostic, tool-agnostic machine contract
so **any** coding agent or CI runner can boot, health-check, drive, and tear
down a project deterministically without hardcoding stack-specific commands.

It works identically for:

- **Standalone repositories** using `.verify/` (zero dependency on Hive), and
- **Hive-enabled repositories** using `.hive/verify/` (100% wire-compatible
  with Hive's shipped v1 adapter contract).

## Directory Layout

```text
.verify/                     # Or .hive/verify/ in Hive repositories
├── run                      # Regular, non-symlink, non-world-writable executable (0755)
├── SKILL.md                 # Cold-agent driving guide (YAML frontmatter + instructions)
└── features/
    ├── README.md            # Index listing every journey guide
    └── <journey>.md         # One user-POV journey per file
```

Rules:

- Every file inside `<verify-dir>/` must be a regular file with no symlink
  ancestry and no markdown link escaping `<verify-dir>/`.
- Keep proof artifacts (`$EVIDENCE_DIR`) **outside** `--data-dir` so `cleanup`
  never deletes captured proof.

## Schema Families (`verify-*` vs `hive-verify-*`)

All fields, types, enums, and constraints are identical across both families:

| Verb | Standalone default (`.verify/`) | Hive v1 compatible (`.hive/verify/`) |
| --- | --- | --- |
| `info --json` | `"schema": "verify-adapter"` | `"schema": "hive-verify-adapter"` |
| `launch` | `"schema": "verify-launch"` | `"schema": "hive-verify-launch"` |
| `doctor --json` | `"schema": "verify-adapter-doctor"` | `"schema": "hive-verify-adapter-doctor"` |

A single adapter MUST use one consistent family across `info`, `launch`, and
`doctor`. `verify-doctor.py` validates both families automatically (strictly
requiring `hive-verify-*` when validating `.hive/verify/` or when
`--schema-family hive` is passed).

## Required Verbs

### 1. `run info --json` (read-only, timeout 15s)

Declares the runnable surfaces and supported verbs without booting the app or
mutating the checkout. Prints ONE JSON object to stdout and exits `0`:

```json
{
  "schema": "verify-adapter",
  "schema_version": 1,
  "surfaces": ["web", "cli"],
  "capabilities": ["launch", "doctor", "cleanup", "restart"]
}
```

Validation rules:

- `schema`: `"verify-adapter"` or `"hive-verify-adapter"`.
- `schema_version`: integer `1`.
- `surfaces`: nonempty unique array; each value in `"web"`, `"cli"`, `"api"`,
  `"worker"` (interactive terminal/TUI apps declare `"cli"`).
- `capabilities`: unique array of lowercase identifiers matching
  `^[a-z][a-z0-9_-]*$`; MUST contain `"launch"`, `"doctor"`, and `"cleanup"`.
- No unknown top-level keys (`additionalProperties: false`).
- Zero checkout mutations (tracked files, dirty files, untracked files, git
  index, and `HEAD` must remain identical before and after `info --json`).

### 2. `run launch --data-dir <dir> [--port <port>]` (timeout 120s)

Boots disposable services, initializes and seeds realistic fixture state
strictly inside `--data-dir`, starts the app bound to `127.0.0.1:<port>` (when
`web` or `api` is declared), waits until truly ready, prints ONE JSON readiness
receipt to stdout, and exits `0`:

```json
{
  "schema": "verify-launch",
  "schema_version": 1,
  "surfaces": ["web", "cli"],
  "source_sha": "0123456789abcdef0123456789abcdef01234567",
  "port": 41234,
  "base_url": "http://127.0.0.1:41234",
  "instance_id": "verify-20261206-abc123",
  "env": {
    "APP_DATA_DIR": "/tmp/verify-data-xyz"
  },
  "writable_paths": [
    "/tmp/verify-data-xyz/runtime"
  ],
  "resources": [
    {
      "kind": "container",
      "runtime": "podman",
      "id": "verify-pg-abc123"
    }
  ]
}
```

Validation rules:

- `schema`: `"verify-launch"` or `"hive-verify-launch"`.
- `schema_version`: integer `1`.
- `surfaces`: nonempty unique subset of `["web", "cli", "api", "worker"]`.
- `source_sha`: 40-char (SHA-1) or 64-char (SHA-256) lowercase hex commit SHA
  matching live `git rev-parse HEAD` (never hardcoded).
- `port`: integer `1..65535`. **Required** when `"web"` or `"api"` is in
  `surfaces`; **forbidden** when neither `"web"` nor `"api"` is declared. If
  `--port` was supplied on the command line, `port` must equal it.
- `base_url` (optional, **only** when `"web"` or `"api"` is in `surfaces`):
  loopback HTTP URL matching `^http://127\.0\.0\.1:[1-9][0-9]{0,4}$` whose port
  matches `port`.
- `instance_id` (optional): `^[A-Za-z0-9._-]+$` (1..128 chars).
- `env` (optional): string map (`^[A-Za-z_][A-Za-z0-9_]*$` -> non-NUL string)
  with runtime variables needed to drive CLI/API tools against `--data-dir`.
  Never include production credentials.
- `writable_paths` (optional): unique non-empty paths strictly inside
  `--data-dir` and disjoint from reserved `<data-dir>/control/`.
- `resources` (optional): unique container custody entries
  `{"kind": "container", "runtime": "podman"|"docker", "id": "<name-or-id>"}`.
  Label containers at creation time (`verify.run_id=<VERIFY_RUN_ID>` and, when
  present, `hive.verify.run_id=<HIVE_VERIFY_RUN_ID>`) so orphaned containers
  can be reaped even if `launch` times out before emitting a receipt.
- No unknown top-level keys (`additionalProperties: false`).

### 3. `run doctor --data-dir <dir> [--port <port>] --json` (timeout 30s)

Read-only health probe against an instance rooted at `--data-dir`. Emits ONE
JSON object to stdout on **both** healthy (`ok: true`, exit `0`) and unhealthy
(`ok: false`, exit `1`) runs:

```json
{
  "schema": "verify-adapter-doctor",
  "schema_version": 1,
  "ok": true,
  "source_sha": "0123456789abcdef0123456789abcdef01234567",
  "port": 41234,
  "instance_id": "verify-20261206-abc123",
  "checks": [
    {"name": "process_alive", "ok": true, "message": "PID 12345 listening on 127.0.0.1:41234"},
    {"name": "source_sha", "ok": true, "message": "Matches HEAD"},
    {"name": "seeded_records", "ok": true, "message": "7 seeded companies present"}
  ]
}
```

Validation rules:

- `schema`: `"verify-adapter-doctor"` or `"hive-verify-adapter-doctor"`.
- `schema_version`: integer `1`.
- `ok`: boolean (`true` iff exit code is `0`; `false` iff exit code is
  non-zero).
- `source_sha`: 40/64-char hex commit SHA (must match `HEAD` when healthy).
- `port` (optional): integer `1..65535`.
- `instance_id` (optional): `^[A-Za-z0-9._-]+$` (1..128 chars).
- `checks` (optional): array of `{"name": "<str>", "ok": <bool>, "message": "<str>"}`
  (`message` optional, no extra keys).
- **Anti-stub requirement:** running `doctor` against an empty or cleaned
  `--data-dir` MUST return `ok: false` and a non-zero exit code.
- **Not just TCP open:** verify that the live process/container belongs to this
  `--data-dir`, runs the exact `HEAD` `source_sha`, and has usable seeded
  preconditions.

### 4. `run cleanup --data-dir <dir>` (timeout 30s)

Stops only resources started by `launch` for `--data-dir` (PIDs recorded under
`<data-dir>/control/` or `<data-dir>/runtime/`, containers created for this run)
and removes named temporary files strictly inside `--data-dir`.

- MUST NOT touch files outside `--data-dir` (especially `$EVIDENCE_DIR`).
- MUST NOT kill unrelated developer servers or databases.
- MUST be idempotent: running `cleanup` twice (or on an empty dir) exits `0`.
- After `cleanup`, `doctor --data-dir <dir> --json` MUST report `ok: false`.

## Optional Additive Capabilities

Declare these in `info --json` `capabilities` only when implemented:

- **`reset`** (`run reset --data-dir <dir> [--port <port>]`): restores clean
  seeded state without full container/runtime cold start; accelerates repeated
  journeys and baseline-vs-head bug-fix runs.
- **`restart`** (`run restart --data-dir <dir> [--port <port>]`): restarts the
  application server against the **same** `--data-dir` without re-seeding, so
  agents can prove writes survive a real process restart.
- **`fuzz`** (`run fuzz --data-dir <dir> [--port <port>] [--duration <sec>]`):
  runs autonomous property-based exploration against the launched disposable
  instance (for example, an LTL web/TUI fuzzer such as
  [Antithesis Bombadil](https://github.com/antithesishq/bombadil)) to uncover
  unscripted interaction crashes at near-zero token cost.

## Practical Hardening Lessons

1. **Stripped `PATH` & non-interactive shims:** Do not assume an interactive
   shell loaded `mise`, `asdf`, `rbenv`, `nvm`, or a virtualenv. Resolve the
   exact interpreter/binary inside `run` or fail with an actionable message.
2. **Host-side lifecycle vs sandboxed driving:** When running under a
   restricted agent sandbox (e.g. network-disabled or user-namespace-restricted
   containers), execute `launch` / `doctor` / `cleanup` on the host side and
   pass the loopback `base_url` + receipt to the driving step.
3. **Fast disposable databases:** Prefer ephemeral SQLite inside `--data-dir`
   or containerized Postgres/MySQL with `--tmpfs` and `--no-sync` (`fsync=off`)
   so cold `launch` finishes in seconds instead of minutes.
4. **Gitignored build assets:** If the app needs compiled assets (CSS/JS
   bundles) that are gitignored, build them into `--data-dir` or run the
   deterministic build step during `launch` without dirtying tracked files.
5. **Evidence survival by construction:** Always place `$EVIDENCE_DIR` outside
   `$DATA_DIR` and never run destructive recursive deletes on parent paths.

## Minimal CLI Adapter Skeleton

Use this structure as a starting point for a real `run` script (replace the
placeholder commands with your project's real runtime, seed, and health probe):

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SHA=$(git -C "$ROOT_DIR" rev-parse HEAD)
CMD=${1:-}
shift || true

DATA_DIR=""
PORT=""
while (($# > 0)); do
  case "$1" in
    --data-dir) DATA_DIR=${2:?missing --data-dir}; shift 2 ;;
    --port) PORT=${2:?missing --port}; shift 2 ;;
    --json) shift ;;
    *) printf 'unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
done

case "$CMD" in
  info)
    printf '{"schema":"verify-adapter","schema_version":1,"surfaces":["cli"],"capabilities":["launch","doctor","cleanup"]}\n'
    ;;
  launch)
    [[ -n $DATA_DIR ]] || { printf 'missing --data-dir\n' >&2; exit 2; }
    mkdir -p "$DATA_DIR/control" "$DATA_DIR/state"
    # Seed realistic fixture data into "$DATA_DIR/state" here.
    printf '%s\n' "$SHA" > "$DATA_DIR/control/source_sha"
    printf '{"schema":"verify-launch","schema_version":1,"surfaces":["cli"],"source_sha":"%s","env":{"APP_DATA_DIR":"%s"},"writable_paths":["%s/state"]}\n' \
      "$SHA" "$DATA_DIR" "$DATA_DIR"
    ;;
  doctor)
    [[ -n $DATA_DIR ]] || { printf 'missing --data-dir\n' >&2; exit 2; }
    if [[ -f "$DATA_DIR/control/source_sha" ]] && [[ $(cat "$DATA_DIR/control/source_sha") == "$SHA" ]]; then
      # Also verify seeded fixture preconditions before reporting ok:true.
      printf '{"schema":"verify-adapter-doctor","schema_version":1,"ok":true,"source_sha":"%s","checks":[{"name":"seeded_state","ok":true,"message":"fixture present"}]}\n' "$SHA"
      exit 0
    fi
    printf '{"schema":"verify-adapter-doctor","schema_version":1,"ok":false,"source_sha":"%s","checks":[{"name":"seeded_state","ok":false,"message":"not launched"}]}\n' "$SHA"
    exit 1
    ;;
  cleanup)
    [[ -n $DATA_DIR ]] || { printf 'missing --data-dir\n' >&2; exit 2; }
    rm -rf "$DATA_DIR/control" "$DATA_DIR/state"
    exit 0
    ;;
  *)
    printf 'usage: %s {info|launch|doctor|cleanup} ...\n' "$0" >&2
    exit 2
    ;;
esac
```
