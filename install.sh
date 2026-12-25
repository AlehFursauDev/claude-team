#!/usr/bin/env bash
# Installs the agent team, guard hooks and workflow skills globally into ~/.claude,
# sets plan mode as the default permission mode, and adds the workflow rule to ~/.claude/CLAUDE.md.
# Safe to re-run. Backs up settings.json and CLAUDE.md before changing them. Deletes nothing.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DST="$HOME/.claude"
STAMP="$(date +%Y%m%d-%H%M%S)"

mkdir -p "$DST/agents" "$DST/agent-hooks" "$DST/skills"

cp "$SRC"/agent-hooks/*.py "$DST/agent-hooks/"
chmod +x "$DST"/agent-hooks/*.py
cp "$SRC"/agents/*.md "$DST/agents/"
cp -R "$SRC/skills/project-rules" "$SRC/skills/team-workflow" "$SRC/skills/circle-back" "$SRC/skills/validate-pr" "$SRC/skills/catch-up" "$SRC/skills/research" "$DST/skills/"
chmod +x "$DST"/skills/circle-back/scripts/*.py
mkdir -p "$HOME/Desktop/conversation" "$HOME/Desktop/validation" "$HOME/Desktop/research"
echo "Installed: $(ls "$DST/agents" | wc -l | tr -d ' ') agents, $(ls "$DST/agent-hooks" | wc -l | tr -d ' ') guard scripts, skills: project-rules, team-workflow, circle-back, validate-pr, catch-up, research"

# Plan mode by default
cp "$DST/settings.json" "$DST/settings.json.bak-$STAMP"
python3 - "$DST/settings.json" <<'EOF'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
old = d.setdefault("permissions", {}).get("defaultMode")
d["permissions"]["defaultMode"] = "plan"
json.dump(d, open(p, "w"), indent=2)
open(p, "a").write("\n")
print("settings.json: defaultMode %s -> plan" % old)
EOF

# Workflow rule in global CLAUDE.md
CM="$DST/CLAUDE.md"
cp "$CM" "$CM.bak-$STAMP"
python3 - "$CM" <<'EOF'
import sys
p = sys.argv[1]
s = open(p).read()
lines = [
    "- For coding tasks, use the `team-workflow` skill: project rules -> research -> plan -> developer agents -> QA -> validators.",
    "- Delegate to the team agents (researchers, junior/middle/senior front-end & back-end, qa, validators); don't write tests in the main context.",
    "- As lead agent, delegate strictly by the complexity matrix in the `team-workflow` skill; never implement yourself.",
    "- Never commit or push without my explicit approval of that specific commit/push.",
]
missing = [l for l in lines if l.split(";")[0].split(":")[0] not in s]
if missing:
    add = "\n".join(missing) + "\n"
    anchor = "- Ask when requirements are unclear"
    s = s.replace(anchor, add + anchor, 1) if anchor in s else s.rstrip("\n") + "\n\n" + add
    open(p, "w").write(s)
    print("CLAUDE.md: added %d rule line(s)" % len(missing))
else:
    print("CLAUDE.md: all rule lines already present")
EOF
cmp -s "$CM" "$CM.bak-$STAMP" && rm -f "$CM.bak-$STAMP"

echo "Done. Backups in ~/.claude: $(cd "$DST" && ls -1 *.bak-"$STAMP" 2>/dev/null | tr '\n' ' ')- restart Claude Code."
