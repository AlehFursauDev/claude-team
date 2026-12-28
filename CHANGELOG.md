# Changelog
All notable changes to this project are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versions: [SemVer](https://semver.org/).

## [0.7.0] - 2026-12-28
### Added
- `CHANGELOG.md` with version history, and changelog checks in `tests/run.sh`.
- `ui-qa` agent: read-only browser QA via Claude in Chrome with the `chrome-browser` skill; reads the project README to start the UI; runs after qa PASS when a plan step is FE (team-workflow step 6a, triage table C).

## [0.6.0] - 2026-12-26
### Changed
- Single `pr-validator` agent (opus) covers requirements, security and quality in one pass.
- `validate-pr` runs one Agent call and reports a verdict per area.
- An unusable validator result after a rerun gives verdict `BLOCKED`.
### Removed
- `requirements-validator`, `security-validator` and `quality-validator` agents.

## [0.5.0] - 2026-12-25
### Added
- `research` skill (`/research <prompt>`): team research from a prompt, optional XML prompt.
- Research report saved to `~/Desktop/research/` after approval.
### Changed
- `install.sh` installs the `research` skill and creates `~/Desktop/research/`.

## [0.4.0] - 2026-12-25
### Changed
- `skills-improver` has no Bash tool; the lead runs the tests.
- `skills-improver-guard.py` simulates each edit and blocks changes to protected sections, invalid new SKILL.md frontmatter and shell injection; it fails closed on bad input.
- Developer and validator agents stop and report on anything the approved plan does not cover, instead of assuming.
- `tests/run.sh` covers the stricter guard checks.

## [0.3.0] - 2026-12-25
### Added
- `skills-improver` agent: proposes and applies skill/agent changes from approved decisions.
- `catch-up` skill (`/catch-up [focus]`) to run skills-improver.
### Changed
- All developer, QA and validator agents must follow the approved plan step and report deviations.
- Agents stop and report when a plan is wrong, incomplete or impossible.

## [0.2.0] - 2026-12-25
### Added
- `plan-format.md` reference: plans and research briefs show code before approval.
### Changed
- Plans include expected changes, before/after code previews and an edge-case table.
- Research briefs (middle and senior researchers) follow the same format.

## [0.1.0] - 2026-12-25
### Added
- Claude Code agent team: researchers, junior/middle/senior developers, QA and validators.
- Guard hooks in `agent-hooks/` (no deletes for juniors, read-only researchers, test-file guard).
- Workflow skills: `team-workflow`, `project-rules`, `circle-back`, `validate-pr`.
- `install.sh` (installs into `~/.claude`) and `tests/run.sh`.

[Unreleased]: https://github.com/AlehFursauDev/claude-team/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/AlehFursauDev/claude-team/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/AlehFursauDev/claude-team/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/AlehFursauDev/claude-team/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/AlehFursauDev/claude-team/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/AlehFursauDev/claude-team/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/AlehFursauDev/claude-team/releases/tag/v0.1.0
