#!/bin/bash
# Runs save, start, finish, sync and undo with both versions from the same set-up project and requires
# the same screen, GitHub calls, history and files.   usage: parity-everyday.sh <go binary> [pwsh]
GOBIN=$1; PW=${2:-pwsh}; HERE=$(cd "$(dirname "$0")" && pwd); PS=$HERE/../gitship/gitship.ps1
T=$(mktemp -d); export HOME=$T/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null NO_COLOR=1
mkdir -p $HOME/.config/gitship; echo '{"newProjectsPrivate":false}' > $HOME/.config/gitship/settings.json  # the old version suggests public
export GOCACHE=${GOCACHE:-$T/gocache} GOTOOLCHAIN=local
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
# times and version numbers differ by nature; so do the lines naming what runs the tool
norm() { sed -E 's/gitship [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{5}/gitship TIME/; s/[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}  //; s/(1\.3\.1|2\.0\.0-dev)/V/g; /^ *(PowerShell|System) /d; /PowerShell .*gitship/d; /^ +A  About gitship/d; /^ +G  Settings for all/d; /^ +G  Get one from GitHub/d; /^ +H  History, and bring/d; /^ +1[123]  (Who can see it|Short description|Check a plain git push)/d; /^Also look through every old save\? It can take a while\. \[y\/N\] *$/d; s/Also look through every old save\? It can take a while\. \[y\/N\] //g; /^ +[0-9]+  (\.NET|Java \(Maven\)|PHP|Rust|Docker)$/d; s/^ +[0-9]+  general \(anything/  5  general (anything/; /^ +gitship V/d; /^gitship +V/d; s/not valid JSON: .*/not valid JSON/; /Copied to the clipboard|Select the text above/d; /^FAILED: The version files disagree/d' "$1" 2>/dev/null; }
run() {  # name, preparation, typed input, command and arguments
  local name=$1 prep=$2 typed=$3; shift 3
  local v rc
  for v in ps go; do
    unset GS_FAKE_CHECKS; rm -rf $HOME/.config/gitship; rm -rf $T/w; mkdir -p $T/w/proj $T/w/gh; cd $T/w/proj
    printf 'module x\n' > go.mod; printf 'package main\n\nconst version = "1.0.0"\n\nfunc main() {}\n' > main.go
    ps_ setup -Yes; $prep >/dev/null 2>&1
    local cmd=("$PW" -NoProfile -File $PS); [ $v = go ] && cmd=($GOBIN)
    printf "$typed" | env_ "${cmd[@]}" "$@" > $T/out 2>/dev/null; rc=$?
    { norm $T/out; echo "exit $rc"; echo "branch $(git branch --show-current)"
      git status --porcelain; git log --all --topo-order --format='%an %s'; git stash list | wc -l; git tag; git -C ../gh/remote.git tag; cat CHANGELOG.md main.go after.txt .gitship.json $HOME/.config/gitship/projects.json 2>/dev/null; git -C ../gh/remote.git log --all --format=%s; grep '^gh pr' ../gh/gh.log; echo '-- log'; norm $HOME/.config/gitship/gitship.log; } > $T/day.$v 2>/dev/null
    cd $T
  done
  case "$name" in *disagree*) sort -o $T/day.ps $T/day.ps; sort -o $T/day.go $T/day.go;; esac  # PowerShell lists them in no fixed order
  if cmp -s $T/day.ps $T/day.go; then pass=$((pass+1)); echo "SAME $name | $(grep -E '^ERROR|^Done|^Started|  ok  |reversed|undone|put aside|are back|Nothing|no unsaved|already exists' $T/day.ps | head -1 | cut -c1-60)"
  else fail=$((fail+1)); echo "DIFF $name"; diff $T/day.ps $T/day.go | head -8; note "$name $(diff $T/day.ps $T/day.go)"; fi
}
if [ -z "${ONLY:-}" ] || [ "${ONLY:-}" = menu ]; then
# the menu: the same keys pressed in both versions
other_() { mkdir ../other; }
inner() { mkdir sub; }
seen() { mkdir ../other; ps_ menu -Path ../other; }
unset_() { rm -rf .git .gitship.json; }
m() { local n=$1 p=$2 t=$3; shift 3; run "menu: $n" $p "$t" menu "$@"; }
m "quit at the question" clean '0\n'
m "input ends at the question" clean ''
m "this folder, look, quit" clean '1\n0\n'
m "more choices and the words" clean '1\nm\n11\n\nm\n0\n'
m "status" clean '1\n7\n\n0\n'
m "save" edit '1\n2\nmenu change\n1\n\n0\n'
m "a number not on the menu" clean '1\n99\n\n0\n'
m "a problem is shown and the menu goes on" clean '1\n4\n\n0\n'
m "switch to another folder" other_ '1\np\n2\n../other\n0\n'
m "a brand-new folder" clean '3\n../brand\n0\n'
m "a file instead of a folder" clean '2\nmain.go\n0\n'
m "a missing folder, no" clean '2\n../nope\nn\n0\n'
m "a folder inside the project" inner '2\nsub\ny\n0\n'
m "a project used before is offered" seen '1\n0\n'
m "before setup, with -Path" unset_ '0\n' -Path .
m "a practice release" clean '1\n5\ny\n2\n\n0\n'
m "report" clean '1\nr\n\n0\n'
m "settings" clean '1\ns\n0\n\n0\n'
run "learn on its own" clean '' learn
fi
[ "${ONLY:-}" = menu ] && { rm -rf $T; echo "RESULT: $pass passed, $fail failed"; [ $fail = 0 ]; exit; }
if [ "${ONLY:-}" != release ] && [ "${ONLY:-}" != settings ]; then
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
fi
[ "${ONLY:-}" = everyday ] && { rm -rf $T; echo "RESULT: $pass passed, $fail failed"; [ $fail = 0 ]; exit; }
if [ "${ONLY:-}" != settings ]; then
# more things a project can be doing before a release
bare() { rm -rf .git .gitship.json; }
broken() { echo nope > .gitship.json; }
keep() { git add -A; git commit -qm "$1"; git push -q; }
setting() { python3 -c 'import json,sys; c=json.load(open(".gitship.json")); c[sys.argv[1]]=json.loads(sys.argv[2]); json.dump(c,open(".gitship.json","w"))' "$1" "$2"; keep config; }
released() { ps_ release minor -Yes; echo "// later" >> main.go; keep 'fix: later'; }
section() { printf '# Changelog\n\n## 1.0.0\n- first\n' > CHANGELOG.md; keep notes; }
badcheck() { setting checks '["go-fmt","exit 3"]'; }
after() { setting afterRelease '"echo {tag} {version} > after.txt"'; }
other() { printf '2.0.0\n' > VERSION; setting versionFiles '[{"path":"main.go","pattern":"version = \"(\\d+\\.\\d+\\.\\d+)\""},{"path":"VERSION","pattern":"(\\d+\\.\\d+\\.\\d+)"}]'; }
behind() { git clone -q ../gh/remote.git ../other && (cd ../other && echo far > far.txt && git add -A && git -c user.name=o -c user.email=o@example.invalid commit -qm theirs && git push -q); }
taken() { git tag v1.1.0; }
touched() { echo "// x" >> main.go; }
run "release minor" clean '' release minor -Yes
run "release patch after a version" released '' release patch -Yes
run "release major" clean '' release major -Yes
run "release the current version" section '' release current -Yes
run "release current without notes" clean '' release current -Yes
run "release practice run" clean '' release minor -DryRun
run "release asks the kind" clean '2\ny\n' release
run "release answered no" clean 'n\n' release minor
run "release with no kind and -Yes" clean '' release -Yes
run "release from a side branch" branch '' release minor -Yes
run "release with unsaved work" touched '' release minor -Yes
run "release when GitHub is ahead" behind '' release minor -Yes
run "release when the tag exists" taken '' release minor -Yes
run "release stops at a failing check" badcheck '' release minor -Yes
run "release runs the command after" after '' release minor -Yes
run "release when version files disagree" other '' release minor -Yes
run "check passes" clean '' check
run "check fails" badcheck '' check
run "doctor" clean '' doctor
run "doctor before setup" bare '' doctor
run "report after some work" worked '' report
run "report with a broken settings file" broken '' report
fi
# the settings screen: what is typed, then the screen, the log and the file must match
bare_() { rm -rf .git .gitship.json; }
extra() { python3 -c 'import json; c=json.load(open(".gitship.json")); c["mine"]=1; json.dump(c,open(".gitship.json","w"))'; }
built() { ps_ settings_none; printf '7\nmake dist\ny\n8\na\ndist/t.zip\n\ny\n0\n' | env_ "$PW" -NoProfile -File $PS settings >/dev/null 2>&1; }
set_() { local n=$1 p=$2 t=$3; run "settings: $n" $p "$t" settings; }
set_ "look and leave" clean '0\n'
set_ "input ends" clean ''
set_ "a number not on the list" clean '42\n0\n'
set_ "change the main branch" clean '2\ntrunk\ny\n0\n'
set_ "a branch name git refuses" clean '2\na b\n0\n'
set_ "answer no" clean '4\nn\n0\n'
set_ "changelog off and on" clean '4\ny\n4\ny\n0\n'
set_ "tag start, then none" clean '3\nrel-\ny\n3\nnone\ny\n0\n'
set_ "a tag start with a space" clean '3\nhas space\n0\n'
set_ "project type" clean '1\n2\ny\n0\n'
set_ "add a check with quotes and backslash" clean '5\na\necho "a\\b"\n\ny\n0\n'
set_ "remove a check" clean '5\n1\n\ny\n0\n'
set_ "a required GitHub check" clean '6\na\nLint\n\ny\n0\n'
set_ "a tab is refused" clean '9\na\tb\n0\n'
set_ "skip list, no" clean '10\na\n*.sample\nn\n\n0\n'
set_ "skip list, yes" clean '10\na\n*.sample\ny\n\ny\n0\n'
set_ "files need a build first" clean '8\n0\n'
set_ "a build and its files" clean '7\nmake dist\ny\n8\na\ndist/t.zip\n\ny\n0\n'
set_ "remove the build" built '7\nnone\ny\n0\n'
set_ "after publishing, set and remove" clean '9\necho hi\ny\n9\nnone\ny\n0\n'
set_ "unknown entries are not rewritten" extra '0\n'
set_ "not set up" bare_ '0\n'
cd /; rm -rf $T; echo "RESULT: $pass passed, $fail failed"; [ $fail = 0 ]
