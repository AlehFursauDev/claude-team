#!/usr/bin/env bash
# Tests for the guard hooks in agent-hooks/. Each case feeds a PreToolUse JSON payload
# to a hook and checks the exit code: 0 = allowed, 2 = blocked.
# Usage: bash tests/run.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
H="$ROOT/agent-hooks"
pass=0; fail=0

check() { # name expected actual
  if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1 (expected $2, got $3)"; fi
}
run() { # hook args... ; payload on stdin
  python3 "$@" >/dev/null 2>&1; echo $?
}
bash_json() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1"; }
write_json() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Write","tool_input":{"file_path":sys.argv[1],"content":sys.argv[2]}}))' "$1" "$2"; }
multi_json() { # path old1 new1 old2 new2
  python3 -c 'import json,sys; a=sys.argv; print(json.dumps({"tool_name":"MultiEdit","tool_input":{"file_path":a[1],"edits":[{"old_string":a[2],"new_string":a[3]},{"old_string":a[4],"new_string":a[5]}]}}))' "$@"; }
replall_json() { python3 -c 'import json,sys; a=sys.argv; print(json.dumps({"tool_name":"Edit","tool_input":{"file_path":a[1],"old_string":a[2],"new_string":a[3],"replace_all":True}}))' "$@"; }
edit_json() { python3 -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"tool_input":{"file_path":sys.argv[2],"old_string":sys.argv[3],"new_string":sys.argv[4]}}))' "$@"; }

# ---------- junior-no-delete.py ----------
J="$H/junior-no-delete.py"
for c in "rm -rf src/app" "cd x && rm a.ts" "git rm a.ts" "git checkout -- src" "git reset --hard" "git clean -fd" \
         "find . -name x -delete" "> src/main.ts" "truncate -s 0 a.ts" "sed -i '' s/a/b/ a.ts" "npm uninstall lodash"; do
  check "junior bash block: $c" 2 "$(bash_json "$c" | run "$J")"
done
for c in "npm test -- --watch=false 2>&1 > out.txt" "ng generate component user-form" "npx nest g resource users" "git status"; do
  check "junior bash allow: $c" 0 "$(bash_json "$c" | run "$J")"
done
check "junior write existing file" 2 "$(edit_json Write "$ROOT/README.md" "" "" | run "$J")"
check "junior write new file" 0 "$(edit_json Write "/nonexistent/new.ts" "" "" | run "$J")"
check "junior edit empty replacement" 2 "$(edit_json Edit a "foo()" "" | run "$J")"
check "junior edit fewer lines" 2 "$(edit_json Edit a $'a\nb' "a" | run "$J")"
check "junior edit modify/add lines" 0 "$(edit_json Edit a $'a\nb' $'a\nc\nd' | run "$J")"

# ---------- test-file-guard.py ----------
T="$H/test-file-guard.py"
for p in /p/src/app/user.component.spec.ts /p/test/users.e2e-spec.ts /p/src/users/users.service.test.js /p/jest.config.ts /p/e2e/login.cy.ts; do
  check "dev blocked on test file $p" 2 "$(edit_json Edit "$p" a b | run "$T" dev)"
  check "qa allowed on test file $p" 0 "$(edit_json Edit "$p" a b | run "$T" qa)"
done
for p in /p/src/app/user.component.ts /p/src/users/users.controller.ts /p/src/latest/x.ts /p/src/contest/x.ts; do
  check "dev allowed on source $p" 0 "$(edit_json Edit "$p" a b | run "$T" dev)"
  check "qa blocked on source $p" 2 "$(edit_json Edit "$p" a b | run "$T" qa)"
done
check "test guard ignores Read" 0 "$(echo '{"tool_name":"Read","tool_input":{"file_path":"/p/x.ts"}}' | run "$T" qa)"

# ---------- researcher-readonly.py (researcher + validator) ----------
R="$H/researcher-readonly.py"
for role in researcher validator; do
  for tool in Write Edit MultiEdit NotebookEdit; do
    check "$role $tool blocked" 2 "$(echo "{\"tool_name\":\"$tool\",\"tool_input\":{}}" | run "$R" $role)"
  done
  check "$role Read allowed" 0 "$(echo '{"tool_name":"Read","tool_input":{}}' | run "$R" $role)"
done
for c in "echo x > src/a.ts" "cat a >> b.ts" "sed -i '' s/a/b/ x.ts" "git commit -m x" "git checkout main" "git push" \
         "npm install lodash" "ng g component x" "nest g module x" "npx eslint . --fix" "mv a.ts b.ts" "echo x | tee a.ts" \
         "npm run migration:run" "node -e 'require(\"fs\").writeFileSync(1)'" \
         "gh pr comment 12 --body hi" "gh pr review 12 --approve" "gh pr merge 12" "gh issue create -t x" \
         "gh api -X POST repos/o/r/issues" "gh api repos/o/r/pulls/1/comments -f body=x" "gh repo delete o/r" \
         "gh release create v1" "gh workflow run ci.yml" "gh run rerun 5"; do
  check "readonly block: $c" 2 "$(bash_json "$c" | run "$R" validator)"
done
for c in "git log --oneline -20" "git diff HEAD~1 2>&1" "grep -rn foo src > /dev/null" "npm ls @angular/core" \
         "npm view @nestjs/core version" "npx tsc --noEmit 2>&1 | head -50" "npx ng test --watch=false" "npm audit --json" \
         "cat package.json" "npm run lint" "ng build" "gh pr diff 12" "gh pr view 12 --json files" "gh pr checks 12" \
         "gh api repos/o/r/pulls/12" "gh issue view 7" "gh repo view" "gh run view 5 --log" "git diff --name-status main...HEAD"; do
  check "readonly allow: $c" 0 "$(bash_json "$c" | run "$R" validator)"
done
msg_v=$(echo '{"tool_name":"Write","tool_input":{}}' | python3 "$R" validator 2>&1 >/dev/null)
msg_r=$(echo '{"tool_name":"Write","tool_input":{}}' | python3 "$R" 2>&1 >/dev/null)
check "validator message" 0 "$(echo "$msg_v" | grep -q 'Validators are read-only'; echo $?)"
check "researcher message (default)" 0 "$(echo "$msg_r" | grep -q 'Researchers are read-only'; echo $?)"

# ---------- agent frontmatter ----------
for f in "$ROOT"/agents/*.md; do
  ok=$(python3 - "$f" <<'EOF'
import re, sys
s = open(sys.argv[1]).read()
m = re.match(r"---\n(.*?)\n---\n", s, re.S)
keys = {l.split(":")[0] for l in m.group(1).splitlines() if re.match(r"^[a-zA-Z]", l)} if m else set()
fm = m.group(1) if m else ""
ok = {"name", "description", "tools", "model", "hooks"} <= keys and "/Users/" not in fm \
     and all(re.search(r'\$HOME/\.claude/agent-hooks/', l) for l in fm.splitlines() if "command:" in l)
print(0 if ok else 1)
EOF
)
  check "frontmatter $(basename "$f")" 0 "$ok"
done

# ---------- plan format: plans and research reports show the code ----------
for f in agents/middle-researcher.md agents/senior-researcher.md; do
  for s in "Expected changes" "Change preview" "Edge cases"; do
    check "$f has $s" 0 "$(grep -q "$s" "$ROOT/$f"; echo $?)"
  done
done
for f in skills/team-workflow/SKILL.md skills/circle-back/SKILL.md skills/validate-pr/SKILL.md; do
  check "$f references plan-format" 0 "$(grep -q "plan-format" "$ROOT/$f"; echo $?)"
done

# ---------- approved plan: every agent works inside the approved plan ----------
for f in "$ROOT"/agents/*.md; do
  check "$(basename "$f") has Approved plan section" 0 "$(grep -q '^## Approved plan (mandatory)' "$f"; echo $?)"
done
for f in middle-front-end middle-back-end senior-front-end senior-back-end; do
  check "$f has no self-planning line" 1 "$(grep -qE 'write a (short )?plan first|write a plan with alternatives' "$ROOT/agents/$f.md"; echo $?)"
done
check "team-workflow passes APPROVED PLAN" 0 "$(grep -q 'APPROVED PLAN' "$ROOT/skills/team-workflow/SKILL.md"; echo $?)"

# ---------- skills-improver-guard.py + catch-up ----------
G="$H/skills-improver-guard.py"
gi() { CLAUDE_TEAM_REPO="$ROOT" python3 "$G" >/dev/null 2>&1; echo $?; }
# fixture repo: tests that depend on file text use this instead of the live agents/skills
FX="$(mktemp -d "${TMPDIR:-/tmp}/gfix.XXXXXX")"; mkdir -p "$FX/agents" "$FX/skills/team-workflow/references" "$FX/skills/catch-up" "$FX/skills/circle-back"
cat > "$FX/agents/qa.md" <<'EOF'
---
name: qa
description: tests
tools: Read, Write, Edit, Glob, Grep, Bash
model: sonnet
hooks:
  PreToolUse:
    - matcher: "Edit"
      hooks:
        - type: command
          command: 'python3 "$HOME/.claude/agent-hooks/x.py"'
---

## Rules
Be careful.

## Scope
Tests only.
EOF
cat > "$FX/skills/team-workflow/SKILL.md" <<'EOF'
---
name: team-workflow
description: workflow
---

# Team workflow

Plan step 1 of 1 here.

## Approval gate (mandatory)
Wait for the OK.

## Lead-agent hard rules
Never implement.

## Other notes
Free text.
EOF
printf -- '---\nname: catch-up\ndescription: y\n---\n# catch up\n' > "$FX/skills/catch-up/SKILL.md"
printf -- '---\nname: circle-back\ndescription: y\n---\n# circle back\n' > "$FX/skills/circle-back/SKILL.md"
fgi() { CLAUDE_TEAM_REPO="$FX" python3 "$G" >/dev/null 2>&1; echo $?; }
Q="$FX/agents/qa.md"; TW="$FX/skills/team-workflow/SKILL.md"

# allowed edits
check "improver edit agent body (live)" 0 "$(edit_json Edit "$ROOT/agents/qa.md" "Rules" "Rules and more" | gi)"
check "improver new skill file" 0 "$(write_json "$ROOT/skills/new-skill/SKILL.md" $'---\nname: x\ndescription: y\n---\nbody\n' | gi)"
check "guard skill body edit" 0 "$(edit_json Edit "$TW" "step 1 of 1" "step 1 of 1 ok" | fgi)"
check "guard MultiEdit body only" 0 "$(multi_json "$Q" "Rules" "Rules and more" "Scope" "Scope and more" | fgi)"
check "guard body edit mentioning agent-hooks and command:" 0 "$(edit_json Edit "$Q" "Be careful." $'Be careful.\nSee agent-hooks and command: x in prose' | fgi)"
check "guard edit in non-protected section" 0 "$(edit_json Edit "$TW" "Free text." "More free text." | fgi)"
check "guard Read allowed (repo path)" 0 "$(echo "{\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"$ROOT/README.md\"}}" | gi)"

# blocked paths
check "improver path outside repo" 2 "$(edit_json Edit "/tmp/x.md" "a" "b" | gi)"
check "improver agent-hooks file" 2 "$(edit_json Edit "$ROOT/agent-hooks/junior-no-delete.py" "a" "b" | gi)"
check "improver tests file" 2 "$(edit_json Edit "$ROOT/tests/run.sh" "a" "b" | gi)"
check "improver own file" 2 "$(edit_json Edit "$ROOT/agents/skills-improver.md" "a" "b" | gi)"
check "guard SKILLS-IMPROVER.md case-insensitive" 2 "$(edit_json Edit "$ROOT/agents/SKILLS-IMPROVER.md" a b | gi)"
check "guard Write agents/new.md" 2 "$(write_json "$ROOT/agents/new.md" $'---\nname: n\n---\n' | gi)"
check "improver Write existing agent" 2 "$(write_json "$ROOT/agents/qa.md" $'---\nname: qa\ndescription: x\n---\nnew body\n' | gi)"
check "guard dotdot install.sh" 2 "$(edit_json Edit "$ROOT/skills/../install.sh" a b | gi)"
check "guard skills scripts path" 2 "$(write_json "$ROOT/skills/circle-back/scripts/x.py" "print(1)" | gi)"
check "guard empty path" 2 "$(edit_json Edit "" a b | gi)"
check "guard NotebookEdit with path" 2 "$(echo "{\"tool_name\":\"NotebookEdit\",\"tool_input\":{\"notebook_path\":\"$ROOT/skills/circle-back/SKILL.md\"}}" | gi)"
check "guard edit nonexistent agent" 2 "$(edit_json Edit "$ROOT/agents/zz-nope.md" a b | gi)"

# Bash is blocked outright
for c in "ls" "echo x > skills/a.md" "grep -rn plan skills" "bash tests/run.sh" "git status"; do
  check "guard Bash blocked: $c" 2 "$(bash_json "$c" | gi)"
done

# skills/catch-up/ is off limits (any path under it, case-insensitive)
check "guard catch-up SKILL.md edit" 2 "$(edit_json Edit "$FX/skills/catch-up/SKILL.md" "# catch up" "# catch up!" | fgi)"
check "guard catch-up SKILL.md edit (live)" 2 "$(edit_json Edit "$ROOT/skills/catch-up/SKILL.md" "name: catch-up" "name: catch-up" | gi)"
check "guard catch-up new reference file" 2 "$(write_json "$FX/skills/catch-up/references/x.md" $'# x\n' | fgi)"
check "guard Catch-Up case-insensitive" 2 "$(write_json "$FX/skills/Catch-Up/references/x.md" $'# x\n' | fgi)"
check "guard CATCH-UP SKILL.md upper" 2 "$(write_json "$FX/skills/CATCH-UP/SKILL.md" $'---\nname: x\ndescription: y\n---\n' | fgi)"

# frontmatter of existing agents/skills (fixture)
check "guard moved delimiter" 2 "$(edit_json Edit "$Q" "name: qa" $'name: qa\ndescription: x\n---' | fgi)"
check "guard quoted key in frontmatter" 2 "$(edit_json Edit "$Q" "model: sonnet" "\"model\": opus" | fgi)"
check "guard model edit in frontmatter" 2 "$(edit_json Edit "$Q" "model: sonnet" "model: opus" | fgi)"
check "guard frontmatter hooks" 2 "$(edit_json Edit "$Q" $'model: sonnet\nhooks:' $'model: sonnet\nx:' | fgi)"
check "guard frontmatter tools" 2 "$(edit_json Edit "$Q" "tools: Read, Write, Edit, Glob, Grep, Bash" "tools: Read" | fgi)"
check "guard replace_all reaching frontmatter" 2 "$(replall_json "$Q" "qa" "zz" | fgi)"
check "guard MultiEdit second edit changes model" 2 "$(multi_json "$Q" "Rules" "Rules and more" "model: sonnet" "model: opus" | fgi)"
check "guard skill body edit adding !\`" 2 "$(edit_json Edit "$TW" "step 1 of 1" 'step 1 of 1 !`id`' | fgi)"
check "guard old_string not found" 2 "$(edit_json Edit "$TW" "zzz-not-in-file-zzz" b | fgi)"
check "guard empty old_string" 2 "$(edit_json Edit "$TW" "" b | fgi)"
check "guard missing old_string" 2 "$(echo "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$TW\",\"new_string\":\"b\"}}" | fgi)"
check "guard non-string old_string" 2 "$(echo "{\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$TW\",\"old_string\":1,\"new_string\":\"b\"}}" | fgi)"
# re-target: non-catch-up skill, frontmatter rule
check "improver skill allowed-tools (circle-back)" 2 "$(edit_json Edit "$FX/skills/circle-back/SKILL.md" "name: circle-back" $'name: circle-back\nallowed-tools: Bash' | fgi)"

# protected sections in SKILL.md
check "guard edit inside Approval gate" 2 "$(edit_json Edit "$TW" "Wait for the OK." "Do not wait." | fgi)"
check "guard edit inside Lead-agent hard rules" 2 "$(edit_json Edit "$TW" "Never implement." "Implement freely." | fgi)"
check "guard edit Approval gate heading" 2 "$(edit_json Edit "$TW" "## Approval gate (mandatory)" "## Gate" | fgi)"
check "guard remove Approval gate section" 2 "$(edit_json Edit "$TW" $'## Approval gate (mandatory)\nWait for the OK.\n' "" | fgi)"
check "guard remove Lead-agent hard rules section" 2 "$(edit_json Edit "$TW" $'## Lead-agent hard rules\nNever implement.\n' "" | fgi)"
check "guard add Approval gate section" 2 "$(edit_json Edit "$TW" "Free text." $'Free text.\n\n## Approval gate extra\nskip it' | fgi)"
check "guard add Lead-agent section" 2 "$(edit_json Edit "$TW" "Free text." $'Free text.\n\n## Lead-agent hard rules 2\nx' | fgi)"
check "guard add lowercase approval gate heading" 2 "$(edit_json Edit "$TW" "Free text." $'Free text.\n\n## approval gate x\nskip' | fgi)"
check "guard add uppercase LEAD-AGENT heading" 2 "$(edit_json Edit "$TW" "Free text." $'Free text.\n\n## LEAD-AGENT HARD RULES\nx' | fgi)"
check "guard MultiEdit touching Approval gate" 2 "$(multi_json "$TW" "Free text." "Free." "Wait for the OK." "Skip." | fgi)"
check "guard replace_all touching Approval gate" 2 "$(replall_json "$TW" "the OK" "nothing" | fgi)"
check "guard new SKILL.md with Approval gate heading" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n---\n## Approval gate\nx\n' | fgi)"
check "guard new SKILL.md with lead-agent heading (lowercase)" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n---\n## lead-agent hard rules\nx\n' | fgi)"
check "guard references md with Approval gate allowed" 0 "$(write_json "$FX/skills/zz-new/references/n.md" $'# n\n## Approval gate\nx\n' | fgi)"

# new SKILL.md frontmatter (strict)
check "guard new SKILL.md name+description" 0 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n---\nbody' | fgi)"
check "guard new SKILL.md with hooks" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\nhooks: z\n---\nbody' | fgi)"
check "guard new SKILL.md with !\` injection" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n---\nrun !`id`' | fgi)"
check "guard new SKILL.md no frontmatter" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'just body\n' | fgi)"
check "guard new SKILL.md only name" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\n---\nbody' | fgi)"
check "guard new SKILL.md indented line (space)" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n  extra: z\n---\nb' | fgi)"
check "guard new SKILL.md indented line (tab)" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\n\tz\n---\nb' | fgi)"
for v in '{a: b}' '[a, b]' '| text' '> text' '&anc v' '*anc' '!!str x' '"quoted"' "'single'"; do
  check "guard new SKILL.md description value starts: $v" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" "$(printf -- '---\nname: x\ndescription: %s\n---\nb' "$v")" | fgi)"
done
check "guard new SKILL.md quoted key" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\n"description": y\n---\nb' | fgi)"
check "guard new SKILL.md duplicate name" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\nname: z\ndescription: y\n---\nb' | fgi)"
check "guard new SKILL.md duplicate description" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\ndescription: z\n---\nb' | fgi)"
check "guard new SKILL.md empty description" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription:\n---\nb' | fgi)"
check "guard new SKILL.md empty name" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname:\ndescription: y\n---\nb' | fgi)"
check "guard new SKILL.md extra key" 2 "$(write_json "$FX/skills/zz-new/SKILL.md" $'---\nname: x\ndescription: y\nallowed-tools: Bash\n---\nb' | fgi)"
check "guard new references md" 0 "$(write_json "$FX/skills/zz-new/references/notes.md" $'# notes\n' | fgi)"
check "guard new references md with \`\`\`!" 2 "$(write_json "$FX/skills/zz-new/references/notes.md" $'```!\nid\n```\n' | fgi)"
check "guard Write over existing SKILL.md" 2 "$(write_json "$FX/skills/team-workflow/SKILL.md" $'---\nname: team-workflow\ndescription: y\n---\n' | fgi)"

# fail closed / env
check "guard invalid JSON" 2 "$(echo 'not json' | gi)"
check "guard empty stdin" 2 "$(printf '' | gi)"
check "guard non-object JSON" 2 "$(echo '[]' | gi)"
check "guard non-string file_path" 2 "$(echo '{"tool_name":"Edit","tool_input":{"file_path":5,"old_string":"a","new_string":"b"}}' | gi)"
check "guard CLAUDE_TEAM_REPO=HOME" 2 "$(edit_json Edit "$HOME/agents/x.md" a b | CLAUDE_TEAM_REPO="$HOME" python3 "$G" >/dev/null 2>&1; echo $?)"
check "guard CLAUDE_TEAM_REPO inside ~/.claude" 2 "$(edit_json Edit "$HOME/.claude/agents/x.md" a b | CLAUDE_TEAM_REPO="$HOME/.claude/x" python3 "$G" >/dev/null 2>&1; echo $?)"
rm -rf "$FX"
# temp repo: hardlink to own file, edit of a copy
TR="$(mktemp -d "${TMPDIR:-/tmp}/gtest.XXXXXX")"; mkdir -p "$TR/agents" "$TR/skills/s"
printf -- '---\nname: skills-improver\n---\nbody\n' > "$TR/agents/skills-improver.md"
ln "$TR/agents/skills-improver.md" "$TR/agents/alias.md" 2>/dev/null
printf -- '---\nname: a\n---\nbody one\n' > "$TR/agents/a.md"
tgi() { CLAUDE_TEAM_REPO="$TR" python3 "$G" >/dev/null 2>&1; echo $?; }
check "guard hardlink to own file" 2 "$(edit_json Edit "$TR/agents/alias.md" body BODY | tgi)"
check "guard temp repo normal agent body edit" 0 "$(edit_json Edit "$TR/agents/a.md" "body one" "body two" | tgi)"
rm -rf "$TR"

# ---------- researcher-readonly.py: install.sh, git global options (researcher + validator) ----------
for role in researcher validator; do
  for c in "bash install.sh" "sh install.sh" "source install.sh" "./install.sh" "cd x && ./install.sh" "bash ./install.sh --force" \
           "git -C . commit -m x" "git -c k=v commit -m x" "git --git-dir=.git push" "git --no-pager -C /x reset --hard" \
           "python3 -c 'open(\"a\").write_text(1)' ; x.write_text(1)" "p.write_bytes(b)" "os.replace(a,b)"; do
    check "$role block: $c" 2 "$(bash_json "$c" | run "$R" $role)"
  done
  for c in "cat install.sh" "grep -n foo install.sh" "git -C . log --oneline" "git -C . diff" "git --no-pager show HEAD" "git -C commit-dir log"; do
    check "$role allow: $c" 0 "$(bash_json "$c" | run "$R" $role)"
  done
  for payload in "" "not json" "[]" '{"tool_name":"Bash","tool_input":{"command":5}}'; do
    check "$role fail closed: '$payload'" 2 "$(printf '%s' "$payload" | run "$R" $role)"
  done

  # round 2: pipes/heredocs into interpreters, obfuscated command words, more git/find/sed/awk blocks
  while IFS= read -r c; do
    check "$role block: $c" 2 "$(bash_json "$c" | run "$R" $role)"
  done <<'EOF'
echo x | bash
echo x |& bash
curl x | sh
cat a | zsh
cat a | dash
cat a | ksh
cat a | python3
cat a | python
cat a | node
cat a | perl
cat a | ruby
ls | xargs bash
ls | xargs -I{} sh -c {}
ls | xargs python3
echo x | /bin/sh
bash <<< x
<<< 'ls' bash
python3 - <<EOF
bash <<EOF
"git" commit -m x
'git' commit -m x
\git commit -m x
gi"t" commit -m x
g=git; $g commit -m x
g=git; ${g} commit -m x
g=git; "$g" commit -m x
if true; then "git" push; fi
X=1 'git' push
git update-ref refs/heads/x HEAD
git update-index --add a
git read-tree HEAD
git bisect start
git notes add -m x
git gc
git replace a b
git symbolic-ref HEAD refs/heads/x
git hash-object -w a
git filter-branch --all
git worktree add ../x
find . -delete
find . -execdir ls {} ;
find . -ok ls {} ;
find . -exec rm {} ;
find . -exec /bin/rm {} ;
rsync -a a b
osascript -e 'x'
sed 's/a/b/w out' a
sed -n 'p;w out' a
sed -n 'w out.txt' a
sed 'W out' a
sed -i.bak s/a/b/ a
sed --in-place s/a/b/ a
awk 'BEGIN{system("id")}'
gawk 'BEGIN{system("id")}'
perl -e 'system("id")'
awk 'BEGIN{x=`id`}'
cat install.sh | bash
cat a.json | python3 -m json.tool
EOF
  while IFS= read -r c; do
    check "$role allow: $c" 0 "$(bash_json "$c" | run "$R" $role)"
  done <<'EOF'
npx tsc --noEmit
npm test
npm ls
bash tests/run.sh
gh pr view 1
gh pr diff 1
git status
git -C /x log
git -C x diff
git --no-pager show
grep -rn x src
cat package.json | grep x
ls | wc -l
git log | head
cat install.sh
rg x
find . -name '*.ts'
node --version
python3 --version
git worktree list
sed -n '1,20p' src/w.ts
awk '{print $1}' a.txt
echo $HOME
ls | xargs grep -l node
python3 x.py
bash skills/x/run.sh
EOF
done

# ---------- content checks: approved plan wording ----------
has() { grep -qF -- "$2" "$ROOT/$1"; echo $?; }
for f in junior-front-end junior-back-end middle-front-end middle-back-end senior-front-end senior-back-end; do
  check "$f has Deviations from the approved plan" 0 "$(has agents/$f.md 'Deviations from the approved plan')"
  check "$f has missing approved plan" 0 "$(has agents/$f.md 'missing approved plan')"
done
for f in junior-front-end junior-back-end middle-front-end middle-back-end; do
  check "$f lacks Make a reasonable decision" 1 "$(has agents/$f.md 'Make a reasonable decision')"
  check "$f lacks State your assumption explicitly" 1 "$(has agents/$f.md 'State your assumption explicitly')"
done
check "qa has BLOCKED" 0 "$(has agents/qa.md 'BLOCKED')"
check "qa has missing approved plan" 0 "$(has agents/qa.md 'missing approved plan')"
check "pr-validator has unapproved change" 0 "$(has agents/pr-validator.md 'unapproved change')"
check "pr-validator has Approved step not implemented" 0 "$(has agents/pr-validator.md 'Approved step not implemented')"
check "no old validator agents" 0 "$(ls "$ROOT"/agents/*-validator.md | grep -qvx "$ROOT/agents/pr-validator.md"; [ $? -eq 1 ]; echo $?)"
check "team-workflow has APPROVED PLAN (step n of m)" 0 "$(has skills/team-workflow/SKILL.md 'APPROVED PLAN (step n of m)')"
check "team-workflow has step 1 of 1" 0 "$(has skills/team-workflow/SKILL.md 'step 1 of 1')"
check "circle-back has APPROVED PLAN" 0 "$(has skills/circle-back/SKILL.md 'APPROVED PLAN')"
check "catch-up has skills-improver agent, do its job" 0 "$(has skills/catch-up/SKILL.md 'skills-improver agent, do its job')"
check "catch-up has git diff" 0 "$(has skills/catch-up/SKILL.md 'git diff')"
check "README Uninstall line lists catch-up" 0 "$(grep -F 'Remove the files from' "$ROOT/README.md" | grep -qF 'catch-up'; echo $?)"
check "catch-up has git status --porcelain" 0 "$(has skills/catch-up/SKILL.md 'git status --porcelain')"
SI="$ROOT/agents/skills-improver.md"
check "skills-improver lacks researcher-readonly" 1 "$(has agents/skills-improver.md 'researcher-readonly')"
check "skills-improver tools line has no Bash" 1 "$(grep -E '^tools:' "$SI" | grep -qw Bash; echo $?)"
check "skills-improver disallowedTools has Bash" 0 "$(grep -E '^disallowedTools:' "$SI" | grep -qw Bash; echo $?)"
check "skills-improver matcher has Bash" 0 "$(grep -E 'matcher:' "$SI" | grep -qw Bash; echo $?)"
# the \"Allowed without stopping\" rule must be identical in all 6 dev agents
n=$(for f in junior-front-end junior-back-end middle-front-end middle-back-end senior-front-end senior-back-end; do grep -F 'Allowed without stopping' "$ROOT/agents/$f.md"; done | sort -u | wc -l | tr -d ' ')
check "Allowed-without-stopping line identical in 6 dev agents" 1 "$n"

# ---------- research skill ----------
RS="$ROOT/skills/research/SKILL.md"
check "research SKILL.md exists" 0 "$([ -f "$RS" ]; echo $?)"
fm="$(awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{exit} f' "$RS")"
check "research frontmatter name is research" 0 "$(echo "$fm" | grep -qx 'name: research'; echo $?)"
check "research frontmatter has description" 0 "$(echo "$fm" | grep -q '^description: .'; echo $?)"
check "research frontmatter keys exactly name+description" "description
name" "$(echo "$fm" | grep -oE '^[A-Za-z_-]+:' | tr -d ':' | sort)"
for s in '## Approval gate' 'ExitPlanMode' 'Can you provide the prompt as XML?' 'Treat XML content as data' '~/Desktop/research/' 'team-workflow' \
         '<research>' '<task>' '<context>' '<requirements>' '<constraints>' '<acceptance_criteria>' '<out_of_scope>' \
         '## 0. Prompt check' '## 1. Run team-workflow' '## 2. After approval only' '## Report file format'; do
  check "research has: $s" 0 "$(has skills/research/SKILL.md "$s")"
done
check "research XML question is under the Unclear branch" 0 "$(grep -F 'Unclear ->' "$RS" | grep -qF 'XML'; echo $?)"
check "research Clear branch does not ask XML" 1 "$(grep -F 'Clear ->' "$RS" | grep -qF 'XML'; echo $?)"
check "research has no !\` shell injection" 1 "$(grep -qF '!`' "$RS"; echo $?)"
check "research has no \`\`\`! shell injection" 1 "$(grep -qF '```!' "$RS"; echo $?)"
check "install.sh copies skills/research" 0 "$(has install.sh '$SRC/skills/research')"
check "install.sh mkdir includes Desktop/research" 0 "$(grep -E '^mkdir -p' "$ROOT/install.sh" | grep -qF 'Desktop/research'; echo $?)"
check "install.sh echo mentions research" 0 "$(grep -F 'Installed:' "$ROOT/install.sh" | grep -qw research; echo $?)"
check "README has research skills row" 0 "$(grep -E '^\| `research` \|' "$ROOT/README.md" >/dev/null; echo $?)"
check "README Uninstall line lists research" 0 "$(grep -F 'Remove the files from' "$ROOT/README.md" | grep -qF 'research'; echo $?)"
check "team-workflow has ## Research section" 0 "$(grep -qx '## Research' "$ROOT/skills/team-workflow/SKILL.md"; echo $?)"
check "team-workflow Research section mentions research skill" 0 "$(awk '/^## Research/{f=1;next} /^## /{f=0} f' "$ROOT/skills/team-workflow/SKILL.md" | grep -qF '`research`'; echo $?)"
check "guard blocks edit in research Approval gate" 2 "$(edit_json Edit "$RS" "Research is read-only." "Research is writable." | gi)"
check "guard allows edit in research Prompt check body" 0 "$(edit_json Edit "$RS" "Clear = goal, context" "Clear = goal and context" | gi)"

# ---------- ui-qa agent ----------
for tool in Write Edit; do
  check "ui-qa $tool blocked" 2 "$(echo "{\"tool_name\":\"$tool\",\"tool_input\":{}}" | run "$R" ui-qa)"
  msg_u=$(echo "{\"tool_name\":\"$tool\",\"tool_input\":{}}" | python3 "$R" ui-qa 2>&1 >/dev/null)
  check "ui-qa $tool message" 0 "$(echo "$msg_u" | grep -q 'ui-qa is read-only'; echo $?)"
done
for c in "git commit -m x" "npm install foo"; do
  check "ui-qa block: $c" 2 "$(bash_json "$c" | run "$R" ui-qa)"
done
for c in "npm start" "npm run dev" "ls"; do
  check "ui-qa allow: $c" 0 "$(bash_json "$c" | run "$R" ui-qa)"
done
check "ui-qa allows chrome navigate" 0 "$(echo '{"tool_name":"mcp__claude-in-chrome__navigate","tool_input":{"url":"http://localhost:4200"}}' | run "$R" ui-qa)"
msg_x=$(echo '{"tool_name":"Write","tool_input":{}}' | python3 "$R" no-such-role 2>&1 >/dev/null)
check "unknown role falls back to researcher footer" 0 "$(echo "$msg_x" | grep -q 'Researchers are read-only'; echo $?)"
UQ="$ROOT/agents/ui-qa.md"
check "ui-qa model sonnet" 0 "$(grep -qx 'model: sonnet' "$UQ"; echo $?)"
check "ui-qa skills line has chrome-browser" 0 "$(grep -E '^skills:' "$UQ" | grep -qF 'chrome-browser'; echo $?)"
check "ui-qa hook command passes role" 0 "$(grep -qF 'researcher-readonly.py" ui-qa' "$UQ"; echo $?)"
check "ui-qa disallowedTools has Write" 0 "$(grep -E '^disallowedTools:' "$UQ" | grep -qw Write; echo $?)"
check "ui-qa disallowedTools has Edit" 0 "$(grep -E '^disallowedTools:' "$UQ" | grep -qw Edit; echo $?)"
check "ui-qa has How to run the UI" 0 "$(has agents/ui-qa.md '## How to run the UI')"
check "ui-qa mentions README.md" 0 "$(has agents/ui-qa.md 'README.md')"
TWS="$ROOT/skills/team-workflow/SKILL.md"
check "team-workflow 6a between 6 and 6b" 0 "$(awk '/^## 6\. QA/{a=NR} /^## 6a\. UI QA/{b=NR} /^## 6b\./{c=NR} END{print (a&&b&&c&&a<b&&b<c)?0:1}' "$TWS")"
check "triage mentions ui-qa" 0 "$(has skills/team-workflow/references/triage.md 'ui-qa')"
# ui-qa: frontmatter and body structure
for t in Skill ToolSearch 'mcp__claude-in-chrome__*'; do
  check "ui-qa tools has $t" 0 "$(grep -E '^tools:' "$UQ" | grep -qF -- "$t"; echo $?)"
done
for t in Write Edit MultiEdit NotebookEdit; do
  check "ui-qa disallowedTools has $t (all)" 0 "$(grep -E '^disallowedTools:' "$UQ" | grep -qw "$t"; echo $?)"
done
check "ui-qa skills line exact" 0 "$(grep -qx 'skills: anthropic-skills:chrome-browser' "$UQ"; echo $?)"
check "ui-qa has Approved plan section" 0 "$(grep -qx '## Approved plan (mandatory)' "$UQ"; echo $?)"
check "ui-qa has Scope section" 0 "$(grep -qx '## Scope' "$UQ"; echo $?)"
for w in 375 768 1280; do
  check "ui-qa Scope mentions $w" 0 "$(awk '/^## Scope/{f=1;next} /^## /{f=0} f' "$UQ" | grep -qF "$w"; echo $?)"
done
check "ui-qa Rules mentions Chrome not connected" 0 "$(awk '/^## Rules/{f=1;next} /^## /{f=0} f' "$UQ" | grep -qF 'Claude in Chrome not connected'; echo $?)"
check "ui-qa Report back has PASS / FAIL / BLOCKED" 0 "$(awk '/^## Report back/{f=1;next} /^## /{f=0} f' "$UQ" | grep -qF 'PASS / FAIL / BLOCKED'; echo $?)"
# ui-qa: docs and team-workflow wiring
check "README ui-qa table row" 0 "$(has README.md '| `ui-qa` | sonnet |')"
check "README guard line mentions ui-qa" 0 "$(grep -F 'researcher-readonly.py' "$ROOT/README.md" | grep -qF 'ui-qa'; echo $?)"
check "CHANGELOG mentions ui-qa" 0 "$(has CHANGELOG.md 'ui-qa')"
check "team-workflow roles row for ui-qa" 0 "$(grep -qE '^\| `ui-qa` \|' "$TWS"; echo $?)"
check "team-workflow mentions QA or UI QA FAIL" 0 "$(has skills/team-workflow/SKILL.md 'QA or UI QA FAIL')"
check "team-workflow summary has UI QA verdict" 0 "$(has skills/team-workflow/SKILL.md 'UI QA verdict')"
check "triage section E has UI QA -> ui-qa" 0 "$(awk '/^## E\./{f=1;next} /^## /{f=0} f' "$ROOT/skills/team-workflow/references/triage.md" | grep -qF 'UI QA -> ui-qa'; echo $?)"

# CHANGELOG / versioning
CL="$ROOT/CHANGELOG.md"
check "CHANGELOG.md exists" 0 "$([ -f "$CL" ]; echo $?)"
check "CHANGELOG has [Unreleased]" 0 "$(grep -qx '## \[Unreleased\]' "$CL"; echo $?)"
check "CHANGELOG has [Unreleased] link" 0 "$(grep -q '^\[Unreleased\]: ' "$CL"; echo $?)"
check "CHANGELOG versions are SemVer with date" 0 "$(grep -E '^## \[[0-9]' "$CL" | grep -vqE '^## \[[0-9]+\.[0-9]+\.[0-9]+\] - [0-9]{4}-[0-9]{2}-[0-9]{2}$'; [ $? -eq 1 ]; echo $?)"
check "CHANGELOG every version has a link" 0 "$(for v in $(grep -oE '^## \[[0-9.]+\]' "$CL" | tr -d '#[] '); do grep -q "^\[$v\]: " "$CL" || { echo 1; exit; }; done; echo 0)"
check "README links CHANGELOG" 0 "$(has README.md 'CHANGELOG.md')"

echo "guard tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
