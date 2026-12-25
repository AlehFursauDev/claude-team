#!/usr/bin/env python3
"""PreToolUse guard for junior subagents: forbid deleting files or code.

Blocks (exit 2, reason on stderr -> shown to the agent):
  - Bash commands that delete/discard files or code (rm, git rm, git clean, ...)
  - Write over an existing file (could silently drop code; use Edit instead)
  - Edit that removes code (empty replacement or fewer non-blank lines than before)
"""
import json
import os
import re
import sys

BASH_DELETE_PATTERNS = [
    (r"(^|[;&|`(]\s*|\s)(sudo\s+)?(rm|rmdir|unlink|shred|srm|trash)(\s|$)", "deleting files"),
    (r"\bgit\s+(rm|clean)\b", "git rm / git clean"),
    (r"\bgit\s+(checkout|restore)\b.*(\s--\s|\s\.(\s|$)|--staged|--worktree)", "discarding changes with git checkout/restore"),
    (r"\bgit\s+reset\s+.*--hard\b", "git reset --hard"),
    (r"\bgit\s+stash\s+(drop|clear)\b", "dropping git stash"),
    (r"\bgit\s+branch\s+.*-[dD]\b", "deleting git branches"),
    (r"\bfind\b.*\s-(delete|exec\s+rm)\b", "find -delete / -exec rm"),
    (r"\bxargs\s+.*\brm\b", "xargs rm"),
    (r"\btruncate\b", "truncating files"),
    (r"(^|[;&|]\s*)(:|true|echo\s*(\"\"|'')?)?\s*>\s*[^>&\s]", "emptying/overwriting a file with >"),
    (r"\bmv\s+.*\s/dev/null\b", "moving files to /dev/null"),
    (r"\b(unlinkSync|rmSync|rmdirSync|os\.remove|os\.unlink|shutil\.rmtree|fs\.rm)\b", "deleting files from a script"),
    (r"\b(npm|yarn|pnpm)\s+(uninstall|remove|rm)\b", "removing packages"),
    (r"\bng\s+.*--force\b", "forced Angular CLI overwrite"),
    (r"\bsed\s+.*-i\b", "in-place sed edits (use Edit)"),
]

FOOTER = (" Juniors must not delete files or code. Stop and report back what should be "
          "removed and why; a senior/human will do it.")


def block(reason):
    sys.stderr.write("BLOCKED: " + reason + "." + FOOTER + "\n")
    sys.exit(2)


def non_blank_lines(text):
    return [line for line in (text or "").splitlines() if line.strip()]


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    tool = data.get("tool_name", "")
    inp = data.get("tool_input", {}) or {}

    if tool == "Bash":
        cmd = inp.get("command", "")
        for pattern, label in BASH_DELETE_PATTERNS:
            if re.search(pattern, cmd):
                block("command looks like " + label)

    elif tool == "Write":
        path = inp.get("file_path", "")
        if path and os.path.exists(path) and os.path.getsize(path) > 0:
            block("Write would overwrite existing file " + path + "; use Edit for targeted changes")

    elif tool in ("Edit", "MultiEdit"):
        edits = inp.get("edits") if tool == "MultiEdit" else [inp]
        for e in edits or []:
            old, new = e.get("old_string", ""), e.get("new_string", "")
            if old.strip() and not new.strip():
                block("Edit removes code (empty replacement)")
            if len(non_blank_lines(new)) < len(non_blank_lines(old)):
                block("Edit removes code (fewer lines than before)")


if __name__ == "__main__":
    main()
