# claude-team

A Claude Code agent team for any projects: researchers, developers at three levels, QA and validators, driven by a lead-agent workflow with a mandatory complexity matrix and hard approval gates.

Changes and versions: see [CHANGELOG.md](CHANGELOG.md).

## The team

| Agent | Model | Role | Hard limits (enforced by hooks) |
|---|---|---|---|
| `middle-researcher` | sonnet | Feature-level investigation, validated solution brief | Read-only |
| `senior-researcher` | opus | Architecture, tech choice, complex bugs, security, perf | Read-only |
| `junior-front-end` / `junior-back-end` | haiku | Small, fully specified changes | No deleting files/code, no tests |
| `middle-front-end` / `middle-back-end` | sonnet | Features inside the existing architecture | No tests |
| `senior-front-end` / `senior-back-end` | opus | Architecture, hard bugs, upgrades, security, perf | No tests |
| `qa` | sonnet | The only agent that writes tests; tests features, reports bugs | Test files only |
| `ui-qa` | sonnet | Tests FE changes in your Chrome (Claude in Chrome + chrome-browser skill); starts the UI per the project README | Read-only |
| `pr-validator` | opus | Requirements + tests, security, quality/lint in one pass | Read-only |
| `skills-improver` | opus | Improves team skills/agents from your decisions (`/catch-up`) | Skills + agent bodies in this repo, only after approval |

Guard hooks (`agent-hooks/`):
- `junior-no-delete.py` - juniors cannot delete/overwrite files or remove code.
- `test-file-guard.py` - developers cannot touch test files; QA can touch only test files.
- `researcher-readonly.py` - researchers, validators, ui-qa and the skills-improver's Bash cannot change files, git state, packages or PRs.
- `skills-improver-guard.py` - skills-improver edits only `skills/` and agent bodies in this repo; no frontmatter, guards or its own file.

## Skills

| Skill | What it does |
|---|---|
| `team-workflow` | Default for coding tasks: project rules → triage → researcher → plan (approval) → developers → QA → validators → finish. Feedback loop on failures (max 3 cycles). |
| `project-rules` | Loads the project's rules (CLAUDE.md, .claude/rules, AGENTS.md, CONTRIBUTING, ADRs, lint/test config); asks for them if missing and drafts a CLAUDE.md. |
| `circle-back` | `/circle-back <new prompt>`: summarizes the work, re-researches with the new prompt, and saves the conversation to `~/Desktop/conversation/` after plan approval. |
| `validate-pr` | `/validate-pr [PR | branch | staged]`: runs `pr-validator` and turns its findings into one report (saved to `~/Desktop/validation/` after approval). |
| `catch-up` | `/catch-up [focus]` or "catch up": skills-improver proposes skill/agent changes from your decisions (before → after); applied after approval, then reinstalled. |
| `research` | `/research <prompt>`: asks for an XML prompt if unclear, runs team-workflow research + plan; report saved to `~/Desktop/research/` after approval. |

## Lead-agent rules

1. **Plan first**: nothing changes until the user approves a plan (plan mode by default). Plans and research reports show the code: Expected changes, before → after snippets per file, and edge cases (`skills/team-workflow/references/plan-format.md`).
2. **Complexity matrix is mandatory** (`skills/team-workflow/references/triage.md`): the task tier picks the researcher (Trivial: none, Standard: middle, Complex: senior); each plan step picks the developer level (S/M/J rows, first match wins); escalation only one level up on a recorded trigger.
3. **The lead never implements**: all code goes to developer agents, all tests to `qa`.
4. **No commit/push without explicit approval** of that specific action.

## Install

Requirements: Claude Code, `python3`, `git`.

```bash
git clone https://github.com/AlehFursauDev/claude-team.git
cd claude-team
bash install.sh
```

Then restart Claude Code and check `/agents` and `/skills`.

`install.sh` (safe to re-run, deletes nothing):
- copies `agents/`, `agent-hooks/` and `skills/` into `~/.claude/`
- sets `permissions.defaultMode` to `plan` in `~/.claude/settings.json`
- adds the team rule lines to `~/.claude/CLAUDE.md` (once)
- creates `~/Desktop/conversation/` and `~/Desktop/validation/`
- backs up `settings.json` and `CLAUDE.md` (`*.bak-<timestamp>` in `~/.claude/`) before changing them

Note: agents in a project's `.claude/agents/` override the global ones with the same name.

## Uninstall

Remove the files from `~/.claude/agents/`, `~/.claude/agent-hooks/` and `~/.claude/skills/{project-rules,team-workflow,circle-back,validate-pr,catch-up,research}/`, and restore `settings.json` / `CLAUDE.md` from the backups (or edit `defaultMode` and the added lines by hand).
