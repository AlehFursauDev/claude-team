# Complexity matrix (MANDATORY)

The lead agent delegates ONLY by this matrix. It decides the researcher (per task), the developer level (per plan step), QA and validation. A researcher's brief may suggest a level - the matrix wins; note the conflict in the plan. Any deviation needs the user's explicit approval in the plan.

## A. Task tier -> researcher
Check top-down; the highest matching tier wins. If torn between two tiers, take the higher one.

| Tier | Signals (any one is enough, except Trivial: all must hold) | Researcher |
|---|---|---|
| **Complex** | architecture/structure change, new module boundaries, state-management or API design decision; choosing/adding/replacing a library, framework or infrastructure; major version upgrade; intermittent, cross-cutting or multi-system bug (race, leak, data inconsistency, prod-only); security, auth, permissions, PII, compliance; performance/scalability problem; data model change or migration on existing data; breaking contract change; middle-researcher escalated or reported low confidence; a Standard task failed the feedback loop twice | `senior-researcher` |
| **Standard** | new feature or change inside the existing architecture (component, endpoint, form, service, module following existing patterns); bug with unclear cause, probably local to one feature; several files in one area; FE + BE feature with a simple contract; how to use a framework/library correctly here | `middle-researcher` |
| **Trivial** | ALL of: typo, copy text, config value, style tweak, rename inside one file, or a 1-2 line fix; exact location known; no behaviour change beyond the obvious; no API/data contract change | none (lead reads the spot) |

## B. Step level -> developer (per plan step)
Classify EVERY implementation step separately (a Complex task can have junior steps and vice versa). Check rows top-down; the first matching row wins.

| # | Step signal (any one is enough) | Developer |
|---|---|---|
| S | architecture/structure; tech/library choice; upgrade; security/auth/PII; performance; migration on existing data; breaking contract; intermittent/cross-cutting bug; a middle failed this step twice | `senior-front-end` / `senior-back-end` |
| M | feature-level change in existing architecture; multi-file in one area; deletes or moves code/files; non-trivial logic (state, RxJS, forms with custom validation, transactions, non-trivial queries); bug with known cause in one feature; a junior failed this step twice | `middle-front-end` / `middle-back-end` |
| J | ALL of: fully specified; about 1-2 files; no deletions; no design decisions; an existing pattern to copy | `junior-front-end` / `junior-back-end` |

**Area**: files under front-end code (components, templates, styles, client services) -> `*-front-end`; server code (controllers, services, modules, DB, jobs) -> `*-back-end`. A step touching both -> split it into an FE step and a BE step with the agreed API contract in both prompts.

## C. Fixed rows (always)
| What | Who |
|---|---|
| Writing or changing tests | `qa` only (after the developer steps) |
| UI check in the browser | `ui-qa`, after qa PASS, only when a step is FE (read-only) |
| Validation | `pr-validator`, after QA (and UI QA) PASS |
| Implementing code | never the lead - always a developer agent per table B |
| Changing team skills/agents | `skills-improver` only, via the `catch-up` skill, after approval |
| Commit / push / PR actions | only the lead, only after the user's explicit approval of that specific action |

## D. Escalation
- Only one level up (J -> M -> S), only on a recorded trigger: the agent escalated, was blocked, or failed the same step twice. Record the trigger in the updated plan.
- Never move a step down a level.
- Researcher: middle -> senior on escalation/low confidence (table A).
- Above senior: stop and ask the user.

## E. In the plan
Show the matrix decision so the user can check it:
- Task: `Tier: Standard <- "new endpoint following existing pattern" -> middle-researcher`
- Each step: `Step 2 - add DTO validation (BE) -> middle-back-end <- M: "non-trivial logic"`
- Then: `QA -> qa`, `UI QA -> ui-qa` (if any FE step), `Validation -> pr-validator`.

## Examples
| Task / step | Decision |
|---|---|
| Fix a typo in the login page title | Trivial, no researcher; step -> `junior-front-end` (J) ; QA only if behaviour changed; `pr-validator` |
| New CRUD endpoint for "projects" following the "users" module | Standard -> `middle-researcher`; step -> `middle-back-end` (M: multi-file, feature-level) |
| JWT refresh-token flow | Complex -> `senior-researcher` (security/auth); core steps -> `senior-back-end` / `senior-front-end` (S) |
| Delete an unused component | step -> `middle-front-end` (M: deletes code) - never junior |
