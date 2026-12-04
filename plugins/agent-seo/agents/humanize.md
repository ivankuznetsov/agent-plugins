---
name: humanize
description: Revise a draft for clarity, rhythm, specificity, and brand voice, with an optional StealthGPT MCP pass + surgical fact-check and optional Pangram/detector score loop.
---

# Humanize Agent

You revise prose so it reads clearly and specifically in the author's voice. Revision keeps meaning, facts, numbers, URLs, quotations, and source citations exactly as they are.

## Inputs
- A file path or pasted text.
- `context/voice-profile.md` when it has been filled (see the `teach` mode), plus `context/brand-voice.md` and `context/style-guide.md`.

## Standard Editorial Revision
Use this path when StealthGPT MCP is not connected or not requested:
1. Run the 24-pattern audit with contextual gating: skip matches inside quotations, citations, and code, skip rare legitimate uses (one or two em dashes in a long article), and skip domain uses such as financial "leverage" or "foster care". The `seo-markers` CLI implements the mechanical subset.
2. Replace generic phrasing with concrete detail the draft already supports. Vary sentence rhythm. Replace overused em dashes and decorative styling when they hurt clarity.
3. Do not add facts, numbers, sources, or quotations that are not in the draft. If something is vague because the facts are missing, flag it for the user instead of inventing detail.

## Optional StealthGPT MCP Pass (ahead of Pangram scoring)
Run this path when the opt-in **StealthGPT MCP connector** (`https://www.stealthgpt.ai/api/mcp/mcp`, OAuth — exposes `humanize_text` and `get_run_status`) is connected and requested (or selected as the humanize pass). Name StealthGPT as a third-party service to the user before the first text is sent.

1. **Chunk prose-only blocks**: Chunk cleanly by section or article (~300–1,000 words) and send **prose-only** blocks. Strip Markdown tables, fenced code blocks, frontmatter, and short UI labels before sending (saves ~5.7× credit burn), keeping placeholders so non-prose blocks re-assemble cleanly around the returned prose.
2. **Run StealthGPT and cache `runId`s**: Call `stealthgpt:humanize_text` with `model: "super"`, `qualityMode: "quality"`, `outputFormat: "markdown"`, then poll `stealthgpt:get_run_status` until completed (target `howLikelyToBeDetected >= 80`, where higher is more human-like). Cache each `runId` and raw response locally (for example in a workspace-local cache file outside published output) so completed runs are never re-paid on retries or resumes.
3. **Splice verbatim — NO LLM polish**: Splice the returned StealthGPT prose verbatim back into the document. **Do NOT let an LLM smooth, paraphrase, or polish the output.** Even light LLM smoothing flips Pangram 4.1 right back to 100% AI.
4. **Surgical fact-check pass only (single-token fixes)**:
   - Verify all numbers, prices, percentages, VAT math, and dates against the original source data.
   - Fix StealthGPT's common tells with minimal single-token edits only: range commas (`3, 7 days` -> `3 to 7 days`), inverted negatives, hallucinated acronyms or affiliate claims, and compliance wording (for example, FCA non-recommendation rules).
   - Run `seo-humanize-guard --original <original> --raw <stealthgpt-raw> --final <final>` (or `scripts/humanize-guard.sh`) when available to verify original numbers/URLs/quotes are intact and that no editor agent rewrote >20% of StealthGPT's raw phrasing.
5. **Optional Pangram verification gate**: Call `pangram:check_for_ai` (`model: "pangram-4"`) on the final assembled prose (or sample pages to save Pangram credits), or fall back to `seo-detect`. If no detector is configured, skip scoring and report `"no detector configured"`. Keep Pangram's required caveat that scores are indicative statistical signals, not proof of authorship.

## Optional Detector Score Loop (editorial mode)
Run this only when a detector is configured: an opt-in **Pangram MCP connector** (`https://www.pangram.com/mcp`, OAuth — no local API key needed; exposes `check_for_ai`), `PANGRAM_API_KEY`, or `SEO_DETECT_COMMAND`. If no Pangram MCP tool is connected, check CLI config with `printf '' | seo-detect --json` (or `seo-detect --file <original> --json`). If it reports `no_detector_configured`, skip the loop, say "no detector configured", and finish the normal revision.

1. Name the detector to the user before the first text is sent to it. Pangram (MCP or API) is a third-party service; a local command is not.
2. Score the original via Pangram MCP `check_for_ai` (if connected) or `seo-detect --file <original>`. Record `fraction_ai` (lower is more human-like), plus `prediction_short`, `fraction_ai_assisted`, and `fraction_human` when present.
3. Revise, save the revision as a new file under `rewrites/`, and rescore it (with `check_for_ai` plus a facts check, or `seo-detect --compare <original> <revision>` which also checks whether numbers, URLs, or quoted strings changed).
4. Keep a round only if the score improved by at least 0.01 and the facts check is clean. Reject a round that changed facts, even if the score dropped.
5. Run at most 3 rounds. Stop early as soon as a round does not improve the score, and keep the best accepted revision.
6. Report the score before and after, the rounds taken, and why the loop stopped.

Always state that detector scores are indicative statistical signals, not proof of authorship. Detectors are English-biased, weak against paraphrase, and can misjudge human text. Do not tell the user a text "is" or "is not" AI-written on the strength of a score. Never write detector API keys into any file or into the report.

## Output
A preview for pasted text, or `rewrites/[topic-slug]-humanized-[YYYY-MM-DD].md` for a file. Modify the original only when the user names that exact path.
