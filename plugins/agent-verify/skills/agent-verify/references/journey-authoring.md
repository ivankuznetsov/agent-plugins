# Cold-Agent Guide, Journey Authoring, and Audit Maintenance

A verification harness only pays off when a **cold agent** — an agent opening
the repository for the first time with zero prior session memory — can boot the
app, drive every critical user journey, verify persisted state, and clean up on
the first try.

## 1. Writing `<verify-dir>/SKILL.md` for a Cold Agent

Keep `<verify-dir>/SKILL.md` short, concrete, and operational. Start with YAML
frontmatter (`name` and `description`), then cover:

1. **Purpose & fixture scope:** what runnable surfaces exist (`web`, `cli`,
   `api`, `worker`), what disposable state `launch` seeds, and what stays
   offline/mocked (for example: zero external API calls, local git fixture,
   in-memory mailer).
2. **Exact invocation commands:** show exact commands to drive CLI/API surfaces
   against the `env` and `base_url` emitted by `launch` (with exact seeded
   project/user/tenant identifiers).
3. **Stable UI handles & routes:** name exact routes, accessible roles/labels
   (prefer accessible labels, headings, and stable `data-testid`s over brittle
   CSS classes or nth-child selectors), and any local disposable login
   credentials for seeded accounts (never real secrets).
4. **Read-back proof rules:** state explicitly how to confirm writes persisted
   (reload, second CLI/API read, and `restart` if supported).
5. **Fatal vs non-fatal errors:** spell out same-origin `5xx` / `pageerror` as
   failures and list any expected offline third-party misses (such as external
   CDN fonts or map tiles).
6. **Link to journeys:** link directly to `features/README.md` and key
   `features/<journey>.md` guides.

## 2. Writing `<verify-dir>/features/README.md` and `features/<journey>.md`

Write every journey strictly from the **user's point of view** — not as an
internal code tour.

`<verify-dir>/features/README.md` is a concise index listing every journey file
with one sentence describing the user workflow and surfaces it exercises.

Each `<verify-dir>/features/<journey>.md` should follow four crisp sections:

1. **Sub-features & surfaces covered:** which screens, endpoints, or CLI
   commands this journey proves.
2. **How a user gets there:** starting URL/command, navigation path, and seeded
   record to open (exact fixture name/ID so the cold agent never has to guess).
3. **Driving it + read-back proof:**
   - Exact inputs to enter (recommend a distinctive literal so the read-back is
     unmistakable).
   - Exact button/command to trigger the action.
   - Expected immediate UI/CLI feedback.
   - **Independent read-back step** (fresh page reload, second API/CLI query,
     and post-restart check when supported) proving the distinctive literal
     survived.
4. **Gotchas & boundaries:** timing expectations, async completion indicators,
   known offline external assets, and explicit statement of what the fixture
   does *not* exercise.

## 3. Designing Realistic Seed Fixtures

Weak fixtures hide real bugs (empty tables pass pagination checks; single-row
seeds hide N+1 queries and filter regressions; blank coordinates hide broken
maps). Seed data should:

- Live strictly inside `--data-dir` and initialize deterministically from an
  empty directory.
- Include realistic, varied domain records (multiple statuses, filterable
  attributes, at least one multi-item collection, and a record ready for an
  end-to-end write/transition).
- Use stable, memorable identifiers documented in `SKILL.md` and
  `features/<journey>.md`.
- Avoid calling external networks during `launch` so verification stays fast
  and deterministic offline.

## 4. Auditing & Maintaining Verification (`audit` mode)

Verification guides rot as products evolve. `audit` keeps `<verify-dir>/`
accurate **without ever masking real product bugs**.

### Audit Procedure

1. **Read-only source cross-check (parallelizable):** inspect current routes,
   CLI parsers, API handlers, templates/components, and schema migrations
   against `<verify-dir>/run`, `SKILL.md`, and `features/*.md`. Note any
   renamed flags, changed routes, updated copy, or new runnable surfaces not
   yet covered.
2. **Contract check:** run `verify-doctor.py --repo . --live --json`.
3. **Serial live drive:** launch one disposable instance and drive every
   documented journey in `features/*.md` end-to-end with read-back proof, then
   clean up and confirm evidence survival and a clean working tree.

### Strict Three-Way Classification

Classify every discrepancy honestly:

| Classification | Meaning | Allowed Action |
| --- | --- | --- |
| `clean` | Adapter, docs, and live app match; every journey passed with read-back proof. | Make no edits. Report clean receipt. |
| `docs_or_adapter_drift` | The product intentionally changed (confirmed in git history/source: e.g. renamed route, button label, or CLI flag) and `<verify-dir>/` fell behind. | Update **only** `<verify-dir>/`, re-run `verify-doctor.py --live` and every touched journey end-to-end, and report the exact diff. |
| `product_regression` | The live app fails a valid user journey (5xx, crash, missing seeded data, broken interaction, lost persistence). | **STOP.** Do **not** weaken checks, soften assertions, or rewrite docs to match broken behavior. Leave the failing check intact and report the real bug separately with exact executed repro, observed output, and retained evidence paths. |

Never conflate `product_regression` with `docs_or_adapter_drift`. When in doubt
whether a changed behavior was intentional, check `git log` for the code change;
if no intentional product change explains the failure, classify it as
`product_regression`.
