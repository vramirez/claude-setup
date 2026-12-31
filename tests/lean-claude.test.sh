#!/usr/bin/env bash
# Runs lean-claude.sh against a fake `claude`, so it costs nothing.
set -euo pipefail

script=$(cd "$(dirname "$0")/.." && pwd)/scripts/lean-claude.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '#!/usr/bin/env bash\nenv | grep -E "^(ANTHROPIC_|CLAUDE_CODE_USE_)" || true\nprintf "arg:%%s\\n" "$@"\n' > "$tmp/claude"
chmod +x "$tmp/claude"

out=$(PATH="$tmp:$PATH" ANTHROPIC_API_KEY=x ANTHROPIC_AUTH_TOKEN=x CLAUDE_CODE_USE_BEDROCK=1 \
  CLAUDE_CODE_USE_VERTEX=1 CLAUDE_CODE_USE_FOUNDRY=1 "$script" "two words" --model sonnet)

fail() { echo "FAIL: $1"; echo "$out"; exit 1; }
if grep -qE '^(ANTHROPIC_|CLAUDE_CODE_USE_)' <<< "$out"; then fail "a billing variable reached claude"; fi
grep -A1 -x 'arg:--tools' <<< "$out" | grep -qx 'arg:Bash' || fail "bash is not the only tool"
[ "$(tail -n 3 <<< "$out")" = $'arg:two words\narg:--model\narg:sonnet' ] || fail "arguments not passed last and intact"
echo "PASS"
