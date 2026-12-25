#!/usr/bin/env python3
"""Export a Claude Code session transcript to a readable markdown file.

Usage:
  export_conversation.py --slug <short-description> [--session <id>] [--cwd <dir>]
                         [--out-dir ~/Desktop/conversation] < summary.md

Reads the circle-back summary (markdown) from stdin and puts it at the top.
File name: <git-branch>-<slug>.md (branch "no-branch" outside git); a timestamp
is appended if the name is taken. Prints the path of the written file.
Keeps user/assistant text and one-line tool-call summaries; drops thinking,
system reminders and raw tool output.
"""
import argparse
import datetime as dt
import glob
import json
import os
import re
import subprocess
import sys


def kebab(text, max_words=8):
    words = re.findall(r"[a-z0-9]+", text.lower())
    return "-".join(words[:max_words]) or "conversation"


def git_branch(cwd):
    try:
        out = subprocess.run(["git", "-C", cwd, "branch", "--show-current"],
                             capture_output=True, text=True, timeout=10)
        branch = out.stdout.strip()
        if out.returncode == 0 and not branch:
            sha = subprocess.run(["git", "-C", cwd, "rev-parse", "--short", "HEAD"],
                                 capture_output=True, text=True, timeout=10).stdout.strip()
            branch = "detached-" + sha if sha else ""
        return branch or "no-branch"
    except (OSError, subprocess.SubprocessError):
        return "no-branch"


def find_transcript(session, cwd):
    base = os.path.expanduser("~/.claude/projects")
    if session:
        hits = glob.glob(os.path.join(base, "*", session + ".jsonl"))
        if hits:
            return hits[0]
    proj = os.path.join(base, re.sub(r"[^A-Za-z0-9]", "-", os.path.abspath(cwd)))
    files = sorted(glob.glob(os.path.join(proj, "*.jsonl")), key=os.path.getmtime, reverse=True)
    if files:
        return files[0]
    sys.exit("No transcript found (session=%s, cwd=%s)" % (session, cwd))


REMINDER = re.compile(r"<system-reminder>.*?</system-reminder>", re.S)


def clean(text):
    return REMINDER.sub("", text or "").strip()


def tool_line(block):
    inp = block.get("input") or {}
    detail = (inp.get("description") or inp.get("file_path") or inp.get("command")
              or inp.get("pattern") or inp.get("subagent_type") or inp.get("skill") or "")
    detail = str(detail).replace("\n", " ")
    if len(detail) > 140:
        detail = detail[:137] + "..."
    return "- `%s` %s" % (block.get("name", "tool"), detail)


def render(path):
    out, last_role = [], None
    for raw in open(path, encoding="utf-8"):
        try:
            d = json.loads(raw)
        except ValueError:
            continue
        role = d.get("type")
        if role not in ("user", "assistant") or d.get("isSidechain") or d.get("isMeta"):
            continue
        content = (d.get("message") or {}).get("content")
        parts = []
        if isinstance(content, str):
            parts.append(clean(content))
        elif isinstance(content, list):
            for b in content:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "text":
                    parts.append(clean(b.get("text")))
                elif b.get("type") == "tool_use":
                    parts.append(tool_line(b))
                # thinking and tool_result blocks are intentionally skipped
        parts = [p for p in parts if p]
        if not parts:
            continue
        if role != last_role:
            out.append("\n## %s\n" % ("User" if role == "user" else "Claude"))
            last_role = role
        out.append("\n".join(parts) + "\n")
    return "".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--slug", required=True, help="short description, will be kebab-cased")
    ap.add_argument("--session", default=os.environ.get("CLAUDE_SESSION_ID", ""))
    ap.add_argument("--cwd", default=os.getcwd())
    ap.add_argument("--out-dir", default="~/Desktop/conversation")
    a = ap.parse_args()

    summary = sys.stdin.read().strip() if not sys.stdin.isatty() else ""
    transcript = find_transcript(a.session.strip(), a.cwd)
    branch = kebab(git_branch(a.cwd).replace("/", "-"), 12)
    out_dir = os.path.expanduser(a.out_dir)
    os.makedirs(out_dir, exist_ok=True)

    name = "%s-%s" % (branch, kebab(a.slug))
    path = os.path.join(out_dir, name + ".md")
    if os.path.exists(path):
        path = os.path.join(out_dir, "%s-%s.md" % (name, dt.datetime.now().strftime("%Y%m%d-%H%M%S")))

    header = ("# %s\n\n- Branch: `%s`\n- Project: `%s`\n- Saved: %s\n- Transcript: `%s`\n"
              % (a.slug, git_branch(a.cwd), os.path.abspath(a.cwd),
                 dt.datetime.now().strftime("%Y-%m-%d %H:%M"), transcript))
    body = header
    if summary:
        body += "\n# Circle-back summary\n\n" + summary + "\n"
    body += "\n# Conversation\n" + render(transcript)

    with open(path, "w", encoding="utf-8") as f:
        f.write(body)
    print(path)


if __name__ == "__main__":
    main()
