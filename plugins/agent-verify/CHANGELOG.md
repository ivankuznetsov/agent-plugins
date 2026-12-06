# Changelog

## [0.1.0] - 2026-12-06

### Added

- Initial standalone, harness-universal `agent-verify` plugin for Claude Code,
  Codex, Antigravity (`agy`), Pi, OpenClaw, OpenCode, Hermes, and generic
  `SKILL.md` hosts.
- Canonical verification workflow (`skills/agent-verify/SKILL.md`) covering
  `init`, `verify`, `audit`, and `doctor` modes with read-back persistence
  proof, baseline-vs-head bug-fix reproduction, fail-closed surface gating,
  evidence survival outside disposable `--data-dir`, and anti-sabotage /
  `[unrun]` execution-proof discipline.
- Standalone `.verify/` v1 adapter contract (`info`, `launch`, `doctor`,
  `cleanup`, plus optional `reset`, `restart`, and `fuzz` capabilities) with
  transparent interoperability for repositories already using Hive's
  `.hive/verify/` v1 layout (zero dependency on Hive).
- Portable, stdlib-only contract validator
  (`skills/agent-verify/scripts/verify-doctor.py`) supporting read-only static
  diagnostics and `--live` end-to-end lifecycle verification.
- Bundled reference specifications (`adapter-contract.md`,
  `evidence-and-proof.md`, `journey-authoring.md`) and full attribution to
  Lauren Tan (`poteto`) and `cursor/plugins/pstack`.
