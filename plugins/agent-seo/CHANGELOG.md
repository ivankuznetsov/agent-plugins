# Changelog

## [2.1.0] - 2026-12-02

### Added

- Four discovery modes in the canonical skill, each with a bundled agent and a
  generated `/seo:*` adapter: `audit` (technical SEO audit), `quick-wins`
  (Search Console analysis), `ai-visibility` (AI answer engine citation check),
  and `agent-readiness` (`llms.txt`, `SKILL.md`, Markdown responses, registries).
- Buying-intent guidance in `research` and `write` (pricing, "vs", "alternative",
  and migration pages with dated, sourced claims).
- `data` mode cross-checks a sample of third-party SERP and rank data with a
  live search and flags differences.
- `internal-linker` outputs a source/target/anchor/location table before edits,
  keeps a changelog, and can list backlink opportunities (roundups, unlinked
  mentions, broken links) with outreach as drafts only.
- Optional draft `llms.txt` and `SKILL.md` files from `write` and `optimize`.
- `ai-markers` mode (detect only): quotes each writing-pattern match and
  never claims authorship. Matches are contextually gated (quotes, code,
  rare or domain-specific uses), with false-positive tests and a labeled
  fixture benchmark (`seo-markers` and `seo-markers-benchmark`) that reports
  precision, recall, false-positive rate, and clean-rewrite damage rate.
- `teach` mode builds `context/voice-profile.md` from writing samples.
  `humanize` follows that profile when it is present.
- `backlinks` mode, `/seo:backlinks`, `agents/backlinks.md`, and the
  `seo-backlinks` CLI (`AgentSeo::BacklinkReport`). Source order: the Ahrefs API
  through the existing client when `AHREFS_API_KEY` is set, else a user CSV
  export, else an Ahrefs connector (MCP) when the host has one, documented as
  an alternative to the API key. Reports referring-domain count, DR
  distribution, top referring domains, new and lost when dates exist, and the
  competitor gap. Outreach is drafts only, written under `output/`, never sent.
- `quick-wins` can use Search Console, and optionally Ahrefs top pages and
  keywords, through `DataAggregator#get_quick_wins_data` and the new
  `seo-quick-wins` CLI when the user selects those sources and names a scope;
  otherwise it uses exports as before. `DataAggregator.new(sources:)` limits
  which clients are built. Missing sources are labelled.
- `detect` mode and `seo-detect` CLI: optional AI-text detector scoring.
  Pangram is used when `PANGRAM_API_KEY` is set (`pangram-4`; returns
  `prediction_short`, `fraction_ai`, `fraction_ai_assisted`, `fraction_human`).
  Otherwise a local command named by `SEO_DETECT_COMMAND` can wrap an
  open-source detector (Binoculars, Fast-DetectGPT, the OpenAI RoBERTa
  detector). With neither set, nothing is called and the result is "no
  detector configured". Scores are indicative, not proof. HTTP calls are
  injectable, so tests use stubs.
- `humanize` score loop: when a detector is configured, up to 3 rounds with
  before and after scores, early stop when the score stops improving, and a
  facts check (numbers, URLs, quotes) that rejects any round that changes
  them. New `agents/humanize.md`.
- `design` mode audits a published page's layout and UI for generic visual
  tells (candy gradients, glows, emoji labels, uneven spacing, shouty copy,
  tracked uppercase labels). It proposes a direction and is read-only by
  default. Informed by Unslop by Damir Sokolovsky (CC BY 4.0); the checklist
  wording in this plugin is original.

### Fixed

- P1 todo 001: `content-analyzer` now uses the shipped Ruby executables instead
  of non-existent Python modules.
- P1 todo 002: `ContentScrubber.scrub_file` rejects paths outside the working
  directory (`../`, absolute paths, escaping symlinked directories) with
  `PathNotAllowedError`.
- The documented Ruby test command now runs every test file.

### Changed

- Length guidance no longer claims longer content ranks higher or sets a fixed
  2000-3000 word target. Length comes from the live top 10 and intent; every
  article needs a first-hand element and a dated source URL per statistic.
- `context/` files and agent prompts are brand-neutral templates; Castos
  material lives only under `examples/castos/`.
- The ground rule that required preserving authorship, provenance, and AI-use
  disclosures is removed. `humanize` still preserves meaning, facts, and source
  citations, and may revise freely for clarity, rhythm, specificity, and brand
  voice.
- `scrub` and `seo-scrub` stay a read-only formatting audit by default. An
  explicit `--clean` or `--output` writes a cleaned copy under `rewrites/`
  (in-place only when the user names that exact path). Path confinement from
  2.1.0 / todo 002 still applies to the destination.

## [2.0.1] - 2026-07-20

### Fixed

- Declare the tested OpenClaw plugin API floor in generated package metadata
  so ClawHub can validate host compatibility.

## [2.0.0] - 2026-07-18

### Changed

- The legacy `scrub` mode and Ruby CLI now perform a read-only formatting
  audit. They report format controls and em dashes without changing content or
  removing authorship/provenance signals.
- Existing-file edits require an explicit request for the exact path; editorial
  revisions otherwise return a preview or create a new file under `rewrites/`.
- Live analytics access now requires an explicit data workflow and declared
  source/scope, while credential setup defaults to protected storage outside
  the repository.
- ClawHub publication excludes development-only todos, Ruby tests, generated
  sample output, and validator reports from the installable bundle.

### Breaking

- `seo-scrub` no longer transforms or writes content. `--output`, cleaned-text
  stdout, legacy mutation counters, and in-place `scrub_file` behavior are
  removed. See `MIGRATION-2.0.md` for the audit result schema and upgrade path.

## [1.2.0] - 2026-07-17

### Added

- Self-contained Pi and native OpenClaw packages for every Agent SEO mode.
- Deterministic four-host package, resource, and public-entrypoint validation.

### Changed

- The canonical skill now owns all ten established workflows, optional
  Ruby/data prerequisites, partial-data behavior, and artifact locations.
- Existing `/seo:*` commands remain as generated argument-preserving adapters.

This vendored release must be published in the upstream Agent SEO repository
before the corresponding marketplace tag is created here.
