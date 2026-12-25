---
name: circle-back
description: Restart a task from research with a new or corrected prompt. In plan mode, summarizes the work so far, re-runs the team-workflow research for the new prompt taking that history into account, and presents a plan; makes NO changes until the user approves it. The first step of the approved plan saves the conversation to ~/Desktop/conversation/<git-branch>-<short-description>.md. Use when the user types /circle-back <new prompt>, or writes "circle-back" / "circle back" with a new direction.
argument-hint: "<new prompt>"
---

# Circle back

New prompt: $ARGUMENTS

## Approval gate (hard rule)
Nothing changes until the user approves the circle-back plan via ExitPlanMode: no saved files (including the conversation file), no edits, no reverts, no git changes, no developer or `qa` agents. Before approval only read-only work: reading, read-only Bash, researcher agents, AskUserQuestion. Same rules as the `team-workflow` approval gate.

The `team-workflow` lead-agent hard rules apply throughout: re-triage and every plan step use the complexity matrix (`team-workflow/references/triage.md`), the lead never implements, and nothing is committed or pushed without the user's explicit approval of that specific action.

## 1. Get the new prompt
Use the arguments above, or the text after "circle-back" in the user's message. If there is none, ask the user for it (one short question) before anything else.

## 2. Enter plan mode and stop current work
Call EnterPlanMode if not already in plan mode (if it cannot be entered, say so and wait for the user to switch with Shift+Tab). Stop any running step. Nothing is reverted or saved at this point.

## 3. Circle-back summary (in the conversation only - not saved yet)
- **Original task** (user's words) and triage tier used
- **Rules in effect** (short)
- **What research found** and the approach chosen
- **What was done**: steps, agents used, files changed (`path`), QA verdict
- **Why we are circling back**: failure, new information, or change of direction
- **Rejected / failed approaches** and why (so research does not repeat them)
- **Keep vs. reconsider**: work that can probably be reused, work that may need reverting
- **New prompt** (verbatim)
- Open questions

## 4. Research again from scratch (read-only)
Follow the `team-workflow` skill steps 1-3 with the **new prompt as the task**:
- Rules: reuse the rules in effect unless the new prompt changes them.
- Triage again - the tier may change; never go below the previous tier if the previous attempt failed.
- Researcher prompt = new prompt + the full circle-back summary + the previous APPROVED PLAN as baseline (if any; propose a delta) + instruction: "Previous approaches listed as rejected/failed must not be proposed again unless the new prompt explicitly asks for them; explain what is different this time." (No saved file exists yet - the summary carries the history.)

## 5. Plan and approval
Write the plan (as in `team-workflow` step 4) with these fixed first steps:
1. **Save the conversation** to `~/Desktop/conversation/<git-branch>-<short-description>.md` - show the exact path (branch from `git branch --show-current`, `no-branch` outside git; short description = 3-6 words for the ORIGINAL task).
2. **Previous work**: keep / change / revert, per item, with reasons.
3. Then the implementation steps, agent levels, and QA plan, with the Expected changes table, Change preview (before → after per file) and Edge cases table per `team-workflow/references/plan-format.md` - including what changes in the previous attempt's code.
Present it with ExitPlanMode. If the user rejects or comments: nothing is saved; revise and present again.

## 6. After approval only
1. Save the conversation (summary on stdin; includes the planning that just happened):
   ```bash
   python3 ~/.claude/skills/circle-back/scripts/export_conversation.py \
     --session "${CLAUDE_SESSION_ID}" --cwd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)" \
     --slug "<short description>" <<'SUMMARY'
   <circle-back summary from step 3>
   SUMMARY
   ```
   The script prints the saved path (a timestamp is added if the name exists) - tell the user. If the sandbox blocks writing to `~/Desktop/conversation`, retry outside the sandbox and mention `/sandbox`.
2. Continue with the approved steps via `team-workflow` steps 5-8 (its approval gate still applies to any plan change).
