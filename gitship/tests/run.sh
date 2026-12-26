#!/usr/bin/env bash
# End-to-end tests of gitship against a local bare repository and a fake `gh`.
# Needs: bash, git, go, node+npm, python3, pwsh (PowerShell 7). Optional: actionlint (ACTIONLINT=/path/to/actionlint).
# Usage: bash tests/run.sh        (works in /tmp/gitship-test; recreated every run)
set -u
HERE=$(cd "$(dirname "$0")" && pwd); GS=$(cd "$HERE/.." && pwd); T=/tmp/gitship-test; PW=${PW:-pwsh}
export GS_TEST_DIR=$T GOCACHE=$(go env GOCACHE) GOPATH=$(go env GOPATH)
rm -rf $T; mkdir -p $T/bin $T/home; cp $HERE/bin/gh $T/bin/gh; chmod +x $T/bin/gh
export HOME=$T/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null PATH=$T/bin:$PATH
pass=0; fail=0
ok(){ if ( eval "$2" ); then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
P=""; newp(){ P=$T/$1; rm -rf $P; mkdir -p $P; }
gs(){ (cd "$P" && "$PW" -NoProfile -File "$GS/gitship.ps1" "$@" < /dev/null); }
gsi(){ local typed="$1"; shift; (cd "$P" && printf "$typed" | "$PW" -NoProfile -File "$GS/gitship.ps1" "$@"); }
g(){ git -C "$P" "$@"; }
cfg(){ python3 -c "import json,sys; d=json.load(open('$P/.gitship.json')); print(eval(sys.argv[1]))" "$1"; }
has(){ grep -q -- "$1" "$2"; }
lint(){ [ -z "${ACTIONLINT:-}" ] || "$ACTIONLINT" -color=false "$@"; }

mk_go(){ newp go; printf 'module example.com/hello\n\ngo 1.22\n' > $P/go.mod; printf 'package main\n\nconst version = "1.2.3"\n\nfunc main() {}\n' > $P/main.go; printf 'package main\n\nimport "testing"\n\nfunc TestOK(t *testing.T) {}\n' > $P/main_test.go; }
mk_node(){ newp node; printf '{\n  "name": "demo",\n  "version": "2.0.0",\n  "scripts": { "test": "node -e \\"process.exit(0)\\"" }\n}\n' > $P/package.json; printf '{\n  "name": "demo",\n  "version": "2.0.0",\n  "lockfileVersion": 3,\n  "packages": { "": { "name": "demo", "version": "2.0.0" } }\n}\n' > $P/package-lock.json; }
mk_py(){ newp py; printf '[project]\nname = "demo"\nversion = "0.3.0"\n' > $P/pyproject.toml; printf 'print("hi")\n' > $P/app.py; }
mk_gas(){ newp gas; printf '{"scriptId":"abc123"}\n' > $P/.clasp.json; printf '{"timeZone":"Africa/Cairo","runtimeVersion":"V8"}\n' > $P/appsscript.json; printf "const VERSION = '1.0.0';\n\nfunction onOpen() {\n  SpreadsheetApp.getUi().createMenu('Demo').addToUi();\n}\n" > $P/Code.gs; }
mk_ver(){ newp ver; printf '0.9.0\n' > $P/VERSION; printf '# demo\n' > $P/README.md; }
gsc(){ local typed="$1"; shift; (cd "$T" && printf "$typed" | "$PW" -NoProfile -File "$GS/gitship.ps1" "$@"); }
mk_tags(){ newp tags; printf '# demo\n' > $P/README.md; }

echo "##### A. init looks at the project"
mk_go; gs init -Yes > $T/a1.out 2>&1
ok "go: type, version file and checks detected" "[ \"\$(cfg 'd[\"type\"]')\" = go ] && [ \"\$(cfg 'd[\"versionFiles\"][0][\"path\"]')\" = main.go ] && [ \"\$(cfg 'd[\"checks\"]')\" = \"['go-fmt', 'go vet ./...', 'go test ./...']\" ]"
ok "go: required check name is the CI job name" "[ \"\$(cfg 'd[\"requiredChecks\"]')\" = \"['Checks']\" ]"
ok "go: standard files created" "for f in .gitignore .gitattributes .github/workflows/ci.yml .github/workflows/release.yml .github/gitship-release.py .github/dependabot.yml .github/PULL_REQUEST_TEMPLATE.md SECURITY.md CHANGELOG.md; do [ -f $P/\$f ] || exit 1; done"
ok "go: ci uses go, dependabot has gomod, no placeholder left" "has setup-go $P/.github/workflows/ci.yml && has gomod $P/.github/dependabot.yml && ! has '__BRANCH__' $P/.github/workflows/ci.yml && ! has '__TAG_GLOB__' $P/.github/workflows/release.yml"
ok "go: branch name filled into the workflow" "has 'branches: \[main\]' $P/.github/workflows/ci.yml"
ok ".gitignore keeps secrets out" "has '.env' $P/.gitignore && has '.clasprc.json' $P/.gitignore && has '*.pem' $P/.gitignore"
echo '# my own ci' > $P/.github/workflows/ci.yml; gs init -Yes > $T/a2.out 2>&1
ok "second init changes nothing and keeps edited files" "[ \"\$(cat $P/.github/workflows/ci.yml)\" = '# my own ci' ] && has 'nothing to add' $T/a2.out"
mk_node; gs init -Yes > $T/a3.out 2>&1
ok "node: both package files hold the version; checks from scripts" "[ \"\$(cfg '[v[\"path\"] for v in d[\"versionFiles\"]]')\" = \"['package.json', 'package-lock.json']\" ] && [ \"\$(cfg 'd[\"checks\"]')\" = \"['npm test']\" ] && has setup-node $P/.github/workflows/ci.yml && has 'package-ecosystem: npm' $P/.github/dependabot.yml"
mk_py; gs init -Yes > $T/a4.out 2>&1
ok "python: version in pyproject, no tests so no checks, pip in dependabot" "[ \"\$(cfg 'd[\"type\"]')\" = python ] && [ \"\$(cfg 'd[\"versionFiles\"][0][\"path\"]')\" = pyproject.toml ] && [ \"\$(cfg 'd[\"checks\"]')\" = '[]' ] && has 'package-ecosystem: pip' $P/.github/dependabot.yml"
mk_gas; gs init -Yes > $T/a5.out 2>&1
ok "apps script: VERSION constant found, syntax-check workflow" "[ \"\$(cfg 'd[\"type\"]')\" = appsscript ] && [ \"\$(cfg 'd[\"versionFiles\"][0][\"path\"]')\" = Code.gs ] && has 'node --check' $P/.github/workflows/ci.yml"
mk_ver; gs init -Yes > $T/a6.out 2>&1
ok "VERSION file project is understood" "[ \"\$(cfg 'd[\"versionFiles\"][0][\"path\"]')\" = VERSION ] && [ \"\$(cfg 'd[\"type\"]')\" = generic ]"
mk_tags; gs init -Yes > $T/a7.out 2>&1
ok "no version file: tags only" "[ \"\$(cfg 'd[\"versionFiles\"]')\" = '[]' ]"
printf '*.log\n' > $T/pre.gitignore; newp pre; cp $T/pre.gitignore $P/.gitignore; mkdir -p $P/.github/workflows; printf 'name: Mine\non: push\njobs:\n  t:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n' > $P/.github/workflows/mine.yml; gs init -Yes > $T/a8.out 2>&1
ok "existing .gitignore is extended, not replaced" "has '*.log' $P/.gitignore && has '.clasprc.json' $P/.gitignore"
ok "own workflows are kept, no CI added, required checks stay empty" "[ ! -f $P/.github/workflows/ci.yml ] && [ \"\$(cfg 'd[\"requiredChecks\"]')\" = '[]' ] && has 'own workflows were kept' $T/a8.out"

echo "##### B. generated workflows are valid"
for t in go node py gas ver; do case $t in go) mk_go;; node) mk_node;; py) mk_py;; gas) mk_gas;; ver) mk_ver;; esac; gs init -Yes >/dev/null 2>&1; ok "actionlint: $t ci.yml + release.yml" "lint $P/.github/workflows/ci.yml $P/.github/workflows/release.yml"; done
mk_go; gs init -Yes >/dev/null 2>&1
ok "release.yml tag filter follows tagPrefix" "has \"tags: \['v\*'\]\" $P/.github/workflows/release.yml"
python3 -c "import ast;ast.parse(open('$GS/templates/gitship-release.py').read())"; ok "release script is valid Python" "[ \$? -eq 0 ]"
mk_gas
ok "apps script CI: good project passes json + syntax + conflict-marker checks" "cd $P && python3 -m json.tool appsscript.json >/dev/null && cp Code.gs $T/check.js && node --check $T/check.js && ! grep -rIn --exclude-dir=.git -E '^(<<<<<<<|>>>>>>>) ' ."
printf 'function broken( {\n' > $P/Bad.gs
ok "apps script CI: a syntax error is caught" "cp $P/Bad.gs $T/check.js && ! node --check $T/check.js 2>/dev/null"

echo "##### C. setup"
mk_go; gs setup -Yes > $T/c1.out 2>&1; rc=$?
ok "setup finishes" "[ $rc -eq 0 ]"
ok "one first commit" "[ \"\$(g log --format=%s)\" = 'Initial commit' ]"
ok "branch is main and reached GitHub" "[ \"\$(g branch --show-current)\" = main ] && git -C $T/remote.git rev-parse main >/dev/null 2>&1"
ok "commit identity from the GitHub account (private e-mail)" "[ \"\$(g config user.name)\" = 'Test User' ] && [ \"\$(g config user.email)\" = '12345+tester@users.noreply.github.com' ]"
ok "repo named after the folder, public" "has 'repo create go --public' $T/gh.log"
ok "protection waits for the generated CI job" "has '\"contexts\":\[\"Checks\"\]' $T/gh.log && has '\"allow_force_pushes\":false' $T/gh.log && has required_approving_review_count $T/gh.log"
ok "security features switched on" "has vulnerability-alerts $T/gh.log && has automated-security-fixes $T/gh.log && has private-vulnerability-reporting $T/gh.log && has secret_scanning_push_protection $T/gh.log"
ok "all generated files are in the first commit" "g ls-files | grep -qx .github/workflows/ci.yml && g ls-files | grep -qx .gitship.json && g ls-files | grep -qx SECURITY.md"
gs setup -Yes > $T/c2.out 2>&1; rc=$?
ok "second setup run is harmless and creates nothing again" "[ $rc -eq 0 ] && [ \$(grep -c 'repo create' $T/gh.log) -eq 1 ]"
mk_go; gs setup -Yes -Private -Name my-tool > $T/c3.out 2>&1
ok "-Private and -Name are used" "has 'repo create my-tool --private' $T/gh.log"
newp empty; (cd $P && "$PW" -NoProfile -File "$GS/gitship.ps1" setup -Yes -Path "$T/go" >/dev/null 2>&1); ok "-Path works from another folder" "[ \$? -eq 0 ]"

echo "##### D. releases"
mk_go; gs setup -Yes >/dev/null 2>&1
gs release current -Yes > $T/d0.out 2>&1; rc=$?
ok "first release without a changelog section is refused" "[ $rc -ne 0 ] && has 'has no \"## 1.2.3\" section' $T/d0.out"
printf '# Changelog\n\n## 1.2.3\n- first public version\n' > $P/CHANGELOG.md; g commit -qam "docs: changelog"; g push -q origin main
gs release current -Yes > $T/d1.out 2>&1; rc=$?
ok "release current publishes the version already in the code" "[ $rc -eq 0 ] && [ \"\$(g cat-file -t v1.2.3)\" = tag ] && git -C $T/remote.git tag -l | grep -qx v1.2.3"
printf '\n// tidy\n' >> $P/main.go; g commit -qam "fix: tidy comment"
gs release patch -DryRun > $T/d2.out 2>&1
ok "dry run: shows the plan, nothing changed" "has '1.2.4' $T/d2.out && has 'main.go' $T/d2.out && has 'Practice run' $T/d2.out && has 'without -DryRun' $T/d2.out && [ -z \"\$(g tag -l v1.2.4)\" ] && [ -z \"\$(g status --porcelain)\" ]"
gsi 'n\n' release patch > $T/d2b.out 2>&1; rc=$?
ok "answering no to the question changes nothing (no changelog edit, no commit, no tag)" "[ $rc -ne 0 ] && has 'This is what will happen' $T/d2b.out && has 'Nothing was changed' $T/d2b.out && [ -z \"\$(g status --porcelain)\" ] && [ -z \"\$(g tag -l v1.2.4)\" ] && [ \"\$(g log -1 --format=%s)\" = 'fix: tidy comment' ]"
gs release patch -Yes > $T/d3.out 2>&1; rc=$?
ok "patch release: code, changelog, commit, tag, push" "[ $rc -eq 0 ] && has 'const version = \"1.2.4\"' $P/main.go && sed -n 1,6p $P/CHANGELOG.md | grep -q '## 1.2.4' && sed -n 1,6p $P/CHANGELOG.md | grep -q -- '- fix: tidy comment' && [ \"\$(g log -1 --format=%s)\" = 'chore: release v1.2.4' ] && git -C $T/remote.git tag -l | grep -qx v1.2.4 && [ \"\$(git -C $T/remote.git rev-parse main)\" = \"\$(g rev-parse HEAD)\" ]"
ok "the release commit is gofmt-clean" "[ -z \"\$(cd $P && gofmt -l .)\" ]"
gs release minor -DryRun > $T/d4.out 2>&1; gs release major -DryRun > $T/d5.out 2>&1
ok "minor -> 1.3.0, major -> 2.0.0" "has 'this release : 1.3.0' $T/d4.out && has 'this release : 2.0.0' $T/d5.out"
echo x >> $P/README.md; gs release patch -Yes > $T/d6.out 2>&1; rc=$?
ok "refuses uncommitted changes" "[ $rc -ne 0 ] && has 'not committed' $T/d6.out"; g checkout -q -- . 2>/dev/null; rm -f $P/README.md; g checkout -q -- . 2>/dev/null
g checkout -q -b feature; gs release patch -Yes > $T/d7.out 2>&1; rc=$?
ok "refuses to release from another branch" "[ $rc -ne 0 ] && has 'Releases are made from main' $T/d7.out"; g checkout -q main
rm -rf $T/other; git clone -q $T/remote.git $T/other; git -C $T/other -c user.name=o -c user.email=o@o commit -q --allow-empty -m "docs: elsewhere"; git -C $T/other push -q origin main
gs release patch -Yes > $T/d8.out 2>&1; rc=$?
ok "refuses when GitHub is ahead" "[ $rc -ne 0 ] && has 'newer commit' $T/d8.out"; g pull -q --rebase
printf 'package main\n\nimport "testing"\n\nfunc TestZZBroken(t *testing.T) {\n\tt.Fatal("broken on purpose")\n}\n' > $P/zz_test.go; g add -A; g commit -qm "test: broken"
before=$(grep -c . $P/main.go); gs release patch -Yes > $T/d9.out 2>&1; rc=$?
ok "failing project checks stop the release, nothing changed" "[ $rc -ne 0 ] && has 'The check failed' $T/d9.out && has 'const version = \"1.2.4\"' $P/main.go && [ -z \"\$(g tag -l v1.2.5)\" ] && [ -z \"\$(g status --porcelain)\" ]"
gs check > $T/d10.out 2>&1; ok "gitship check fails on the same broken test" "[ \$? -ne 0 ]"
g reset -q --hard HEAD~1; gs check > $T/d11.out 2>&1; ok "gitship check passes on good code" "[ \$? -eq 0 ] && has 'All checks passed' $T/d11.out"
printf '# Changelog\n\n## 1.2.5\n- hand written\n\n' > $T/cl.txt; cat $P/CHANGELOG.md >> $T/cl.txt; sed -i '0,/^# Changelog$/{//d}' $T/cl.txt 2>/dev/null; cp $T/cl.txt $P/CHANGELOG.md; g commit -qam "docs: hand-written changelog"
gs release patch -Yes > $T/d12.out 2>&1; rc=$?
ok "a hand-written changelog section is kept" "[ $rc -eq 0 ] && [ \$(grep -c '^## 1.2.5' $P/CHANGELOG.md) -eq 1 ] && has 'hand written' $P/CHANGELOG.md"
g tag -a v5.0.0 -m x HEAD~1; gs release patch -Yes > $T/d13.out 2>&1; rc=$?
ok "a version that is not newer than an existing tag is refused" "[ $rc -ne 0 ] && has 'not newer than the latest tag' $T/d13.out"
g tag -d v5.0.0 >/dev/null

echo "##### E. other project types"
mk_node; gs setup -Yes >/dev/null 2>&1; gs release patch -Yes > $T/e1.out 2>&1; rc=$?
ok "node: package.json and package-lock.json both get 2.0.1, still valid JSON" "[ $rc -eq 0 ] && python3 -c \"import json;a=json.load(open('$P/package.json'));b=json.load(open('$P/package-lock.json'));assert a['version']=='2.0.1' and b['version']=='2.0.1' and b['packages']['']['version']=='2.0.0'\" && git -C $T/remote.git tag -l | grep -qx v2.0.1"
printf '{"name":"demo","version":"1.0.0","lockfileVersion":3}\n' > $P/package-lock.json; g commit -qam "chore: stale lock"; gs release patch -Yes > $T/e2.out 2>&1; rc=$?
ok "node: files that disagree stop the release" "[ $rc -ne 0 ] && has 'version files disagree' $T/e2.out"
mk_py; gs setup -Yes >/dev/null 2>&1; gs release minor -Yes > $T/e3.out 2>&1; rc=$?
ok "python: pyproject version 0.3.0 -> 0.4.0" "[ $rc -eq 0 ] && has 'version = \"0.4.0\"' $P/pyproject.toml && git -C $T/remote.git tag -l | grep -qx v0.4.0"
mk_gas; gs init -Yes >/dev/null 2>&1; python3 - "$P" <<'PY'
import json,sys
p=sys.argv[1]+'/.gitship.json'; d=json.load(open(p)); d['afterRelease']='echo {tag} {version} > /tmp/gitship-test/hook.out'; json.dump(d,open(p,'w'),indent=2)
PY
gs setup -Yes >/dev/null 2>&1; gs release patch -Yes > $T/e4.out 2>&1; rc=$?
ok "apps script: VERSION constant updated, quotes kept" "[ $rc -eq 0 ] && has \"const VERSION = '1.0.1';\" $P/Code.gs && git -C $T/remote.git tag -l | grep -qx v1.0.1"
ok "afterRelease command ran with {tag} and {version}" "[ \"\$(cat $T/hook.out)\" = 'v1.0.1 1.0.1' ]"
mk_ver; gs setup -Yes >/dev/null 2>&1; gs release patch -Yes > $T/e5.out 2>&1; rc=$?
ok "VERSION file: 0.9.0 -> 0.9.1 and newline kept" "[ $rc -eq 0 ] && [ \"\$(cat $P/VERSION)\" = 0.9.1 ] && [ \"\$(tail -c1 $P/VERSION | xxd -p)\" = 0a ]"
mk_tags; gs setup -Yes >/dev/null 2>&1; gs release current -Yes > $T/e6.out 2>&1; rc=$?
ok "tags-only: 'current' explains there is no current version" "[ $rc -ne 0 ] && has 'no \"current\" version' $T/e6.out"
gs release minor -Yes > $T/e7.out 2>&1; rc=$?; gs release patch -Yes > $T/e8.out 2>&1; rc2=$?
ok "tags-only: minor starts at 0.1.0, patch goes to 0.1.1" "[ $rc -eq 0 ] && [ $rc2 -eq 0 ] && git -C $T/remote.git tag -l | grep -qx v0.1.0 && git -C $T/remote.git tag -l | grep -qx v0.1.1 && has '## 0.1.1' $P/CHANGELOG.md"

echo "##### F. safety guards"
: > $T/gh.log
mk_gas; printf "const KEY = 'AIza%s';\n" "$(printf 'a%.0s' $(seq 1 35))" >> $P/Code.gs; gs setup -Yes > $T/f1.out 2>&1; rc=$?
ok "setup refuses a Google API key in the code" "[ $rc -ne 0 ] && has 'Code.gs:' $T/f1.out && has 'Google API key' $T/f1.out"
ok "...the secret itself is never printed" "! has 'AIzaaaaaaaa' $T/f1.out"
ok "...and nothing was committed or created" "! g rev-parse HEAD >/dev/null 2>&1 && ! has 'repo create' $T/gh.log"
mk_go; printf -- '-----BEGIN RSA PRIVATE KEY-----\nabc\n' > $P/notes.txt; gs setup -Yes > $T/f2.out 2>&1; rc=$?
ok "setup refuses a private key block" "[ $rc -ne 0 ] && has 'notes.txt:1' $T/f2.out && has 'a private key' $T/f2.out"
gs init -Yes >/dev/null 2>&1; python3 - "$P" <<'PY'
import json,sys
p=sys.argv[1]+'/.gitship.json'; d=json.load(open(p)); d['allow']=['notes.txt']; json.dump(d,open(p,'w'),indent=2)
PY
gs setup -Yes > $T/f3.out 2>&1; ok "a file listed under allow passes" "[ \$? -eq 0 ]"
mk_go; printf 'TOKEN=abc\n' > $P/.env; printf 'x' > $P/credentials.json; gs setup -Yes > $T/f4.out 2>&1
ok ".env and credentials.json are ignored by the generated .gitignore, never committed" "! g ls-files | grep -q -e '^.env$' -e credentials.json"
mk_go; printf 'x' > $P/dummy.zip; gs setup -Yes > $T/f5.out 2>&1; rc=$?
ok "a zip in the folder is refused" "[ $rc -ne 0 ] && has dummy.zip $T/f5.out && ! g rev-parse HEAD >/dev/null 2>&1"
mk_go; printf 'x' > $P/.env.example; printf 'https://user:hunter22@example.com/x\n' > $P/links.txt; gs setup -Yes > $T/f6.out 2>&1; rc=$?
ok "a password inside a web address is caught" "[ $rc -ne 0 ] && has 'links.txt:1' $T/f6.out"
mk_go; printf '\xff\xfe binary\x00\n' > $P/blob.dat; gs setup -Yes > $T/f7.out 2>&1; ok "odd binary files do not break the scan" "[ \$? -eq 0 ]"

mk_go; printf "const K = 'sk_live_%s';\n" "$(printf 'a%.0s' $(seq 1 24))" > $P/billing.js; gs setup -Yes > $T/f8.out 2>&1; rc=$?
ok "setup refuses a Stripe live key" "[ $rc -ne 0 ] && has 'billing.js:1' $T/f8.out && has 'Stripe live key' $T/f8.out"
ok "...the Stripe key itself is never printed" "! has 'sk_live_aaaa' $T/f8.out"
mk_go; printf "const P = 'pk_live_%s'; const T = 'sk_test_%s';\n" "$(printf 'a%.0s' $(seq 1 24))" "$(printf 'a%.0s' $(seq 1 24))" > $P/billing.js; gs setup -Yes > $T/f9.out 2>&1; ok "a Stripe publishable key and a test key are not flagged" "[ \$? -eq 0 ]"
mk_go; gs init -Yes >/dev/null 2>&1; sed -i '/^client_secret\*\.json$/d' $P/.gitignore; printf '{"web":{"client_id":"x"}}' > $P/client_secret_123.apps.googleusercontent.com.json; gs check > $T/f10.out 2>&1; rc=$?
ok "a Google OAuth client_secret file is refused (also in a project set up by an older gitship)" "[ $rc -ne 0 ] && has 'client_secret_123' $T/f10.out && has 'normally holds secrets' $T/f10.out"
mk_go; printf 'notes' > $P/client_secret_notes.md; gs setup -Yes > $T/f11.out 2>&1; ok "an ordinary file with client_secret in its name is fine" "[ \$? -eq 0 ]"
mk_go; gs init -Yes >/dev/null 2>&1; ok ".gitignore keeps client_secret files out" "has 'client_secret\*.json' $P/.gitignore"
echo "##### G. the release script that runs on GitHub"
mk_go; gs setup -Yes >/dev/null 2>&1
printf '# Changelog\n\n## 1.2.4\n- from the changelog\n\n## 1.2.3\n- older\n' > $P/CHANGELOG.md; sed -i 's/1\.2\.3/1.2.4/' $P/main.go; g commit -qam "chore: prepare 1.2.4"; g push -q origin main
rel(){ (cd $P && GITHUB_REF_NAME=$1 GITHUB_SHA=$(g rev-parse HEAD) GITHUB_REPOSITORY=tester/hello python3 .github/gitship-release.py); }
: > $T/gh.log; rel v1.2.4 > $T/g1.out 2>&1; rc=$?
ok "good tag: publishes with notes from the changelog" "[ $rc -eq 0 ] && has 'release create v1.2.4' $T/gh.log && has '--notes-file notes.md' $T/gh.log && has '--verify-tag' $T/gh.log && has 'from the changelog' $P/notes.md && ! has 'older' $P/notes.md"
: > $T/gh.log; rel v9.9.9 > $T/g2.out 2>&1; rc=$?
ok "tag that does not match the version files is refused" "[ $rc -ne 0 ] && has 'main.go says 1.2.4 but the tag is v9.9.9' $T/g2.out && ! has 'release create' $T/gh.log"
printf '\n// local only\n' >> $P/main.go; g commit -qam "wip: not pushed"; : > $T/gh.log; rel v1.2.4 > $T/g3.out 2>&1; rc=$?
ok "a tagged commit that is not on main is refused" "[ $rc -ne 0 ] && has 'is not on main' $T/g3.out && ! has 'release create' $T/gh.log"
g reset -q --hard origin/main
python3 - "$P" <<'PY'
import json,sys
p=sys.argv[1]+'/.gitship.json'; d=json.load(open(p)); d['build']={'command':'mkdir -p dist && echo hi > dist/app-{version}.txt','artifacts':['dist/*']}; json.dump(d,open(p,'w'),indent=2)
PY
g commit -qam "chore: build config"; g push -q origin main; : > $T/gh.log; rel v1.2.4 > $T/g4.out 2>&1; rc=$?
ok "build command and artifacts are attached" "[ $rc -eq 0 ] && has 'dist/app-1.2.4.txt' $T/gh.log"
python3 - "$P" <<'PY'
import json,sys
p=sys.argv[1]+'/.gitship.json'; d=json.load(open(p)); d['build']['artifacts']=['nothing/*']; json.dump(d,open(p,'w'),indent=2)
PY
: > $T/gh.log; rel v1.2.4 > $T/g5.out 2>&1; rc=$?
ok "a build that produces no files stops the release" "[ $rc -ne 0 ] && has 'produced no files' $T/g5.out && ! has 'release create' $T/gh.log"

echo "##### H. doctor, status, install, help"
mk_go; gs setup -Yes >/dev/null 2>&1
gs doctor > $T/h1.out 2>&1; ok "doctor reports the project and GitHub connection" "[ \$? -eq 0 ] && has 'signed in to GitHub as tester' $T/h1.out && has '.gitship.json found' $T/h1.out && has 'connected to' $T/h1.out"
gs status > $T/h2.out 2>&1; ok "status shows where things stand, saves, published versions and GitHub runs" "[ \$? -eq 0 ] && has 'Where things stand' $T/h2.out && has 'Published versions' $T/h2.out && has 'GitHub: published releases' $T/h2.out"
gs help > $T/h3.out 2>&1; ok "help lists the commands, grouped by situation" "has 'gitship release' $T/h3.out && has 'gitship setup' $T/h3.out && has 'gitship save' $T/h3.out && has 'Every day' $T/h3.out"
gs release > $T/h4.out 2>&1; ok "release without a kind explains the choices" "[ \$? -ne 0 ] && has 'current | patch | minor | major' $T/h4.out"
newp bare; gs release patch > $T/h5.out 2>&1; ok "release before init points to gitship init" "[ \$? -ne 0 ] && has 'gitship init' $T/h5.out"
cd $T; "$PW" -NoProfile -File "$GS/gitship.ps1" install -To $T/inst > $T/h6.out 2>&1
ok "install copies the tool and its templates" "[ -f $T/inst/gitship.ps1 ] && [ -f $T/inst/gitship.cmd ] && [ -f $T/inst/templates/ci-go.yml ] && ls $T/inst | grep -q "Drop a project folder" && [ -f $T/inst/templates/gitship-release.py ]"
mk_node; (cd $P && "$PW" -NoProfile -File $T/inst/gitship.ps1 init -Yes >/dev/null 2>&1); ok "the installed copy works (finds its templates)" "[ -f $P/.github/workflows/ci.yml ] && has setup-node $P/.github/workflows/ci.yml"
ok "PowerShell parses the script without errors" "\"$PW\" -NoProfile -Command '\$e=\$null;\$t=\$null;[void][System.Management.Automation.Language.Parser]::ParseFile(\"$GS/gitship.ps1\",[ref]\$t,[ref]\$e);exit \$e.Count'"


echo "##### I. everyday commands"
mk_go; gs setup -Yes >/dev/null 2>&1
printf '\n// one\n' >> $P/main.go
gs save "fix: tidy one" -Yes > $T/i1.out 2>&1; rc=$?
ok "save: commits with the message and sends it to GitHub" "[ $rc -eq 0 ] && [ \"\$(g log -1 --format=%s)\" = 'fix: tidy one' ] && [ \"\$(git -C $T/remote.git rev-parse main)\" = \"\$(g rev-parse HEAD)\" ] && has 'sent to GitHub' $T/i1.out"
ok "save: lists the changed files in plain words" "has 'changed : main.go' $T/i1.out"
gs save -Yes > $T/i2.out 2>&1; ok "save with nothing changed says so" "[ \$? -eq 0 ] && has 'Nothing new to save' $T/i2.out"
printf '\n// two\n' >> $P/main.go; gs save -Yes > $T/i3.out 2>&1; rc=$?
ok "save without a description is refused (with -Yes)" "[ $rc -ne 0 ] && has 'Say what you changed' $T/i3.out && [ \"\$(g log -1 --format=%s)\" = 'fix: tidy one' ]"
gsi '2\n' save "tidy two" > $T/i4.out 2>&1
ok "save asks what kind of change it is and adds feat:" "[ \"\$(g log -1 --format=%s)\" = 'feat: tidy two' ]"
printf '\n// three\n' >> $P/main.go; gsi 'added a note\n4\n' save > $T/i5.out 2>&1
ok "save asks for the description when none is given" "[ \"\$(g log -1 --format=%s)\" = 'added a note' ] && has 'What did you change' $T/i5.out"
printf 'const k = "AIza%s"\n' "$(printf 'a%.0s' $(seq 1 35))" > $P/secret.txt
gs save "docs: oops" -Yes > $T/i6.out 2>&1; rc=$?
ok "save stops on a secret and commits nothing" "[ $rc -ne 0 ] && has 'secret.txt:1' $T/i6.out && ! has 'AIzaaaaaaaa' $T/i6.out && [ \"\$(g log -1 --format=%s)\" = 'added a note' ]"
rm -f $P/secret.txt

echo "   -- a change on a separate copy"
gs start "Login page fix!" > $T/i7.out 2>&1; rc=$?
ok "start makes change/login-page-fix" "[ $rc -eq 0 ] && [ \"\$(g branch --show-current)\" = change/login-page-fix ]"
gs start "another" > $T/i8.out 2>&1; ok "start refuses while a separate copy is open" "[ \$? -ne 0 ] && has 'already working on a separate copy' $T/i8.out"
printf '\n// login\n' >> $P/main.go; gs save "fix: login page" -Yes > $T/i9.out 2>&1
ok "save on the separate copy sends that copy to GitHub" "git -C $T/remote.git rev-parse change/login-page-fix >/dev/null 2>&1 && has 'gitship finish' $T/i9.out"
printf '\n// bad\n' >> $P/main.go; gs finish > $T/i10.out 2>&1; ok "finish refuses unsaved changes" "[ \$? -ne 0 ] && has 'not saved yet' $T/i10.out"; g checkout -q -- main.go
: > $T/gh.log; GS_FAKE_CHECKS=fail gs finish > $T/i11.out 2>&1; rc=$?
ok "finish: asks GitHub for the review request with the first save as title" "has 'pr create --base main --title fix: login page' $T/gh.log"
ok "finish: failing GitHub checks stop it and nothing is merged" "[ $rc -ne 0 ] && has 'found a problem' $T/i11.out && ! has 'pr merge' $T/gh.log && [ \"\$(g branch --show-current)\" = change/login-page-fix ]"
: > $T/gh.log; gs finish > $T/i12.out 2>&1; rc=$?
ok "finish again: reuses the open request, waits for checks, merges" "[ $rc -eq 0 ] && has 'already exists on GitHub' $T/i12.out && ! has 'pr create' $T/gh.log && has 'pr checks --watch' $T/gh.log && has 'pr merge --squash --delete-branch' $T/gh.log"
ok "finish: back on main, change is in the main copy, small copy gone" "[ \"\$(g branch --show-current)\" = main ] && has '// login' $P/main.go && [ -z \"\$(g branch --list 'change/*')\" ] && [ \"\$(git -C $T/remote.git log -1 --format=%s main)\" = 'fix: login page' ]"
gs finish > $T/i13.out 2>&1; ok "finish on main explains there is nothing to finish" "[ \$? -ne 0 ] && has 'nothing to finish' $T/i13.out"

echo "   -- get the latest, and undo"
rm -rf $T/other; git clone -q $T/remote.git $T/other; printf 'from elsewhere\n' > $T/other/NOTES.md; git -C $T/other add -A; git -C $T/other -c user.name=o -c user.email=o@o commit -qm "docs: notes"; git -C $T/other push -q origin main
printf '\n// pending\n' >> $P/main.go; gs sync > $T/i14.out 2>&1; ok "sync refuses while changes are unsaved" "[ \$? -ne 0 ] && has 'not saved yet' $T/i14.out"
gs undo aside > $T/i15.out 2>&1
ok "undo aside puts changes away, nothing deleted" "[ \$? -eq 0 ] && [ -z \"\$(g status --porcelain)\" ] && [ \$(g stash list | wc -l) -eq 1 ] && ! has '// pending' $P/main.go"
gs sync > $T/i16.out 2>&1; ok "sync brings the newest changes from GitHub" "[ \$? -eq 0 ] && [ -f $P/NOTES.md ] && has 'latest from GitHub' $T/i16.out"
gs undo back > $T/i17.out 2>&1; ok "undo back returns the changes that were put aside" "has '// pending' $P/main.go && [ \$(g stash list | wc -l) -eq 0 ]"
g checkout -q -- main.go
printf '\n// local only\n' >> $P/main.go; g commit -qam "wip: local only"
gs undo last -Yes > $T/i18.out 2>&1
ok "undo last (not sent yet): the save is undone, the files stay" "[ \$? -eq 0 ] && [ \"\$(g log -1 --format=%s)\" != 'wip: local only' ] && has '// local only' $P/main.go && [ -n \"\$(g status --porcelain)\" ]"
g checkout -q -- main.go
printf '\n// sent\n' >> $P/main.go; gs save "fix: sent change" -Yes >/dev/null 2>&1
gs undo last -Yes > $T/i19.out 2>&1; rc=$?
ok "undo last (already on GitHub): a reversing save is added and sent" "[ $rc -eq 0 ] && g log -1 --format=%s | grep -q '^Revert' && ! has '// sent' $P/main.go && [ \"\$(git -C $T/remote.git rev-parse main)\" = \"\$(g rev-parse HEAD)\" ]"
g tag -a v9.9.9 -m x; gs undo last -Yes > $T/i20.out 2>&1; ok "undo last refuses a published version" "[ \$? -ne 0 ] && has 'published version' $T/i20.out"; g tag -d v9.9.9 >/dev/null
gs undo > $T/i21.out 2>&1; ok "undo with no choice does nothing" "[ \$? -ne 0 ] && has 'Nothing was undone' $T/i21.out"

echo "##### J. the menu and the plain-language guide"
mk_go; gs setup -Yes >/dev/null 2>&1
gsi '' -Path $P > $T/j1.out 2>&1; rc=$?
ok "menu with a given project: shows it, suggests a step, ends cleanly when input ends" "[ $rc -eq 0 ] && has '=== gitship' $T/j1.out && has 'Working on   : main (the main copy' $T/j1.out && has 'Suggested right now: 3' $T/j1.out"
gsi '7\n\n0\n' -Path $P > $T/j2.out 2>&1
ok "menu: choosing 7 shows where things stand, 0 quits" "has 'Where things stand' $T/j2.out && has 'Your latest saves' $T/j2.out"
gsi '99\n\n0\n' -Path $P > $T/j3.out 2>&1; ok "menu: a wrong number is explained" "has 'not on the list' $T/j3.out"
printf '\n// via menu\n' >> $P/main.go
gsi '2\nfix: via the menu\n\n0\n' -Path $P > $T/j4.out 2>&1
ok "menu: save from the menu works and the menu suggested it" "[ \"\$(g log -1 --format=%s)\" = 'fix: via the menu' ]"
printf '\n// again\n' >> $P/main.go; gsi '' -Path $P > $T/j5.out 2>&1; ok "menu suggests saving when files changed" "has 'Not saved    : 1 file(s) changed' $T/j5.out && has 'Suggested right now: 2' $T/j5.out"; g checkout -q -- main.go
mk_tags; gsi '' -Path $P > $T/j6.out 2>&1; ok "menu in a project that is not set up suggests choice 1" "has 'not set up yet' $T/j6.out && has 'Suggested right now: 1' $T/j6.out"
gsi '11\n\n0\n' -Path $P > $T/j7.out 2>&1; ok "menu: the words explained" "has 'pull request' $T/j7.out && has 'A normal day' $T/j7.out"
gs learn > $T/j8.out 2>&1; ok "gitship learn explains commit, branch, tag, release" "has 'a \"commit\"' $T/j8.out && has 'a \"branch\"' $T/j8.out && has 'tag ' $T/j8.out && has 'release ' $T/j8.out"

ok "menu labels say what they do: new repository, update with a comment" "has 'Start a new GitHub repository for this project' $T/j6.out && has 'Make an update - save my changes with a comment' $T/j1.out && has 'Work on a different project' $T/j1.out"
ok "menu is grouped by situation" "has 'Every day' $T/j1.out && has 'Versions' $T/j1.out && has 'This project' $T/j1.out && has 'Publish a new version' $T/j1.out"
ok "menu before setup shows only the first step, and More" "has 'Start a new GitHub repository' $T/j6.out && ! has 'Publish a new version' $T/j6.out && ! has 'Undo something' $T/j6.out && has 'More choices' $T/j6.out"
ok "menu after setup hides the first-time step" "! has 'Start a new GitHub repository' $T/j1.out && has 'More choices' $T/j1.out"
ok "menu marks the suggested step" "grep -q -E 'Make an update.*<- suggested' $T/j5.out"
gsi 'm\n0\n' -Path $P > $T/j13.out 2>&1
ok "M shows every choice and offers to show fewer" "has 'Fewer choices' $T/j13.out && has 'Is my computer ready' $T/j13.out && has 'Explain the words' $T/j13.out && has 'Copy a report' $T/j13.out && [ \$(grep -c 'Is my computer ready' $T/j13.out) -eq 1 ]"
gsi 'r\n\n0\n' -Path $P > $T/j14.out 2>&1; ok "menu: R shows the report" "has '=== gitship report ===' $T/j14.out"
mk_tags; gsi '2\n\n0\n' -Path $P > $T/j15.out 2>&1; ok "typing a hidden number still works and explains" "has 'not set up yet' $T/j15.out && has 'menu choice 1' $T/j15.out"
echo "   -- plain-language questions"
mk_go; gsi 'y\nmy-fancy-name\n2\ny\n' setup > $T/j10.out 2>&1; rc=$?
ok "setup asks the name and who may see it, then creates a private project" "[ $rc -eq 0 ] && has 'repo create my-fancy-name --private' $T/gh.log && has 'Who should be able to see this project' $T/j10.out"
mk_go; gs setup -Yes >/dev/null 2>&1; gsi '2\ny\n' release > $T/j11.out 2>&1; rc=$?
ok "release asks the kind in plain words (with the new version numbers) and publishes" "[ $rc -eq 0 ] && has 'A new feature:  1.2.3 -> 1.3.0' $T/j11.out && git -C $T/remote.git tag -l | grep -qx v1.3.0"
gs release -Yes > $T/j12.out 2>&1; ok "release with -Yes and no kind never guesses" "[ \$? -ne 0 ] && has 'Say which kind' $T/j12.out"


echo "##### K. the menu asks which project"
mk_go; gs setup -Yes >/dev/null 2>&1; rm -rf $T/home/.config/gitship; mkdir -p $T/inst2
gsc "$P\n7\n\n0\n" > $T/k1.out 2>&1; rc=$?
ok "asks which project, takes a pasted path, then shows that project" "[ $rc -eq 0 ] && has 'Which project do you want to work on?' $T/k1.out && has \"Folder       : $P\" $T/k1.out && has 'Where things stand' $T/k1.out"
ok "the project is remembered" "grep -q \"$P\" $T/home/.config/gitship/projects.json"
gsc '1\n0\n' > $T/k2.out 2>&1
ok "next time it is offered in the list and Enter/1 picks it" "has \"1  go   $P\" $T/k2.out && has \"Folder       : $P\" $T/k2.out"
printf '"%s"\n0\n' "$P" > $T/in.txt; (cd $T && "$PW" -NoProfile -File "$GS/gitship.ps1" < $T/in.txt > $T/k3.out 2>&1)
ok "a path in quotes (Windows 'Copy as path') works" "has \"Folder       : $P\" $T/k3.out"
gsc '99\n0\n' > $T/k4.out 2>&1; ok "a wrong number is explained, the question is asked again" "has 'not on the list' $T/k4.out"
gsc "$P/go.mod\n0\n" > $T/k5.out 2>&1; ok "a file instead of a folder is explained" "has 'That is a file' $T/k5.out"
rm -rf $T/nope; gsc "$T/nope\nn\n0\n" > $T/k6.out 2>&1; ok "a missing folder: asks before creating, 'no' creates nothing" "has 'does not exist' $T/k6.out && [ ! -d $T/nope ]"
rm -rf $T/brandnew; gsc "$T/brandnew\ny\n7\n\n0\n" > $T/k7.out 2>&1
ok "a missing folder: 'yes' creates it as a brand-new project" "[ -d $T/brandnew ] && has 'brand-new project' $T/k7.out && has 'not set up yet' $T/k7.out && has 'Suggested right now: 1' $T/k7.out"
rm -rf $T/home/.config/gitship $T/proj-new; : > $T/gh.log
gsc "2\n$T/proj-new\n1\ny\n\n1\ny\n\n0\n" > $T/k8.out 2>&1
ok "start a brand-new project end to end (new folder, README, repository on GitHub)" "[ -f $T/proj-new/README.md ] && has '# proj-new' $T/proj-new/README.md && has 'repo create proj-new --public' $T/gh.log && [ \"\$(git -C $T/proj-new log --format=%s)\" = 'Initial commit' ]"
mk_py; gs setup -Yes >/dev/null 2>&1; P2=$P; mk_go; gs setup -Yes >/dev/null 2>&1; P1=$P
gsc "$P1\np\n$P2\n7\n\n0\n" > $T/k9.out 2>&1
ok "P switches to a different project" "has \"Folder       : $P1\" $T/k9.out && has \"Folder       : $P2\" $T/k9.out"
mkdir -p $P1/sub; gsc "$P1/sub\ny\n7\n\n0\n" > $T/k10.out 2>&1
ok "a folder inside a project offers the project's top folder" "has 'inside the project at' $T/k10.out && has \"Folder       : $P1\" $T/k10.out && ! has \"Folder       : $P1/sub\" $T/k10.out"
gsc '' > $T/k11.out 2>&1; ok "the question ends cleanly when input ends" "[ \$? -eq 0 ] && has 'Which project' $T/k11.out"
gsc '7\n\n0\n' -Path $P1 > $T/k12.out 2>&1; ok "-Path skips the question" "! has 'Which project' $T/k12.out && has \"Folder       : $P1\" $T/k12.out"
rm -rf $T/desk $T/inst; mkdir -p $T/desk; (cd $T && GITSHIP_DESKTOP=$T/desk "$PW" -NoProfile -File "$GS/gitship.ps1" install -To $T/inst < /dev/null > $T/k13.out 2>&1)
ok "install puts a double-click launcher on the Desktop that opens the menu" "[ -f $T/desk/gitship.cmd ] && has \"$T/inst/gitship.ps1\" $T/desk/gitship.cmd && has ' menu' $T/desk/gitship.cmd && [ -f \"$T/inst/Start gitship.cmd\" ]"

echo "##### L. run log and report"
LOG=$T/home/.config/gitship/gitship.log; rm -f $LOG
mk_go; gs setup -Yes > $T/l1.out 2>&1
ok "a run writes its steps to the log" "[ -f $LOG ] && grep -q -E '^[0-9-]+ [0-9:]+  ---- gitship [0-9.]+  setup' $LOG && grep -q 'ok   git commit' $LOG && grep -q 'ok   gh repo create' $LOG"
mk_go; printf "const K = 'sk_live_%s';\\n" "$(printf 'a%.0s' $(seq 1 24))" > $P/billing.js; gs setup -Yes > $T/l2.out 2>&1
ok "a run that stops is recorded with its reason" "grep -q 'FAILED: Possible secrets' $LOG && grep -q 'billing.js:1' $LOG"
ok "...and the key itself is not in the log" "! grep -q 'sk_live_aaaa' $LOG"
mk_go; gs setup -Yes >/dev/null 2>&1; printf '\n// two\n' >> $P/main.go; gs save "rotated AKIAIOSFODNN7EXAMPLE today" -Yes > $T/l3.out 2>&1
ok "a key typed into a save message never reaches the log" "grep -q 'git commit' $LOG && ! grep -q 'AKIAIOSFODNN7EXAMPLE' $LOG && grep -q '\\[removed\\]' $LOG"
python3 -c "
import os; p='$LOG'; os.makedirs(os.path.dirname(p), exist_ok=True)
open(p,'w').write(''.join('2020-01-01 00:00:00  ok   filler line %05d xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\n' % i for i in range(5000)))"
mk_go; gs status > $T/l4.out 2>&1
ok "an old long log is cut down to its newest lines" "[ \$(wc -l < $LOG) -lt 450 ] && [ \$(wc -l < $LOG) -gt 390 ] && grep -q 'filler line 04999' $LOG && ! grep -q 'filler line 00000' $LOG"
rm -f $LOG; mk_go; gs report > $T/l5.out 2>&1; rc=$?
ok "report with nothing recorded says so and still prints the facts" "[ $rc -eq 0 ] && has '=== gitship report ===' $T/l5.out && has 'PowerShell ' $T/l5.out && has '(no steps recorded yet)' $T/l5.out"
newp home/zedtester-proj; printf 'module x\n' > $P/go.mod; printf 'package main\nconst version = "1.2.3"\nfunc main(){}\n' > $P/main.go; gs setup -Yes >/dev/null 2>&1
(cd $P && USERNAME=zedtester "$PW" -NoProfile -File "$GS/gitship.ps1" report < /dev/null) > $T/l6.out 2>&1
ok "report shows the project type and the latest steps" "has 'Project type   Go' $T/l6.out && has 'Last steps' $T/l6.out && has 'ok   git commit' $T/l6.out"
ok "report hides your user name and your home folder" "! has 'zedtester' $T/l6.out && ! has \"$T/home\" $T/l6.out && has '%USERPROFILE%' $T/l6.out"
ok "report hides your git name and e-mail" "! has 'Test User' $T/l6.out && ! has 'users.noreply' $T/l6.out && has 'user.name \\[hidden\\]' $T/l6.out"
mk_go; printf '{' > $P/.gitship.json; gs report > $T/l7.out 2>&1
ok "report still works when .gitship.json is broken" "[ \$? -eq 0 ] && has 'not valid JSON' $T/l7.out"
gsc '' report > $T/l8.out 2>&1
ok "report works outside a project" "[ \$? -eq 0 ] && has 'Project type   none found here' $T/l8.out && has 'not a git repository' $T/l8.out"
gs help > $T/l9.out 2>&1; ok "help lists the report command" "has 'gitship report' $T/l9.out"

echo "##### M. the settings screen"
inchecks(){ EXP="$2" python3 -c 'import json,os,sys;d=json.load(open(sys.argv[1]));sys.exit(0 if os.environ["EXP"] in d["checks"] else 1)' "$1"; }
jsonok(){ python3 -c 'import json,sys;json.load(open(sys.argv[1]))' "$1" 2>/dev/null; }
nchecks(){ python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))["checks"]))' "$1"; }
mk_go; gs setup -Yes >/dev/null 2>&1
gsi '0\n' settings -Path $P > $T/m1.out 2>&1; rc=$?
ok "settings shows every setting in plain words" "[ $rc -eq 0 ] && has '=== Settings for' $T/m1.out && has 'Project type' $T/m1.out && has 'Main branch' $T/m1.out && has 'Keep a changelog' $T/m1.out && has 'Checks before save and publish' $T/m1.out && has 'Version number lives in' $T/m1.out"
gsi '' settings -Path $P > $T/m0.out 2>&1; ok "settings ends cleanly when input ends" "[ \$? -eq 0 ]"
gsi '2\ntrunk\ny\n0\n' settings -Path $P > $T/m2.out 2>&1
ok "the main branch name can be changed, after saying what that does" "has 'does not rename anything on GitHub' $T/m2.out && has '\"branch\": \"trunk\"' $P/.gitship.json && jsonok $P/.gitship.json"
cp $P/.gitship.json $T/before.json; gsi '2\nbad~name\n0\n' settings -Path $P > $T/m3.out 2>&1
ok "a branch name git refuses is refused and nothing changes" "has 'is not a name git accepts' $T/m3.out && cmp -s $P/.gitship.json $T/before.json"
gsi '2\nmain\nn\n0\n' settings -Path $P > $T/m3b.out 2>&1; ok "answering no changes nothing" "has '\"branch\": \"trunk\"' $P/.gitship.json && ! has 'Saved' $T/m3b.out"
gsi '4\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "the changelog can be turned off" "has '\"changelog\": false' $P/.gitship.json"
gsi '4\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "...and on again" "has '\"changelog\": true' $P/.gitship.json"
gsi '3\nrel-\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "the version tag start can be changed" "has '\"tagPrefix\": \"rel-\"' $P/.gitship.json"
gsi '3\nnone\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "...and set to nothing" "has '\"tagPrefix\": \"\"' $P/.gitship.json"
gsi '3\nbad prefix\n0\n' settings -Path $P > $T/m5.out 2>&1; ok "a tag start with spaces is refused" "has 'Use only letters, numbers' $T/m5.out && has '\"tagPrefix\": \"\"' $P/.gitship.json"
gsi '1\n2\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "the project type can be changed" "has '\"type\": \"node\"' $P/.gitship.json"
before=$(nchecks $P/.gitship.json)
gsi '5\nA\n.\\check.ps1 -x "y"\n\ny\n0\n' settings -Path $P > $T/m6.out 2>&1
ok "a check can be added; quotes and backslashes survive in valid JSON" "[ \$(nchecks $P/.gitship.json) -eq $((before+1)) ] && inchecks $P/.gitship.json '.\\check.ps1 -x \"y\"' && jsonok $P/.gitship.json"
gsi '5\n1\n\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "a check can be removed by its number" "[ \$(nchecks $P/.gitship.json) -eq $before ]"
cp $P/.gitship.json $T/before.json; gsi '5\nA\nbad\tline\n0\n' settings -Path $P > $T/m7.out 2>&1
ok "a line with a tab is refused and nothing changes" "has 'control characters' $T/m7.out && cmp -s $P/.gitship.json $T/before.json"
gsi '10\nA\nexample.env\nn\n\n0\n' settings -Path $P > $T/m8.out 2>&1
ok "the safety scan skip list warns first, and 'no' adds nothing" "has 'NOT checked for passwords' $T/m8.out && ! has 'example.env' $P/.gitship.json"
gsi '10\nA\nexample.env\ny\n\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "...and 'yes' adds it" "has '\"example.env\"' $P/.gitship.json && jsonok $P/.gitship.json"
gsi '8\n0\n' settings -Path $P > $T/m9.out 2>&1; ok "release files need a build command first" "has 'Set a build command first' $T/m9.out"
gsi '7\nmake dist\ny\n8\nA\ndist/tool.zip\n\ny\n0\n' settings -Path $P >/dev/null 2>&1
ok "a build command and its release files can be set" "has '\"command\": \"make dist\"' $P/.gitship.json && has '\"dist/tool.zip\"' $P/.gitship.json && jsonok $P/.gitship.json"
gsi '7\nnone\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "the build can be removed again" "! has '\"build\"' $P/.gitship.json && jsonok $P/.gitship.json"
gsi '9\necho done\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "the after-publishing command can be set" "has '\"afterRelease\": \"echo done\"' $P/.gitship.json"
gsi '9\nnone\ny\n0\n' settings -Path $P >/dev/null 2>&1; ok "...and removed" "! has 'afterRelease' $P/.gitship.json && jsonok $P/.gitship.json"
ok "every saved change is in the run log" "grep -q 'settings: checks changed' $LOG && grep -q 'settings: main branch is now trunk' $LOG"
python3 - "$P/.gitship.json" <<'PY'
import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["customNote"]="mine"; open(p,"w").write(json.dumps(d,indent=2)+"\n")
PY
cp $P/.gitship.json $T/before.json; gsi '5\nA\nx\n\ny\n0\n' settings -Path $P > $T/m10.out 2>&1; rc=$?
ok "a file with entries gitship does not know is never rewritten" "[ $rc -ne 0 ] && has 'does not know (customNote)' $T/m10.out && cmp -s $P/.gitship.json $T/before.json"
mk_tags; gs settings > $T/m11.out 2>&1; rc=$?
ok "a project that is not set up is told what to do first" "[ $rc -ne 0 ] && has 'Run  gitship setup' $T/m11.out"
mk_go; gs setup -Yes >/dev/null 2>&1; gsi '' -Path $P > $T/m12.out 2>&1
ok "the menu offers Settings once the project is on GitHub" "has 'Settings - change how gitship treats this project' $T/m12.out"
gsi 's\n0\n\n0\n' -Path $P > $T/m13.out 2>&1; ok "menu: S opens the settings" "has '=== Settings for' $T/m13.out"
gs help > $T/m14.out 2>&1; ok "help lists the settings command" "has 'gitship settings' $T/m14.out"

echo "##### N. 1.3.1 fixes"
hidden(){ mkdir -p $P/cmd/go; echo 'package main' > $P/cmd/go/main.go; }
mk_go; gs init -Yes > /dev/null 2>&1; g init -q -b main; hidden
ok "go: the project name is ignored only at the top of the project" "has '^/go\$' $P/.gitignore && ! has '^/\$' $P/.gitignore"
ok "go: the source in cmd/<name> is not hidden from git" "! g check-ignore -q cmd/go/main.go"
mk_go; gs setup -Yes > /dev/null 2>&1; printf '*.test\n/\ngo\n' > $P/.gitignore; g commit -qam old; hidden
gs save 'fix: bring the source back' -Yes > $T/n2.out 2>&1
ok "save repairs the old line, says so, and saves the hidden source" "has '^/go\$' $P/.gitignore && has 'Fixed .gitignore' $T/n2.out && g ls-files --error-unmatch cmd/go/main.go >/dev/null"
mk_go; printf '*.test\r\n/\r\ngo\r\n' > $P/.gitignore; gs init -Yes > /dev/null 2>&1
ok "init repairs the old line in a file with Windows line endings" "has '^/go' $P/.gitignore"
mk_go; printf 'a\n/\nb\n' > $P/.gitignore; gs init -Yes > /dev/null 2>&1
ok "a slash line that gitship did not write is left alone" "[ \"\$(head -3 $P/.gitignore | tr '\n' ,)\" = 'a,/,b,' ]"
mk_go; rm -f $T/gh.dirs; gsc '' setup -Yes -Path $P > /dev/null 2>&1
ok "setup run from another folder reads the project's own repository" "has '/go | repo view' $T/gh.dirs"
gsc '' status -Path $P > /dev/null 2>&1
ok "status run from another folder asks about the project" "has '/go | run list' $T/gh.dirs && has '/go | release list' $T/gh.dirs"
ok "no folder-dependent GitHub look-up is made from the wrong place" "! grep -qE '& gh (repo view|run list|release list)' $GS/gitship.ps1"

echo; echo "RESULT: $pass passed, $fail failed"
[ $fail -eq 0 ]
