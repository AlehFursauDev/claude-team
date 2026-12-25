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

echo "guard tests: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
