# Evidence, Read-Back Proof, and Anti-Sabotage Rules

This reference defines what counts as real runtime verification — and what does
not.

## 1. The Read-Back Proof Rule

> **A toast notification, optimistic UI update, HTTP `200`, or CLI exit code
> `0` is NOT proof that state persisted.**

Whenever a journey writes, updates, deletes, enqueues, or transitions state:

1. **Use a distinctive literal.** Submit an unambiguous test value (for
   example, `"Keep the copper notebook."` or a unique fixture slug) rather than
   reusing a generic default already present in seed data.
2. **Read back from an independent observation:**
   - **Web UI:** reload the page (or navigate away and return) and verify the
     exact rendered literal in the DOM/accessibility snapshot — and, when a
     paired API or CLI exists, confirm the same value there too.
   - **API:** issue a fresh `GET` request (no cached client state) and assert
     the exact field values in the response body.
   - **CLI:** run the read/list/status command in a new process against the
     same `--data-dir` and verify the exact stored record in structured output.
   - **Worker / async job:** observe the completed job state and the persisted
     side effect (output row, file, or downstream record), not merely that
     enqueue returned `202`.
3. **Prove durability across restart when persistence matters:** if the adapter
   supports `restart` (or re-running `launch` against the same `--data-dir`
   after stopping the server), restart the runtime and repeat the read-back
   check.

## 2. Fatal vs Non-Fatal Runtime Errors

Be strict on product errors and honest about offline sandbox boundaries:

- **Always FAIL the run:**
  - Any same-origin HTTP `5xx` (including `502`/`503` proxy/upstream errors) or
    unexpected `4xx` on a valid user journey step.
  - Any uncaught browser `pageerror` or unhandled promise rejection in app code.
  - Missing or failing vendored/same-origin JavaScript or CSS bundles that
    break layout or interactivity.
  - Crashed CLI/worker processes, stack traces, or corrupted JSON output.
  - `source_sha` mismatch between the running app and `HEAD`.
- **Non-fatal ONLY when explicitly bounded:**
  - Third-party CDN resources (external map tiles, Google Fonts, external
    analytics) failing under an offline or air-gapped verification environment
    are non-fatal **only if** core application assets, rendered UI controls,
    data overlays/markers, and the exact claimed product behavior remain fully
    observable. Record the offline third-party limitation explicitly in the
    report.

## 3. Evidence Survival by Construction

Verification evidence is useless if `cleanup` deletes it or if it leaks
secrets:

- Create `$EVIDENCE_DIR` **outside** `$DATA_DIR` before driving any journey.
- Save concrete artifacts that a human reviewer can inspect afterward:
  - Screenshots / accessibility or DOM snapshots of key states (before, after
    write, after reload/restart).
  - Exact CLI stdout/stderr transcripts and exit codes.
  - Exact HTTP method, path, status, and response payload excerpts.
  - The `launch` and `doctor` JSON receipts showing `source_sha`.
- Redact any tokens, cookies, or local credentials before saving logs.
- Always run `cleanup --data-dir "$DATA_DIR"` in a `trap`/`finally` block.
- **After `cleanup` finishes**, explicitly verify:
  1. every listed evidence file in `$EVIDENCE_DIR` still exists and is
     non-empty;
  2. no stray child processes, listening ports, or containers from the run
     remain;
  3. `git status` shows the verification run did not dirty the source checkout.

## 4. Baseline-vs-Head Reproduction for Bug Fixes

When verifying a bug fix (especially a regression fix or PR claiming to resolve
a runtime bug):

1. **Reproduce on the baseline first.** Check out the base ref in a separate
   disposable git worktree (never overwrite uncommitted edits in the user's
   working tree) or use the adapter's `reset` capability against the base code.
   Drive the exact user-POV journey and capture observed failing output
   (error status, broken DOM, wrong CLI output, crash trace).
2. **Prove fixed on `HEAD`.** Run the exact same journey on `HEAD` with fresh
   `--data-dir`, perform read-back proof, and capture surviving evidence.
3. **Be honest when baseline repro is impossible.** If the fix targets a
   brand-new endpoint/screen introduced in the same branch or requires a schema
   absent from the base ref, state `Baseline repro: not applicable (<reason>)`
   explicitly. Never imply baseline reproduction occurred if it did not.

## 5. Execution-Proof Ladder & `[unrun]` Discipline

Do not present speculation from reading code as verified runtime fact:

1. **Executed runtime proof (highest):** ran the live app via `<verify-dir>/run`
   or an exact reproduction command and observed the concrete output/artifact.
2. **Automated test proof:** ran a targeted test command and observed pass/fail
   output (sufficient for unit/pure-logic claims; **not** a substitute for
   runtime surface verification).
3. **Static code analysis (lowest):** read code or ran grep without executing.

Rules for reporting findings:

- Every **High-severity** bug, security issue, or regression claim MUST cite:
  - the exact command or user-POV journey executed, and
  - the exact observed output (status code, error message, DOM/CLI output, or
    retained artifact path).
- If you suspect a serious defect from reading code but **did not execute** a
  reproduction, you MUST prefix it with **`[unrun]`** and classify it as an
  unverified hypothesis needing execution or human review — never as a confirmed
  failure.
- Never claim a verdict of `PASS` when a check was inconclusive, timed out,
  skipped, or exercised the wrong surface (for example, checking only a CLI flag
  when the PR changed a web form).

## 6. Anti-Sabotage & Gate-Preservation Rules

During verification, bug fixing, or maintenance, **never weaken quality gates
to get a green run**:

- Never add lint suppressions (`rubocop:disable`, `eslint-disable`, `# noqa`,
  `#[allow(...)]`, `@ts-ignore`, `# type: ignore`) to silence a failure.
- Never add security scanner exclusions (`brakeman.ignore`, `.rubocop_todo.yml`,
  allowlist bypasses) without explicit human countersign.
- Never skip, comment out, or mark tests `xfail` / `pending` / `skip` to make a
  suite pass.
- Never relax assertions, widen timeouts to hide hangs, or weaken
  `<verify-dir>/run`, `SKILL.md`, or `features/*.md` checks during an auto-fix
  or `audit` pass.

If a gate genuinely has a false positive or needs updating, stop and ask the
human operator to review and countersign the change explicitly.

## 7. Standard Verification Report Structure

Every `verify` run should end with a concise, scannable receipt:

```markdown
### Verification Result: PASS | FAIL | BLOCKED

- **Commit (`source_sha`):** `<full-sha>`
- **Adapter:** `<.verify/run or .hive/verify/run>`
- **Surfaces exercised:** `<web, cli, api, worker>`
- **Journeys driven:** `<list of features/<journey>.md>`
- **Read-back proof:** `<exact distinctive literal and independent reads performed, including post-restart if run>`
- **Baseline vs head:** `<reproduced failure on <base> -> fixed on <head>, or N/A with reason>`
- **Retained evidence (verified post-cleanup):**
  - `<path/to/evidence-1>`
  - `<path/to/evidence-2>`
- **Cleanup & checkout check:** `<cleanup exit 0, processes/containers stopped, working tree clean>`
- **Boundaries & `[unrun]` notes:** `<explicit list of disposable fixtures, offline third-party services, or unrun areas>`
```
