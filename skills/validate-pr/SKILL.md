---
name: validate-pr
description: Validate a PR, branch or staged change before it is considered done - runs requirements-validator, security-validator and quality-validator in parallel on the changed files, checks test results against the task requirements, and merges their findings into one report with a verdict. In plan mode and read-only; the report is saved to ~/Desktop/validation/ and fixes are planned only after the user approves. Use when the user types /validate-pr, asks to validate/review a PR or branch, or as the validation step of team-workflow.
argument-hint: "[PR number | branch | staged]"
---

# Validate PR

Target: $ARGUMENTS

## Approval gate (hard rule)
Validation is read-only. Nothing changes until the user approves the plan via ExitPlanMode: no saved report, no edits, no git or PR changes (no PR comments), no developer or `qa` agents. Enter plan mode first (EnterPlanMode; if it cannot be entered, say so and wait). Inside `team-workflow` the approved plan already includes "validate + save report", so step 7 saves without a second approval.

The `team-workflow` lead-agent hard rules apply: fix steps are assigned by the complexity matrix (`team-workflow/references/triage.md`), the lead never implements fixes, and nothing is committed, pushed or posted to the PR without the user's explicit approval of that specific action.

## 1. Target and diff
- PR number → `gh pr view <n> --json number,title,body,baseRefName,headRefName,files,url` and `gh pr diff <n>`; CI: `gh pr checks <n>`.
- Branch (default: current) → base = PR base if a PR exists, else `main`/`master` (whichever exists); diff `git diff <base>...<branch>`.
- `staged` → `git diff --cached`.
- Changed files: `git diff --name-status <range>` (or the PR `files`). Skip generated/lock/binary files from line review, but keep lockfiles for the dependency check.
- Nothing changed → say so and stop.

## 2. Requirements
In order: the approved team-workflow plan's acceptance criteria → PR title/description + linked issue (`gh issue view` for `#n`/`Fixes #n`) → ask the user with AskUserQuestion. Write them as R1..Rn.

## 3. Rules
Invoke `project-rules`; keep the **Rules in effect** block.

## 4. Run the validators in parallel (one message, three Agent calls)
`requirements-validator`, `security-validator`, `quality-validator`, each with the same input:
- the diff command and range, the changed-files list (with status)
- requirements R1..Rn
- the rules block (incl. test/lint/typecheck commands)
- the QA report and CI status if available
- "Return your report in your standard format."

## 5. Merge
- Collect all findings; dedupe ones that point at the same `path:line` and problem (keep the highest severity, list both categories).
- Sort: blocker → major → minor → info; group by file within each severity.
- Overall verdict = worst of the three: any blocker → `BLOCKED`; any major → `CHANGES REQUESTED`; else `PASS`.
- If a validator failed or returned nothing usable, rerun it once; if it still fails, mark that area "not validated" (verdict cannot be `PASS`).

## 6. Show the summary in chat (concise)
- Verdict, target, base, files changed, counts by severity per validator.
- Every blocker and major in full (`severity · category · path:line · evidence · suggested fix`).
- Requirements matrix summary (done/partial/missing, proven yes/no).
- Minors/info: count only (full list goes in the report file).
- Not checked / not validated areas.

## 7. Plan and save
Present a plan with ExitPlanMode:
1. Save the full report to `~/Desktop/validation/<git-branch>-<short-description>.md` - show the exact path (branch with `/` → `-`, `no-branch` outside git, short description = 3-6 words for the change; append `-YYYYMMDD-HHMM` if the file exists).
2. If there are blockers/majors: proposed fix steps - findings to the researcher (feedback run) → developer level per fix → `qa` → re-validate. Per blocker/major finding show, per `team-workflow/references/plan-format.md`: the current code (Before, `path:line`), the fix (After), and the edge case it closes (Edge cases table row with the QA test that proves it).
After approval: create `~/Desktop/validation/` if needed, write the report with the Write tool, tell the user the path, then continue with any approved fix steps via `team-workflow` (steps 5-7).

## Report file format
```
# Validation: <title>
- Verdict: <PASS|CHANGES REQUESTED|BLOCKED>
- Target / base / commit: ...
- Date: ...
## Requirements matrix
## Test results (commands, counts, CI, QA verdict)
## Findings (blocker → info; each: severity · category · path:line · evidence · why · suggested fix · ref)
## Not checked
## Validator verdicts (requirements / security / quality)
```
Never post the report to GitHub unless the user explicitly asks, and then only after showing the exact text.
