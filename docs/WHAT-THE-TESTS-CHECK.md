# What the automatic checks do

> These checks were written for the 1.x script. GitHub now also runs them against the 2.x program (`go/suite.sh`), where
> three differ on purpose. Features added in 2.x are covered by the tests described in [TESTING.md](TESTING.md).

gitship comes with **189 automatic checks** (`gitship/tests/run.sh`). This page explains, in plain words, what they are, how they work, and what each one checks. It was written from a real run of version 1.3.0; 52 of the checks are new in that version and are marked **(new)**.

## The idea

A check is one sentence that must be true. For example: *"setup refuses a Stripe live key"*. To test it, the test program builds a small pretend project, makes gitship set it up, and then looks at what happened: which files exist, what was printed, what git recorded. If the sentence is true the check prints `PASS`, otherwise `FAIL`. All the checks together are the safety net: when someone changes gitship, the checks tell them straight away if something that used to work has broken.

## How it is done safely

- Everything happens in a temporary folder (`/tmp/gitship-test`) that is thrown away and rebuilt on every run. Your own projects are never touched.
- Git is the real git. **GitHub is pretend**: a local folder stands in for it, and a small fake `gh` command answers gitship's questions and writes down what it was asked. So no internet, no account and no real repository is involved.
- Git is told to ignore your own git settings (the tests give it an empty home folder), so they cannot change the result.
- Each check prints one line, `PASS` or `FAIL`, and the run ends with the totals. Any `FAIL` makes the run exit with an error.

## What the checks cannot prove

- **The real GitHub.** The first real `setup` is the real test. Nothing is created until you confirm.
- **Windows and Windows PowerShell 5.1.** The checks run on Linux with PowerShell 7. The code is written to the PowerShell 5.1 rules, but only a run on Windows shows it for sure. [TESTING.md](TESTING.md) has a step-by-step Windows checklist.
- **Things only a person can judge**, such as whether a message is easy to understand. The *Better view or wording* issue form is for that.

## The checks, by section

| Section | What it covers | Checks |
|---|---|---|
| A | It looks at a project and sets it up | 14 |
| B | The files it writes for GitHub are valid | 9 |
| C | It creates the GitHub repository | 11 |
| D | It publishes versions | 15 |
| E | Releases for other kinds of project | 8 |
| F | The safety scan | 15 |
| G | The release script that runs on GitHub | 5 |
| H | The helper commands | 8 |
| I | The everyday commands | 24 |
| J | The menu and the plain-language guide | 19 |
| K | It asks which project | 14 |
| L | The run log and the report (new in 1.3.0) | 12 |
| M | The settings screen (new in 1.3.0) | 27 |
| N | Fixes in 1.3.1 | 8 |
| | **Total** | **189** |

### A. It looks at a project and sets it up

`gitship init` examines a folder and writes the standard files (settings, ignore list, CI, release workflow, security policy, changelog). These checks make sure it recognises each kind of project, fills in the right settings, never overwrites anything you already have, and keeps secrets out of the ignore list.

- go: type, version file and checks detected
- go: required check name is the CI job name
- go: standard files created
- go: ci uses go, dependabot has gomod, no placeholder left
- go: branch name filled into the workflow
- .gitignore keeps secrets out
- second init changes nothing and keeps edited files
- node: both package files hold the version; checks from scripts
- python: version in pyproject, no tests so no checks, pip in dependabot
- apps script: VERSION constant found, syntax-check workflow
- VERSION file project is understood
- no version file: tags only
- existing .gitignore is extended, not replaced
- own workflows are kept, no CI added, required checks stay empty

### B. The files it writes for GitHub are valid

The automatic GitHub Actions files gitship creates (CI and releases) are run through `actionlint`, the standard checker for those files, for every kind of project. Without `actionlint` installed, these checks only confirm that the files are created.

- actionlint: go ci.yml + release.yml
- actionlint: node ci.yml + release.yml
- actionlint: py ci.yml + release.yml
- actionlint: gas ci.yml + release.yml
- actionlint: ver ci.yml + release.yml
- release.yml tag filter follows tagPrefix
- release script is valid Python
- apps script CI: good project passes json + syntax + conflict-marker checks
- apps script CI: a syntax error is caught

### C. It creates the GitHub repository

`gitship setup` makes the first commit, the repository, the branch rules and the security settings. These checks cover the happy path, a project that is already set up, and what happens when something is missing.

- setup finishes
- one first commit
- branch is main and reached GitHub
- commit identity from the GitHub account (private e-mail)
- repo named after the folder, public
- protection waits for the generated CI job
- security features switched on
- all generated files are in the first commit
- second setup run is harmless and creates nothing again
- -Private and -Name are used
- -Path works from another folder

### D. It publishes versions

`gitship release` bumps the version, updates the changelog, makes the tag and sends it. These checks cover patch, minor and major versions, and every reason it must refuse (unsaved changes, wrong branch, failing checks, a version that already exists).

- first release without a changelog section is refused
- release current publishes the version already in the code
- dry run: shows the plan, nothing changed
- answering no to the question changes nothing (no changelog edit, no commit, no tag)
- patch release: code, changelog, commit, tag, push
- the release commit is gofmt-clean
- minor -> 1.3.0, major -> 2.0.0
- refuses uncommitted changes
- refuses to release from another branch
- refuses when GitHub is ahead
- failing project checks stop the release, nothing changed
- gitship check fails on the same broken test
- gitship check passes on good code
- a hand-written changelog section is kept
- a version that is not newer than an existing tag is refused

### E. Releases for other kinds of project

The same release steps for Node.js, Python, Google Apps Script, a plain VERSION file and projects that only use tags, plus the optional command after publishing.

- node: package.json and package-lock.json both get 2.0.1, still valid JSON
- node: files that disagree stop the release
- python: pyproject version 0.3.0 -> 0.4.0
- apps script: VERSION constant updated, quotes kept
- afterRelease command ran with {tag} and {version}
- VERSION file: 0.9.0 -> 0.9.1 and newline kept
- tags-only: 'current' explains there is no current version
- tags-only: minor starts at 0.1.0, patch goes to 0.1.1

### F. The safety scan

Before the first commit and before every release gitship looks for passwords, keys and large downloads and stops if it finds any. These checks cover what must be stopped, what must not be flagged, and that a secret is never printed. Version 1.3.0 added Stripe live keys and Google `client_secret` files.

- setup refuses a Google API key in the code
- ...the secret itself is never printed
- ...and nothing was committed or created
- setup refuses a private key block
- a file listed under allow passes
- .env and credentials.json are ignored by the generated .gitignore, never committed
- a zip in the folder is refused
- a password inside a web address is caught
- odd binary files do not break the scan
- setup refuses a Stripe live key **(new)**
- ...the Stripe key itself is never printed **(new)**
- a Stripe publishable key and a test key are not flagged **(new)**
- a Google OAuth client_secret file is refused (also in a project set up by an older gitship) **(new)**
- an ordinary file with client_secret in its name is fine **(new)**
- .gitignore keeps client_secret files out **(new)**

### G. The release script that runs on GitHub

`gitship-release.py` runs on GitHub when a version tag is pushed. These checks make sure a good tag publishes and a wrong one is refused.

- good tag: publishes with notes from the changelog
- tag that does not match the version files is refused
- a tagged commit that is not on main is refused
- build command and artifacts are attached
- a build that produces no files stops the release

### H. The helper commands

`doctor` (is my computer ready), `status` (where things stand), `install` and `help`.

- doctor reports the project and GitHub connection
- status shows where things stand, saves, published versions and GitHub runs
- help lists the commands, grouped by situation
- release without a kind explains the choices
- release before init points to gitship init
- install copies the tool and its templates
- the installed copy works (finds its templates)
- PowerShell parses the script without errors

### I. The everyday commands

`save`, `start`, `finish`, `sync` and `undo`: what each one does, and that each one asks first and refuses to do something unsafe.

- save: commits with the message and sends it to GitHub
- save: lists the changed files in plain words
- save with nothing changed says so
- save without a description is refused (with -Yes)
- save asks what kind of change it is and adds feat:
- save asks for the description when none is given
- save stops on a secret and commits nothing
- start makes change/login-page-fix
- start refuses while a separate copy is open
- save on the separate copy sends that copy to GitHub
- finish refuses unsaved changes
- finish: asks GitHub for the review request with the first save as title
- finish: failing GitHub checks stop it and nothing is merged
- finish again: reuses the open request, waits for checks, merges
- finish: back on main, change is in the main copy, small copy gone
- finish on main explains there is nothing to finish
- sync refuses while changes are unsaved
- undo aside puts changes away, nothing deleted
- sync brings the newest changes from GitHub
- undo back returns the changes that were put aside
- undo last (not sent yet): the save is undone, the files stay
- undo last (already on GitHub): a reversing save is added and sent
- undo last refuses a published version
- undo with no choice does nothing

### J. The menu and the plain-language guide

The guided menu (grouped and adapting to the project since 1.3.0), `learn`, and the plain questions gitship asks.

- menu with a given project: shows it, suggests a step, ends cleanly when input ends
- menu: choosing 7 shows where things stand, 0 quits
- menu: a wrong number is explained
- menu: save from the menu works and the menu suggested it
- menu suggests saving when files changed
- menu in a project that is not set up suggests choice 1
- menu: the words explained
- gitship learn explains commit, branch, tag, release
- menu labels say what they do: new repository, update with a comment
- menu is grouped by situation **(new)**
- menu before setup shows only the first step, and More **(new)**
- menu after setup hides the first-time step **(new)**
- menu marks the suggested step **(new)**
- M shows every choice and offers to show fewer **(new)**
- menu: R shows the report **(new)**
- typing a hidden number still works and explains **(new)**
- setup asks the name and who may see it, then creates a private project
- release asks the kind in plain words (with the new version numbers) and publishes
- release with -Yes and no kind never guesses

### K. It asks which project

Picking a project: a pasted path, the last projects you used, a folder that does not exist yet, a folder inside a bigger project, and the Desktop icon.

- asks which project, takes a pasted path, then shows that project
- the project is remembered
- next time it is offered in the list and Enter/1 picks it
- a path in quotes (Windows 'Copy as path') works
- a wrong number is explained, the question is asked again
- a file instead of a folder is explained
- a missing folder: asks before creating, 'no' creates nothing
- a missing folder: 'yes' creates it as a brand-new project
- start a brand-new project end to end (new folder, README, repository on GitHub)
- P switches to a different project
- a folder inside a project offers the project's top folder
- the question ends cleanly when input ends
- -Path skips the question
- install puts a double-click launcher on the Desktop that opens the menu

### L. The run log and the report (new in 1.3.0)

What gitship writes to its log, that tokens, keys, your git name and e-mail, your home folder and your user name never reach the log or the report, and that `report` works in awkward situations.

- a run writes its steps to the log **(new)**
- a run that stops is recorded with its reason **(new)**
- ...and the key itself is not in the log **(new)**
- a key typed into a save message never reaches the log **(new)**
- an old long log is cut down to its newest lines **(new)**
- report with nothing recorded says so and still prints the facts **(new)**
- report shows the project type and the latest steps **(new)**
- report hides your user name and your home folder **(new)**
- report hides your git name and e-mail **(new)**
- report still works when .gitship.json is broken **(new)**
- report works outside a project **(new)**
- help lists the report command **(new)**

### M. The settings screen (new in 1.3.0)

Each setting can be changed in plain words, every change asks first, and bad input, a file gitship cannot safely rewrite, and a failed write all leave the file exactly as it was.

- settings shows every setting in plain words **(new)**
- settings ends cleanly when input ends **(new)**
- the main branch name can be changed, after saying what that does **(new)**
- a branch name git refuses is refused and nothing changes **(new)**
- answering no changes nothing **(new)**
- the changelog can be turned off **(new)**
- ...and on again **(new)**
- the version tag start can be changed **(new)**
- ...and set to nothing **(new)**
- a tag start with spaces is refused **(new)**
- the project type can be changed **(new)**
- a check can be added; quotes and backslashes survive in valid JSON **(new)**
- a check can be removed by its number **(new)**
- a line with a tab is refused and nothing changes **(new)**
- the safety scan skip list warns first, and 'no' adds nothing **(new)**
- ...and 'yes' adds it **(new)**
- release files need a build command first **(new)**
- a build command and its release files can be set **(new)**
- the build can be removed again **(new)**
- the after-publishing command can be set **(new)**
- ...and removed **(new)**
- every saved change is in the run log **(new)**
- a file with entries gitship does not know is never rewritten **(new)**
- a project that is not set up is told what to do first **(new)**
- the menu offers Settings once the project is on GitHub **(new)**
- menu: S opens the settings **(new)**
- help lists the settings command **(new)**

## Running them

You need `bash`, `git`, `go`, Node.js with `npm`, `python3` and PowerShell 7 (`pwsh`). `actionlint` is optional. It is written for Linux and macOS (and WSL on Windows). From the folder that holds `gitship`:

```bash
bash gitship/tests/run.sh
```

It takes about two minutes. With `actionlint`: `ACTIONLINT=/path/to/actionlint bash gitship/tests/run.sh`. The last line says `RESULT: N passed, 0 failed` when all is well.

## Adding a check

In `gitship/tests/run.sh` a check looks like this:

```bash
ok "what must be true, in plain words" "a command that succeeds when it is true"
```

Put it in the section it belongs to, make sure it can fail (break the code on purpose and watch it go red), and add a line for it to the list on this page. See [CONTRIBUTING.md](../CONTRIBUTING.md).

### N. Fixes in 1.3.1

- A Go project's name is ignored only at the top, so `cmd/<name>` source reaches GitHub. `save` and `init` repair the line an older version wrote, and leave other lines alone.
- `setup` and `status` run from another folder ask GitHub about the project's own folder.
