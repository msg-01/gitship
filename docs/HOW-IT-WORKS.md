# How gitship works (technical reference, v1.3.1)

> Written for the 1.x PowerShell version. The 2.0 program behaves the same; this page has not been rewritten yet.

## Files
```
gitship/
  gitship.ps1                 the tool (one PowerShell file, ~1839 lines; Windows PowerShell 5.1 compatible, runs in PowerShell 7 too)
  gitship.cmd                 terminal shortcut:  powershell -NoProfile -ExecutionPolicy Bypass -File gitship.ps1 %*
  Start gitship.cmd           double-click: opens the menu, then waits (pause)
  Drop a project folder here.cmd   drag a folder onto it: opens the menu for that folder (skips the "which project" question)
  install.cmd                 double-click: runs `gitship.ps1 install`
  templates/                  files that `init` copies into projects (the person can edit them)
    ci-go.yml ci-node.yml ci-python.yml ci-appsscript.yml ci-generic.yml   GitHub CI, one job called "Checks"
    release.yml               runs on a version tag; calls .github/gitship-release.py
    gitship-release.py        the release logic that runs ON GitHub (Python 3)
    PULL_REQUEST_TEMPLATE.md  SECURITY.md
  tests/run.sh  tests/bin/gh  the test suite and a fake GitHub CLI
  README.md  CHANGELOG.md
```
Written outside the project: only two files in `%LOCALAPPDATA%\gitship` (Windows) or `~/.config/gitship`: `projects.json` (the recent-projects list) and `gitship.log` (the run log, see below).
Inside the project gitship writes `.gitship.json` and the standard files; git's local config gets `user.name` / `user.email` if unset.

## Start-up
`gitship.ps1 [command] [kind] [-Path dir] [-Name x] [-Message text] [-To dir] [-Private] [-DryRun] [-Yes]`
Commands: `menu` (default) `help learn install doctor init setup save start finish sync undo check release status report settings`.
The second positional value (`$Kind`) is the release kind, the change name for `start`, the comment for `save`, or what to undo.
The **project folder** (`$script:Root`) is: for `init` / `setup` the exact `-Path`; for `menu` without `-Path` it is chosen by the
question below; for everything else the nearest folder (starting at `-Path`, upwards) that contains `.gitship.json` or `.git`.

## "Which project?" (ChooseProject, runs when the menu starts without -Path)
1. Options: this folder (only if it already looks like a project and is not in the list), the recent projects (max 8, newest
   first, folders that no longer exist are dropped), "Another folder", "Start a brand-new project in a new folder", and on Windows "Browse".
2. The person types a number or pastes a path. `CleanPath` strips quotes, expands `~` and environment variables.
3. `UsePath`: a file is refused; a folder that does not exist is created after asking (or without asking for "brand-new");
   `ProjectTop`: a folder inside a git repository offers the repository's top folder.
4. `RememberProject` writes the list as a JSON array (own writer). Enter picks option 1 when it is a project.
5. `BrowseFolder` uses `System.Windows.Forms.FolderBrowserDialog` in try/catch (Windows only; **not tested** - falls back to "paste the path").
`-Path` given -> the question is skipped. End of input -> returns without choosing.

## The menu (DoMenu)
Loop: `ProjectState` (is it a repo, remote, branch, number of changed files, saves not yet sent, last tag) -> `ShowState` -> the choices -> `Suggest` (1 if not on GitHub; 2 if unsaved/unsent; 4 if on a separate copy with nothing pending; else 3) -> read a key -> run the action inside try/catch (a failure prints "Problem: ..." and returns to the menu) -> "Press Enter to go back".
The choices come from one table, `$script:MenuItems` (key, group, text, `when`). `MenuVisible` decides what is shown: `setup` items only before the project is on GitHub, `github` items only after, `more` items only after `M`. Groups are Every day / Versions / This project / Help; the suggested key gets `<- suggested`. A key never changes meaning between versions of the menu, and a choice that is not shown can still be typed (the action explains what to do first).
`M` shows or hides the rest of the choices, `R` runs the report, `S` the settings, `P` switches project, `0`/`q` quits. Input is read with `[Console]::In.ReadLine()` (not `Read-Host`) so the **end of piped input is detectable** (`$script:Eof`) and the loop ends instead of repeating.

## Settings file `.gitship.json`
| Field | Default | Meaning / validation |
|---|---|---|
| `type` | `generic` | `go node python appsscript generic`: picks the CI template |
| `branch` | `main` | the main branch |
| `tagPrefix` | `v` | tags are `<prefix>1.2.3` |
| `changelog` | `true` | maintain `CHANGELOG.md` |
| `description` | `` | repository description for `gh repo create` |
| `versionFiles` | `[]` | `[{ "path", "pattern" }]`; pattern = .NET/Python-compatible regex with **exactly one group** around `x.y.z` (validated on load); all files must agree; empty = versions live in tags only |
| `checks` | `[]` | command lines run before a release / by `check`; `go-fmt` is built in (fails when `gofmt -l .` prints files) |
| `requiredChecks` | `[]` | CI job names branch protection waits for (generated CI: `Checks`); empty when the project has its own workflows |
| `build` | none | `{ "command": "...{version}...", "artifacts": ["dist/*"] }`, used by the release script on GitHub |
| `afterRelease` | `` | command run locally after a release is pushed; `{version}`, `{tag}` replaced; failure only warns |
| `allow` | `[]` | wildcard paths skipped by the secret and download guards |
The file is written by `WriteConfig` (own JSON writer, because Windows PowerShell 5.1's `ConvertTo-Json` escapes `'` and `<`), read with `ConvertFrom-Json`.

## Project detection (DetectProject) - first match wins
Every kind of project is one entry of the table `$script:Types` (id, name, CI template, Dependabot ecosystem, `.gitignore` lines, a `detect` block and a `fill` block that sets the version files and checks). `TypeName`, `IgnoreFor`, `DependabotFor`, `CiTemplateFor` and `DetectProject` all read it. To add a kind of project: one entry in the table and one `templates/ci-<id>.yml`.
| Order | Found | type | versionFiles | checks |
|---|---|---|---|---|
| 1 | `go.mod` | go | first non-test `.go` file with `^\s*(const\|var)\s+version\s*=\s*"x.y.z"` | `go-fmt`, `go vet ./...`, `go test ./...` |
| 2 | `package.json` | node | `package.json` (+ `package-lock.json` if present): `"version"\s*:\s*"x.y.z"` | `npm run lint` / `npm test` (not the default "no test specified") / `npm run build` when those scripts exist |
| 3 | `pyproject.toml`, `setup.py` or `requirements.txt` | python | `pyproject.toml`: `^version\s*=\s*"x.y.z"` | `python -m pytest` when `test_*.py` / `*_test.py` exist |
| 4 | `.clasp.json` or a `*.gs` file | appsscript | first `.gs`/`.js` with `^\s*(const\|var\|let)\s+VERSION\s*=\s*['"]x.y.z['"]` | none |
| - | a `VERSION` file holding x.y.z (only if nothing found yet) | (any) | `VERSION` | - |
| - | nothing | generic | none (tags only) | none |
File scanning (`ListFiles`) goes 5 levels deep and skips `.git node_modules vendor dist build .venv venv __pycache__ .idea`.

## Versions
`CurrentVersion`: the version files (they must agree, else the release stops and lists them) -> else the newest `tagPrefix` tag -> else 0.0.0.
`release current` needs version files (otherwise there is no "current"); it publishes the version as written and needs a `## x.y.z`
section in CHANGELOG.md. `patch/minor/major` bump. A new version must be **newer than the newest existing tag** and its tag must not exist.
`SetVersionFiles` replaces only group 1 of the first match in each file, so formatting is untouched (verified for package.json,
package-lock.json, pyproject.toml, `.gs`, `VERSION`, Go).
`UpdateChangelog(cfg, version, lastTag, write)`: if a `## version` section exists it is **kept**; else a section is built from the
commit subjects since the last tag (without `chore: release...`); it only writes when `write` is true (the plan preview must not touch files).

## Safety scan (SecretGuard / DownloadGuard)
Files scanned: tracked + untracked-but-not-ignored (`git ls-files`, `--others --exclude-standard`); without a repo, a folder walk. `save` scans only changed files.
`.gitship.json` and paths matching `allow` are skipped; binary extensions are skipped; files over 1 MB are not content-scanned (20 000 lines max per file).
- By **file name**: `.env` (not `.env.example/.sample/.template`), `.clasprc.json`, `id_rsa/dsa/ecdsa/ed25519`, `*.pem *.p12 *.pfx *.jks *.keystore`, `credentials.json`, `service-account*.json`, `client_secret*.json`, `*.tfstate`, `.htpasswd`.
- By **content**: private key blocks, AWS access key ids (`AKIA...`), GitHub tokens (`gh[pousr]_...`, `github_pat_...`), Slack tokens, Google API keys (`AIza...`), Google access tokens (`ya29....`), OAuth `"refresh_token"` values, `sk-` / `sk-ant-` keys, Stripe live keys (`sk_live_...`, `rk_live_...`), passwords inside web addresses (`://user:pass@`).
- The message lists `file:line - looks like <kind>`; **the matched text is never printed**.
- DownloadGuard: `zip exe tar.gz tgz dmg msi iso 7z rar` and any file over 10 MB.
Both guards stop the action (setup, save, release, check).

## init (DoInit) - creates only what is missing
`.gitship.json` (after one confirmation), `.gitignore` (type-specific; an existing one only gets the missing secret patterns appended),
`.gitattributes`, `README.md` (only when no README* exists), `.github/workflows/ci.yml` (from the type's template, `__BRANCH__` filled) unless any
workflow already exists, `.github/workflows/release.yml` + `.github/gitship-release.py` unless a `release*.yml` exists, `.github/dependabot.yml`
(github-actions + gomod/npm/pip by type), `.github/PULL_REQUEST_TEMPLATE.md`, `SECURITY.md`, `CHANGELOG.md` (when `changelog` is true).
`requiredChecks` becomes `["Checks"]` only when gitship generated the CI; with the person's own workflows it stays empty.

## setup (DoSetup)
1. `gh auth status`; if not signed in, `gh auth login --web --git-protocol https` (browser).
2. `DoInit` (idempotent). 3. `git init -b <branch>` if the folder is not a repository.
4. If `user.name`/`user.email` are unset: from `gh api user` -> name (or login) and `<id>+<login>@users.noreply.github.com` (repository-local config only).
5. If there are no commits: SecretGuard + DownloadGuard, `git add -A`, commit "Initial commit". Rename the branch to `branch` if needed.
6. If there is no `origin`: ask the name (default: folder name, characters outside `A-Za-z0-9._-` become `-`) and public/private (`-Name`, `-Private`, `-Yes` skip the questions),
   confirm, `gh repo create <name> --public|--private [--description] --source <folder> --remote origin --push`. Else `git push -u origin <branch>`.
7. Settings via `gh` (each failure is only a warning - plan or account limits): `gh repo edit` (`--delete-branch-on-merge --enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false --enable-wiki=false`),
   `PUT vulnerability-alerts`, `PUT automated-security-fixes`, `PUT private-vulnerability-reporting`, `PATCH` secret scanning + push protection,
   and `PUT branches/<branch>/protection` with: pull request required (0 approvals), `required_status_checks` = `requiredChecks` (or none), `enforce_admins` **false**,
   linear history, no force-push, no deletion, conversations resolved.

## Everyday commands
- **save**: needs a set-up project; lists changed files (new/changed/deleted), safety scan on them, comment from the argument / `-Message` / a question; if the comment has no
  `feat:`/`fix:`/`docs:`... prefix (and not `-Yes`) asks what kind of change it is and adds the prefix; `git add -A`, `git commit`, `git push -q -u origin <branch>` (failure: "saved on this computer, try sync").
  Also sends earlier unsent saves. With no changes it says so (and still sends unsent saves).
- **sync**: refuses with unsaved changes; `git fetch`; `git pull --rebase` when the branch has an upstream.
- **start "name"**: only from the main branch; `change/<slug>` (lowercase, non-alphanumerics -> `-`, max 40); `git pull --ff-only` first; `git switch -c`.
- **finish**: from a `change/...` branch; refuses unsaved changes; pushes; PR title = comment/argument or the first save's subject, body = list of the saves;
  `gh pr view` -> reuse or `gh pr create --base <branch> --title --body`; if `requiredChecks` is not empty waits (`gh pr checks`, retries while "no checks reported", then `--watch --fail-fast`);
  `gh pr merge --squash --delete-branch`; switches back to main, `git pull --ff-only`, deletes the local branch.
- **undo aside**: `git stash push -u -m "gitship <time>"`; **back**: `git stash pop` (clash -> the stash stays); **last**: refuses a commit that carries a tag; unpushed -> `git reset --soft HEAD~1` (files stay);
  pushed -> `git revert --no-edit HEAD` + push. Asks first. Nothing is deleted.
- **status**: state, last 6 saves, last 3 tags, `gh run list`, `gh release list`. **check**: safety scan, `checks`, DownloadGuard. **doctor**: git, gh, sign-in, commit name, config, remote.

## release (DoRelease)
Kind from the argument or a plain-words question (shows the new numbers; with `-Yes` and no kind it **never guesses**).
Preconditions: on `branch`, nothing uncommitted, `origin` exists, GitHub not ahead (`git fetch`, behind count). Then version rules above.
Prints the **plan** ("This is what will happen" / "Practice run" with `-DryRun`), runs DownloadGuard + secret scan + `checks`, asks, then:
writes version files + changelog, commits `chore: release v<x>` (only if something changed), annotated tag, `git push -q --atomic origin <branch> <tag>`, runs `afterRelease`.
**On GitHub** (`release.yml` -> `.github/gitship-release.py`): the tag must start with `tagPrefix`, the tagged commit must be on `origin/<branch>`, every version file must show the tag's version,
notes = the CHANGELOG section (else GitHub's generated notes), optional `build.command` (`{version}` replaced) and `build.artifacts` (globs; none found = stop),
`gh release create <tag> <files> --title "<repo> <version>" <notes> --verify-tag`.

## Run log and report
`LogLine` appends one line per step to `gitship.log` in the data folder: `RunGit`, `TryGh` and the direct `gh` / `git` action calls call `LogStep` (`ok` or `FAIL` plus the exit code), `Warn` logs warnings and the top-level `catch` logs `FAILED: <message>`. Quiet look-ups are not logged. `LogStart` writes a header per command (not for help, learn and report) and cuts the file to its last 400 lines once it passes 200 KB. Logging is wrapped in try/catch so it can never stop a command.
`Redact` runs on every line before it is written and on the whole report: secret patterns (the same `$script:SecretContentRules` the safety scan uses) become `[removed]`, the value after `user.name` / `user.email` becomes `[hidden]`, the home folder becomes `%USERPROFILE%` and the user name becomes `[user]` (not for generic names such as `root`).
`gitship report` (`ReportText`) prints versions (gitship, PowerShell, system, git, gh and whether it is signed in), the project type, whether the folder is on GitHub and the last 25 log lines. It copies the text with `Set-Clipboard` and says so only when reading the clipboard back returns the same text.

## Settings (DoSettings)
`gitship settings` (menu `S`) needs a `.gitship.json`. It refuses when the file has entries outside `$script:ConfigKeys` (rewriting would lose them). Each choice explains what it changes and asks; typed values go through `OneLine` (no control characters, 300 characters at most) and are checked (`git check-ref-format --branch` for the branch, letters, numbers and `._-` for the tag start). `SaveSettings` keeps a copy of the old file, writes with `WriteConfig`, reads it back with `LoadConfig` and puts the old file back if that fails. `versionFiles` and `description` are shown but not edited here. Every saved change goes to the run log.

## install (DoInstall)
Copies `gitship.ps1`, the three `.cmd` files, README, CHANGELOG and `templates/` to `%LOCALAPPDATA%\gitship` (or `-To`); on Windows adds that folder to the **user** PATH,
runs `Unblock-File`, and writes a Desktop launcher `gitship.cmd` containing the absolute path (folder from `[Environment]::GetFolderPath('Desktop')`, overridable by env `GITSHIP_DESKTOP`).

## Compatibility rules the code follows (Windows PowerShell 5.1)
No `&&`, `||`, `??`, `?.`, ternary; `Join-Path` with two arguments; no `2>&1` on native commands while `$ErrorActionPreference = 'Stop'` (stderr would turn into errors) - `2>$null` / `*> $null` instead;
a function that returns a value must not leave stray output (`InShell` pipes the command to `Out-Host`); helper named `RunGit`, never `Git` (PowerShell command names are case-insensitive and a function wins over the program);
files are written as UTF-8 **without** BOM; no empty-string arguments to native commands; `$LASTEXITCODE` checked after every native call that matters.
