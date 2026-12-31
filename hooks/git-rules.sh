#!/bin/bash
# PreToolUse hook: blocks a `git commit` whose message breaks the commit rules.
# Pattern-based, so it fails open: a message it can't read (-F file, editor,
# "$VAR") is let through.
exec python3 /dev/fd/3 3<<'PY'
import json
import re
import sys

MAX_SUBJECT = 50
QUOTED = r"""(?sx)
    (?:"\$\(\s*cat\s+)? <<-?\s*(?P<q>['"]?)(?P<tag>\w+)(?P=q)[^\n]*\n (?P<heredoc>.*?) \n?[ \t]*(?P=tag)\b (?:\s*\)")?
    | '(?P<single>[^']*)' | "(?P<double>(?:\\.|[^"\\])*)" | \\."""
COMMIT = r"""(?x)\s*(?:(?:if|then|else|do|!)\s+)* (?:\w+=\S*\s+)*
    git\s+(?:-[cC]\s+\S+\s+|-\S+\s+)*commit(?P<args>\s.*)"""
MESSAGE = r"\s(?:-[a-z]*m|--message|-F\s*-|--file[\s=]-)[\s=]*(\S+)"
CO_AUTHOR = r"(?im)(?:^|=)\s*co-authored-by\s*[:=]"

quotes = []


def stash(match):
    """Swap quoted text for a placeholder, so only real shell syntax is left."""
    quotes.append(next((text for text in match.group("heredoc", "single", "double") if text is not None), ""))
    return f"\0{len(quotes) - 1}\0"


def restore(text):
    return re.sub(r"\0(\d+)\0", lambda match: "\n" + quotes[int(match[1])].replace('\\"', '"'), text)


command = json.load(sys.stdin.buffer)["tool_input"]["command"].replace("\\\n", " ")
problems = []
for part in re.split(r"[;&|()\n]", re.sub(QUOTED, stash, command)):
    if not (commit := re.match(COMMIT, part)):
        continue
    message = re.search(MESSAGE, commit["args"])
    subject = restore(message[1]).strip().split("\n")[0].strip() if message else ""
    if len(subject) > MAX_SUBJECT and not re.search(r"`|\$[\w({]", subject):
        problems.append(f"Subject line is {len(subject)} chars; it must be {MAX_SUBJECT} or fewer.")
    if re.search(CO_AUTHOR, restore(commit["args"])):
        problems.append("Do NOT include Co-Authored-By lines.")
if problems:
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": "Commit blocked by git-rules.sh: " + " ".join(problems),
    }}))
PY
