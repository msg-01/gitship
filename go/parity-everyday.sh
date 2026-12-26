#!/bin/bash
# Runs save, start, finish, sync and undo with both versions from the same set-up project and requires
# the same screen, GitHub calls, history and files.   usage: parity-everyday.sh <go binary> [pwsh]
GOBIN=$1; PW=${2:-pwsh}; HERE=$(cd "$(dirname "$0")" && pwd); PS=$HERE/../gitship/gitship.ps1
T=$(mktemp -d); export HOME=$T/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null NO_COLOR=1
export GIT_AUTHOR_DATE='2025-01-01T12:00:00Z' GIT_COMMITTER_DATE='2025-01-01T12:00:00Z'
mkdir -p $HOME $T/fake; cp $HERE/../gitship/tests/bin/gh $T/fake/gh; chmod +x $T/fake/gh
pass=0; fail=0
note() { [ -z "${GITHUB_ACTIONS:-}" ] || { local m; m=$(printf '%s' "$1" | head -12 | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}'); echo "::error::$m"; }; }
env_() { GS_TEST_DIR=$T/w/gh PATH=$T/fake:$PATH "$@"; }
# things a project can be doing when the command is typed
ps_() { env_ "$PW" -NoProfile -File $PS "$@" >/dev/null 2>&1 </dev/null; }
clean() { :; }
edit() { echo more >> main.go; echo new > notes.txt; }
branch() { ps_ start 'login page' -Yes; }
worked() { branch; edit; ps_ save 'feat: login page' -Yes; }
dirty() { worked; echo again >> main.go; }
failing() { worked; touch ../gh/checks.fail; export GS_FAKE_CHECKS=fail; }
leak() { printf 'k = "AIza%035d"\n' 7 > key.txt; }
ahead() { git clone -q ../gh/remote.git ../other && (cd ../other && echo far > far.txt && git add -A && git -c user.name=o -c user.email=o@example.invalid commit -qm theirs && git push -q); }
aside() { edit; ps_ undo aside; }
unsent() { edit; git add -A; git commit -qm 'local only'; }
sent() { edit; ps_ save 'fix: sent' -Yes; }
tagged() { sent; git tag v1.0.0; }
run() {  # name, preparation, typed input, command and arguments
  local name=$1 prep=$2 typed=$3; shift 3
  local v rc
  for v in ps go; do
    unset GS_FAKE_CHECKS; rm -rf $T/w; mkdir -p $T/w/proj $T/w/gh; cd $T/w/proj
    printf 'module x\n' > go.mod; printf 'package main\nconst version = "1.0.0"\nfunc main() {}\n' > main.go
    ps_ setup -Yes; $prep >/dev/null 2>&1
    local cmd=("$PW" -NoProfile -File $PS); [ $v = go ] && cmd=($GOBIN)
    printf "$typed" | env_ "${cmd[@]}" "$@" > $T/out 2>/dev/null; rc=$?
    { sed -E 's/gitship [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{5}/gitship TIME/' $T/out; echo "exit $rc"; echo "branch $(git branch --show-current)"
      git status --porcelain; git log --all --topo-order --format='%an %s'; git stash list | wc -l; git -C ../gh/remote.git log --all --format=%s; grep '^gh pr' ../gh/gh.log; } > $T/day.$v
    cd $T
  done
  if cmp -s $T/day.ps $T/day.go; then pass=$((pass+1)); echo "SAME $name | $(grep -E '^ERROR|^Done|^Started|  ok  |reversed|undone|put aside|are back|Nothing|no unsaved|already exists' $T/day.ps | head -1 | cut -c1-60)"
  else fail=$((fail+1)); echo "DIFF $name"; diff $T/day.ps $T/day.go | head -8; note "$name $(diff $T/day.ps $T/day.go)"; fi
}
run "save with a message" edit '' save 'fix: a thing' -Yes
run "save asks what kind" edit 'did a thing\n2\n' save
run "save without words is refused" edit '' save -Yes
run "save with nothing new" clean '' save -Yes
run "save refuses a key" leak '' save 'x' -Yes
run "start a change" clean '' start 'Login Page: fix!' -Yes
run "start while on a change" branch '' start other -Yes
run "finish" worked '' finish -Yes
run "finish with unsaved changes" dirty '' finish -Yes
run "finish when checks fail" failing '' finish -Yes
run "finish on the main copy" clean '' finish -Yes
run "sync brings newer saves" ahead '' sync
run "sync with unsaved changes" edit '' sync
run "undo aside" edit '' undo aside
run "undo back" aside '' undo back
run "undo last, not sent" unsent 'y\n' undo last
run "undo last, on GitHub" sent '' undo last -Yes
run "undo refuses a published version" tagged '' undo last -Yes
run "undo asks, nothing chosen" edit '\n' undo
cd /; rm -rf $T; echo "RESULT: $pass passed, $fail failed"; [ $fail = 0 ]
