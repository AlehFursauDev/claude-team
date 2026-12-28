#!/usr/bin/env python3
"""PreToolUse guard for read-only agents (researchers, validators, ui-qa).

Usage: researcher-readonly.py [researcher|validator|improver|ui-qa]   (default: researcher)
  researcher, validator: no code or file changes at all; Bash stays available for read-only commands.
  ui-qa: same rules as researcher (no code/file changes; Bash read-only); MCP browser tools pass.
  improver: accepted only to pick the block message (the skills-improver has no Bash; its
            Edit/Write calls are guarded by skills-improver-guard.py, not by this hook).

Blocks (exit 2, reason on stderr -> shown to the agent):
  - invalid or unparseable hook input (fails closed)
  - any Write/Edit/MultiEdit/NotebookEdit call
  - Bash commands that create, modify, move or delete files, change git state (also with
    global options first, e.g. `git -C . commit`, `git -c k=v push`, `git --git-dir=.git push`),
    install packages, run the installer (install.sh), run generators/formatters/fixers,
    run migrations/deploys, or write files from scripts (incl. Python write_text/write_bytes/os.replace)
  - piping, here-strings (<<<) or heredocs (<<) into a shell or interpreter
    (sh/bash/zsh/dash/ksh, python, node, perl, ruby), also via `xargs`
  - quoted, backslash-escaped or variable command names (`"git" commit`, `\\git commit`, `$g commit`)
  - find -delete/-exec rm/-execdir/-ok, rsync, sed with -i or a w/W command,
    awk/gawk/perl with system( or backticks, osascript
Output redirection is allowed only to /dev/null (and 2>&1 style fd merges).
"""
import json
import re
import sys

WRITE_TOOLS = ("Write", "Edit", "MultiEdit", "NotebookEdit")

GIT_STATE_CMDS = (r"(add|commit|push|pull|merge|rebase|reset|checkout|switch|restore|stash|clean|rm|mv|"
                  r"cherry-pick|revert|apply|am|tag|branch\s+-[dDmM]|init|clone|fetch|"
                  r"worktree(?!\s+list\b)|submodule|config|update-ref|update-index|read-tree|bisect|notes|"
                  r"gc|replace|symbolic-ref|filter-branch|hash-object\b[^;&|\n]*\s-w)\b")
_ARG = r"(?:\"[^\"]*\"|'[^']*'|\S+)"
_GIT_VALUE_OPTS = r"(?:git-dir|work-tree|namespace|super-prefix|config-env)"
# Global options allowed between `git` and the subcommand: -C <path>, -c <k=v>,
# --git-dir[=| ]<path> (and similar), or any other flag such as --no-pager / -p / --bare.
# Matches e.g. `-C /x` and `-c k=v` in `git -C /x -c k=v commit`, `--git-dir=.git` and
# `--work-tree .` in `git --git-dir=.git --work-tree . push`, `--no-pager` in `git --no-pager reset`.
GIT_GLOBAL_OPT = (r"(?:-[Cc]\s+" + _ARG + r"|--" + _GIT_VALUE_OPTS + r"(?:=" + _ARG + r"|\s+" + _ARG + r")"
                  r"|-(?![Cc](?:\s|$))(?!-" + _GIT_VALUE_OPTS + r"\b)[\w-]+(?:=" + _ARG + r")?)")

# Start of a command word: start of input or after a separator, then optional prefixes
# (env assignments, sudo/env/command/exec/..., shell keywords).
CMD_START = (r"(?:^|[;&|`(\n]|\$\()\s*"
             r"(?:(?:\w+=(?:\"[^\"]*\"|'[^']*'|[^\s;&|]*)|sudo|env|command|builtin|exec|nohup|time|nice|"
             r"if|then|else|elif|do|while|until|!|\{)\s+)*")
_CMD_WORD = re.compile(CMD_START + r"(?P<word>(?:\"[^\"]*\"|'[^']*'|\\.|[^\s;&|()<>\"'\\`])+)")
_INTERP = r"(?:[^\s;&|'\"]*/)?(?:(?:ba|z|da|k)?sh|python[\d.]*|node|perl|ruby)\b"
_XARGS_OPTS = r"(?:xargs\s+(?:(?:-[InPLsdEa]\s*\S+|--?[\w-]+(?:=\S+)?)\s+)*)?"

BASH_PATTERNS = [
    (r"(^|[;&|`(]\s*|\s)(sudo\s+)?(rm|rmdir|unlink|shred|mv|cp|touch|mkdir|ln|chmod|chown|truncate|dd|install|patch)(\s|$)",
     "a file-changing command"),
    (r"\btee\b", "tee (writes files)"),
    (r"\bsed\b[^|;&]*\s-i", "in-place sed"),
    (r"\bperl\b[^|;&]*\s-[a-z]*i", "in-place perl"),
    (r"\bgit\s+(?:" + GIT_GLOBAL_OPT + r"\s+)*" + GIT_STATE_CMDS, "a git command that changes state"),
    (r"(^|[;&|`(\n]|\$\()\s*(sudo\s+)?((bash|sh|zsh|dash|ksh|source|exec|\.)\s+(-\S+\s+)*)?"
     r"['\"]?([^\s;&|'\"]*/)?install\.sh\b", "running the installer (install.sh)"),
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
     r"os\.remove|os\.rename|os\.replace|write_text|write_bytes|shutil\.|open\([^)]*['\"][wa]['\"])",
     "a script that writes files"),
    (r"\bcurl\b[^|;&]*\s-(o|O)\b|\bwget\b", "downloading to a file"),
    (r"\bgh\s+(pr|issue)\s+(comment|review|create|edit|merge|close|reopen|ready|lock|delete|develop)\b",
     "a GitHub CLI command that posts or changes a PR/issue"),
    (r"\bgh\s+(repo\s+(create|delete|edit|fork|rename|archive|unarchive|sync|clone)|"
     r"release\s+(create|delete|edit|upload)|label\s+(create|edit|delete|clone)|"
     r"(secret|variable)\s+(set|delete)|workflow\s+(run|enable|disable)|run\s+(rerun|cancel|delete)|"
     r"gist\s+(create|edit|delete))\b", "a GitHub CLI command that changes repo state"),
    (r"\bgh\s+api\b[^|;&]*(-X|--method)\s*(POST|PATCH|PUT|DELETE)\b", "a GitHub API write call"),
    (r"\bgh\s+api\b[^|;&]*\s(-f|-F|--field|--raw-field|--input)\b", "a GitHub API call with a request body"),
    (r"(?<!\|)\|&?\s*" + _XARGS_OPTS + _INTERP, "piping into a shell or interpreter"),
    (CMD_START + _INTERP + r"[^;&|\n]*<<", "a here-string/heredoc fed to a shell or interpreter"),
    (CMD_START + r"<<<?\s*" + _ARG + r"\s+" + _INTERP, "a here-string/heredoc fed to a shell or interpreter"),
    (CMD_START + r"\$(?:\{|[\w@*#?!$-])", "a variable used as a command name"),
    (r"\bfind\b[^;&|\n]*\s-(?:delete|execdir|okdir|ok)\b|\bfind\b[^;&|\n]*\s-exec\s+(?:\S*/)?rm\b",
     "find deleting files or running commands"),
    (r"\brsync\b", "rsync (copies/writes files)"),
    (r"\bosascript\b", "osascript"),
]

# sed / awk / perl arguments up to the end of the command segment (quoted strings may contain ; & |).
_SCRIPT_ARGS = r"((?:\"[^\"]*\"|'[^']*'|[^|;&\n'\"])*)"
SED = re.compile(r"\bsed\b" + _SCRIPT_ARGS)
SED_WRITE = re.compile(r"(?:^|[\s'\"/;}!$\d]|/[gpiImMe\d]*)[wW](?:\s|['\"]|$)|\s-[a-zA-Z]*i|--in-place")
AWK_PERL = re.compile(r"\b(?:awk|gawk|mawk|nawk|perl)\b" + _SCRIPT_ARGS)
AWK_PERL_EXEC = re.compile(r"\bsystem\s*\(|`")

REDIRECT = re.compile(r"(?<![<>&\d])(\d?>>?|&>>?)\s*(?!&)(\S+)")

FOOTERS = {
    "researcher": (" Researchers are read-only: no code or file changes. Put the proposed change "
                   "in your report (implementation brief) for a developer agent."),
    "validator": (" Validators are read-only: no code, file, git or PR changes. Report the issue "
                  "with a suggested fix in your findings; developers fix it after the user approves."),
    "ui-qa": (" ui-qa is read-only: no code, test, file or git changes. Report the bug with "
              "steps and evidence to the lead instead of changing anything."),
    "improver": (" skills-improver: Bash is read-only; edits go through Edit/Write in APPLY mode only, "
                 "for the approved text."),
}
ROLE = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] in FOOTERS else "researcher"


def block(reason):
    sys.stderr.write("BLOCKED: " + reason + "." + FOOTERS[ROLE] + "\n")
    sys.exit(2)


def normalize(cmd):
    """Strip quotes and backslashes from command words: `"git"`, `'git'`, `\\git` -> `git`."""
    def unquote(m):
        word = m.group("word")
        clean = word.replace("\\", "").replace('"', "").replace("'", "")
        return m.group(0)[:m.start("word") - m.start(0)] + clean
    return _CMD_WORD.sub(unquote, cmd)


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        block("invalid hook input (not JSON)")
    if not isinstance(data, dict):
        block("invalid hook input (not a JSON object)")
    tool = data.get("tool_name", "")
    if tool in WRITE_TOOLS:
        block(str(tool) + " is not allowed")
    if tool != "Bash":
        return
    inp = data.get("tool_input", {}) or {}
    cmd = inp.get("command", "") if isinstance(inp, dict) else None
    if not isinstance(cmd, str):
        block("invalid hook input (Bash command is not a string)")
    for m in REDIRECT.finditer(cmd):
        if m.group(2) not in ("/dev/null",):
            block("output redirection to a file (" + m.group(0).strip() + ")")
    for text in (cmd, normalize(cmd)):
        for pattern, label in BASH_PATTERNS:
            if re.search(pattern, text):
                block("command looks like " + label)
        for m in SED.finditer(text):
            if SED_WRITE.search(m.group(1)):
                block("command looks like sed writing a file (-i or a w/W command)")
        for m in AWK_PERL.finditer(text):
            if AWK_PERL_EXEC.search(m.group(1)):
                block("command looks like awk/perl running a command (system( or backticks)")


if __name__ == "__main__":
    main()
