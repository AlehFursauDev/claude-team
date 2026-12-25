#!/usr/bin/env python3
"""PreToolUse guard for the skills-improver agent (Write/Edit/MultiEdit/NotebookEdit).

Allows edits only inside the claude-team repo's skills/ and agents/ folders
($CLAUDE_TEAM_REPO, default ~/Desktop/claude-team). Blocks (exit 2):
  - any path outside those folders, and NotebookEdit
  - agents/skills-improver.md itself
  - Write over an existing agents/*.md (use Edit)
  - agent edits that touch guard-relevant frontmatter (hooks, tools, disallowedTools,
    model, permissionMode, mcpServers, command:, agent-hooks); skill edits touching allowed-tools
"""
import json
import os
import re
import sys

REPO = os.path.realpath(os.path.expanduser(os.environ.get("CLAUDE_TEAM_REPO", "~/Desktop/claude-team")))
SKILLS = os.path.join(REPO, "skills") + os.sep
AGENTS = os.path.join(REPO, "agents") + os.sep
SELF = os.path.join(AGENTS, "skills-improver.md")
AGENT_KEYS = re.compile(r"^\s*(hooks|tools|disallowedTools|model|permissionMode|mcpServers)\s*:|command\s*:|agent-hooks", re.M)
SKILL_KEYS = re.compile(r"^\s*allowed-tools\s*:", re.M)
FOOTER = (" skills-improver may only edit skill files and agent bodies in the claude-team repo, "
          "and only the text approved in the APPROVED PLAN. Report anything else as 'needs a separate plan'.")


def block(reason):
    sys.stderr.write("BLOCKED: " + reason + "." + FOOTER + "\n")
    sys.exit(2)


def texts(tool, inp):
    if tool == "Write":
        return [inp.get("content", "")]
    if tool == "MultiEdit":
        out = []
        for e in inp.get("edits", []) or []:
            out += [e.get("old_string", ""), e.get("new_string", "")]
        return out
    return [inp.get("old_string", ""), inp.get("new_string", "")]


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    tool = data.get("tool_name", "")
    if tool not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return
    if tool == "NotebookEdit":
        block("NotebookEdit is not allowed")
    inp = data.get("tool_input", {}) or {}
    raw = inp.get("file_path", "")
    path = os.path.realpath(os.path.expanduser(raw)) if raw else ""
    in_skills, in_agents = path.startswith(SKILLS), path.startswith(AGENTS)
    if not (in_skills or in_agents):
        block("%s outside %s or %s" % (raw or "(no path)", SKILLS, AGENTS))
    if path == SELF:
        block("editing your own agent definition is not allowed")
    body = "\n".join(t or "" for t in texts(tool, inp))
    if in_agents:
        if tool == "Write" and os.path.exists(path):
            block("Write over an existing agent file is not allowed - use Edit with the approved Before/After")
        if AGENT_KEYS.search(body):
            block("changing agent frontmatter (hooks, tools, model, ...) or guard commands is not allowed")
    if in_skills and SKILL_KEYS.search(body):
        block("changing a skill's allowed-tools is not allowed")


if __name__ == "__main__":
    main()
