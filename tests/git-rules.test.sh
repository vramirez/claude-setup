#!/bin/bash
# Feeds commands to the git rules hook and checks which ones it blocks.
# Run: bash tests/git-rules.test.sh
hook="$(dirname "$0")/../hooks/git-rules.sh"
fails=0
ok50=$(printf 'x%.0s' {1..50})
long=${ok50}x

check() { # check <allow|block> <command>
  local out got=allow
  out=$(jq -n --arg c "$2" '{tool_input: {command: $c}}' | bash "$hook" 2>&1) || got=error
  if [ "$got" = allow ] && [ -n "$out" ]; then
    got=$(jq -r 'if .hookSpecificOutput.permissionDecision == "deny" then "block" else "error" end' <<<"$out" 2>/dev/null) || got=error
  fi
  [ "$got" = "$1" ] && return
  echo "FAIL: expected $1, got $got: $2"
  fails=$((fails + 1))
}

heredoc() { printf "git commit -m \"\$(cat <<'EOF'\n%s\n\nIt's a \"quoted\" body; really\n%s\nEOF\n)\"" "$1" "$2"; }
trailer='Co-Authored-By: A <a@example.com>'

check allow "git status"
check allow "git commit"
check allow "git commit -m '$ok50'"
check allow "git commit -m '${ok50%??}éé'"
check allow "git commit -m short -m '$long'"
check allow "git commit -m 'Drop Co-Authored-By lines'"
check allow "git commit -F message.txt"
check allow "git commit -m \"\$SUBJECT_FROM_A_VERY_LONG_VARIABLE_NAME_THAT_IS_OVER_FIFTY\""
check allow "echo git commit -m '$long'"
check allow "git log --grep commit -m '$long'"
check allow "git commit -m 'unclosed"
check allow "$(heredoc short '')"
check allow "cat > notes.sh <<'EOF'
git commit -m '$long'
EOF"
check allow "git commit -m wip && git tag -a v1 -m '$long'"
check allow "git commit --no-edit && git tag -a v1 -m '$long'"
check allow "git commit -F msg.txt; git tag -a v1 -m '$long'"
check allow "git commit -m short && gh pr create --body 'x
$trailer'"
check allow "git commit-tree abc -m '$long'"
check allow "$(heredoc short "git commit -m '$long'")"
check allow "git log | grep 'x; git commit -m \"$long\"'"

check block "git commit -m '$long'"
check block "git --no-pager commit -m '$long'"
check block "git -C '/tmp/my dir' commit -m '$long'"
check block "git -c user.name='A B' commit -m '$long'"
check block "if true; then git commit -m '$long'; fi"
check block "git commit -m \"Say \\\"hi\\\" $long\""
check block "git commit -m \"It's $long\""
check block "git commit \\
  -m '$long'"
check block "git commit -m 'a; b' -m 'body
$trailer'"
check block "git commit -m short && git commit -m '$long'"
check block "git commit -m'$long'"
check block "git commit -am '$long'"
check block "git commit --amend --message='$long'"
check block "git commit --message '$long'"
check block "cd x && git add . && git commit -m '$long' && git push"
check block "git add .
git commit -m '$long'"
check block "git -C /tmp/x -c user.name=me commit -m '$long'"
check block "GIT_EDITOR=true git commit -m '$long'"
check block "$(heredoc "$long" '')"
check block "$(heredoc short "$trailer")"
check block "$(heredoc short "$trailer") && git push"
check block "git commit -m short -m '$trailer'"
check block "git commit -m short --trailer '$trailer'"
check block "git commit -m short --trailer='$trailer'"
for file_arg in "-F -" "-F-" "--file=-" "--file -"; do
  check block "git commit $file_arg <<'EOF'
$long
EOF"
done

[ "$fails" -eq 0 ] && echo PASS || exit 1
