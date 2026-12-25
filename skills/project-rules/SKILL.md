---
name: project-rules
description: Find and load the current project's rules and conventions (CLAUDE.md, .claude/rules, AGENTS.md, CONTRIBUTING, ADRs, lint/format/test config) before any coding task, and summarize the rules in effect. If the project has no rule documents, ask the user which rules to follow and draft a project CLAUDE.md that is written only as part of an approved plan. Read-only: this skill itself never writes files. Use at the start of every coding task (team-workflow calls it first) or when the user types /project-rules.
---

# Project rules

Goal: know which rules apply before anyone plans or writes code. Read only what you need.

## 1. Find the project root
`git rev-parse --show-toplevel`, otherwise the current working directory.

## 2. Discover rule documents (these count as "rules exist")
Search the root (and nested dirs for CLAUDE.md) with Glob - do not read whole directories:
- `CLAUDE.md`, `**/CLAUDE.md`, `CLAUDE.local.md`, `.claude/rules/**/*.md`
- `AGENTS.md`, `CONTRIBUTING.md`, `.github/copilot-instructions.md`, `.cursorrules`, `.cursor/rules/**`
- `docs/adr/**`, `docs/architecture*`, `docs/**/conventions*`, `docs/**/guidelines*`
CLAUDE.md files already loaded into context need not be re-read.

## 3. Infer conventions from config (supporting evidence, NOT rules on their own)
- `package.json`: framework versions, `scripts` for lint / typecheck / test / build / e2e.
- Lint/format: `eslint.config.*`/`.eslintrc*`, `.prettierrc*`, `.editorconfig`, `stylelint`.
- `tsconfig*.json` strictness; `angular.json` / `nest-cli.json`; `commitlint.config.*`, `.husky/`; `.github/PULL_REQUEST_TEMPLATE*`, CI workflows.

## 4a. Rules exist -> summarize
Output a short **Rules in effect** block (max ~15 bullets):
- Stack and versions
- Code style and architecture rules (with source `path`)
- Commands: lint, typecheck, test, build
- Git: branch/commit conventions, what must not be done
- Definition of done
Note conflicts between sources and which wins (more specific/nested file wins; ask if unclear).

## 4b. No rule documents -> ask, then draft (written only after plan approval)
1. Show what you inferred from config (step 3), in a few bullets.
2. Ask with AskUserQuestion (max 4 questions per call; offer the inferred value as the first, "(Recommended)" option):
   - Stack and versions to target; architecture style to follow
   - Code style (formatter/linter as-is? naming, strict typing)
   - Git: branch naming, commit message convention, who commits/pushes
   - Tests: required for every change? which levels (unit/component/e2e)?
   - Commands for lint / typecheck / test / build
   - Forbidden areas (files, folders, generated code, infra) and definition of done
3. Draft a concise project `CLAUDE.md` (short bullets; long reference material goes to `docs/` and is imported with `@path`). Show the full text to the user.
4. Do NOT write the file in this skill. Return the draft so the caller puts "write `<root>/CLAUDE.md`" as step 1 of the plan; it is written only after the user approves that plan (ExitPlanMode). Never overwrite an existing file without showing the diff in the plan.
5. Use the answers as the rules in effect for the rest of the task.

## Output
The **Rules in effect** block, which the caller passes verbatim into every subagent prompt.
