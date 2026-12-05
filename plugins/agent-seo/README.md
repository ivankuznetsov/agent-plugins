# Agent SEO

Existing Claude Code installs that use `ivankuznetsov/claude-seo` remain supported. New installs should use the shared `ivankuznetsov/agent-plugins` marketplace.

Agent SEO is a plugin and `SKILL.md` package for Claude Code, Codex, Antigravity,
Pi, OpenClaw, Hermes, and other `SKILL.md`-compatible agents. Use it by name to
research topics, write articles, revise prose for clarity and brand voice,
fact-check claims, analyze existing pages, audit technical SEO/AI visibility/agent
readiness, and review performance or backlink data.

## Installation

### Claude Code

Add the shared marketplace and install Agent SEO:

```text
/plugin marketplace add ivankuznetsov/agent-plugins
/plugin install agent-seo@aikuznetsov-marketplace
```

Existing legacy marketplace installs still work:

```text
/plugin marketplace add ivankuznetsov/claude-seo
/plugin install agent-seo@agent-seo
```

### Codex

Add the shared marketplace:

```bash
codex plugin marketplace add ivankuznetsov/agent-plugins
```

Then open Codex, run `/plugins`, select `aikuznetsov-marketplace`, and install `agent-seo`.

Codex loads Agent SEO as a skill, not as native `/seo:*` slash commands. Ask for the skill by name:

```text
Use Agent SEO to research podcast monetization.
Use Agent SEO to write an article from research/brief-podcast-monetization-2026-04-29.md.
Use Agent SEO to audit drafts/podcast-monetization.md for SEO gaps and factual claims.
```

### Antigravity

Install as a full plugin (loads the `agent-seo` skill — invokable via `/agent-seo`
or natural language — plus all 18 bundled subagents and optional Ruby tools):

```bash
agy plugin install /path/to/agent-plugins/plugins/agent-seo
```

Or install from GitHub once published:

```bash
agy plugin install https://github.com/ivankuznetsov/agent-plugins/tree/main/plugins/agent-seo
```

For standalone skill-only discovery (without bundled subagents), copy
`skills/agent-seo/` into `.agents/skills/agent-seo` (workspace) or
`~/.gemini/config/skills/agent-seo` (global).

### Hermes (and other `SKILL.md` agents)

Install via the Hermes CLI or copy the skill folder:

```bash
hermes skills install ivankuznetsov/agent-plugins/plugins/agent-seo/skills/agent-seo
# Or copy the whole plugin directory into your skills root for bundled agents/context/Ruby tools:
cp -R /path/to/agent-plugins/plugins/agent-seo ~/.hermes/skills/agent-seo
```

### Pi

Install the self-contained package directory from a clone:

```bash
pi install /path/to/agent-plugins/plugins/agent-seo
```

### OpenClaw

Install the public ClawHub release:

```bash
openclaw plugins install clawhub:agent-seo
```

For development against a clone, install the local directory instead:

```bash
openclaw plugins install /path/to/agent-plugins/plugins/agent-seo
```

Codex, Antigravity, Pi, OpenClaw, and Hermes expose `agent-seo` with the same
nineteen modes and artifact paths as Claude Code. Invoke it by name, for example:

```text
Use Agent SEO to audit article.md for formatting controls.
```

### Requirements

- Claude Code, Codex, Antigravity, Pi, OpenClaw, Hermes, or another `SKILL.md`-compatible agent
- Ruby 3.0+ with Bundler, optional and only needed for local analysis tools

Core prompt-driven workflows work without Ruby: research, write, humanize, fact-check, optimize, rewrite, and analyze existing content.

## Claude Commands

Claude Code users can use these slash commands:

| Command | Description |
| --- | --- |
| `/seo:research [topic]` | Keyword research with web search |
| `/seo:write [topic]` | Write an SEO-optimized article |
| `/seo:humanize [file]` | Revise clarity, specificity, rhythm, and brand voice |
| `/seo:fact-check [file]` | Verify claims using web search |
| `/seo:optimize [file]` | Final SEO optimization |
| `/seo:rewrite [topic]` | Update existing content |
| `/seo:analyze-existing [URL or file]` | Analyze content for improvements |
| `/seo:scrub [file]` | Audit formatting controls (optional cleaned copy under `rewrites/`) |
| `/seo:ai-markers [file]` | Detect writing patterns and quote each match (no authorship claim) |
| `/seo:teach [samples]` | Build a voice profile from writing samples |
| `/seo:design [URL or file]` | Audit page layout and UI for generic visual tells (read-only) |
| `/seo:detect [file or text]` | Optional AI-text detector score (Pangram or a local command); indicative, not proof |
| `/seo:backlinks [domain or export path]` | Referring domains, DR distribution, competitor gap, and outreach drafts (never sent) |
| `/seo:audit [domain]` | Technical SEO audit (crawl basics, robots, sitemap, rendered HTML) |
| `/seo:quick-wins [domain or export path]` | Search Console quick wins (positions 5–20, question queries, internal links) |
| `/seo:ai-visibility [domain]` | AI answer engine mention and citation check |
| `/seo:agent-readiness [domain]` | Agent readiness (`llms.txt`, `SKILL.md`, Markdown responses) |
| `/seo:data [type]` | Fetch GA4/GSC/DataForSEO/Ahrefs data |
| `/seo:performance-review [days]` | Review content performance |

## Codex Skill Workflows

Codex users should describe the workflow naturally:

- "Use Agent SEO to research [topic]"
- "Use Agent SEO to write from this research brief"
- "Use Agent SEO to humanize this draft for clarity and brand voice"
- "Use Agent SEO to fact-check this article"
- "Use Agent SEO to optimize this file before publishing"
- "Use Agent SEO to fetch quick-win keyword data"

The installed `agent-seo` skill maps those requests to the same workflows as the Claude commands.

## Typical Workflow

```text
/seo:research cloud storage        # Claude command form
/seo:write cloud storage
/seo:humanize drafts/cloud-*.md
/seo:fact-check drafts/cloud-*.md
/seo:optimize drafts/cloud-*.md
```

In Codex, use the same sequence as natural language:

```text
Use Agent SEO to research cloud storage.
Use Agent SEO to write a draft from the cloud storage research brief.
Use Agent SEO to humanize, fact-check, and optimize the draft.
```

Each step builds on the previous one. Research saves a brief, writing loads it automatically when available, and review steps work on saved drafts.

## Backlinks and Ahrefs

`/seo:backlinks` builds a report from the first source available: the Ahrefs API
(`AHREFS_API_KEY`, with `seo-backlinks --ahrefs`), else an Ahrefs or other CSV
export you provide, else an Ahrefs connector (MCP) already connected to your
host agent. The connector is an alternative to `AHREFS_API_KEY`, not an
addition. The report covers the referring-domain count, DR distribution, top
referring domains, new and lost domains when the data has dates, and the
competitor gap (domains that link to competitors but not to you). Outreach is
written as drafts under `output/` and is never sent. No keys go in files.

`/seo:quick-wins` can use Search Console, and optionally Ahrefs top pages and
keywords, through `seo-quick-wins --gsc [--ahrefs]` when you select those
sources and name the scope. Otherwise it uses exports. Missing sources are
labelled in the report.

## Optional StealthGPT humanizer pass

`humanize` defaults to standard editorial revision. When the opt-in
**StealthGPT OAuth MCP** server (`https://www.stealthgpt.ai/api/mcp/mcp`, using
`humanize_text` and `get_run_status`) is connected and explicitly requested or
confirmed, `humanize` runs a mutually exclusive StealthGPT pass: prose-only
chunking (~300–1,000 words), local `runId` + raw prose caching under
`tmp/stealthgpt-cache/`, verbatim splicing without LLM polishing, surgical
single-token fact-checking verified with `seo-humanize-guard`, and an optional
single Pangram check (skipping the 3-round editorial detector score loop). See
[`data-sources-setup.md`](data-sources-setup.md).

## Optional AI-text detector scoring

`seo-detect` and the editorial `humanize` score loop are optional and off unless a
detector is configured. Scores are **indicative, not proof**. Never put keys in
files; use a secret manager or a protected shell session.

- **Pangram OAuth MCP (opt-in, no local API key)**: connect your host to
  `https://www.pangram.com/mcp` via OAuth (`check_for_ai`). Your key stays
  server-side; see [`data-sources-setup.md`](data-sources-setup.md).
- **Pangram REST API (CLI fallback)**: set `PANGRAM_API_KEY`. The CLI POSTs the
  text to `https://text.external-api.pangram.com/task` with `model: pangram-4`
  and an `x-api-key` header, then polls `GET /task/{id}` until `STAGE_SUCCESS`.
  It reports `prediction_short`, `fraction_ai`, `fraction_ai_assisted`, and
  `fraction_human`. Your text is sent to Pangram.
- **Local command hook**: set `SEO_DETECT_COMMAND` to a command that reads text
  on stdin and prints JSON with `fraction_ai` (or `score`) between 0 and 1.
  Wrap an open-source detector such as Binoculars, Fast-DetectGPT, or the OpenAI
  RoBERTa detector. Nothing is sent over the network by Agent SEO in this mode.
- **Neither set**: nothing is called and the result is `no detector configured`
  (exit status 0).

Limits to keep in mind: detectors are English-biased, weak against paraphrase,
and can misjudge human text. Fast-DetectGPT has a high false-positive rate at
its default threshold; the OpenAI RoBERTa detector is older and was trained on
GPT-2 output. Treat all scores as a hint to review, not a verdict.

In editorial revision mode (Path A), `humanize` runs up to 3 revision rounds
only when a detector is configured. It reports the score before and after, stops
early when the score stops improving, and rejects any round that changes
numbers, URLs, or quotations. When the StealthGPT pass (Path B) runs, this
3-round loop is skipped in favor of a single verification check.

## Optional Ruby Analysis Tools

Ruby tools live in `data_sources/ruby/bin/`:

```bash
seo-keywords --file article.md --keyword "podcast tips" --json
seo-readability --file article.md --json
seo-quality --file article.md --keyword "podcast tips" --json
seo-intent --keyword "how to start a podcast"
seo-scrub --file article.md --stats
seo-markers --file article.md --json
seo-markers-benchmark --json
seo-detect --file article.md --json
seo-humanize-guard --original orig.md --raw stealthgpt.md --final final.md --json
seo-backlinks --domain example.com --csv backlinks.csv --json
seo-quick-wins --gsc --days 30 --json
```

`seo-scrub` is a read-only audit by default. Pass `--clean` or `--output` to
write a cleaned copy under `rewrites/` (in-place only when `--output` names the
source path). See [`MIGRATION-2.0.md`](MIGRATION-2.0.md) for the 2.0 audit
schema and the 2.1 write path. `seo-markers-benchmark` reads fixtures under
`data_sources/ruby/test/fixtures/ai_markers` (available in source checkouts;
excluded from published ClawHub archives via `.clawhubignore`).

Manual setup:

```bash
cd data_sources/ruby
bundle config set --local path vendor/bundle
bundle install
```

Claude Code runs `scripts/ensure-deps.sh` from its SessionStart hook when Ruby is available. Codex users should run the manual setup command only if they want the optional Ruby tools.

## Configuration

Customize files in `context/` for your brand:

| File | Purpose |
| --- | --- |
| `brand-voice.md` | Tone, messaging, vocabulary |
| `writing-examples.md` | Style reference articles |
| `style-guide.md` | Editorial standards |
| `seo-guidelines.md` | SEO requirements |
| `target-keywords.md` | Keyword priorities |
| `internal-links-map.md` | Internal linking targets |
| `features.md` | Product or service positioning |

Optional live data sources:

Use a secret manager, OS keychain, or exported environment variables. If a
credential file is unavoidable, store it outside the repository with mode
`0600`; never put service-account JSON or API secrets in a project-local file.

```bash
export GA4_PROPERTY_ID="your-property-id"
export GA4_CREDENTIALS_PATH="path/to/credentials.json"
export GSC_SITE_URL="https://yoursite.com"
export GSC_CREDENTIALS_PATH="path/to/credentials.json"
export DATAFORSEO_LOGIN="your-login"
export DATAFORSEO_PASSWORD="your-password"
export AHREFS_API_KEY="your-api-key"
```

## Project Structure

```text
agent-seo/
├── .claude-plugin/
│   ├── plugin.json
│   └── marketplace.json
├── .codex-plugin/
│   └── plugin.json
├── .antigravity-plugin/plugin.json
├── skills/agent-seo/SKILL.md
├── commands/
├── agents/
├── hooks/hooks.json
├── scripts/
│   ├── ensure-deps.sh
│   └── humanize-guard.sh
├── data_sources/ruby/
├── context/
├── drafts/
├── published/
├── rewrites/
└── research/
```

## Running Tests

```bash
cd data_sources/ruby
bundle exec ruby -Ilib:test -e 'Dir["test/*_test.rb"].sort.each { |f| require File.expand_path(f) }'
```

## License

MIT
