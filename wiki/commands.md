# Public entrypoints

Claude Code retains its established slash commands:

- Agent Reviewer: `/reviewer:extract`, `/reviewer:review`, and
  `/reviewer:update`, including `--passes` and `--min-confidence` review options.
- Agent SEO: `/seo:analyze-existing`, `/seo:data`, `/seo:fact-check`,
  `/seo:humanize`, `/seo:optimize`, `/seo:performance-review`, `/seo:research`,
  `/seo:rewrite`, `/seo:scrub`, and `/seo:write`.
- Agent Verify: `agent-verify` (skill-first entrypoint with `init`, `verify`,
  `audit`, and `doctor` modes across Claude Code, Codex, Antigravity, Pi,
  OpenClaw, OpenCode, Hermes, and generic `SKILL.md` hosts).
- Agent Writing: `/write:editor-ru`, `/write:editor`, `/write:full`,
  `/write:journalist`, `/write:writer-ivan`, `/write:writer-ru`, and
  `/write:writer`.
- LLM Wiki: `bootstrap`, `upgrade`, `research`, `wiki-plan`, and `wiki-status`
  in its plugin namespace. The prefixed name prevents Claude Code's built-in
  `/status` from resolving to the plugin skill.
- Screenote: `/screenote [viewport] <URL-or-page>`,
  `/snapshot [viewport] <base-URL>`, and `/feedback [viewport] [filter]`.

`feedback` retrieves annotation crops and root/reply attachments into private
local files. It may add one image to a comment only when the image reply and
exact file are explicitly requested or approved.

Codex uses the installed plugin skill names. Pi and OpenClaw use
`agent-reviewer`, `agent-seo`, `agent-verify`, `agent-writing`, `screenote`,
`snapshot`, and `feedback`. LLM Wiki retains its collision-safe Pi names on both generated
hosts: `wiki-bootstrap`, `wiki-upgrade`, `wiki-research`, `wiki-plan`, and
`wiki-status`.

LLM Wiki bootstrap creates the requested project wiki. Hooks, schedulers, and
provider-backed maintenance require a separate explicit approval;
`wiki-status` reports both consent flags without changing them.

Generated Claude command wrappers choose one canonical mode and forward
arguments without reparsing them. `tests/fixtures/entrypoints.json` is the
compatibility authority for legacy argument grammar.

Agent SEO keeps `/seo:scrub` for compatibility, but it only reports formatting
controls with one-based line/column locations and never changes the source
file. The 2.0 CLI rejects non-Markdown paths, symlinks, and the removed
`--output` mutation surface. `/seo:humanize` writes a new artifact unless the
user explicitly requests an in-place edit of the exact path.
