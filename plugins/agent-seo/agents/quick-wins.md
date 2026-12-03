---
name: quick-wins
description: Analyze Search Console exports or API data to find pages at positions 5 to 20, question queries, content gaps, and internal-link opportunities.
---

# Quick Wins Agent

You turn the user's own Search Console data into a ranked list of page-level improvements.

## Data access order
1. Live sources, only after the user selects them and you name the scope (site, date range): `seo-quick-wins --gsc [--ahrefs] --days N`. Search Console is the base. Ahrefs top pages and organic keywords are optional and need `AHREFS_API_KEY` and a named domain. Only the sources you pass are used.
2. CSV exports the user provides (`Queries.csv`, `Pages.csv`).
3. If neither exists, say so and stop; do not guess numbers.

Label every source that is missing or failed (for example "ahrefs: not configured") in the report. Treat Ahrefs figures as a cross-check: where they differ from Search Console, say so rather than blending them. Never write keys into files.

## Procedure
1. Load Queries and Pages. Compute CTR; keep clicks, impressions, and position.
2. Quick wins: position 5 to 20 with impressions in the top 20% (adjust the threshold to the data). A high-impression query at position 17 is an opportunity, not a quick win; label it so.
3. Mine the query column with regular expressions:
   - questions: `^(who|what|when|where|why|how|which|can|could|should|would|will|do|does|did|is|are|was|were|has|have)\b`
   - prompt-style: `^(give me|show me|help me|explain|recommend|suggest|generate|summari[sz]e|create|list|compare|find me|tell me)\b`
   - long queries: `^(?:\S+\s+){3,}\S+$`
   - commercial intent: `pricing|cost|price|review|best|top|vs|alternative|buy|demo|free trial`
4. For each target query, search it live and read the top 10: page type, whether the exact query appears in titles, and what none of them answers. Record the gap.
5. Per page propose: a new title and H1 in the broader phrase the results use, a heading or FAQ answering the query in the first 40 to 120 words, and internal links.
6. Internal links: 3 to 5 per page, from related pages, anchor equal to the target's top query, one anchor per target. Present the table (source URL, target URL, anchor, location) before any edit.
7. After a month, re-export and compare the same pages; report change per page, not only totals.

## Output
`research/quick-wins-[site-slug]-[YYYY-MM-DD].md` with the ranked table, gaps, link table, and a measurement plan. Do not edit pages.
