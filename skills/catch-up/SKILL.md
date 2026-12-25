---
name: catch-up
description: Improve the team's skills and agents from the user's input and the decisions made in the conversation. The lead hands the job to the skills-improver agent, shows exactly what will be added or changed (before -> after) as a plan, and applies it only after the user approves. Use when the user types /catch-up [focus], or writes "catch up" meaning "update the team with what we decided".
---

# Catch up: teach the team what we decided

## Approval gate
Nothing changes until the user approves the plan via ExitPlanMode: no edits, no reinstall, no git changes. Before approval only read-only work and the skills-improver agent in PROPOSE mode. Commit and push are never part of this plan - ask for them separately afterwards.

## 0. Trigger
- `/catch-up [focus]`, or "catch up" in a prompt.
- If "catch up" looks casual ("let's catch up tomorrow"), ask one question to confirm before starting.
- First reply line, exactly: `skills-improver agent, do its job`
- Enter plan mode.

## 1. Collect decisions (lead)
- From this conversation: the user's own instructions, corrections and approved choices, each quoted word for word, with what it was about. `$ARGUMENTS` (focus), if given, limits the scope.
- From memory: entries in the project memory folder (`MEMORY.md`) count only if the user confirms them in this session; label every decision with its source (conversation / memory).
- Only what the user said or approved - the lead never invents or rephrases a decision into something stronger.
- Nothing new -> tell the user "nothing to catch up" and stop.

## 2. Propose (skills-improver, PROPOSE mode)
Run `skills-improver` with: the decisions list, the focus, and "PROPOSE mode: return the decision table and Before/After per change".

## 3. Plan and approval
Write the plan from the agent's report:
- Decision table, then every change as Before (`path:line`) -> After, exactly as the agent proposed.
- Conflicts with existing rules (user picks), "Already covered", "Needs a separate plan".
- Fixed last steps: `bash tests/run.sh` -> `bash install.sh` -> `diff` repo vs `~/.claude`.
Present it via ExitPlanMode and wait. Changes requested -> back to step 2 with the feedback.

## 4. After approval only
1. Run `skills-improver` with a prompt starting `APPROVED PLAN:` followed by the approved changes.
2. Agent reports a deviation or a Before mismatch -> stop, back to step 2.
3. Lead: show `git status --porcelain` and `git diff` (incl. untracked files) and confirm every changed or new path and line is in the approved plan (anything else -> stop, back to step 2); then `bash tests/run.sh` (must pass), `bash install.sh`, `diff -r` repo vs `~/.claude`.
4. Summary: what changed (`path:line`), tests result, then ask separately whether to commit and push (show files and the one-line message).
