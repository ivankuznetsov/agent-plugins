# agent-plugins

This is the toolkit I use when working with coding agents. Six plugins,
vendored here so Claude Code, Codex, Antigravity, Pi, OpenClaw, and other
`SKILL.md` hosts can install them from a single Git clone. I package it as a
marketplace because that's what the agents read.

Six tools, six jobs. I picked or built each one to do a thing the others don't.

## What I use each for

**Customer-facing writing.** [`agent-writing`](plugins/agent-writing/) is what I reach for when the output is going to be read by humans who'll notice if the prose is flat. Posts, customer-facing copy, anything where voice matters. It runs three voices as rivals: a journalist who investigates and grounds, a writer who drafts, and an editor who cuts. The writer and editor never call each other — the cycle is external to both — because cooperation creates sycophancy. A single agent that drafts and then polishes its own work will praise the parts it just wrote.

**SEO content.** [`agent-seo`](plugins/agent-seo/) is my long-form pipeline for search — keyword research, drafting, humanizing AI-shaped prose, fact-checking, and optimizing against my existing site. `/seo:fact-check` ships as a first-class command because I want fact-checking inside the workflow, not bolted on after the article's already convinced me.

**UI work.** [`screenote`](plugins/screenote/) gives the agent eyes. It captures the rendered page, publishes it through the OAuth-enabled [Screenote CLI](https://github.com/ivankuznetsov/screenote-cli) for human annotation, and pulls the comments back into the agent's context. I use it when the agent needs to see what it just built, instead of guessing from the DOM.

**Project documentation.** [`llm-wiki`](plugins/llm-wiki/) bootstraps and maintains an LLM-readable wiki for the project, indexed by [QMD](https://github.com/tobilu/qmd). I use it to keep what one agent learned available to the next one, across sessions and across machines. The pattern is Karpathy's — the wiki is the agent's memory, not mine.

**Code review.** [`agent-reviewer`](plugins/agent-reviewer/) clones my team's best reviewers from their PR history and runs them as a review panel. It reads a reviewer's past comments *in the context of the code they were reviewing* and extracts a persona — what they care about, what they let slide, how they sound — not a rule list. Point it at several repos and it calibrates: separating the person's standards from what one codebase happened to drag out of them. It ships a cheat-proof, model-agnostic eval harness ([`plugins/agent-reviewer/eval/`](plugins/agent-reviewer/eval/)) so you can measure a persona against the real reviewer with any model and no way to game it.

**Runtime verification.** [`agent-verify`](plugins/agent-verify/) bootstraps and drives a project-owned verification harness (`.verify/`, or `.hive/verify/` in Hive repos with zero dependency on Hive) so agents prove changes against the running app instead of trusting unit tests or diffs. It boots disposable seeded state, drives user-POV journeys, requires independent read-back proof ("a toast or exit 0 is not persistence"), keeps evidence outside the temp data directory so proof survives cleanup, enforces anti-sabotage and `[unrun]` execution-proof rules, and audits verification docs without masking product regressions. Inspired by Lauren Tan (`poteto`) and Cursor's [`cursor/plugins/pstack`](https://github.com/cursor/plugins/tree/main/pstack), rebuilt independently as a harness-universal skill package for Claude Code, Codex, Antigravity (`agy`), Pi, OpenClaw, OpenCode, Hermes, and other `SKILL.md` hosts.

## Install

### Claude Code

```text
/plugin marketplace add ivankuznetsov/agent-plugins
/plugin install agent-writing@aikuznetsov-marketplace
/plugin install agent-seo@aikuznetsov-marketplace
/plugin install screenote@aikuznetsov-marketplace
/plugin install llm-wiki@aikuznetsov-marketplace
/plugin install agent-reviewer@aikuznetsov-marketplace
/plugin install agent-verify@aikuznetsov-marketplace
```

### Codex

```bash
codex plugin marketplace add ivankuznetsov/agent-plugins
```

Open Codex, run `/plugins`, select `aikuznetsov-marketplace`, and install the plugins you want.

### Pi

Clone this repository, then install any self-contained plugin directory:

```bash
pi install /path/to/agent-plugins/plugins/agent-writing
pi install /path/to/agent-plugins/plugins/agent-seo
pi install /path/to/agent-plugins/plugins/screenote
pi install /path/to/agent-plugins/plugins/llm-wiki
pi install /path/to/agent-plugins/plugins/agent-reviewer
pi install /path/to/agent-plugins/plugins/agent-verify
```

### OpenClaw

Install the same copied directories as native OpenClaw packages:

```bash
openclaw plugins install /path/to/agent-plugins/plugins/agent-writing
openclaw plugins install /path/to/agent-plugins/plugins/agent-seo
openclaw plugins install /path/to/agent-plugins/plugins/screenote
openclaw plugins install /path/to/agent-plugins/plugins/llm-wiki
openclaw plugins install /path/to/agent-plugins/plugins/agent-reviewer
openclaw plugins install /path/to/agent-plugins/plugins/agent-verify
```

### Antigravity (`agy`) & `SKILL.md` hosts

Antigravity installs plugins directly from GitHub URLs or local clones (no
separate marketplace registration command needed). Point `agy plugin install`
at the repository root to bulk-install all plugins under `plugins/`, or at a
single plugin subfolder URL:

```bash
# Bulk-install every plugin in this repository directly from GitHub
agy plugin install https://github.com/ivankuznetsov/agent-plugins

# Or install a single plugin directly from GitHub (no clone needed)
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-verify
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-seo
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-writing
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-reviewer
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/llm-wiki
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/screenote

# Or install from a local clone (repo root for bulk install, or one plugin directory)
agy plugin install /path/to/agent-plugins/plugins/agent-verify
```

All six plugins (`agent-verify`, `agent-seo`, `agent-writing`, `agent-reviewer`,
`llm-wiki`, and `screenote`) ship native `.antigravity-plugin/plugin.json`
manifests with bundled SVG logos.

For OpenCode, Hermes, Antigravity skill-only installs, or any other
`SKILL.md`-compatible agent, copy `plugins/agent-verify/skills/agent-verify`
into your host's skill root (for example `.agents/skills/agent-verify`,
`~/.gemini/config/skills/agent-verify`, `.opencode/skills/agent-verify`, or
`~/.hermes/skills/agent-verify`).

See the complete invocation and tested-version matrix in
[Agent compatibility](docs/agent-compatibility.md). Screenote 2.x users should
also read the [JSON CLI migration](docs/screenote-cli-migration.md) before
upgrading.

## Repository layout

```text
.claude-plugin/marketplace.json     # Claude Code marketplace catalog
.agents/plugins/marketplace.json    # Codex marketplace catalog
plugins/agent-writing               # vendored plugin files
plugins/agent-seo                   # vendored plugin files
plugins/screenote                   # vendored plugin files
plugins/llm-wiki                    # vendored plugin files
plugins/agent-reviewer              # vendored plugin files
plugins/agent-verify                # standalone verification plugin files
```

Plugins are vendored as plain directories, not submodules. Codex reads marketplace-local plugin paths from a normal clone and doesn't initialize submodules first, so vendoring is what makes a single repo work for both agents. `llm-wiki` and `agent-seo` have upstream plugin repositories; `screenote`, `agent-writing`, `agent-reviewer`, and `agent-verify` are maintained here. The Screenote CLI remains its own public repository.

## Development

When refreshing a plugin from an upstream source repo, I copy the contents into the matching `plugins/<name>` directory without the nested `.git` metadata, then update both marketplace catalogs if the plugin metadata changed.

Validate the contract, generated packages, and offline behavior after any edit:

```bash
python3 scripts/validate-agent-packages.py --inventory
python3 scripts/generate-agent-packages.py --check
python3 -m unittest discover -s tests -v
```

The required package contract, offline security suite, and isolated native-host
smokes are documented in [Agent compatibility](docs/agent-compatibility.md).

## The through-line

One principle shows up across all six plugins: **ground claims before producing them.** `llm-wiki` doesn't invent documentation — it reads source files and records uncertainty in `wiki/gaps.md`. `agent-writing`'s journalist never writes the story they cannot ground; every citation in a brief is verified against reality before the brief is final. `agent-seo` runs fact-check as a workflow step, not a final polish. `screenote` exists because pixels are easier to lie about than to look at. `agent-verify` refuses to treat a toast or exit code `0` as proof — it runs the app, drives the user journey, reads persisted state back, and verifies the evidence survived cleanup.

That's the style I want my agents to work in. The plugins are the implementation.

— [Ivan Kuznetsov](https://ikuznetsov.com)
