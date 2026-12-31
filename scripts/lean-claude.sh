#!/usr/bin/env bash
# Starts Claude Code with a short system prompt and bash as its only tool, so
# each call carries far less context. The idea comes from microsoft/FreeHand.
#
# Uses the claude.ai login: API key and cloud provider variables are cleared so
# a run is not billed to them. CLAUDE.md files, hooks and permission prompts
# still apply; skills and MCP servers are off.
#
# Usage: lean-claude.sh [any claude arguments]
#   lean-claude.sh                                         # interactive
#   lean-claude.sh -p "fix the test" --allowedTools Bash   # headless, bash runs unasked
set -euo pipefail

prompt='You are a coding agent. You have one tool, bash: use it to read, search, edit and run code.

How you approach the task is yours to decide. Complete it accurately and with as little overhead as you can. Read only what you need, keep command output short, and check that your work runs before you finish.

When the task is done, reply without calling a tool: say what changed, where, and how you checked it.'

# --tools takes a list, so a single-value flag must sit between it and "$@".
exec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDE_CODE_USE_BEDROCK \
  -u CLAUDE_CODE_USE_VERTEX -u CLAUDE_CODE_USE_FOUNDRY \
  claude --tools Bash --strict-mcp-config --disable-slash-commands \
  --system-prompt "$prompt" --model opus "$@"
