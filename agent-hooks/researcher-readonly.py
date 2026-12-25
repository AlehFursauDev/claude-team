#!/usr/bin/env python3
"""PreToolUse guard for read-only agents (researchers, validators): no code or file changes at all.

Usage: researcher-readonly.py [researcher|validator|improver]   (role only changes the message)

Blocks (exit 2, reason on stderr -> shown to the agent):
  - any Write/Edit/MultiEdit/NotebookEdit call
  - Bash commands that create, modify, move or delete files, change git state,
    install packages, run generators/formatters/fixers, or run migrations/deploys
Output redirection is allowed only to /dev/null (and 2>&1 style fd merges).
"""
import json
import re
import sys

WRITE_TOOLS = ("Write", "Edit", "MultiEdit", "NotebookEdit")

BASH_PATTERNS = [
    (r"(^|[;&|`(]\s*|\s)(sudo\s+)?(rm|rmdir|unlink|shred|mv|cp|touch|mkdir|ln|chmod|chown|truncate|dd|install|patch)(\s|$)",
     "a file-changing command"),
    (r"\btee\b", "tee (writes files)"),
    (r"\bsed\b[^|;&]*\s-i", "in-place sed"),
    (r"\bperl\b[^|;&]*\s-[a-z]*i", "in-place perl"),
    (r"\bgit\s+(add|commit|push|pull|merge|rebase|reset|checkout|switch|restore|stash|clean|rm|mv|"
     r"cherry-pick|revert|apply|am|tag|branch\s+-[dDmM]|init|clone|fetch|worktree|submodule|config)\b",
     "a git command that changes state"),
    (r"\b(npm|pnpm|yarn|bun)\s+(i|install|add|ci|uninstall|remove|rm|update|upgrade|link|publish|init|"
     r"dedupe|prune|version|audit\s+fix|pkg\s+set)\b", "a package-manager change"),
    (r"\bnpx\s+(-y\s+)?(\S+@\S+)", "npx downloading a package"),
    (r"\bpip3?\s+install\b|\bbrew\s+(install|upgrade|uninstall)\b", "installing software"),
    (r"\bng\s+(g|generate|add|update|new|deploy)\b", "an Angular CLI change"),
    (r"\bnest\s+(g|generate|new|add)\b", "a Nest CLI change"),
    (r"(--fix\b|--write\b|\s-w\b.*prettier|prettier.*\s-w\b|--update-snapshot|\s-u\b.*jest|jest.*\s-u\b)",
     "a fixer/formatter/snapshot update that rewrites files"),
    (r"\b(migrat\w*|db:push|db:seed|seed|deploy|terraform|kubectl|docker\s+(build|run|push|compose))\b",
     "a migration/deploy/infra command"),
    (r"\b(unlinkSync|rmSync|writeFileSync|appendFileSync|writeFile|appendFile|renameSync|mkdirSync|"
     r"os\.remove|os\.rename|shutil\.|open\([^)]*['\"][wa]['\"])", "a script that writes files"),
    (r"\bcurl\b[^|;&]*\s-(o|O)\b|\bwget\b", "downloading to a file"),
    (r"\bgh\s+(pr|issue)\s+(comment|review|create|edit|merge|close|reopen|ready|lock|delete|develop)\b",
     "a GitHub CLI command that posts or changes a PR/issue"),
    (r"\bgh\s+(repo\s+(create|delete|edit|fork|rename|archive|unarchive|sync|clone)|"
     r"release\s+(create|delete|edit|upload)|label\s+(create|edit|delete|clone)|"
     r"(secret|variable)\s+(set|delete)|workflow\s+(run|enable|disable)|run\s+(rerun|cancel|delete)|"
     r"gist\s+(create|edit|delete))\b", "a GitHub CLI command that changes repo state"),
    (r"\bgh\s+api\b[^|;&]*(-X|--method)\s*(POST|PATCH|PUT|DELETE)\b", "a GitHub API write call"),
    (r"\bgh\s+api\b[^|;&]*\s(-f|-F|--field|--raw-field|--input)\b", "a GitHub API call with a request body"),
]

REDIRECT = re.compile(r"(?<![<>&\d])(\d?>>?|&>>?)\s*(?!&)(\S+)")

FOOTERS = {
    "researcher": (" Researchers are read-only: no code or file changes. Put the proposed change "
                   "in your report (implementation brief) for a developer agent."),
    "validator": (" Validators are read-only: no code, file, git or PR changes. Report the issue "
                  "with a suggested fix in your findings; developers fix it after the user approves."),
    "improver": (" skills-improver: Bash is read-only; edits go through Edit/Write in APPLY mode only, "
                 "for the approved text."),
}
ROLE = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] in FOOTERS else "researcher"


def block(reason):
    sys.stderr.write("BLOCKED: " + reason + "." + FOOTERS[ROLE] + "\n")
    sys.exit(2)


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    tool = data.get("tool_name", "")
    if tool in WRITE_TOOLS:
        block(tool + " is not allowed")
    if tool != "Bash":
        return
    cmd = (data.get("tool_input", {}) or {}).get("command", "")
    for m in REDIRECT.finditer(cmd):
        if m.group(2) not in ("/dev/null",):
            block("output redirection to a file (" + m.group(0).strip() + ")")
    for pattern, label in BASH_PATTERNS:
        if re.search(pattern, cmd):
            block("command looks like " + label)


if __name__ == "__main__":
    main()
