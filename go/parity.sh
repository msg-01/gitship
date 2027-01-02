#!/bin/bash
# Runs the Go and PowerShell versions on the same sample projects and requires identical screens.
#   usage: parity.sh <go binary> [pwsh]
GOBIN=$1; PW=${2:-pwsh}; HERE=$(cd "$(dirname "$0")" && pwd); PS=$HERE/../gitship/gitship.ps1
T=$(mktemp -d); export HOME=$T/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null NO_COLOR=1
mkdir -p $HOME/.config/gitship; echo '{"newProjectsPrivate":false}' > $HOME/.config/gitship/settings.json  # the old version suggests public
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_AUTHOR_DATE='2025-01-01T12:00:00Z' GIT_COMMITTER_DATE='2025-01-01T12:00:00Z'
mkdir -p $HOME $T/bin; printf '#!/bin/sh\necho "gh $* (in $(basename "$PWD"))"\n' > $T/bin/gh; chmod +x $T/bin/gh; export PATH=$T/bin:$PATH
pass=0; fail=0
# on GitHub, also put each difference where it can be read without opening the log
note() { [ -z "${GITHUB_ACTIONS:-}" ] || { local m; m=$(printf '%s' "$1" | head -12 | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}'); echo "::error::$m"; }; }
same() {  # name, folder to run in, arguments
  local name=$1 dir=$2; shift 2
  local a ra b rb
  a=$(cd $dir && "$PW" -NoProfile -File $PS "$@" 2>/dev/null </dev/null); ra=$?
  b=$(cd $dir && $GOBIN "$@" 2>/dev/null </dev/null); rb=$?
  b=$(printf '%s\n' "$b" | grep -vE '^  gitship (about|clone|history) ')  # new since 2.0.0
  b=$(printf '%s\n' "$b" | sed 's|   -Public public repository||')
  b=$(printf '%s\n' "$b" | sed 's|^  More:  https://github.com/msg-01/gitship$|  More:  README.md next to this script|')
  a=${a//1.3.1/V}; b=${b//2.0.0-dev/V}
  if [ "$a" = "$b" ] && [ $ra = $rb ]; then pass=$((pass+1)); echo "SAME $name"; else fail=$((fail+1)); echo "DIFF $name (exit $ra/$rb)"; diff <(echo "$a") <(echo "$b") | head -8; note "$name (exit $ra/$rb)
$(diff <(echo "$a") <(echo "$b"))"; fi
}
repo() { git init -q -b main $T/$1 && cd $T/$1; }
save() { echo "$RANDOM" >> ${1:-file.txt} && git add -A && git commit -qm "${2:-save}"; }
mkdir $T/plain; same "plain folder" $T/plain status
repo empty; same "repository with no saves" $T/empty status
repo local; save; save a.txt second; echo x >> file.txt; mkdir sub; touch sub/one sub/two; same "saves, no GitHub, changed files" $T/local status
mkdir -p $T/local/sub; same "from a subfolder" $T/local/sub status
git init -q --bare $T/r.git; repo up; save; git tag v1.0.0; git remote add origin $T/r.git; git push -qu origin main; same "on GitHub, all sent" $T/up status
printf '\357\273\277{ "type": "node", "branch": "main" }\n' > .gitship.json; save; save; same "unsent saves, config with byte order mark" $T/up status
git switch -qc fix/thing; save; same "separate copy not sent yet" $T/up status
for i in 1 2 3; do git tag v1.0.$i; done; same "only three versions listed" $T/up status
printf '{ "branch": "trunk" }' > .gitship.json; same "other main branch, no type" $T/up status
same "help" $T/plain help
ln -s $T/local $T/link; same "through a linked folder (macOS temporary folders are links)" $T/link status
echo "--- run from another folder with -Path"
(cd $T/plain && "$PW" -NoProfile -File $PS status -Path $T/up 2>&1 </dev/null | grep '^gh ' | head -1 | sed 's/^/PowerShell: /'); (cd $T/plain && $GOBIN status -Path $T/up | grep '^gh ' | head -1 | sed 's/^/Go:         /')
printf 'not json' > $T/up/.gitship.json; (cd $T/up && $GOBIN status >/dev/null 2>&1) && { fail=$((fail+1)); echo "DIFF broken config accepted"; } || { pass=$((pass+1)); echo "SAME broken config is refused"; }
echo "--- init: the screen and every file must match"
made() {  # name, function that fills the folder, typed input, arguments
  local name=$1 setup=$2 typed=$3; shift 3
  local a ra b rb v
  for v in ps go; do rm -rf $T/$v; mkdir -p $T/$v/proj; (cd $T/$v/proj && $setup); done
  a=$(cd $T/ps/proj && printf "$typed" | "$PW" -NoProfile -File $PS init "$@" 2>/dev/null); ra=$?
  b=$(cd $T/go/proj && printf "$typed" | $GOBIN init "$@" 2>/dev/null); rb=$?
  if [ "$a" = "$b" ] && [ $ra = $rb ] && diff -r $T/ps/proj $T/go/proj >/dev/null; then pass=$((pass+1)); echo "SAME init: $name"
  else fail=$((fail+1)); echo "DIFF init: $name (exit $ra/$rb)"; diff <(echo "$a") <(echo "$b") | head -8; diff -r $T/ps/proj $T/go/proj | head -8; note "init: $name $ra/$rb $(diff <(echo "$a") <(echo "$b"); diff -r $T/ps/proj $T/go/proj)"; fi
}
empty() { :; }
gomod() { echo 'module x' > go.mod; mkdir -p cmd vendor; echo 'const version = "1.2.3"' > cmd/v.go; echo 'const version = "9.9.9"' > a_test.go; echo 'var version = "4.5.6"' > z.go; echo 'const version = "7.7.7"' > vendor/v.go; }
node() { echo '{"version":"0.1.0","scripts":{"lint":"x","test":"jest","build":"y"}}' > package.json; echo '{}' > package-lock.json; }
nodeplain() { printf '\357\273\277{"scripts":{"test":"echo \\"Error: no test specified\\""}}' > package.json; }
python_() { printf '[project]\nversion = "2.0.1"\n' > pyproject.toml; mkdir tests; touch tests/test_a.py; }
script() { echo "const VERSION = '3.1.4';" > Code.gs; touch .clasp.json; }
plainversion() { echo '5.6.7' > VERSION; }
lived() { printf '*.pem\r\nbuild/\r\n\r\n' > .gitignore; echo hi > Readme.txt; mkdir -p .github/workflows; echo x > .github/workflows/release-mine.yml; }
configured() { printf '{"type":"node","branch":"trunk","tagPrefix":"rel-","changelog":false,"checks":"npm test"}' > .gitship.json; }
badconfig() { printf '{"versionFiles":[{"path":"a","pattern":"no-group"}]}' > .gitship.json; }
broken() { echo 'module x' > go.mod; printf '# go\n*.test\n/\nproj\n' > .gitignore; }
for s in broken empty gomod node nodeplain python_ script plainversion lived configured badconfig; do made $s $s '' -Yes; done
made "typed yes" node 'y\n'
made "typed no writes nothing" node 'n\n'
made "no input at all" node ''
made "run twice over its own files" configured '' -Yes
echo "--- setup: screen, GitHub calls, history and files must match"
mkdir -p $T/fake; cp $HERE/../gitship/tests/bin/gh $T/fake/gh; chmod +x $T/fake/gh
up() {  # name, function that fills the folder, typed input, arguments
  local name=$1 prep=$2 typed=$3; shift 3
  local v rc
  for v in ps go; do
    rm -rf $T/w; mkdir -p $T/w/proj $T/w/gh; (cd $T/w/proj && $prep >/dev/null 2>&1)
    local run=("$PW" -NoProfile -File $PS); [ $v = go ] && run=($GOBIN)
    (cd $T/w/proj && printf "$typed" | env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL GS_TEST_DIR=$T/w/gh PATH=$T/fake:$PATH "${run[@]}" setup "$@" >$T/out 2>/dev/null); rc=$?
    { cat $T/out; echo "exit $rc"
      [ -f $T/w/gh/gh.log ] && python3 -c 'import sys,json
for l in open(sys.argv[1]): print("  stdin:", json.dumps(json.loads(l[9:]), sort_keys=True)) if l.startswith("  stdin: ") else print(l, end="")' $T/w/gh/gh.log
      git -C $T/w/proj log --format='%an <%ae> %s' 2>/dev/null; git -C $T/w/proj ls-files 2>/dev/null; git -C $T/w/gh/remote.git log --format=%s main 2>/dev/null; } > $T/setup.$v
  done
  # new: creating a public repository looks through old saves first
  python3 -c 'import re,sys; p=sys.argv[1]; s=open(p,"rb").read(); open(p,"wb").write(re.sub(rb"  Looking through \d+ saves? on all branches\.\.\.\r?\n  ok  no secrets in old saves\r?\n",b"",s))' $T/setup.go
  if cmp -s $T/setup.ps $T/setup.go; then pass=$((pass+1)); echo "SAME setup: $name"
  else fail=$((fail+1)); echo "DIFF setup: $name"; diff $T/setup.ps $T/setup.go | head -8; note "setup: $name $(diff $T/setup.ps $T/setup.go)"; fi
}
gkey() { printf 'AIza%035d' 7; }
secret() { echo "key = \"$(gkey)\"" > a.txt; echo x > .env.local; echo x > .env.example; echo x > id_rsa; }
utf16() { python3 -c 'import sys; open("notes.txt","w",encoding="utf-16").write("k = " + sys.argv[1])' "$(gkey)"; }
download() { echo x > tool.zip; }
allowedf() { echo x > tool.zip; echo "$(gkey)" > sample.txt; printf '{"allow":["*.zip","sample.*"]}' > .gitship.json; }
onremote() { git init -q -b main . && git init -q --bare ../r.git && git remote add origin ../r.git && echo x > f && git add f && git -c user.name=a -c user.email=a@example.invalid commit -qm first; }
up "public with -Yes" gomod '' -Yes
up "private with a given name" node '' -Yes -Private -Name my-app
up "typed name and private" python_ 'y\ncool\n2\ny\n'
up "typed no creates nothing" plainversion 'y\n\n1\nn\n'
up "a number not on the list" empty 'y\n\n9\n'
up "secrets are refused and not printed" secret '' -Yes
up "a key in a UTF-16 file is refused" utf16 '' -Yes
up "a download is refused" download '' -Yes
up "the allow list" allowedf '' -Yes
up "repository already on GitHub" onremote '' -Yes
if diff -r $HERE/templates $HERE/../gitship/templates >/dev/null; then pass=$((pass+1)); echo "SAME templates"; else fail=$((fail+1)); echo "DIFF templates"; fi
rm -rf $T; echo "RESULT: $pass passed, $fail failed"; [ $fail = 0 ]
