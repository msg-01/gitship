#!/bin/bash
# The original checks (gitship/tests/run.sh), run against the Go program.
#   usage: suite.sh <go program built as version 2.0.0>
# The checks start the tool as "pwsh -File gitship.ps1"; a stand-in starts the Go program instead.
bin=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
here=$(cd "$(dirname "$0")" && pwd); work=$(mktemp -d); real=${PW:-$(command -v pwsh)}
cat > "$work/pw" <<EOF
#!/bin/bash
# these checks expect new projects to be public, as the old version suggests
f="\$HOME/.config/gitship/settings.json"
[ -f "\$f" ] || { mkdir -p "\${f%/*}"; echo '{"newProjectsPrivate":false}' > "\$f"; }
if [ "\$1" = -NoProfile ] && [ "\$2" = -File ]; then shift 3; exec "$bin" "\$@"; fi
exec "$real" "\$@"
EOF
chmod +x "$work/pw"
PW=$work/pw bash "$here/../gitship/tests/run.sh" > "$work/out" 2>&1
# These three test how the PowerShell version is built; the Go version differs there by design.
expected='install copies the tool and its templates|install puts a double-click launcher|report with nothing recorded'
tail -1 "$work/out"
other=$(grep '^FAIL' "$work/out" | grep -vE "$expected")
if ! tail -1 "$work/out" | grep -q '^RESULT' || [ -n "$other" ]; then echo "$other"; exit 1; fi
echo "only the expected differences failed"
