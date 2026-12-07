# Agent Verify

Standalone, harness-universal runtime verification for coding agents. Bootstrap
a project-owned `.verify/` harness (or interoperate transparently with Hive's
`.hive/verify/` v1 layout), drive the live application like a user, prove state
changes with independent read-back checks, retain surviving evidence outside
disposable data directories, and audit verification docs without masking
product regressions.

**Zero dependency on Hive or Cursor.** Works in any repository across Claude
Code, Codex, Antigravity (`agy`), Pi, OpenClaw, OpenCode, Hermes, and any other
`SKILL.md`-compatible agent.

## Attribution & Inspiration

The verification methodology behind Agent Verify — project-owned verification
skills written for a cold agent, user-POV `features/` journey maps, read-back
persistence proof ("a toast, HTTP 200, or exit 0 is not persistence"),
baseline-vs-head bug-fix reproduction, maintenance audits that report real
product regressions separately instead of softening docs, and anti-sabotage /
execution-proof discipline — was inspired by **Lauren Tan (`poteto`)** and
Cursor's [`cursor/plugins/pstack`](https://github.com/cursor/plugins/tree/main/pstack).

Agent Verify is an independent, original, harness-universal implementation built
from scratch as a portable `SKILL.md` plugin package (see [NOTICE](NOTICE)).

## Why Agent Verify

Coding agents routinely pass unit tests and still ship broken runtime flows:
empty seed tables, broken assets, silent 500s, missing persistence across
reloads or restarts, or "fixed" bugs never reproduced before the patch.

Agent Verify turns live verification into a small, project-owned contract:

```text
.verify/                     # Default in standalone repos (or .hive/verify/ in Hive repos)
├── run                      # Executable: info | launch | doctor | cleanup (+ optional reset/restart/fuzz)
├── SKILL.md                 # Cold-agent driving guide (routes, handles, fixtures, read-back rules)
└── features/
    ├── README.md            # Index of user-POV journeys
    └── <journey>.md         # Concrete steps, read-back proof, and boundaries
```

- **Standalone by default, Hive-compatible out of the box.** If a repo already
  ships `.hive/verify/` (`hive-verify-*` v1 schemas), Agent Verify detects and
  uses it directly without needing Hive installed.
- **Read-back proof over optimistic UI.** Writes must be confirmed by an
  independent read (page reload, second CLI/API query, or restart against the
  same `--data-dir`).
- **Evidence survives cleanup by construction.** Screenshots, DOM snapshots,
  and logs live in `$EVIDENCE_DIR` outside disposable `--data-dir`; `cleanup`
  stops only what `launch` started and leaves proof intact.
- **Fail closed & anti-sabotage.** Empty repos never get fake stubs; missing
  runnable surface coverage fails closed instead of passing from unit tests;
  High findings require executed reproduction + observed output (or explicit
  `[unrun]` tag); lint/security/test/verify gates are never loosened to pass.

## Install

### Claude Code

```text
/plugin marketplace add ivankuznetsov/agent-plugins
/plugin install agent-verify@aikuznetsov-marketplace
```

Invoke with `/agent-verify` or natural language.

### Codex

```bash
codex plugin marketplace add ivankuznetsov/agent-plugins
```

Open Codex, run `/plugins`, select `aikuznetsov-marketplace`, and install
`agent-verify` (or run `codex plugin add agent-verify@aikuznetsov-marketplace`).
Invoke with `$agent-verify:agent-verify` or natural language.

### Antigravity (`agy`)

Install directly from GitHub (no clone or separate marketplace registration
needed) — either `agent-verify` alone via its subfolder URL, or every plugin
in `agent-plugins` at once via the repository URL:

```bash
# Single plugin directly from GitHub
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-verify

# Or bulk-install all plugins from ivankuznetsov/agent-plugins
agy plugin install https://github.com/ivankuznetsov/agent-plugins

# Or install from a local clone
agy plugin install /path/to/agent-plugins/plugins/agent-verify
```

For standalone skill-only discovery (no plugin manifest required), copy the
self-contained skill directory into your workspace or global customization
root, or register it in `.agents/skills.json` / `~/.gemini/config/skills.json`:

```bash
# Workspace-scoped
cp -R /path/to/agent-plugins/plugins/agent-verify/skills/agent-verify .agents/skills/agent-verify

# Machine-global
cp -R /path/to/agent-plugins/plugins/agent-verify/skills/agent-verify ~/.gemini/config/skills/agent-verify
```

Invoke with `/agent-verify` or natural language.

### Pi

Clone this repository and install the self-contained plugin package:

```bash
pi install /path/to/agent-plugins/plugins/agent-verify
```

Invoke as `agent-verify`.

### OpenClaw

Install the self-contained plugin directory from a clone:

```bash
openclaw plugins install /path/to/agent-plugins/plugins/agent-verify
```

Invoke as `agent-verify`.

### OpenCode, Hermes, and Other `SKILL.md` Hosts

`skills/agent-verify/` is completely self-contained (`SKILL.md`, `references/`,
and `scripts/verify-doctor.py`). Copy it into your host's skill directory:

```bash
# OpenCode (project or global)
cp -R /path/to/agent-plugins/plugins/agent-verify/skills/agent-verify .opencode/skills/agent-verify
# or ~/.config/opencode/skills/agent-verify

# Hermes
hermes skills install ivankuznetsov/agent-plugins/plugins/agent-verify/skills/agent-verify
# or: cp -R /path/to/agent-plugins/plugins/agent-verify/skills/agent-verify ~/.hermes/skills/agent-verify
```

## Usage

Ask your agent to run any of the four modes:

| Mode | Example prompt | What it does |
| --- | --- | --- |
| `init` | *"Use Agent Verify to bootstrap `.verify/` for this repo."* | Inspects runnable surfaces, authors `.verify/run`, `SKILL.md`, and `features/*.md`, and self-proves end-to-end before handoff (refuses fake stubs on empty repos). |
| `verify` | *"Use Agent Verify to verify my current PR live."* | Launches disposable runtime, runs `doctor`, drives user-POV journeys, performs independent read-back proof (and baseline-vs-head repro for bug fixes), retains evidence outside `--data-dir`, runs `cleanup`, and verifies proof survived. |
| `audit` | *"Use Agent Verify to audit our verification docs against the live app."* | Cross-checks `.verify/` (or `.hive/verify/`) against source and live runs; classifies findings as `clean`, `docs_or_adapter_drift`, or `product_regression` (never weakens checks to hide real bugs). |
| `doctor` | *"Use Agent Verify to validate our `.verify/` contract."* | Runs `verify-doctor.py` statically (read-only) or with `--live` for full disposable lifecycle verification. |

### Portable Contract Validator CLI

Run `verify-doctor.py` directly from any terminal or CI job (Python 3.10+
standard library only, zero external packages):

```bash
# Read-only static contract check (auto-detects .verify/ or .hive/verify/)
python3 skills/agent-verify/scripts/verify-doctor.py --repo /path/to/project --json

# Full disposable end-to-end lifecycle smoke (negative empty-dir doctor ->
# launch -> positive doctor -> evidence survival -> idempotent cleanup)
python3 skills/agent-verify/scripts/verify-doctor.py --repo /path/to/project --live --json
```

## Components

| Path | Role |
| --- | --- |
| [`skills/agent-verify/SKILL.md`](skills/agent-verify/SKILL.md) | Canonical multi-harness workflow (`init`, `verify`, `audit`, `doctor`). |
| [`skills/agent-verify/references/adapter-contract.md`](skills/agent-verify/references/adapter-contract.md) | Full v1 `.verify/` and `.hive/verify/` adapter protocol and schemas. |
| [`skills/agent-verify/references/evidence-and-proof.md`](skills/agent-verify/references/evidence-and-proof.md) | Read-back proof, baseline-vs-head bug-fix repro, `[unrun]` & anti-sabotage rules. |
| [`skills/agent-verify/references/journey-authoring.md`](skills/agent-verify/references/journey-authoring.md) | Cold-agent `SKILL.md`, user-POV `features/*.md`, seeds, and `audit` classification. |
| [`skills/agent-verify/scripts/verify-doctor.py`](skills/agent-verify/scripts/verify-doctor.py) | Zero-dependency static + `--live` adapter contract validator. |
| [`NOTICE`](NOTICE) | Attribution to Lauren Tan (`poteto`) and `cursor/plugins/pstack`. |
| [`CHANGELOG.md`](CHANGELOG.md) | Release history. |

## License

MIT — see [LICENSE](LICENSE) and [NOTICE](NOTICE).
