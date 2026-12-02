---
name: agent-seo
description: "Complete SEO content workflow for Claude Code, Codex, Pi, and OpenClaw. Use only when the user explicitly asks for Agent SEO, agent-seo, a /seo:* command, or one of its named SEO modes: research, write, humanize, fact-check, optimize, analyze-existing, rewrite, scrub, data, performance-review, audit (technical SEO audit), quick-wins (Search Console analysis), ai-visibility (AI answer engine citation check), agent-readiness (llms.txt, SKILL.md, Markdown for agents), ai-markers (detect-only pattern quotes), teach (build a voice profile from samples), design (layout and UI audit for generic visual tells), detect (optional AI-text detector scoring), or backlinks (referring domains and competitor gap). Do not select it for generic writing or analytics discussion. The scrub mode is a read-only formatting audit by default, with an explicit option to write a cleaned copy under rewrites/. All four hosts can invoke Agent SEO by name; Claude Code also exposes the workflows as /seo:* commands."
---

# Agent SEO

Agent SEO creates, analyzes, and optimizes long-form SEO content, and audits how a site is found by search engines, AI answer engines, and coding agents. Claude Code,
Codex, Pi, and OpenClaw all load this canonical skill. Claude Code users can
also use the `/seo:*` command files.

## Invocation

In Codex, Pi, and OpenClaw, respond to natural requests such as:

```text
Use Agent SEO to research podcast monetization.
Use Agent SEO to write an article from research/brief-podcast-monetization-2026-04-29.md.
Use Agent SEO to check drafts/podcast-monetization.md for SEO gaps and factual claims.
```

Do not promise Codex-, Pi-, or OpenClaw-native `/seo:*` slash commands. Those
command names are the Claude Code interface. When a user on another host
mentions `/seo:research`, `/seo:write`, or another `/seo:*` command, run the
equivalent workflow from this skill.

The canonical mode selectors are `research`, `write`, `humanize`, `fact-check`,
`optimize`, `analyze-existing`, `rewrite`, `scrub`, `data`, `performance-review`, `audit`, `quick-wins`,
`ai-visibility`, `agent-readiness`, `ai-markers`, `teach`, `design`, `detect`, and `backlinks`. Preserve the argument after the selector unchanged.

## Shared Ground Rules

- Use current web research for statistics, trends, competitor analysis, and factual claims.
- Prefer primary or authoritative sources for facts and cite source URLs in reports and drafts.
- Load available context files from `context/` before writing or optimizing: `brand-voice.md`, `writing-examples.md`, `style-guide.md`, `seo-guidelines.md`, `target-keywords.md`, `internal-links-map.md`, `features.md`, `competitor-analysis.md`, and `voice-profile.md` when it has been filled.
- Save durable artifacts to the existing workspace folders: `research/`, `drafts/`, `rewrites/`, and `published/`.
- Default to new project-local artifacts. Never overwrite or edit an existing file unless the user explicitly asks to modify that exact path; otherwise return a preview or save a new file under `rewrites/`.
- Query configured analytics or SEO providers only after the user explicitly selects `data` or `performance-review`. Before the first external query, name the configured sources and requested scope; never reveal credentials or unrelated records in output.
- Use Ahrefs (API key or connector) only when the user selects `backlinks`, `quick-wins` with Ahrefs, or `data`, and has named the domain. Outreach is drafts only: never send, post, or submit it. Never write API keys or connector tokens into files.
- Send text to an AI-text detector only when the user selects `detect` or the `humanize` score loop and a detector is configured. Name the detector before the first send. Without `PANGRAM_API_KEY` or `SEO_DETECT_COMMAND`, call nothing and report "no detector configured". Never write detector keys into files or reports.
- Use lowercase hyphenated slugs and ISO dates in generated filenames.
- Ruby tools are optional. If Ruby, Bundler, or data source credentials are missing, continue with prompt-driven workflows and give setup guidance instead of failing.
- Resolve bundled `agents/`, `context/`, `data_sources/`, `hooks/`, and `scripts/`
  relative to the installed plugin root. Artifacts belong in the invocation
  working directory. Never depend on another checkout or a developer-specific
  absolute path.
- Agents and workflows call only the Ruby executables under
  `data_sources/ruby/bin/` and the configured Ruby integrations. No Python
  analysis modules ship with this plugin; if older prose names
  `data_sources/modules`, ignore it and continue with Ruby or clearly labeled
  partial data.

## Workflow Map

| User intent | Claude command equivalent | Output |
| --- | --- | --- |
| Research a topic | `/seo:research [topic]` | `research/brief-[topic-slug]-[YYYY-MM-DD].md` |
| Write an article | `/seo:write [topic or brief]` | `drafts/[topic-slug]-[YYYY-MM-DD].md` |
| Humanize content | `/seo:humanize [file or text]` | Rewritten response or new file under `rewrites/` |
| Fact-check content | `/seo:fact-check [file or text]` | `drafts/seo:fact-check-[topic-slug]-[YYYY-MM-DD].md` |
| Optimize a draft | `/seo:optimize [file]` | `drafts/optimization-report-[topic-slug]-[YYYY-MM-DD].md` |
| Analyze existing content | `/seo:analyze-existing [URL or file]` | `research/analysis-[post-slug]-[YYYY-MM-DD].md` |
| Rewrite content | `/seo:rewrite [topic or analysis]` | `rewrites/[topic-slug]-rewrite-[YYYY-MM-DD].md` |
| Audit or clean formatting controls | `/seo:scrub [file]` | Read-only formatting report, or a cleaned copy under `rewrites/` when requested |
| Fetch SEO data | `/seo:data [type]` | Data-backed recommendations |
| Review performance | `/seo:performance-review [days]` | `research/seo:performance-review-[YYYY-MM-DD].md` |
| Technical SEO audit | `/seo:audit [domain]` | `research/audit-[site-slug]-[YYYY-MM-DD].md` |
| Search Console quick wins | `/seo:quick-wins [domain or export path]` | `research/quick-wins-[site-slug]-[YYYY-MM-DD].md` |
| AI answer engine visibility | `/seo:ai-visibility [domain]` | `research/ai-visibility-[site-slug]-[YYYY-MM-DD].csv` plus a short report |
| Agent readiness | `/seo:agent-readiness [domain]` | `research/agent-readiness-[site-slug]-[YYYY-MM-DD].md` and drafts under `drafts/` |
| Detect writing patterns | `/seo:ai-markers [file or text]` | `research/ai-markers-[topic-slug]-[YYYY-MM-DD].md` |
| Build a voice profile | `/seo:teach [samples]` | `context/voice-profile.md` |
| Audit page layout and UI | `/seo:design [URL or file]` | `research/design-audit-[page-slug]-[YYYY-MM-DD].md` |
| Score text with an AI-text detector | `/seo:detect [file or text]` | Score report in chat; "no detector configured" when none is set |
| Report on backlinks and competitor gap | `/seo:backlinks [domain or export path]` | `research/backlinks-[site-slug]-[YYYY-MM-DD].md`, outreach drafts under `output/` |

## Research Workflow

Use this when the user asks for topic research, keyword research, competitor analysis, or content planning.

1. Search the current landscape:
   - `[topic] 2026`, `[topic] statistics`, `[topic] trends`, `best [topic]`
   - `[topic] questions`, `how to [topic]`, `[topic] problems`
   - `[topic] research study`, `[topic] industry report`, `[topic] expert opinion`
2. Identify the primary keyword, secondary keywords, long-tail variations, related questions, and search intent.
3. Run the intent-analysis pass and classify search intent as informational, navigational, transactional, or commercial investigation, with confidence and content format recommendation.
4. Compare the top 10 SERP results for common sections, word count, content gaps, featured snippet opportunities, and unique angles.
5. Cross-check context files for brand voice, product positioning, internal links, target keywords, and SEO requirements.
6. Produce a research brief with SEO foundation, competitive landscape, recommended outline, statistics to include, source URLs, internal linking strategy, meta preview, and next steps.
7. For buying-intent topics (pricing and limits, "X vs Y", "X alternative", migration guides, cost queries), record each competitor claim from that competitor's own pricing or docs page with the claim, URL, and date accessed. Leave out anything you cannot verify.
8. Record the length benchmark from the live top 10 and the first-hand element the article will contain (own test, own numbers, or a method at a stable URL). If none exists, ask the user for one.
9. Save to `research/brief-[topic-slug]-[YYYY-MM-DD].md`.

## Writing Workflow

Use this when the user asks to create a new long-form article.

1. Read the relevant research brief if available.
2. Load brand voice, writing examples, style guide, SEO guidelines, target keywords, internal links, and product features from `context/`.
3. Search for current statistics, examples, best practices, authoritative sources, and competitor gaps before drafting.
4. Set the length from the live top 10 and the search intent recorded in the brief; there is no fixed word target. Write a complete markdown article with:
   - H1 containing the primary keyword naturally
   - an introduction that answers the question in the first 40 to 120 words, with the keyword in the first 100 words
   - question-style H2 sections with useful H3 subsections as the topic needs
   - 3-5 internal links and 2-3 authoritative external links
   - at least one first-hand element: your own test, your own numbers, or a method published at a stable URL
   - a dated source URL for every statistic; drop any number you cannot trace
   - for buying-intent pages: a plain Markdown comparison table, claims taken from each competitor's own page with the date accessed, and never the user's product ranked first in a roundup
   - practical examples, clear takeaways, and a conclusion with a relevant CTA
5. Include frontmatter or a metadata block with meta title, meta description, primary keyword, secondary keywords, URL slug, links, and word count and the length benchmark.
6. Add an SEO checklist covering keyword placement, links, metadata lengths, word count, hierarchy, readability, and CTA.
7. Save to `drafts/[topic-slug]-[YYYY-MM-DD].md`. When the user asks, also save draft `llms.txt` and `SKILL.md` files for the site as new files under `drafts/` (see the Agent Readiness Workflow); never publish them.
8. Dispatch the five established post-write agents: `content-analyzer`,
   `seo-optimizer`, `meta-creator`, `internal-linker`, and `keyword-mapper`.
   Preserve their distinct reports: content analysis, SEO recommendations,
   metadata options, internal-link opportunities, and keyword mapping. Missing
   optional Ruby/data inputs produce partial reports, not a failed article.

## Humanize Workflow

Use this when the user explicitly selects `humanize` to revise content for
clarity, specificity, rhythm, and brand voice.

1. Read the file or supplied text.
2. Run the established 24-pattern audit: inflated significance, notability
   claims, superficial `-ing` analysis, promotional language, vague
   attribution, formulaic sections, overused AI vocabulary, copula avoidance,
   negative parallelisms, rule-of-three padding, elegant-variation synonyms,
   fake quotations, excessive headings, sentence fragments, repetitive
   conclusions, generic transitions, canned reader address, needless
   restatement, hedging, throat-clearing, chatbot artifacts, decorative
   styling, em-dash overuse, and generic conclusions. Apply contextual
   gating: skip matches inside quotations, citations, and code; skip rare
   legitimate uses (one or two em dashes in a long article) and domain
   uses such as financial "leverage" or "foster care". The optional
   `seo-markers` CLI and its false-positive tests implement this subset.
3. If `context/voice-profile.md` exists and is filled, follow it. If the
   user has provided samples and no profile exists, run the Teach Workflow
   first.
4. Replace overused em dashes and decorative styling when they reduce clarity.
5. Preserve meaning, facts, and source citations. Revise freely for clarity,
   rhythm, specificity, and brand voice.
6. Add specificity, varied rhythm, concrete examples, and practical judgments where the draft is generic.
7. Return a preview for supplied text. For a file path, save the revision to
   `rewrites/[topic-slug]-humanized-[YYYY-MM-DD].md` by default. Modify the
   original only when the user explicitly asks to edit that exact path.
8. Score loop (optional, only when a detector is configured; see the Detect
   Workflow). Score the original, then revise and rescore for up to 3 rounds.
   Keep a round only if the score improves and meaning, facts, numbers, URLs,
   quotations, and citations are unchanged. Stop early when a round does not
   improve the score. Report the score before and after, the rounds taken, and
   why the loop stopped. Always say scores are indicative, not proof. If no
   detector is configured, skip this step and say "no detector configured".

## Fact-Check Workflow

Use this when the user asks to verify a draft or specific claims.

1. Run a separate extraction pass for factual claims: statistics, dates,
   company/product claims, technical assertions, rankings, comparisons, and
   quotes. Do not let verification bias which claims get extracted.
2. Prioritize high-impact claims first.
3. In a separate verification pass, search primary or authoritative sources;
   use recent sources for fast-changing topics and seek 2-3 independent sources
   for important claims.
4. Mark each claim as `VERIFIED`, `NEEDS UPDATE`, `UNVERIFIABLE`, or `LIKELY FALSE`.
5. Suggest exact corrections and cite the best source URL.
6. Apply accepted corrections to the checked content, preserving meaning and
   citations; do not stop after producing recommendations.
7. Save the compatibility report to
   `drafts/seo:fact-check-[topic-slug]-[YYYY-MM-DD].md` when checking a file.

## Optimization Workflow

Use this for final SEO review before publishing.

1. Audit keyword density, placement, semantic variations, and stuffing risk.
2. Check heading hierarchy, word count, paragraph length, sentence length, readability, active voice, and scannability.
3. Validate internal links against `context/internal-links-map.md` and check external links for authority and freshness.
4. Review meta title length, meta description length, URL slug, featured snippet opportunities, image alt text needs, and schema suggestions.
5. Assess brand alignment, introduction strength, value delivery, conclusion, and CTA.
6. Dispatch `content-analyzer`, `seo-optimizer`, `meta-creator`,
   `internal-linker`, and `keyword-mapper` on the complete draft. Score the
   result out of 100 as four explicit 25-point categories: content quality,
   keyword optimization, technical/on-page SEO, and links/authority. Produce
   priority fixes, quick wins, strategic improvements, meta options, link
   recommendations, keyword distribution, final checklist, and publishing
   readiness.
7. Check that length fits the live top 10 and intent, that a first-hand element exists, and that every statistic has a dated source URL.
8. When the user asks, include draft `llms.txt` and `SKILL.md` files for the optimized site in the report as new files under `drafts/`.
9. Save to `drafts/optimization-report-[topic-slug]-[YYYY-MM-DD].md`.

## Analyze Existing Workflow

Use this when the user gives a URL or existing file for audit.

1. Fetch or read the content, including headings and structure.
2. Identify publication age, freshness issues, target keyword, search intent, keyword placement, content gaps, readability problems, and metadata issues.
3. Run `content-analyzer` metrics and compare current coverage with the top
   10-20 SERP competitors, including their length/word-count benchmark,
   structure, gaps, and freshness where evidence is available.
4. Produce a content health score, quick wins, strategic improvements, detailed analysis, rewrite recommendation, and an initial research brief if a rewrite is needed.
5. Save to `research/analysis-[post-slug]-[YYYY-MM-DD].md`.

## Rewrite Workflow

Use this when the user asks to refresh or improve existing content.

1. Read the original content and any analysis report.
2. Choose rewrite scope: light update, moderate refresh, major rewrite, or complete overhaul.
3. Keep still-accurate sections and unique insights; update outdated statistics, examples, terminology, metadata, and links.
4. Add sections that fill competitor gaps and remove duplicate or outdated material.
5. Preserve ranking-sensitive URL slug unless the user asks otherwise.
6. Save the rewritten article to `rewrites/[topic-slug]-rewrite-[YYYY-MM-DD].md` and a change summary to `rewrites/changes-[topic-slug]-[YYYY-MM-DD].md`.
7. Dispatch `content-analyzer`, `seo-optimizer`, `meta-creator`, and
   `internal-linker` as the established four-agent rewrite
   review wave. Keep partial-data labels when optional inputs are unavailable.

## Scrub Workflow

The `scrub` selector is a **formatting audit** of an existing Markdown file,
read-only by default. Refuse a missing path, directory, non-Markdown input,
symlink, or any path whose real location is outside the invocation working
directory (including `../` traversal and symlinked directories).

1. Read the file without changing its contents or permissions.
2. Count Unicode category `Cf` format-control characters and em dashes. Report
   their line and column locations so the user can distinguish intentional
   punctuation from accidental artifacts.
3. By default, do not remove characters, rewrite punctuation, or create a
   cleaned copy. Return the report in chat. The optional Ruby `seo-scrub` CLI
   performs the same read-only audit and reports `content_changed: false`.
4. If the user explicitly asks to clean the file, or passes `--output` or
   `--clean` to `seo-scrub`, write a cleaned copy that removes format-control
   characters and replaces em dashes with a spaced hyphen (` - `). Save it as
   a new file under `rewrites/[topic-slug]-scrubbed-[YYYY-MM-DD].md` by
   default (`seo-scrub --clean` uses `rewrites/<stem>-scrubbed.md`). Never
   overwrite or edit the source, or any other existing file, unless the user
   names that exact path. Validate the output path the same way as the input:
   it must stay inside the working directory.

## Data Workflow

Use this when the user asks for live performance data, priority queues, opportunities, quick wins, declining content, page analysis, backlink data, authority, or competitors.

Supported types:

- `priority [limit]` (default 10)
- `opportunities [days]` (default 30)
- `quick-wins [days]` (default 30)
- `declining [days]` (default 30)
- `page [url]`
- `backlinks [domain]`
- `authority [domain]`
- `competitors [domain]`

Run this workflow only after an explicit `data` request. Before running Ruby
data calls, name the requested scope and check configuration:

- `GA4_PROPERTY_ID` and `GA4_CREDENTIALS_PATH`
- `GSC_SITE_URL` and `GSC_CREDENTIALS_PATH`
- `DATAFORSEO_LOGIN` and `DATAFORSEO_PASSWORD`
- `AHREFS_API_KEY`

Cross-check third-party data: for rank, SERP, or keyword data from DataForSEO or Ahrefs, pick a sample of 5 to 10 keywords, run a live search for each, and compare the live top results and positions with the provider's values. Flag every difference (bad fetches, location or device mismatch, stale cache) in the output and label the affected figures as unverified.

If no data sources are configured, respond with setup guidance and explain what each source provides. Do not attempt a Ruby call that is guaranteed to fail. If some sources are configured, return partial results and clearly label missing sources.

## Audit Workflow

Use this when the user asks for a technical SEO audit of a domain. Read-only.

1. Gather the domain, a one-line product description, and 3 to 5 comparable sites; state any assumption.
2. Dispatch the bundled `audit` agent: crawl basics, `robots.txt` and AI crawler rules, sitemap sampling, page checks, rendered-HTML check, redirect chains, duplicate intent, and structured data.
3. Return a table of URL, issue, fix, effort, and priority, plus the three highest-impact findings.
4. Save to `research/audit-[site-slug]-[YYYY-MM-DD].md`. Ask before any edit; never change a live site or request indexing.

## Quick Wins Workflow

Use this for Search Console analysis. Run it only after the user provides exports or explicitly selects a configured Search Console source and a named scope (site, date range). This mode is separate from the `data` type `quick-wins`.

1. Choose the data source, in this order:
   - Selected live sources: when the user chose Search Console (and optionally Ahrefs top pages and keywords) and named the scope, run `seo-quick-wins --gsc [--ahrefs] --days N`. It reads through `DataAggregator`, initialises only the sources you pass, and never queries a source the user did not select. Ahrefs needs `AHREFS_API_KEY` and a named domain.
   - Exports: otherwise use the user's `Queries.csv` and `Pages.csv`.
   - If neither exists, say so and stop.
   Label every missing source in the report (for example "ahrefs: not configured"); do not fill gaps with guesses.
2. Dispatch the bundled `quick-wins` agent on the data.
3. Find pages at positions 5 to 20, mine question, prompt-style, long, and commercial-intent queries, and read the live top 10 for each target query. Treat Ahrefs keyword and top-page data as a cross-check, and flag differences from Search Console.
4. Propose titles, headings, answer placement, and internal links as a table (source URL, target URL, anchor, location).
5. Save to `research/quick-wins-[site-slug]-[YYYY-MM-DD].md` and a re-measurement plan for a month later.

## Backlinks Workflow

Use this when the user asks for a backlink profile, referring domains, link gaps against competitors, or link-building targets. Read-only; outreach is drafts only.

1. Name the domain and competitors. Pick the data source in this order and tell the user which one you will use:
   - Ahrefs API: only when the user selected it and `AHREFS_API_KEY` is set. Run `seo-backlinks --domain DOMAIN --ahrefs [--competitor DOMAIN]`.
   - A user-supplied export (Ahrefs or another tool): `seo-backlinks --domain DOMAIN --csv FILE [--competitor-csv NAME=FILE]`.
   - An Ahrefs connector (MCP) when the host agent has one connected: use its tools for the same fields (domain rating, backlink stats, referring domains, organic competitors), save the rows to a CSV in the working directory, and run `seo-backlinks --csv` on it. The connector is an alternative to `AHREFS_API_KEY`.
   - If none exists, ask for an export and stop.
2. Dispatch the bundled `backlinks` agent. The report covers referring-domain count, DR distribution, top referring domains, new and lost (only when the data has dates), and the competitor gap. Label missing sources.
3. For outreach, run with `--drafts` to write a new file under `output/`. Drafts only: never send, post, or submit anything, never invent contact details, and let the user decide.
4. Save the report to `research/backlinks-[site-slug]-[YYYY-MM-DD].md`.

## AI Visibility Workflow

Use this to measure mentions and citations in AI answer engines.

1. Build 20 buyer prompts and run each on each engine separately through an official API or a session the user already signed in.
2. Dispatch the bundled `ai-visibility` agent to log prompt, engine, mentioned, position, cited URLs, and date to CSV.
3. Rank cited domains, report gaps and an action list, and show the diff against the previous run.
4. Outreach to cited page owners and any forum posts are drafts only.

## Agent Readiness Workflow

Use this for `llms.txt`, `SKILL.md`, Markdown responses, registries, and agent-readable docs.

1. Dispatch the bundled `agent-readiness` agent to test `/llms.txt`, `/SKILL.md`, `/.well-known/search`, Markdown content negotiation, and what an agent receives from the homepage and docs.
2. Draft `llms.txt`, `SKILL.md`, and Markdown doc pages as new files under `drafts/`. Declared, visible instructions to agents are legitimate; hidden text on ordinary pages is not.
3. Save the report to `research/agent-readiness-[site-slug]-[YYYY-MM-DD].md`. Registry listings and publishing are the user's decision.

## Performance Review Workflow

Use this for periodic content portfolio analysis.

1. Collect available GA4, GSC, DataForSEO, and Ahrefs data.
2. Identify quick wins, declining content, low-CTR opportunities, trending topics, and competitor gaps.
3. Dispatch the bundled `performance` agent and score opportunities as **50%
   impact**, **30% effort**, and **20% confidence**. Keep those weights stable
   across hosts.
4. Produce an executive summary, priority queue, detailed analysis, implementation roadmap, and success metrics.
5. Save to `research/seo:performance-review-[YYYY-MM-DD].md`.

## AI Markers Workflow

Use this when the user wants a detect-only scan of writing patterns.

1. Dispatch the bundled `ai-markers` agent on the file or pasted text.
2. Quote each reported match with its pattern and location. List gated
   matches separately with the reason they were skipped.
3. Do not claim authorship. Do not edit the source. This mode does not
   write a cleaned or rewritten file.
4. Save to `research/ai-markers-[topic-slug]-[YYYY-MM-DD].md` when scanning
   a file.

## Teach Workflow

Use this when the user wants a voice profile built from writing samples.

1. Dispatch the bundled `teach` agent on the samples (files, URLs, or pasted
   text). Two or more samples are preferred.
2. Describe rhythm, person, formality, diction, structure, and punctuation
   habits, with short quoted excerpts and their sources. Do not invent a
   voice the samples do not support.
3. Save to `context/voice-profile.md` when that file is missing or is still
   the blank template. If a filled profile already exists, save
   `context/voice-profile-[YYYY-MM-DD].md` and ask before replacing it.

## Design Workflow

Use this when the user wants an audit of a published page's layout or UI for
generic, AI-looking visual tells.

1. Dispatch the bundled `design` agent on the URL, screenshots, or local
   HTML, CSS, or component files.
2. List each tell with where it lives: candy gradients, glows and blobs,
   emoji or sparkle labels, uneven spacing, shouty interchangeable copy,
   and tracked uppercase labels, plus the other items in the agent
   checklist.
3. Propose a direction taken from the product itself (character, quiet
   palette, the one or two moments that should carry craft, type, spacing,
   and a specific headline). Do not start edits.
4. Save to `research/design-audit-[page-slug]-[YYYY-MM-DD].md`. This mode
   is read-only by default. Later visual or code changes need an explicit
   request and a named path.

This workflow was informed by the Unslop project by Damir Sokolovsky
(https://github.com/heydamir/unslop), licensed under CC BY 4.0. The
checklist in `agents/design.md` is original wording written for this
plugin.

## Detect Workflow

Use this when the user asks for an AI-text detector score, or when `humanize`
runs its optional score loop. Scores are indicative, not proof.

1. Check configuration. If `PANGRAM_API_KEY` is set, Pangram is the detector
   (`pangram-4`; the CLI submits the text and polls until `STAGE_SUCCESS`).
   Otherwise, if `SEO_DETECT_COMMAND` is set, a local command is the detector
   (it reads text on stdin and prints JSON with `fraction_ai` or `score`).
   Otherwise report "no detector configured" and stop. Do not call anything
   and do not fail.
2. Name the detector to the user, then run `seo-detect --file PATH` (or pipe
   text). Report `prediction_short`, `fraction_ai`, `fraction_ai_assisted`, and
   `fraction_human` for Pangram, or the single score for a local command.
3. State the limits: scores are indicative, not proof; detectors are
   English-biased and weak against paraphrase, and Fast-DetectGPT has a high
   false-positive rate at its default threshold. Never claim a text "is" or "is
   not" AI-written from a score.
4. Never put detector keys in files or reports.

## Ruby Analysis Tools

Optional tools live in `data_sources/ruby/bin/`:

```bash
seo-keywords --file article.md --keyword "podcast tips" --json
seo-readability --file article.md --json
seo-quality --file article.md --keyword "podcast tips" --json
seo-intent --keyword "how to start a podcast"
seo-scrub --file article.md --stats
seo-markers --file article.md --json
seo-markers-benchmark --json
seo-detect --file article.md --json
seo-backlinks --domain example.com --csv backlinks.csv --json
seo-quick-wins --gsc --days 30 --json
```

Manual setup:

```bash
cd data_sources/ruby
bundle config set --local path vendor/bundle
bundle install
```

Claude Code may run `scripts/ensure-deps.sh` from its SessionStart hook. Codex users should run the manual setup command only if they want the optional Ruby analysis tools.

## Quality Targets

- Primary keyword density: 1-2%, placed in H1, first 100 words, 2-3 H2s, meta title, and meta description.
- Article length: set from the live top 10 and search intent; no fixed word target. Include at least one first-hand element and a dated source URL for every statistic.
- Internal links: 3-5 relevant links with descriptive anchor text.
- External links: 2-3 authoritative sources for claims and data.
- Meta title: 50-60 characters.
- Meta description: 150-160 characters.
- Readability: 8th-10th grade, short paragraphs, varied sentence rhythm.
- Editorial quality: no filler, chatbot artifacts, inflated language, or unsupported claims.
