#!/bin/bash
# PreToolUse hook: blocks a `git commit` whose message breaks the commit rules.
# Pattern-based, so it fails open: a message it can't read (-F file, editor,
# "$VAR") is let through.
exec python3 /dev/fd/3 3<<'PY'
import json
import re
import sys

MAX_SUBJECT = 50
# Heredocs that write files, not messages: their text is not a command.
OTHER_HEREDOC = r"(?s)(?<!\$\(cat )(?<!-F - )<<-?\s*(['\"]?)(\w+)\1.*?\n\s*\2\b"
COMMIT = r"(?m)(?:^|[;&|(])\s*(?:\w+=\S*\s+)*git\s+(?:-[cC]\s+\S+\s+)*commit\b"
SUBJECT = r"""(?x)\s(?:-[a-z]*m|--message|-F\ -)[\s=]*
    (?:(?:"\$\(cat\ )?<<-?\s*['"]?\w+['"]?\n\s*([^\n]*)|'\s*([^'\n]*)|"\s*([^"\n]*)|(\S+))"""
CO_AUTHOR = r"(?im)(?:^|['\"=])\s*co-authored-by\s*[:=]"

command = json.load(sys.stdin.buffer)["tool_input"]["command"]
problems = []
for commit in re.split(COMMIT, re.sub(OTHER_HEREDOC, "", command))[1:]:
    match = re.search(SUBJECT, commit)
    subject = next(filter(None, match.groups()), "").strip() if match else ""
    if len(subject) > MAX_SUBJECT and not re.search(r"`|\$[\w({]", subject):
        problems.append(f"Subject line is {len(subject)} chars; it must be {MAX_SUBJECT} or fewer.")
    if re.search(CO_AUTHOR, commit):
        problems.append("Do NOT include Co-Authored-By lines.")
if problems:
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": "Commit blocked by git-rules.sh: " + " ".join(problems),
    }}))
PY
