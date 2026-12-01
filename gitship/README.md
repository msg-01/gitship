# gitship

Puts **any project** on GitHub and publishes versions of it - with checks and safety built in.
It does the boring, easy-to-get-wrong parts for you: creating the repository, the protections, the CI, the version
number, the changelog, the tag, the release.

Works with Go, Node, Python, Google Apps Script (clasp), or anything else (plain files, HTML, notes) - it looks at the
project, writes a small `.gitship.json`, and you can edit that file.

| Command | What it does |
|---|---|
| `gitship install` | puts gitship on your computer so `gitship` works in every folder (once) |
| `gitship doctor` | checks your computer is ready: git, GitHub CLI, signed in, name on commits |
| `gitship init` | looks at the project, writes `.gitship.json` and the standard files that are missing |
| `gitship setup` | creates the GitHub repository, pushes, switches on branch rules and security features |
| `gitship check` | runs the project's checks and the secret scan |
| `gitship release current` | publishes the version already written in the project (the first release) |
| `gitship release patch` / `minor` / `major` | `1.2.3` -> `1.2.4` / `1.3.0` / `2.0.0`: checks, version, changelog, tag, push |
| `gitship status` | branch, last commits, tags, GitHub runs and releases |

Add `-DryRun` to a release to see what it would do without changing anything, `-Yes` to skip the questions,
`-Private` to `setup` for a private repository, `-Name x` to choose the repository name (default: the folder name),
`-Path folder` to run it on another folder.

---

## 1. Set up your computer (once)

**a) Install git and the GitHub CLI.** Open PowerShell or Command Prompt and run:

```
winget install Git.Git
winget install GitHub.cli
```

Close the window and open a new one (so the new programs are found).

**b) Install gitship.** Unzip this package anywhere and double-click **`install.cmd`**
(or in a terminal inside the folder: `gitship.cmd install`). It copies gitship to `%LOCALAPPDATA%\gitship` and adds it to
your PATH. Open a **new** terminal window afterwards.

> Windows may show "Windows protected your PC" for a downloaded `.cmd` file: click *More info*, then *Run anyway*.
> If PowerShell ever says "running scripts is disabled", you ran `gitship.ps1` directly - use `gitship` (the `.cmd`
> shortcut), which starts it in the right mode.

**c) Check everything:**

```
gitship doctor
```

Anything marked `FAIL` tells you the exact command to fix it. If it says you are not signed in, run
`gh auth login --web` - a browser window opens, you sign in to GitHub there. **Your password or token is never typed
into gitship** (and please never paste one into a chat or a file).

## 2. Put a project on GitHub (once per project)

```
cd C:\path\to\your\project
gitship init      (optional: shows what it found and writes .gitship.json - you can edit it)
gitship setup
```

`setup` (it runs `init` first if needed):
1. signs you in if necessary and sets the name on your commits from your GitHub account (the private
   `...@users.noreply.github.com` address, so your real e-mail stays hidden);
2. **scans the files for secrets and downloads** before the first commit (see "Safety" below);
3. makes the first commit, creates the repository on GitHub (public by default, `-Private` for private) and pushes;
4. switches on: protection of the main branch (changes need a pull request and green checks, no force-push),
   Dependabot alerts and security updates, secret scanning with push protection, private vulnerability reporting.

`init` creates only what is **missing** and never overwrites your files: `.gitignore` (an existing one just gets the
secret patterns added), `.gitattributes`, a CI workflow for your kind of project, a release workflow,
Dependabot config, a pull-request template, `SECURITY.md`, `CHANGELOG.md`. If you already have your own workflows
they are kept - then put their job names under `"requiredChecks"` in `.gitship.json` (or leave it empty).

## 3. Every day

```
git switch -c fix/short-name          # one branch per change
... edit, test ...
git add -A
git commit -m "fix: say why, in one line"
git push -u origin fix/short-name
```

Open the link git prints, create the **Pull Request**, wait for the green check, press **Squash and merge**. Then:

```
git switch main
git pull
```

Habits that keep the history useful:
- one logical change per commit; start the message with `fix:`, `feat:` or `docs:` - the release notes are built from these lines;
- never rewrite history that is already on GitHub (undo with `git revert <commit>`);
- never commit passwords, tokens or keys - and never commit downloads (zip, exe); they belong in Releases;
- `gitship status` any time you wonder where things stand.

## 4. Publish a version

```
gitship release minor -DryRun     # look first
gitship release minor             # then do it
```

The first time a project has a version in a file (for example `1.2.3`), publish exactly that with
`gitship release current` (it needs a `## 1.2.3` section in `CHANGELOG.md`). A project with no version number starts with
`release minor` (0.1.0) or `release major` (1.0.0).

A release: checks you are on the main branch, with nothing uncommitted, and up to date with GitHub; runs the secret scan and
your project's checks; writes the new version into the version files and a section into `CHANGELOG.md` (from your commit
messages - unless you wrote that section by hand); commits `chore: release vX.Y.Z`; tags; pushes. GitHub then builds
and publishes the release with the changelog text. If anything is wrong it stops **before** changing or pushing
anything, with a clear message.

Version rules (SemVer): `patch` = bug fixes, `minor` = a new feature, `major` = something that changes old behaviour.

## 5. What runs where

| | Where | What |
|---|---|---|
| `gitship check`, and the start of every release | your computer | secret scan, big-file/download guard, the commands under `"checks"` |
| CI workflow (`.github/workflows/ci.yml`) | GitHub, on every push to main and every pull request | the checks for your project type: Go: gofmt, vet, tests with the race detector; Node: install, lint, test, build; Python: install, tests (or a syntax check); Apps Script: JSON, JavaScript syntax, conflict markers; anything else: conflict markers and huge files |
| Release workflow (`release.yml` + `.github/gitship-release.py`) | GitHub, when a version tag is pushed | the tag is on the main branch and matches the version files; release notes; your optional build; publishes the release |
| Weekly security, Dependabot | GitHub | alerts and update proposals |

GitHub cannot test things only your own machine has (a real firewall, a phone, a Google account). Keep a short manual
checklist for those.

## 6. Safety: secrets and downloads

Before the first commit and before every release gitship reads the files that would be committed and **stops** when it finds
a file that normally holds secrets (`.env`, `.clasprc.json`, `*.pem`, `id_rsa`, `credentials.json`, service-account files,
...) or text that looks like one: private keys, AWS keys, GitHub tokens, Slack tokens, Google API keys and tokens, OAuth
refresh tokens, `sk-` keys, a password inside a web address. It prints *where* (file and line), never the secret itself.
Files bigger than 10 MB and downloads (zip, exe, dmg, msi, ...) are refused too.

The generated `.gitignore` already keeps the usual secret files out. If a flagged line is harmless (a test example), list that
file under `"allow"` in `.gitship.json`.

**If a secret was ever committed or pushed:** revoke it at the provider first (it is exposed whatever you delete), then remove it
from the code. For Google Apps Script: never commit `.clasprc.json` (your login); keep keys in Script Properties.

## 7. `.gitship.json`

Written by `gitship init`; edit it any time. All fields:

| Field | Meaning |
|---|---|
| `type` | `go`, `node`, `python`, `appsscript` or `generic` - decides the CI template |
| `branch` | the main branch (default `main`) |
| `tagPrefix` | tags look like `v1.2.3` (default `v`) |
| `changelog` | `true`: gitship maintains `CHANGELOG.md` |
| `versionFiles` | where the version number is written: a list of `{ "path": "...", "pattern": "..." }`. The pattern is a regular expression with **exactly one (group)** around `1.2.3`. All files must agree. Empty list: the version lives in git tags only |
| `checks` | commands run before every release and by `gitship check`; `go-fmt` is built in (fails when `gofmt -l` lists files) |
| `requiredChecks` | names of the CI jobs that must pass before a change may enter the main branch (the generated CI has one job called `Checks`) |
| `build` | optional, for the release workflow: `{ "command": "...{version}...", "artifacts": ["dist/*"] }` - files attached to the release |
| `afterRelease` | optional command run on your computer after a release is pushed; `{version}` and `{tag}` are replaced |
| `allow` | files the secret/download guard should skip (wildcards allowed) |
| `description` | repository description used by `setup` |

Examples (`init` writes these for you):

```jsonc
// Go
"versionFiles": [ { "path": "cmd/app/main.go", "pattern": "(?m)^const version = \"(\\d+\\.\\d+\\.\\d+)\"" } ],
"checks": [ "go-fmt", "go vet ./...", "go test ./..." ]

// Node: package.json (and package-lock.json)
"versionFiles": [ { "path": "package.json", "pattern": "\"version\"\\s*:\\s*\"(\\d+\\.\\d+\\.\\d+)\"" } ],
"checks": [ "npm test" ]

// Python
"versionFiles": [ { "path": "pyproject.toml", "pattern": "(?m)^version\\s*=\\s*\"(\\d+\\.\\d+\\.\\d+)\"" } ]

// Google Apps Script: a  const VERSION = '1.0.0';  line in one of your .gs files, and deploy after each release
"versionFiles": [ { "path": "Code.gs", "pattern": "(?m)^\\s*(?:const|var|let)\\s+VERSION\\s*=\\s*['\"](\\d+\\.\\d+\\.\\d+)['\"]" } ],
"afterRelease": "clasp push && clasp deploy --description \"{tag}\""

// anything else: no version file at all - the version is the newest git tag
"versionFiles": []
```

For Apps Script projects with no `VERSION` constant, leave `versionFiles` empty: `gitship release minor` then starts at `v0.1.0`
and tags every release. (The `afterRelease` line above needs `clasp` installed and logged in; it is not tested by gitship.)

## 8. If something goes wrong

| You see | Do this |
|---|---|
| `gitship` is not recognised | open a **new** terminal after installing; or run `install.cmd` again |
| `git` / `gh` not recognised | `winget install Git.Git`, `winget install GitHub.cli`, then a new terminal |
| "Possible secrets - nothing was committed" | open the listed file/line, move the secret out; if it is a harmless example, add the file to `allow` |
| "GitHub could not create the repository" | the name is taken: `gitship setup -Name another-name` |
| "Could not set the branch rules" | a private repo on a free plan cannot have them: make it public or upgrade |
| "The check failed" / "tests failed" | nothing was released; run the same command yourself to see why |
| "GitHub has N newer commits" | `git pull`, then run the release again |
| CI is red on the first run | normal once: open the run on GitHub, read the failing step, fix it on a branch |
| a release workflow failed after the tag was pushed | fix the cause, delete the tag (`git push --delete origin vX.Y.Z` and `git tag -d vX.Y.Z`), release again |

Uninstall: delete `%LOCALAPPDATA%\gitship` and remove that folder from your user PATH.
On macOS/Linux use PowerShell 7 (`pwsh`): `pwsh gitship.ps1 <command>`.

## 9. What has been tested - and what has not

Tested (78 checks, `tests/run.sh`): detection and files for Go, Node, Python, Apps Script, VERSION-file and tag-only projects;
setup against a stand-in for GitHub (the real GitHub CLI's flags were checked against `gh --help`); every refusal (uncommitted
changes, wrong branch, GitHub ahead, failing checks, existing tag, disagreeing version files, secrets, downloads); the release
script that runs on GitHub; all generated workflows with `actionlint`; and it was run against a real Go project.
Run the suite yourself: `bash tests/run.sh` (needs bash, git, go, node, python3, PowerShell 7).

**Not tested:** against the real GitHub (the first `gitship setup` is the real test - nothing is created before you confirm,
and `-Yes` is only for automation), and in Windows PowerShell 5.1 at run time (written to be compatible, parse-checked in PowerShell 7).
Report anything odd and it gets fixed the same way.

## Files

`gitship.ps1` the tool - `gitship.cmd` the shortcut that starts it - `install.cmd` one-click install - `templates/` the CI and
release workflows, the release script and the security files that `init` copies into projects (edit them if you like) -
`tests/` the test suite - `CHANGELOG.md`.
