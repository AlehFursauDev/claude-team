#!/usr/bin/env python3
"""PreToolUse guard for the skills-improver agent (Bash/Write/Edit/MultiEdit/NotebookEdit).

Allows edits only to these files in the claude-team repo ($CLAUDE_TEAM_REPO,
default ~/Desktop/claude-team), matched case-insensitively after realpath:
  skills/<name>/SKILL.md, skills/<name>/references/<name>.md, agents/<name>.md
  (<name> = [a-z0-9_-]+). Other tools (Read/Glob/Grep) are allowed. Blocks (exit 2):
  - unparseable stdin JSON (fail closed), Bash (the lead runs the tests), NotebookEdit,
    empty path, any other path
  - a repo that is $HOME or inside ~/.claude (installed copies) - blocks every write
  - agents/skills-improver.md itself (by name or os.path.samefile)
  - any path under skills/catch-up/ (case-insensitive)
  - any Write under agents/ (Edit existing agents only)
  - Write over an existing skill file (use Edit); a new SKILL.md whose frontmatter is
    not exactly one `name:` and one `description:` line with non-empty plain values
    (no indented lines, no quoted keys, no value starting with { [ | > & * ! " ')
  - a new SKILL.md containing a "## Approval gate" or "## Lead-agent hard rules" heading
  - a SKILL.md Edit/MultiEdit that changes, adds or removes any "## Approval gate..." or
    "## Lead-agent hard rules..." section (heading line up to the next "## " heading or EOF,
    heading prefix matched case-insensitively; compared before vs simulated after)
  - Edit/MultiEdit whose old_string is not found, or that changes the frontmatter
    (simulated: the file is read, the edits applied, frontmatter compared)
  - skill content (Write content or simulated Edit result) containing "!`" or "```!"
"""
import json
import os
import re
import sys

REPO = os.path.realpath(os.path.expanduser(os.environ.get("CLAUDE_TEAM_REPO", "~/Desktop/claude-team")))
SELF = os.path.join(REPO, "agents", "skills-improver.md")
SELF_REL = "agents/skills-improver.md"
NAME = r"[a-z0-9_-]+"
SKILL_MD = re.compile(r"^skills/%s/skill\.md$" % NAME, re.I)
SKILL_REF = re.compile(r"^skills/%s/references/%s\.md$" % (NAME, NAME), re.I)
AGENT_MD = re.compile(r"^agents/%s\.md$" % NAME, re.I)
TOP_KEY = re.compile(r"^([A-Za-z0-9_-]+)\s*:")
SHELL_INJECTION = ("!`", "```!")
CATCH_UP_PREFIX = "skills/catch-up/"
PROTECTED_HEADINGS = ("## approval gate", "## lead-agent hard rules")
BAD_VALUE_START = ("{", "[", "|", ">", "&", "*", "!", '"', "'")
FOOTER = (" skills-improver may only edit skill files and agent bodies in the claude-team repo, "
          "and only the text approved in the APPROVED PLAN. Report anything else as 'needs a separate plan'.")


def block(reason):
    sys.stderr.write("BLOCKED: " + reason + "." + FOOTER + "\n")
    sys.exit(2)


def repo_is_unsafe():
    home = os.path.realpath(os.path.expanduser("~"))
    claude = os.path.realpath(os.path.join(home, ".claude"))
    repo = REPO.lower()
    return repo == home.lower() or repo == claude.lower() or repo.startswith(claude.lower() + os.sep)


def frontmatter(text):
    """Text between a leading '---' line and the next '---' line; None if absent."""
    lines = text.splitlines(True)
    if not lines or lines[0].rstrip("\r\n") != "---":
        return None
    for i in range(1, len(lines)):
        if lines[i].rstrip("\r\n") == "---":
            return "".join(lines[1:i])
    return None


def read(path):
    try:
        with open(path, encoding="utf-8", newline="") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        block("cannot read %s to check the edit" % path)


def apply_edit(text, edit):
    old, new = edit.get("old_string"), edit.get("new_string", "")
    if not isinstance(old, str) or not isinstance(new, str) or not old:
        block("old_string/new_string missing or invalid")
    if old not in text:
        block("old_string not found in the file")
    return text.replace(old, new) if edit.get("replace_all") else text.replace(old, new, 1)


def simulate(tool, inp, path):
    """Return (before, after) text of the file for an Edit/MultiEdit."""
    before = read(path)
    after = before
    if tool == "MultiEdit":
        edits = inp.get("edits")
        if not isinstance(edits, list) or not edits:
            block("MultiEdit without edits")
        for e in edits:
            if not isinstance(e, dict):
                block("invalid MultiEdit entry")
            after = apply_edit(after, e)
    else:
        after = apply_edit(after, inp)
    return before, after


def check_new_skill_frontmatter(content):
    fm = frontmatter(content)
    if fm is None:
        block("a new SKILL.md needs frontmatter with exactly name and description")
    keys = []
    for line in fm.splitlines():
        if not line:
            continue
        if line[0] in " \t":
            block("indented lines are not allowed in a new SKILL.md frontmatter")
        if line[0] in "\"'":
            block("quoted keys are not allowed in a new SKILL.md frontmatter")
        m = TOP_KEY.match(line)
        if not m:
            block("unrecognised frontmatter line in new SKILL.md")
        value = line[m.end():].strip()
        if not value:
            block("frontmatter key %s needs a non-empty plain value" % m.group(1))
        if value.startswith(BAD_VALUE_START):
            block("frontmatter values must be plain text (no { [ | > & * ! or quotes at the start)")
        keys.append(m.group(1))
    if sorted(keys) != ["description", "name"]:
        block("a new SKILL.md frontmatter must contain exactly one name and one description")


def protected_sections(text):
    """List of '## Approval gate...' / '## Lead-agent hard rules...' sections (heading to next '## ' or EOF)."""
    sections, current = [], None
    for line in text.splitlines(True):
        if line.startswith("## "):
            if current is not None:
                sections.append("".join(current))
                current = None
            if line.lower().startswith(PROTECTED_HEADINGS):
                current = [line]
        elif current is not None:
            current.append(line)
    if current is not None:
        sections.append("".join(current))
    return sections


def check_no_shell_injection(text):
    if any(s in text for s in SHELL_INJECTION):
        block("shell-injection syntax (!` or ```!) is not allowed in skills")


def main():
    try:
        data = json.load(sys.stdin)
        tool = data.get("tool_name", "")
        inp = data.get("tool_input", {}) or {}
        if not isinstance(inp, dict):
            raise ValueError
    except (ValueError, AttributeError):
        block("invalid hook input")
    if tool == "Bash":
        block("skills-improver has no Bash; the lead runs the tests")
    if tool not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return
    if tool == "NotebookEdit":
        block("NotebookEdit is not allowed")
    if repo_is_unsafe():
        block("CLAUDE_TEAM_REPO %s is $HOME or inside ~/.claude - edit the repo, not the installed copies" % REPO)
    raw = inp.get("file_path", "")
    if not raw or not isinstance(raw, str):
        block("no file_path")
    path = os.path.realpath(os.path.expanduser(raw))
    rel = os.path.relpath(path, REPO).replace(os.sep, "/")
    exists = os.path.exists(path)
    if rel.lower().startswith(CATCH_UP_PREFIX):
        block("skills/catch-up/ is not allowed - it needs a separate plan")
    if rel.lower() == SELF_REL:
        block("editing your own agent definition is not allowed")
    if exists:
        try:
            if os.path.samefile(path, SELF):
                block("editing your own agent definition is not allowed")
        except OSError:
            pass
    is_agent = bool(AGENT_MD.match(rel))
    is_skill_md = bool(SKILL_MD.match(rel))
    is_skill = is_skill_md or bool(SKILL_REF.match(rel))
    if not (is_agent or is_skill):
        block("%s is not skills/<name>/SKILL.md, skills/<name>/references/<name>.md or agents/<name>.md in %s"
              % (raw, REPO))
    if tool == "Write":
        if is_agent:
            block("Write under agents/ is not allowed - Edit existing agents only")
        if exists:
            block("Write over an existing skill file is not allowed - use Edit with the approved Before/After")
        content = inp.get("content", "")
        if not isinstance(content, str):
            block("invalid content")
        if is_skill_md:
            check_new_skill_frontmatter(content)
            if protected_sections(content):
                block("a new SKILL.md may not contain an Approval gate or Lead-agent hard rules section")
        check_no_shell_injection(content)
        return
    if not exists:
        block("%s does not exist - Edit needs an existing file" % raw)
    before, after = simulate(tool, inp, path)
    if frontmatter(before) != frontmatter(after):
        block("frontmatter must stay unchanged")
    if is_skill_md and protected_sections(before) != protected_sections(after):
        block("Approval gate and Lead-agent hard rules sections must stay unchanged - needs a separate plan")
    if is_skill:
        check_no_shell_injection(after)


if __name__ == "__main__":
    main()
