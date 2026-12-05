# Data Sources Setup Guide

Agent SEO can read Google Analytics 4, Google Search Console, DataForSEO, and
Ahrefs only when the user explicitly selects the `data`, `performance-review`,
`quick-wins` (with a named scope), or `backlinks` workflow. All integrations are optional; prompt-driven
research, writing, revision, fact-checking, and optimization work without them.

## Security baseline

- Prefer workload identity, a secret manager, or an OS keychain over downloaded
  long-lived keys.
- Grant read-only access and the narrowest property/site scope available.
- Never store credentials, service-account JSON, or a populated `.env` inside
  the repository.
- If a credential file is unavoidable, keep it in a user-owned configuration
  directory outside the project and set mode `0600` before use.
- Export secrets only for the process that needs them, rotate them regularly,
  and remove access when the integration is no longer used.

Example private directory:

```bash
install -d -m 700 "$HOME/.config/agent-seo"
install -m 600 /path/to/downloaded-key.json "$HOME/.config/agent-seo/google.json"
```

Do not copy literal secret values into shell history. Configure them through
your secret manager or a protected shell/session environment.

## Google Analytics 4

1. Enable the Google Analytics Data API in a Google Cloud project.
2. Prefer workload identity. If that is unavailable, create a dedicated
   service account and grant it Viewer access to the required GA4 property.
3. Set the property ID and the absolute path to the protected credential file:

```bash
export GA4_PROPERTY_ID="your-property-id"
export GA4_CREDENTIALS_PATH="$HOME/.config/agent-seo/google.json"
```

## Google Search Console

1. Enable the Google Search Console API.
2. Add the dedicated service account as a Restricted user for view-only report
   access to the intended site; never grant Owner. See Google's
   [permission reference](https://support.google.com/webmasters/answer/7687615).
3. Set the exact property URL and protected credential path:

```bash
export GSC_SITE_URL="https://example.com/"
export GSC_CREDENTIALS_PATH="$HOME/.config/agent-seo/google.json"
```

## DataForSEO

Store the API login and password in a secret manager or protected session
environment:

```bash
export DATAFORSEO_LOGIN="your-login"
export DATAFORSEO_PASSWORD="your-password"
```

DataForSEO is paid and may charge per request. Check the current provider
pricing, set account budget limits, and use the smallest query scope needed.

## Ahrefs

Use a protected session variable for the API key:

```bash
export AHREFS_API_KEY="your-api-key"
```

Ahrefs requires an account with API access and may impose plan or usage limits.

### Ahrefs connector (MCP) instead of an API key (opt-in)

Ahrefs provides an official remote **OAuth 2.0 MCP server** (Streamable HTTP) at
`https://api.ahrefs.com/mcp/mcp` on **Lite** and higher plans — unlike direct
REST API v3 (`AHREFS_API_KEY`), which requires an Enterprise plan. Leave it
opt-in in your host's user MCP configuration rather than bundling it in the
plugin so users without Ahrefs are not prompted to sign in.

- **Antigravity CLI** (registers via `mcp-remote` in `~/.gemini/config/mcp_config.json`):

  ```bash
  agy mcp add ahrefs -- npx -y mcp-remote https://api.ahrefs.com/mcp/mcp
  ```

- **Antigravity manual `mcp_config.json`** (`~/.gemini/config/mcp_config.json`):

  ```json
  {
    "mcpServers": {
      "ahrefs": {
        "command": "npx",
        "args": ["-y", "mcp-remote", "https://api.ahrefs.com/mcp/mcp"]
      }
    }
  }
  ```

- **Claude Code**:

  ```bash
  claude mcp add ahrefs --transport http https://api.ahrefs.com/mcp/mcp
  ```

- **Codex, Hermes, and other MCP hosts**: register the same Streamable HTTP URL
  (`https://api.ahrefs.com/mcp/mcp`).

On first connect, your browser opens Ahrefs' OAuth consent screen and mints an
MCP-scoped key (separate from REST API v3 keys; not interchangeable with
`AHREFS_API_KEY`). Calls draw from your monthly API unit quota.

When the connector is active, `backlinks` can use its tools instead of
`AHREFS_API_KEY` (domain rating, backlink stats, referring domains, and organic
competitors). The connector is an alternative to the key, not an addition, and
its OAuth sign-in holds the credential so nothing goes in a file. Use it through
the host agent only (do not script the MCP endpoint). The agent saves the rows
it gets to a CSV in your working directory and runs `seo-backlinks --csv` on
that file so the report is built the same way as from an export.

### What each mode uses Ahrefs for

| Mode | Source order | Output |
| --- | --- | --- |
| `backlinks` | Ahrefs API (`seo-backlinks --ahrefs`), else a user CSV export (`--csv`), else the Ahrefs connector | Referring-domain count, DR distribution, top domains, new and lost (needs dates, so an export), competitor gap, outreach drafts only |
| `quick-wins` | Search Console and optionally Ahrefs top pages and keywords (`seo-quick-wins --gsc --ahrefs`), else exports | Quick-win table; missing sources labelled |

Select each source explicitly. With no source selected, `seo-quick-wins` calls
nothing, and `seo-backlinks --ahrefs` without `AHREFS_API_KEY` reports the
source as not configured and calls nothing. Outreach output is written as
drafts under `output/` and is never sent.

## Before the first query

The agent must state which configured providers it will query, the site or
property scope, the time range, and the fields it expects to return. If the
user's request did not already authorize that exact access, the agent pauses
for confirmation. Credentials and unrelated analytics records must never be
included in generated artifacts.

## Test configuration

Run an explicit, minimal data request and verify that only the intended source
and property are accessed. If a source is absent or misconfigured, Agent SEO
returns partial results with setup guidance rather than attempting unrelated
credentials or failing the whole workflow.

## AI-text detectors (optional)

Used by `detect` (`seo-detect` or an opt-in Pangram MCP connector) and the
`humanize` score loop. Scores are indicative, not proof. Nothing is called
unless one of these is configured, and a missing configuration is reported as
`no detector configured`, not an error.

### Pangram remote OAuth MCP (opt-in, no API key needed)

Pangram provides an official hosted **OAuth 2.0 MCP server** (Streamable HTTP)
at `https://www.pangram.com/mcp` exposing `check_for_ai`,
`check_for_similarity`, and `list_models`. Your API key stays server-side and
usage draws from your Pangram account balance. Keep it opt-in in your host's
user MCP config rather than bundling it in the plugin:

- **Antigravity CLI** (registers via `mcp-remote` in `~/.gemini/config/mcp_config.json`):

  ```bash
  agy mcp add pangram -- npx -y mcp-remote https://www.pangram.com/mcp
  ```

- **Antigravity manual `mcp_config.json`** (`~/.gemini/config/mcp_config.json`):

  ```json
  {
    "mcpServers": {
      "pangram": {
        "command": "npx",
        "args": ["-y", "mcp-remote", "https://www.pangram.com/mcp"]
      }
    }
  }
  ```

- **Claude Code**:

  ```bash
  claude mcp add pangram --transport http https://www.pangram.com/mcp
  ```

- **Codex, Cursor, Hermes, and other MCP hosts**: register the same Streamable
  HTTP URL (`https://www.pangram.com/mcp`).

### CLI / headless fallback (`seo-detect`)

When no MCP connector is configured, `seo-detect` supports `PANGRAM_API_KEY` or
a local command hook:

```bash
# Pangram REST API (sends the text to Pangram; model pangram-4)
export PANGRAM_API_KEY="..."   # set from your secret manager, not from a file

# Or a local command that reads text on stdin and prints {"fraction_ai": 0.0-1.0}
export SEO_DETECT_COMMAND="python3 $HOME/.config/agent-seo/detect.py"
```

Open-source options for the local hook and their limits:

| Detector | Notes |
| --- | --- |
| Binoculars | Zero-shot, compares two language models; needs local model weights; English-biased; weak against paraphrase. |
| Fast-DetectGPT | Zero-shot, needs a local model; high false-positive rate at the default threshold, so calibrate on your own human text; English-biased. |
| OpenAI RoBERTa detector | Older GPT-2-era classifier; weak on current models and on paraphrased text; English only. |

For all detectors: do not treat a score as evidence of authorship, and do not
use one to accuse a writer. Use it as a hint to review the text.

## StealthGPT humanizer (optional)

Used by the opt-in StealthGPT pass (Path B) in `humanize` (`agents/humanize.md`)
ahead of surgical fact-checking and an optional single Pangram verification
check. Standard editorial revision (Path A) remains the default; StealthGPT is
never called in `detect` and runs in `humanize` only when connected and
explicitly requested or confirmed before the first paid chunk.

### StealthGPT remote OAuth MCP (opt-in, no API key needed)

StealthGPT provides an official remote **OAuth MCP server** at
`https://www.stealthgpt.ai/api/mcp/mcp` (Agent SEO uses `humanize_text` and
`get_run_status`). Usage draws from your StealthGPT account credits. Keep it
opt-in in your host's user MCP config rather than bundling it in the plugin so
users without StealthGPT are not prompted to sign in:

- **Antigravity CLI** (registers via `mcp-remote` in `~/.gemini/config/mcp_config.json`):

  ```bash
  agy mcp add stealthgpt -- npx -y mcp-remote https://www.stealthgpt.ai/api/mcp/mcp
  ```

- **Antigravity manual `mcp_config.json`** (`~/.gemini/config/mcp_config.json`):

  ```json
  {
    "mcpServers": {
      "stealthgpt": {
        "command": "npx",
        "args": ["-y", "mcp-remote", "https://www.stealthgpt.ai/api/mcp/mcp"]
      }
    }
  }
  ```

- **Claude Code**:

  ```bash
  claude mcp add stealthgpt --transport http https://www.stealthgpt.ai/api/mcp/mcp
  ```

- **Codex, Cursor, Hermes, and other MCP hosts**: register the same Streamable
  HTTP URL (`https://www.stealthgpt.ai/api/mcp/mcp`).

Credit discipline and cache hygiene: send prose-only section chunks
(~300–1,000 words) after stripping tables, code blocks, frontmatter, and short
UI labels, and cache both `runId`s and raw prose under workspace-local
`tmp/stealthgpt-cache/` (gitignored; inside `Dir.pwd` so `seo-humanize-guard --raw`
can read it) so completed runs are never re-paid. Cap retries at 1 retry per
chunk if `howLikelyToBeDetected < 80`, splice verbatim without LLM polishing,
apply surgical single-token fact-check fixes only, and skip the 3-round
editorial detector score loop.
