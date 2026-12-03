# Quick Start

Agent SEO works in Claude Code, Codex, Antigravity, Pi, OpenClaw, Hermes, and
other `SKILL.md`-compatible agents. New Claude/Codex installs use the shared
marketplace; OpenClaw installs use ClawHub.

## 1. Install

Claude Code:

```text
/plugin marketplace add ivankuznetsov/agent-plugins
/plugin install agent-seo@aikuznetsov-marketplace
```

Codex:

```bash
codex plugin marketplace add ivankuznetsov/agent-plugins
```

Then open Codex, run `/plugins`, select `aikuznetsov-marketplace`, and install `agent-seo`.

Existing Claude Code users with `ivankuznetsov/claude-seo` can keep that marketplace installed.

Antigravity from a clone:

```bash
agy plugin install /path/to/agent-plugins/plugins/agent-seo
```

Hermes:

```bash
hermes skills install ivankuznetsov/agent-plugins/plugins/agent-seo/skills/agent-seo
```

Pi from a clone:

```bash
pi install /path/to/agent-plugins/plugins/agent-seo
```

OpenClaw from ClawHub:

```bash
openclaw plugins install clawhub:agent-seo
```

## 2. Configure Context

Fill in the files that shape the output:

1. `context/brand-voice.md` - voice, tone, vocabulary, positioning.
2. `context/features.md` - product or service features and differentiators.
3. `context/writing-examples.md` - 3-5 strong articles for style reference.

Optional but useful:

- `context/internal-links-map.md` for key pages and preferred anchors.
- `context/target-keywords.md` for keyword clusters.
- `context/style-guide.md` for editorial preferences.

## 3. Run Your First Workflow

Claude Code:

```text
/seo:research your topic
/seo:write your topic
/seo:humanize drafts/your-topic-*.md
/seo:fact-check drafts/your-topic-*.md
/seo:optimize drafts/your-topic-*.md
```

Codex:

```text
Use Agent SEO to research your topic.
Use Agent SEO to write an article from the research brief.
Use Agent SEO to humanize the draft for clarity and brand voice, then fact-check and optimize it.
```

Antigravity, Pi, OpenClaw, and Hermes use the same named-skill form:

```text
Use Agent SEO to audit drafts/your-topic.md for formatting controls.
```

Research briefs are saved in `research/`. Drafts are saved in `drafts/`.

## Optional Ruby Tools

Core workflows do not require Ruby. Install the optional local analysis tools only if you want keyword density, readability, SEO quality, search intent, and the formatting-audit CLI (read-only by default, with an optional cleaned copy):

```bash
cd data_sources/ruby
bundle config set --local path vendor/bundle
bundle install
```

## Common Workflows

```text
Research a topic
Write from a research brief
Analyze an existing URL or local article
Rewrite outdated content
Run a final optimization pass
Fetch quick-win keyword data
Score a draft with an optional AI-text detector
```

In Claude Code these map to `/seo:*` commands. In Codex, Antigravity, Pi,
OpenClaw, and Hermes, ask for Agent SEO by name and describe the workflow.

Agent SEO writes new project-local artifacts by default. It edits an existing
file only when you explicitly ask it to modify that exact path.

## Backlinks and quick wins from live data

`/seo:backlinks example.com` reports referring domains and the competitor gap
from an Ahrefs export you give it, from `AHREFS_API_KEY` if you select the API,
or from an Ahrefs connector your host already has (an alternative to the key).
Outreach comes back as drafts only and nothing is sent. `/seo:quick-wins` can
read Search Console, and optionally Ahrefs, when you select them and name the
site and date range; otherwise give it exports. Keep keys in your session or
secret manager, never in files.

## Optional detector scoring

Connect Pangram's opt-in remote OAuth MCP server (`https://www.pangram.com/mcp`,
no local API key needed — see `data-sources-setup.md`), or set `PANGRAM_API_KEY`
or `SEO_DETECT_COMMAND` (a local detector command) in your session, not in a
file. Then `/seo:detect drafts/topic.md` or `humanize` can report before and
after scores. With none configured, Agent SEO calls nothing and says "no
detector configured". Scores are indicative, not proof.

## More Detail

See `README.md` for installation, configuration, data source, and testing details.
