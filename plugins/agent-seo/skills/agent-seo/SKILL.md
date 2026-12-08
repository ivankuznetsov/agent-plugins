---
name: agent-seo
description: "Complete SEO content workflow for Claude Code, Codex, Antigravity, Pi, OpenClaw, Hermes, and other SKILL.md-compatible agents. Use only when the user explicitly asks for Agent SEO, agent-seo, a /seo:* command, or one of its named SEO modes: research, write, humanize, fact-check, optimize, analyze-existing, rewrite, scrub, data, performance-review, audit, quick-wins, ai-visibility, agent-readiness, ai-markers, teach, design, detect, or backlinks. Do not select it for generic writing or analytics discussion. The scrub mode is a read-only formatting audit by default, with an explicit option to write a cleaned copy under rewrites/. Every supported host can invoke Agent SEO by name; Claude Code also exposes /seo:* commands."
---

# Agent SEO

Agent SEO creates, analyzes, and optimizes SEO content, and audits how a site is found by search engines, AI answer engines, and coding agents. Claude Code, Codex, Antigravity, Pi, OpenClaw, Hermes, and other `SKILL.md`-compatible agents all load this canonical skill. Claude Code users can also use `/seo:*` commands.

## Invocation

In Codex, Antigravity, Pi, OpenClaw, Hermes, or other `SKILL.md` hosts, respond to natural requests such as:

```text
Use Agent SEO to research [topic].
Use Agent SEO to write an article from research/brief-[slug]-[YYYY-MM-DD].md.
Use Agent SEO to check drafts/[slug].md for SEO gaps and factual claims.
```

Do not promise host-native `/seo:*` slash commands outside Claude Code. In Antigravity and Hermes, `/agent-seo` invokes this skill directly. When a user on any host mentions `/seo:<mode>`, run the matching workflow from this skill.

Canonical mode selectors: `research`, `write`, `humanize`, `fact-check`, `optimize`, `analyze-existing`, `rewrite`, `scrub`, `data`, `performance-review`, `audit`, `quick-wins`, `ai-visibility`, `agent-readiness`, `ai-markers`, `teach`, `design`, `detect`, and `backlinks`. Preserve the argument after the selector unchanged.

## Shared Ground Rules

- Use current web research for statistics, trends, competitor analysis, and factual claims; cite primary or authoritative source URLs.
- Load available context files from `context/` before writing or optimizing: `brand-voice.md`, `writing-examples.md`, `style-guide.md`, `seo-guidelines.md`, `target-keywords.md`, `internal-links-map.md`, `features.md`, `competitor-analysis.md`, and `voice-profile.md` when filled.
- Save durable artifacts to workspace folders (`research/`, `drafts/`, `rewrites/`, `published/`, `output/`) using lowercase hyphenated slugs and ISO dates.
- Default to new project-local artifacts. Never overwrite or edit an existing file unless the user explicitly asks to modify that exact path; otherwise return a preview or save a new file under `rewrites/`.
- Query configured analytics or SEO providers only after the user explicitly selects `data` or `performance-review` (or selects sources in `quick-wins`/`backlinks`). Name configured sources and requested scope before the first external call; never expose credentials or unrelated records.
- Use Ahrefs (API key or connector) only when the user selects `backlinks`, `quick-wins` with Ahrefs, or `data`, and names the domain. Outreach is drafts only: never send, post, or submit it. Never write API keys or tokens into files.
- Send text to an AI-text detector only when the user selects `detect` or `humanize` and a detector is configured (Pangram MCP, `PANGRAM_API_KEY`, or `SEO_DETECT_COMMAND`). Use StealthGPT MCP (`https://www.stealthgpt.ai/api/mcp/mcp`) only in `humanize` (never `detect`) when connected and explicitly requested or confirmed before the first paid chunk. Name each third-party service before the first send. With no detector configured, call nothing and report "no detector configured". Never write keys into files or reports.
- Ruby tools are optional. If Ruby, Bundler, or credentials are missing, continue with prompt-driven workflows and give setup guidance instead of failing.
- Resolve bundled `agents/`, `context/`, `data_sources/`, `hooks/`, and `scripts/` relative to the installed plugin root. Artifacts belong in the invocation working directory. Never depend on another checkout or developer-specific absolute paths.
- Call only the Ruby executables under `data_sources/ruby/bin/` and configured Ruby integrations. No Python modules ship; ignore older prose naming `data_sources/modules` and continue with Ruby or clearly labeled partial data.

## Workflow Map

| User intent | Claude command | Output |
| --- | --- | --- |
| Research a topic | `/seo:research [topic]` | `research/brief-[topic-slug]-[YYYY-MM-DD].md` |
| Write an article | `/seo:write [topic or brief]` | `drafts/[topic-slug]-[YYYY-MM-DD].md` |
| Humanize content | `/seo:humanize [file or text]` | Preview or new file under `rewrites/` |
| Fact-check content | `/seo:fact-check [file or text]` | `drafts/seo:fact-check-[topic-slug]-[YYYY-MM-DD].md` |
| Optimize a draft | `/seo:optimize [file]` | `drafts/optimization-report-[topic-slug]-[YYYY-MM-DD].md` |
| Analyze existing content | `/seo:analyze-existing [URL or file]` | `research/analysis-[post-slug]-[YYYY-MM-DD].md` |
| Rewrite content | `/seo:rewrite [topic or analysis]` | `rewrites/[topic-slug]-rewrite-[YYYY-MM-DD].md` |
| Audit/clean formatting controls | `/seo:scrub [file]` | Read-only formatting report, or cleaned copy under `rewrites/` |
| Fetch SEO data | `/seo:data [type]` | Data-backed recommendations |
| Review performance | `/seo:performance-review [days]` | `research/seo:performance-review-[YYYY-MM-DD].md` |
| Technical SEO audit | `/seo:audit [domain]` | `research/audit-[site-slug]-[YYYY-MM-DD].md` |
| Search Console quick wins | `/seo:quick-wins [domain or export]` | `research/quick-wins-[site-slug]-[YYYY-MM-DD].md` |
| AI answer engine visibility | `/seo:ai-visibility [domain]` | `research/ai-visibility-[site-slug]-[YYYY-MM-DD].csv` + report |
| Agent readiness | `/seo:agent-readiness [domain]` | `research/agent-readiness-[site-slug]-[YYYY-MM-DD].md` + `drafts/` |
| Detect writing patterns | `/seo:ai-markers [file or text]` | `research/ai-markers-[topic-slug]-[YYYY-MM-DD].md` |
| Build a voice profile | `/seo:teach [samples]` | `context/voice-profile.md` |
| Audit page layout and UI | `/seo:design [URL or file]` | `research/design-audit-[page-slug]-[YYYY-MM-DD].md` |
| AI-text detector score | `/seo:detect [file or text]` | Score report in chat; "no detector configured" if unset |
| Backlinks & competitor gap | `/seo:backlinks [domain or export]` | `research/backlinks-[site-slug]-[YYYY-MM-DD].md` + `output/` drafts |

## Research Workflow

1. Search the current landscape (`[topic] 2026`, statistics, trends, `best [topic]`, questions, problems, studies).
2. Identify primary/secondary/long-tail keywords, questions, and search intent (informational, navigational, transactional, commercial investigation) with confidence and format recommendation.
3. Compare live top 10 SERP results for sections, length, content gaps, featured snippets, and unique angles. Cross-check `context/`.
4. For buying-intent topics (pricing/limits, "X vs Y", "X alternative", migrations, cost queries), record each competitor claim from their own pricing or docs page with URL and access date; omit unverified claims.
5. Record the live-top-10 length benchmark and the first-hand element (own test, own numbers, or method at a stable URL); ask the user if none exists.
6. Save the brief (SEO foundation, competitive landscape, outline, sourced stats, internal links, meta preview, next steps) to `research/brief-[topic-slug]-[YYYY-MM-DD].md`.

## Writing Workflow

1. Read the relevant research brief and `context/` files, then search for current stats, authoritative sources, and competitor gaps.
2. Set length from the live top 10 and search intent (no fixed word target). Write a complete Markdown article with:
   - H1 with primary keyword; intro answering the query in 40–120 words with keyword in first 100 words
   - question-style H2s and H3s; 3–5 internal links; 2–3 authoritative external links
   - at least one first-hand element (own test, own numbers, or published method) and a dated source URL for every statistic (drop untraceable numbers)
   - for buying-intent pages: plain Markdown comparison table, dated claims from each competitor's own page, and never rank the user's product first in a roundup
   - metadata block (title, description, keywords, slug, links, word count, length benchmark), SEO checklist, and relevant CTA
3. Save to `drafts/[topic-slug]-[YYYY-MM-DD].md`. When asked, also save draft `llms.txt` and `SKILL.md` under `drafts/` (never publish).
4. Dispatch the five post-write agents: `content-analyzer`, `seo-optimizer`, `meta-creator`, `internal-linker`, and `keyword-mapper`. Preserve their distinct reports; missing Ruby/data inputs yield partial reports, not failure.

## Humanize Workflow

1. Read the file or text and dispatch `humanize` (`agents/humanize.md`). Choose **one** mutually exclusive path below:
2. **Path A (default — Editorial Revision)**: run the 24-pattern audit (inflated significance, notability claims, superficial `-ing` analysis, promotional language, vague attribution, formulaic sections, AI vocabulary, copula avoidance, negative parallelisms, rule-of-three padding, elegant-variation synonyms, fake quotations, excessive headings, fragments, repetitive/generic conclusions, generic transitions, canned reader address, restatement, hedging, throat-clearing, chatbot artifacts, decorative styling, em-dash overuse) with contextual gating (skip quotes, citations, code, rare em dashes, and domain terms such as financial "leverage" or "foster care"; `seo-markers` covers the mechanical subset). Follow `context/voice-profile.md` when filled (run `teach` first if samples were supplied and none exists), preserving meaning, facts, and citations. Optional detector score loop (Path A only, when a detector is configured): score original, then revise and rescore for up to 3 rounds; keep a round only when the score improves and facts/numbers/URLs/quotations/citations are unchanged; stop early when a round does not improve; report before/after scores, rounds taken, and stop reason. Always state scores are indicative, not proof. If none is configured, skip and say "no detector configured".
3. **Path B (opt-in — StealthGPT MCP pass, mutually exclusive with Path A)**: run only when `stealthgpt` MCP is connected and explicitly requested or confirmed (name StealthGPT as a paid third-party service first). **Skip Path A and the 3-round editorial score loop completely.**
   - Chunk prose-only blocks (~300–1,000 words), stripping tables, code, frontmatter, and short UI labels.
   - Call `stealthgpt:humanize_text` (`model: "super"`, `qualityMode: "quality"`, `outputFormat: "markdown"`, or `"text"` when headings/lists stay outside chunks since `"markdown"` can alter headings/lists) and poll `stealthgpt:get_run_status` until terminal (target `howLikelyToBeDetected >= 80`). Cache `runId`s and raw prose in workspace-local `tmp/stealthgpt-cache/` so completed runs are never re-paid. Retry a chunk scoring `< 80` at most once (max 2 runs/chunk), keep the higher-scoring cached output, flag any still `< 80`, and stop immediately on terminal errors (e.g., `"Payment required"`).
   - Splice returned prose verbatim — do NOT let an LLM polish or smooth it (even light post-editing raises detector AI scores).
   - Run a surgical single-token fact-check pass only: verify numbers, currencies, percentages, tax/fee calculations, and dates; restore heading/list structure if altered; fix StealthGPT tells (range commas `3, 7 days` -> `3 to 7 days`, inverted negatives, hallucinated acronyms/affiliate claims, regulatory/compliance disclaimers). Check with `seo-humanize-guard` (`--raw tmp/stealthgpt-cache/...`).
   - Optional **single** Pangram check: call `pangram:check_for_ai` (`model: "pangram-4"`; poll with `task_id` on `PROCESSING`) on final prose or sample pages (caveat: indicative statistical signals, not proof of authorship).
4. Return a preview for pasted text, or save to `rewrites/[topic-slug]-humanized-[YYYY-MM-DD].md`. Edit the original only when the user explicitly asks to modify that exact path.

## Fact-Check Workflow

1. Extract factual claims (statistics, dates, product claims, technical assertions, rankings, comparisons, quotes) in a separate pass unbiased by verification. Prioritize high-impact claims.
2. Verify against primary/authoritative current sources (2–3 independent sources for key claims). Label each `VERIFIED`, `NEEDS UPDATE`, `UNVERIFIABLE`, or `LIKELY FALSE` with corrections and source URLs.
3. Apply accepted corrections while preserving meaning and citations. Save file reports to `drafts/seo:fact-check-[topic-slug]-[YYYY-MM-DD].md`.

## Optimization Workflow

1. Audit keyword density/placement/stuffing, heading hierarchy, readability, active voice, internal links (`context/internal-links-map.md`), external link authority/freshness, metadata lengths, slug, snippets, alt text, schema, and CTA.
2. Dispatch `content-analyzer`, `seo-optimizer`, `meta-creator`, `internal-linker`, and `keyword-mapper`. Score out of 100 across four 25-point categories (content quality, keyword optimization, technical/on-page SEO, links/authority) with priority fixes, quick wins, strategic improvements, meta/link recommendations, keyword map, checklist, and publishing readiness.
3. Verify length fits the live top 10 and intent, a first-hand element exists, and every statistic has a dated source URL. When asked, add draft `llms.txt` and `SKILL.md` under `drafts/`.
4. Save to `drafts/optimization-report-[topic-slug]-[YYYY-MM-DD].md`.

## Analyze Existing Workflow

1. Fetch or read the URL/file and assess freshness, keyword/intent fit, gaps, readability, and metadata.
2. Run `content-analyzer` and compare against top 10–20 SERP competitors (length benchmark, structure, gaps, freshness).
3. Produce a health score, quick wins, strategic improvements, rewrite recommendation, and initial brief if needed. Save to `research/analysis-[post-slug]-[YYYY-MM-DD].md`.

## Rewrite Workflow

1. Read the original and any analysis report; pick scope (light update, moderate refresh, major rewrite, overhaul).
2. Keep accurate sections and unique insights; update stale stats, examples, metadata, and links; fill competitor gaps; preserve ranking-sensitive URL slug unless asked otherwise.
3. Save to `rewrites/[topic-slug]-rewrite-[YYYY-MM-DD].md` and `rewrites/changes-[topic-slug]-[YYYY-MM-DD].md`.
4. Dispatch `content-analyzer`, `seo-optimizer`, `meta-creator`, and `internal-linker` as the four-agent review wave (label partial data if optional inputs are missing).

## Scrub Workflow

The `scrub` selector is a **read-only formatting audit** of an existing Markdown file by default. Refuse missing paths, directories, non-Markdown files, symlinks, or paths resolving outside the working directory (`../` traversal or escaping symlinked directories).

1. Read without modifying contents or permissions. Count Unicode `Cf` format-control characters and em dashes with line/column locations.
2. By default, do not change characters or create a copy; return the report in chat. `seo-scrub` performs the same read-only audit and reports `content_changed: false`.
3. Only when the user explicitly asks to clean the file (or passes `--output`/`--clean` to `seo-scrub`), write a cleaned copy removing format controls and replacing em dashes with ` - ` under `rewrites/[topic-slug]-scrubbed-[YYYY-MM-DD].md` (`seo-scrub --clean` writes `rewrites/<stem>-scrubbed.md`). Never overwrite the source or any existing file unless the user names that exact path. Confine the output path to the working directory.

## Data Workflow

Run only after an explicit `data` request. Supported types: `priority [limit]` (10), `opportunities [days]` (30), `quick-wins [days]` (30), `declining [days]` (30), `page [url]`, `backlinks [domain]`, `authority [domain]`, `competitors [domain]`.

Name the requested scope and check configuration before calling Ruby integrations: `GA4_PROPERTY_ID`/`GA4_CREDENTIALS_PATH`, `GSC_SITE_URL`/`GSC_CREDENTIALS_PATH`, `DATAFORSEO_LOGIN`/`DATAFORSEO_PASSWORD`, `AHREFS_API_KEY`. Cross-check 5–10 sampled DataForSEO/Ahrefs keywords against live search and flag mismatches as unverified. If unconfigured, give setup guidance instead of failing; label partial results clearly.

## Audit Workflow

Read-only technical SEO audit. Gather domain, one-line product description, and 3–5 comparable sites (state assumptions). Dispatch `audit` (`agents/audit.md`: crawl basics, `robots.txt` and AI crawler rules, sitemap sampling, page/rendered-HTML checks, redirects, duplicate intent, structured data). Return a table (`URL`, `Issue`, `Fix`, `Effort`, `Priority`) plus top 3 findings. Save to `research/audit-[site-slug]-[YYYY-MM-DD].md`. Never edit a live site or request indexing.

## Quick Wins Workflow

Search Console analysis (separate from `data quick-wins`). Run only with user exports or explicitly selected sources and scope:
1. Source order: (a) selected live sources via `seo-quick-wins --gsc [--ahrefs] --days N` through `DataAggregator` (never queries unselected sources; Ahrefs needs `AHREFS_API_KEY` and a domain); (b) user CSV exports (`Queries.csv`, `Pages.csv`); (c) otherwise stop and say so. Label missing sources; never guess.
2. Dispatch `quick-wins` (`agents/quick-wins.md`): find positions 5–20, mine question/prompt/long/commercial queries, inspect live top 10, cross-check Ahrefs vs GSC, and propose titles, headings, 40–120 word answers, and an internal-link table.
3. Save to `research/quick-wins-[site-slug]-[YYYY-MM-DD].md` with a 1-month re-measurement plan.

## Backlinks Workflow

Read-only backlink profile and competitor gap; outreach is drafts only (never send, post, or submit).
1. Name the domain and competitors; state which source will run:
   - Ahrefs API (only when selected and `AHREFS_API_KEY` is set): `seo-backlinks --domain DOMAIN --ahrefs [--competitor DOMAIN]`
   - User CSV/TSV export: `seo-backlinks --domain DOMAIN --csv FILE [--competitor-csv NAME=FILE]`
   - An Ahrefs connector (MCP) when connected to the host agent: fetch domain rating, backlink stats, referring domains, and organic competitors, save to a local CSV, and run `seo-backlinks --csv`. The connector is an alternative to `AHREFS_API_KEY`.
   - If none exists, ask for an export and stop.
2. Dispatch `backlinks` (`agents/backlinks.md`) for referring-domain count, DR distribution, top domains, dated new/lost, and competitor gap (label missing sources).
3. Use `--drafts` for outreach drafts under `output/` (never invent contacts). Save report to `research/backlinks-[site-slug]-[YYYY-MM-DD].md`.

## AI Visibility Workflow

Build 20 buyer prompts, run each on each engine via an official API or user-signed-in session, and dispatch `ai-visibility` (`agents/ai-visibility.md`) to log `prompt, engine, mentioned, position, cited_urls, date` to `research/ai-visibility-[site-slug]-[YYYY-MM-DD].csv`. Rank cited domains, report gaps/actions and monthly diff. Outreach and forum posts are drafts only.

## Agent Readiness Workflow

Dispatch `agent-readiness` (`agents/agent-readiness.md`) to test `/llms.txt`, `/SKILL.md`, `/.well-known/search`, `Accept: text/markdown`, and agent-visible homepage/docs. Draft `llms.txt`, `SKILL.md`, and Markdown docs under `drafts/` (declared visible files only; no hidden text on normal pages). Save report to `research/agent-readiness-[site-slug]-[YYYY-MM-DD].md`.

## Performance Review Workflow

Collect available GA4, GSC, DataForSEO, and Ahrefs data. Dispatch `performance` (`agents/performance.md`) to score opportunities as **50% impact**, **30% effort**, and **20% confidence** consistently across hosts. Save executive summary, priority queue, roadmap, and metrics to `research/seo:performance-review-[YYYY-MM-DD].md`.

## AI Markers Workflow

Detect-only scan. Dispatch `ai-markers` (`agents/ai-markers.md`) on file or text, quote each match with pattern/location, list gated matches separately with reasons, never claim authorship, and never edit or write cleaned copies. Save file scans to `research/ai-markers-[topic-slug]-[YYYY-MM-DD].md`.

## Teach Workflow

Dispatch `teach` (`agents/teach.md`) on 2+ writing samples (files, URLs, or text) to document rhythm, person, formality, diction, structure, punctuation, and quoted excerpts. Save to `context/voice-profile.md` if missing or blank template; if already filled, save `context/voice-profile-[YYYY-MM-DD].md` and ask before replacing.

## Design Workflow

Read-only UI/layout audit. Dispatch `design` (`agents/design.md`) on URL, screenshots, or local HTML/CSS/components to list generic tells (candy gradients, glows/blobs, emoji/sparkle labels, uneven spacing, shouty copy, tracked uppercase labels) with locations, then propose a product-grounded direction without editing. Save to `research/design-audit-[page-slug]-[YYYY-MM-DD].md`. Informed by Unslop by Damir Sokolovsky (https://github.com/heydamir/unslop, CC BY 4.0); checklist wording is original.

## Detect Workflow

Optional AI-text detector scoring (indicative, not proof).
1. Check available detector in order: (a) an opt-in **Pangram connector (MCP)** (`https://www.pangram.com/mcp`, OAuth — no local API key needed; call `check_for_ai` and poll with `task_id` on `PROCESSING` rather than resubmitting text), else (b) `PANGRAM_API_KEY` via `seo-detect` (`pangram-4`, async task poll to `STAGE_SUCCESS`), else (c) `SEO_DETECT_COMMAND` via `seo-detect` (local command, stdin -> JSON with `fraction_ai` or `score`), else report "no detector configured" and stop without calling anything.
2. Name the detector, then score the file or text (`check_for_ai` on the Pangram MCP connector, or `seo-detect --file PATH`). Report `prediction_short`, `fraction_ai`, `fraction_ai_assisted`, `fraction_human` (or local score).
3. State limits (English-biased, weak vs paraphrase, Fast-DetectGPT high default FPR); never claim authorship from a score; never write keys into files or reports.

## Ruby Analysis Tools

Optional executables in `data_sources/ruby/bin/`:

```bash
seo-keywords --file article.md --keyword "topic" --json
seo-readability --file article.md --json
seo-quality --file article.md --keyword "topic" --json
seo-intent "how to choose a tool" --json
seo-scrub --file article.md --stats
seo-markers --file article.md --json
seo-markers-benchmark --json
seo-detect --file article.md --json
seo-humanize-guard --original orig.md --raw stealthgpt.md --final final.md --json
seo-backlinks --domain example.com --csv backlinks.csv --json
seo-quick-wins --gsc --days 30 --json
```

Manual setup: `cd data_sources/ruby && bundle config set --local path vendor/bundle && bundle install`. Claude Code may run `scripts/ensure-deps.sh` on `SessionStart`; other hosts run manual setup only if using optional Ruby tools.

## Quality Targets

- Primary keyword density: 1–2% (H1, first 100 words, 2–3 H2s, meta title, meta description).
- Article length: set from the live top 10 and search intent (no fixed target); include a first-hand element and dated source URL per statistic.
- Links: 3–5 internal links, 2–3 authoritative external links.
- Metadata & readability: meta title 50–60 chars, meta description 150–160 chars, 8th–10th grade readability, varied rhythm, no filler or unsupported claims.
