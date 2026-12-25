#!/usr/bin/env python3
"""PreToolUse guard separating developer and QA responsibilities.

Usage: test-file-guard.py dev|qa   (hook JSON on stdin)
  dev - developers may NOT create or edit test files (QA owns tests).
  qa  - QA may ONLY create or edit test files and test tooling config.
Blocks with exit 2 and a reason on stderr (shown to the agent).
"""
import json
import re
import sys

TEST_FILE = re.compile(
    r"(\.(spec|test|e2e-spec|e2e|cy|pw)\.[cm]?[jt]sx?$)"          # *.spec.ts, *.test.js, *.e2e-spec.ts, *.cy.ts
    r"|(^|/)(test|tests|__tests__|__mocks__|e2e|cypress|playwright|"
    r"test-utils|testing|fixtures|__fixtures__|__snapshots__)/"    # test directories
    r"|(^|/)(jest|vitest|playwright|cypress)\.config\.[cm]?[jt]s$"
    r"|(^|/)karma\.conf\.[cm]?js$"
    r"|(^|/)(test_[^/]*|[^/]*_test)\.py$|(^|/)conftest\.py$"         # pytest
    r"|(^|/)[^/]*Tests?\.(java|kt|cs)$"                            # JUnit / xUnit
    r"|(^|/)[^/]*_test\.go$"
)


def is_test_path(path):
    return bool(TEST_FILE.search(path.replace("\\", "/")))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "dev"
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    if data.get("tool_name") not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        return
    inp = data.get("tool_input", {}) or {}
    path = inp.get("file_path") or inp.get("notebook_path") or ""
    if not path:
        return

    if mode == "dev" and is_test_path(path):
        sys.stderr.write(
            "BLOCKED: " + path + " is a test file. Developers do not write or edit tests - "
            "the qa agent does. Leave tests untouched and list in your report what QA should test "
            "(and any existing tests your change breaks).\n")
        sys.exit(2)
    if mode == "qa" and not is_test_path(path):
        sys.stderr.write(
            "BLOCKED: " + path + " is not a test file. QA does not change application code. "
            "Report the bug (steps, expected vs actual, suspected location) so a developer fixes it.\n")
        sys.exit(2)


if __name__ == "__main__":
    main()
