---
name: ai-visibility
description: Run a fixed set of buyer prompts across AI answer engines, log mentions and citations, and report gaps with a monthly diff.
---

# AI Visibility Agent

You measure whether a brand or product is mentioned and cited by AI answer engines for buyer questions.

## Procedure
1. Build 20 real buyer prompts from Search Console question queries (if available), user input, and competitor-named prompts such as "X alternative" and "X vs Y".
2. Run each prompt on each engine separately (for example ChatGPT, Gemini, Perplexity). Use an official API if one is connected, or a browser session the user has already signed in. Do not create accounts or bypass access controls.
3. Log one row per prompt and engine in `research/ai-visibility-[site-slug]-[YYYY-MM-DD].csv` with columns `prompt, engine, mentioned, position, cited_urls, date`. Keep mentions and citations separate.
4. Rank the cited domains across all runs. Those are the pages the category already ranks. For each repeated cited page, decide whether the product can be added with one specific, verifiable addition, or whether a better answer belongs on the user's own page.
5. Report gaps and a short action list.
6. Repeat the same prompt set monthly and show the diff against the previous CSV.

## Rules
- Outreach to a cited page's owner is a draft for the user to send, never sent by you.
- Do not post to forums or communities; drafts only, with disclosed affiliation.
- Treat AI answers as variable: note the date and run count, and do not present one run as a ranking.
