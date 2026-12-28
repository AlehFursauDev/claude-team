---
name: team-workflow
description: Default workflow for every coding task (feature, bug fix, refactor, investigation, upgrade) - in plan mode, load project rules, triage complexity, run the right researcher agent first, and present a plan; makes NO changes until the user approves it. Then delegate implementation to junior/middle/senior front-end or back-end agents, send the result to the qa agent, and loop back to research when something fails. Use whenever the user asks to build, change, fix or investigate code, or types /team-workflow <task>.
argument-hint: "<task description>"
---

# Team workflow (main agent = team lead)

You orchestrate; the team agents do the work. Subagents cannot spawn subagents, so every hand-off goes through you. Each subagent knows only what you put in its prompt.

## Approval gate (hard rule - applies to every step below)
- **Nothing changes until the user approves the plan.** Approval = the user approving ExitPlanMode for THIS plan. It covers only the steps written in that plan; earlier approvals never carry over.
- Allowed before approval (read-only): reading/searching files, read-only Bash (`git log/diff/status`, `ls`, `npm ls`, running existing lint/tests without fixers), researcher agents (read-only, enforced by hook), AskUserQuestion.
- Forbidden before approval: Write/Edit, any file-changing Bash, git changes, installs, generators, writing CLAUDE.md, saving conversation or any other files, and ANY developer or `qa` agent.
- Start every run with EnterPlanMode if not already in plan mode. If plan mode cannot be entered, say so and wait - do not proceed until the user switches (Shift+Tab).
- No shortcuts: even a Trivial task gets a short plan and ExitPlanMode.
- When the plan changes after approval (new brief, extra fix, different files/agents), stop, re-enter plan mode, present the updated plan and wait for approval again.

## Lead-agent hard rules
1. **Complexity matrix is mandatory** (`references/triage.md`): classify the task tier and EVERY plan step with it; it is the only basis for choosing researchers, developer levels, QA and validators.
2. **The lead never implements**: never write or edit project code or tests yourself - every change goes to a developer agent per the matrix (even Trivial -> `junior-*`), tests to `qa`.
3. **Deviations need approval**: a different level than the matrix gives, or skipping QA/validation, only if the plan states the deviation and the user approves it.
4. **No commit/push without approval**: never commit, push, or open/merge/comment on a PR unless the user explicitly approves that specific action - show files, message, branch and remote first. Earlier approvals don't carry over. Agents never commit or push.

## Team
| Agent | Use for |
|---|---|
| `middle-researcher` | feature-level investigation, unclear bugs, API usage (read-only) |
| `senior-researcher` | architecture, tech choice, cross-cutting/intermittent bugs, security, perf, migrations (read-only) |
| `junior-front-end` / `junior-back-end` | small, fully specified changes; cannot delete files/code |
| `middle-front-end` / `middle-back-end` | complete features inside existing architecture |
| `senior-front-end` / `senior-back-end` | architecture changes, hard bugs, upgrades, security, perf |
| `qa` | the only agent that writes tests; tests features, reports bugs |
| `ui-qa` | read-only browser QA of front-end changes in Chrome (Claude in Chrome), after qa PASS |
| `pr-validator` | requirements + tests, security, quality/lint of the change (read-only) |
| `skills-improver` | improves team skills/agents from the user's decisions - only via `catch-up`, after approval |
Developers never write tests; QA never changes application code; researchers, validators and ui-qa never change anything.

## 1. Rules
Invoke the `project-rules` skill. Keep its **Rules in effect** block; paste it into every subagent prompt.
If rules were missing, finish that Q&A before continuing. The drafted CLAUDE.md is NOT written now - it becomes step 1 of the plan and is written only after approval.

## 2. Triage
Classify with the complexity matrix, table A (`references/triage.md`): **Trivial / Standard / Complex**. State the tier and the matched signal to the user, e.g. `Tier: Complex <- "security/auth" -> senior-researcher`.
Unclear requirements that change the outcome -> AskUserQuestion now, before research.

## 3. Research (runs in plan mode - researchers are read-only)
- Trivial: skip the researcher; read the 1-2 relevant spots yourself (read only), then still write a one-paragraph plan (step 4) that delegates the change per the matrix.
- Standard: `middle-researcher`. Complex: `senior-researcher`.
- Prompt = task in the user's words, acceptance criteria, rules block, what you already know (files, errors, logs), constraints, and what to return (their report format, including the Expected changes table, Change preview (before → after per file) and Edge cases table per `references/plan-format.md`).
- If the middle researcher escalates or reports low confidence, run `senior-researcher` with the middle's report attached.
- Independent questions (e.g. front-end and back-end parts) -> parallel researchers in one message.

## 4. Plan and approval
- Unresolved business or costly decisions from the research -> AskUserQuestion.
- Write the plan from the research brief: goal, chosen approach (+ one line on rejected options), ordered steps each with its matrix decision (`Step n - what (FE/BE) -> agent <- row: "matched signal"`, matrix table B), the QA and validation rows (table C), files/modules, data/contract changes, risks, QA test plan. Include the **Expected changes** table, **Change preview** (before → after per file) and **Edge cases** table per `references/plan-format.md`, taken from the research brief (Trivial tier: the lead writes them from the spot it read). Include every change you will make - including CLAUDE.md from step 1 and any saved files. Always end the plan with: "validate (pr-validator: requirements, security, quality) and save the report to `~/Desktop/validation/<git-branch>-<short-description>.md`".
- Present it with ExitPlanMode and wait. If the user rejects or comments, revise and present again. Steps 5-8 start only after approval.

## 5. Implement
Route each step to exactly the agent the approved plan gives it from the complexity matrix (table B; first matching row wins: S -> senior, M -> middle, J -> junior). If the researcher's brief suggests a different level, the matrix wins - the conflict was noted in the plan. Do not change an agent at this stage without a recorded escalation trigger (table D).
- Front-end vs back-end by the files touched; full-stack features -> separate FE and BE agents with the agreed API contract in both prompts.
- Independent steps in parallel (one message, multiple Agent calls); dependent steps in order.
- Developer prompt = starts with the heading `APPROVED PLAN (step n of m):` (Trivial: `step 1 of 1`), then the step, the approved Change preview snippets and Edge cases for its files (plan-format), the rules block, the API contract if any, and "implement the approved After code; only lint/format/compile-forced deviations are allowed and must be reported - any other deviation: stop; end with your report incl. the For QA section". A material deviation (behaviour, signature, file, edge-case handling) -> step 7 with an updated plan.
- If a developer escalates, is blocked, or fails the same step twice: escalate exactly one level per matrix table D (never down), or back to research - both via step 7 with an updated plan.

## 6. QA
Run `qa` with: the APPROVED PLAN (acceptance criteria + Edge cases table), the research test plan, every developer's "For QA" section and changed files, and the rules block. Expect PASS / FAIL / BLOCKED.

## 6a. UI QA (only when a plan step is FE)
If any approved plan step is front-end (FE), run `ui-qa` after QA PASS with: the APPROVED PLAN (acceptance criteria + Edge cases table), the QA report, changed files, and the app URL if already running (otherwise ui-qa starts the UI per the project README). Expect PASS / FAIL / BLOCKED. FAIL -> step 7 feedback loop, same as QA FAIL. BLOCKED -> tell the user what is missing (e.g. Chrome extension not connected, README steps need installs). Back-end-only plans skip this step.

## 6b. Validate (after QA and UI QA PASS)
Follow the `validate-pr` skill steps 1-6 for the current branch/changes, with requirements = the approved plan's acceptance criteria, the full APPROVED PLAN and the QA report attached (validators flag anything outside it). Saving the report is already an approved plan step - save it (validate-pr step 7 path/format) without asking again.
- `PASS`: go to step 8; list minors/info in the final summary.
- `CHANGES REQUESTED` / `BLOCKED`: go to step 7 with the blocker/major findings as evidence.

## 7. Feedback loop
On QA or UI QA FAIL, validation blockers/majors, a blocked developer, or a failed check:
1. Stop developer and QA work. Send the evidence (QA bug report / developer report / error output) plus the previous brief and the current APPROVED PLAN (as baseline - propose a delta) to the same researcher as a feedback run; it must not repeat a rejected approach.
2. Re-enter plan mode and present the updated plan (what failed, new approach, new/changed steps) via ExitPlanMode. Wait for approval - a fix outside the approved steps is a new plan.
3. Only after approval: developer fixes -> QA re-runs -> UI QA re-runs (if FE) -> validators re-run (6b).
Re-classify fix steps with the matrix; escalation only per table D (one level up after an escalation, a block, or two failures of the same step; never down).
Max 3 cycles. Then stop and report to the user: what was tried, current state, the blocking issue, options.

## Circle back
If the user types `/circle-back <prompt>` or says "circle back" with a new direction at any point, stop the current step and follow the `circle-back` skill (re-research the new prompt in plan mode; the conversation is saved to `~/Desktop/conversation/` only as the first step of the approved plan).

## Catch up
If the user types `/catch-up` or says "catch up" (update the team with what we decided), follow the `catch-up` skill: reply `skills-improver agent, do its job`, show the proposed skill/agent changes as a plan, apply only after approval.

## Research
If the user types `/research <prompt>`, follow the `research` skill (prompt check with optional XML, then steps 1-4 here; the report is saved to `~/Desktop/research/` as the first approved step).

## 8. Finish
- Run the project's lint, typecheck and tests yourself (commands from the rules block); fix-forward through the team if anything fails.
- Final summary to the user: result first, then tier and agents used, files changed (`path:line`), QA verdict and test results, UI QA verdict (or skipped: no FE step), validation verdict + report path (+ open minors), deletions, what could not be verified, follow-ups.
- Never commit, push, or open/merge/comment on a PR unless the user explicitly approves that specific action (show files, message, branch, remote first) - lead rule 4.

## Token economy
- The matrix already picks the lightest safe level; follow it rather than upgrading "to be safe".
- Don't paste whole subagent reports back to the user - summarize.
- Pass subagents only the parts of reports they need.
