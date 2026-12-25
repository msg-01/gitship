# gitship - GitHub made easy

gitship puts any project on GitHub and helps you look after it: it saves your work, keeps it organised, checks it, and
publishes versions. **You do not need to know git.** You start it, it **asks which project** (you paste the folder path, or pick
one you used before), then it **asks what you want to do** - start a new repository, make an update with a comment, publish a version,
undo something - in plain words, and it explains what it is about to do before it does it.

It works the same for **every project**: Go, Node, Python, Google Apps Script, websites, notes, anything.

```
Which project do you want to work on?
  1  my-tool   C:\Projects\my-tool
  2  portal    D:\Work\portal
  3  Another folder - I will type or paste its path
  4  Start a brand-new project in a new folder
  5  Browse for the folder in a window
  0  Quit
Type a number, or paste the folder path [1]

=== gitship ===
  Project      : my-tool  (Go)
  Folder       : C:\Projects\my-tool
  GitHub       : https://github.com/you/my-tool
  Working on   : main (the main copy of your project)
  Not saved    : 3 file(s) changed since your last save
  Sent         : everything is on GitHub

  Every day
   2  Make an update - save my changes with a comment and send them to GitHub   <- suggested
   3  Start a new change on a separate copy
   4  Finish my change (add it to the main copy)
   6  Get the latest from GitHub
  Versions
   5  Publish a new version
  This project
   7  See what is going on
   8  Undo something
   9  Check my project for problems
   S  Settings - change how gitship treats this project

   M  More choices
   P  Work on a different project
   0  Quit
  Suggested right now: 2
```

The menu shows what fits your project right now (a project that is not on GitHub yet sees just the first step), always tells you what it suggests next, and **M** shows every choice. Nothing is changed until you confirm.

---

## 1. Set up your computer (once, about 5 minutes)

**Step 1 - install two free programs.** Open PowerShell (press the Windows key, type `powershell`, Enter) and paste:

```
winget install Git.Git
winget install GitHub.cli
```

Then close the window and open a new one.

**Step 2 - install gitship.** Unzip this package anywhere and double-click **`install.cmd`**.
It puts a **gitship** icon on your Desktop - that is how you start it from now on (or type `gitship` in a new PowerShell window).

> If Windows says "Windows protected your PC", click *More info*, then *Run anyway* - that is normal for a file you downloaded.

**Step 3 - check everything.** Open a new PowerShell window and type:

```
gitship doctor
```

It lists what is ready and what is not, and gives the exact command to fix anything marked `FAIL`.
If it says you are not signed in to GitHub, type `gh auth login --web` - a browser opens and you sign in there.
**Your password or token is never typed into gitship** (and never paste one into a chat or a file).

You need a free GitHub account: <https://github.com/signup>.

## 2. Put a project on GitHub (once per project)

Double-click the **gitship** icon on your Desktop (or type `gitship`). It asks:

> **Which project do you want to work on?**

- **Paste the folder path.** In File Explorer: right-click the project folder, choose *Copy as path*, paste it here
  (quotes are fine). On Windows you can also choose *Browse for the folder in a window*.
- **A folder that does not exist yet?** It offers to create it as a brand-new project - that is how you start a new repository from scratch.
- **Next time** your projects are in the list: just press Enter (or the number). It remembers your last 8.

Then choose **1  Start a new GitHub repository for this project**. It will:

1. look at your project and tell you what it found;
2. add the standard files a project should have (a `.gitignore` that keeps passwords out, automatic checks, a security note,
   a README if there is none) - **nothing you already have is changed**;
3. scan your files for **passwords, keys and tokens** and stop if it finds any (see "Safety" below);
4. ask the name and **who may see it** (everyone / only you), then create the project on GitHub and send the files;
5. switch on GitHub's protections (security alerts, secret scanning, safety rules for the main copy).

Prefer a window-free shortcut? Drag a project folder onto **`Drop a project folder here.cmd`** - it skips the question and opens that project.
Working on several projects in one sitting? Choose **P** in the menu to switch.

## 3. Every day

There are two ways to work. Pick the one you like - you can mix them.

**The simple way - make an update with a comment** (menu choice 2, or in one line)

```
gitship save "what I did"
```

It shows which files changed, checks them for passwords, saves them with your note, and sends them to GitHub.
Do it as often as you like. Run `gitship save` alone and it will ask you what you changed.

**The safe way - one change at a time on a separate copy** (recommended for bigger changes)

```
gitship start "login page fix"     begin a change on a separate copy - the main copy stays untouched
gitship save "what I did"          save as often as you like
gitship finish                     GitHub checks your change, then it joins the main copy
```

`finish` waits for GitHub's checks (usually 1-3 minutes). If a check finds a problem your change is **not** added, and it tells
you what to do. If it passes, the change joins the main copy and your folder is back on it, ready for the next change.

**Other everyday commands**

| Command | What it does |
|---|---|
| `gitship sync` | get the newest changes from GitHub (for example if you work on two computers) |
| `gitship status` | where things stand: unsaved files, your latest saves, published versions, GitHub's checks |
| `gitship check` | look for problems (passwords, big files, your project's tests) without saving anything |
| `gitship settings` | change how gitship treats this project, in plain words (menu **S**) |
| `gitship learn` | the words explained |

## 4. Publish a version

When something is ready for other people:

```
gitship release minor -DryRun     practice first - shows exactly what would happen, changes nothing
gitship release minor             do it
```

Or choose **5** in the menu - it asks what kind of release this is, and shows the new number:

| Kind | Example | Use it for |
|---|---|---|
| `patch` | 1.2.3 -> 1.2.4 | small fixes |
| `minor` | 1.2.3 -> 1.3.0 | a new feature |
| `major` | 1.2.3 -> 2.0.0 | a big change - things now work differently |
| `current` | 1.2.3 | publish the version already written in the project (the very first release) |

Before publishing it makes sure everything is in order (right place, nothing unsaved, up to date with GitHub), scans for
secrets, runs your project's tests, then: writes the new number into your files, adds the changes to `CHANGELOG.md`
(from your saves - or keeps the text if you wrote it yourself), labels that point `v1.3.0` and sends it to GitHub.
GitHub then builds your downloads and publishes the release by itself. If anything is wrong, it stops **before** changing anything.

A project with no version number yet starts with `gitship release minor` (0.1.0) or `gitship release major` (1.0.0).

## 5. Made a mistake?

`gitship undo` (or menu **8**) - nothing is ever thrown away:

| | |
|---|---|
| `gitship undo aside` | put your unsaved changes aside, safely (to get a clean start) |
| `gitship undo back` | bring those changes back |
| `gitship undo last` | undo your last save. If it is only on your computer, your files stay as they are; if it is already on GitHub, a new save that reverses it is added (nothing is lost). A published version cannot be undone this way |

## 6. The words, in plain language

`gitship learn` prints this any time.

- **git** - remembers every version of your files, so you can go back and see what changed.
- **GitHub** - a website that keeps a copy of your project online (backup, history, sharing).
- **save** (a "commit") - a snapshot of your files with a short note.
- **send** (a "push") / **get** (a "pull") - copy saves to GitHub / copy newer saves from GitHub.
- **main copy** (the "main branch") - the official, working version of your project.
- **separate copy** (a "branch") - a safe place to try a change without touching the main copy.
- **review request** (a "pull request") - asking GitHub to add your separate copy to the main copy after checking it.
- **checks** (called "CI") - tests GitHub runs by itself on every change.
- **version** - a number like 1.2.3: first = big change, second = new feature, third = small fix.
- **release / tag** - a published version on GitHub / the label that marks it in the history.

## 7. Safety: passwords, keys and big files

Before the first save and every save and release, gitship reads the files it is about to send and **stops** if it finds:
- files that normally hold secrets (`.env`, `.clasprc.json`, `*.pem`, `id_rsa`, `credentials.json`, service-account and Google `client_secret` files ...);
- text that looks like a secret: private keys, AWS keys, GitHub / Slack / Google tokens and API keys, Stripe live keys, `sk-` keys, a password inside a web address;
- downloads (zip, exe, dmg, msi ...) and files over 10 MB - those belong in GitHub Releases, not in the project.

It tells you the file and line - **never the secret itself**. The generated `.gitignore` already keeps the usual secret files out.
If a flagged line is harmless (a test example), add that file under `"allow"` in `.gitship.json`.

**If a secret was ever sent to GitHub:** revoke it at the provider first (it is exposed whatever you delete), then remove it.
For Google Apps Script: never commit `.clasprc.json` (your login); keep keys in Script Properties.

## 8. Every kind of project

`gitship` looks at your project and writes a small settings file, `.gitship.json`. **You normally never need to open it.**
It knows:

| Project | How it is detected | What it does for it |
|---|---|---|
| Go | `go.mod` | version in a `const version = "..."` line; checks: formatting, vet, tests; CI: the same on GitHub |
| Node.js | `package.json` | version in `package.json` (and `package-lock.json`); checks from your `lint`, `test`, `build` scripts |
| Python | `pyproject.toml`, `setup.py`, `requirements.txt` | version in `pyproject.toml`; tests with pytest if you have tests |
| Google Apps Script | `.clasp.json` or `.gs` files | version in a `const VERSION = '1.0.0'` line if you have one; CI checks JSON, JavaScript syntax and conflict markers |
| anything else | - | version in a `VERSION` file, or just kept as labels (tags); CI checks conflict markers and huge files |

Want something different (another test command, a build, a deploy after publishing)? Edit `.gitship.json`:

| Field | Meaning |
|---|---|
| `checks` | commands run before every release and by `gitship check` (`go-fmt` is built in) |
| `versionFiles` | where the version number is written: `{ "path": "...", "pattern": "..." }` with exactly one `(group)` around `1.2.3`; empty = versions live in tags only |
| `build` | for the release: `{ "command": "make dist {version}", "artifacts": ["dist/*"] }` - the files attached to the release |
| `afterRelease` | a command run on your computer after publishing; `{version}` and `{tag}` are replaced. For Apps Script: `clasp push && clasp deploy --description "{tag}"` (needs clasp; not tested by gitship) |
| `allow` | files the safety scan should skip |
| `requiredChecks` | names of the GitHub checks that must pass before a change joins the main copy (generated CI: `Checks`) |
| `branch`, `tagPrefix`, `changelog`, `description` | main copy name (`main`), label prefix (`v`), keep `CHANGELOG.md` (`true`), project description |

If you already have your own GitHub workflows, they are kept - then list their job names under `requiredChecks` (or leave it empty).

## 9. If something goes wrong

| You see | Do this |
|---|---|
| `gitship` is not recognised | use the Desktop icon, or open a **new** PowerShell window after installing, or run `install.cmd` again |
| `git` / `gh` not recognised | `winget install Git.Git` and `winget install GitHub.cli`, then a new window |
| "running scripts is disabled" | you started `gitship.ps1` directly - type `gitship` (the shortcut) instead |
| "Possible secrets - nothing was saved" | open the file and line it names, move the secret out; if it is a harmless example, add the file to `allow` |
| "Say what you changed" | add a note: `gitship save "what I did"` |
| "GitHub could not create the project" | the name is taken: choose another name when it asks |
| "Could not set the branch rules" | a private project on a free GitHub plan cannot have them - make it public or upgrade |
| "GitHub found a problem with the change" | open the review request link, see which check failed, fix it, `gitship save`, `gitship finish` again |
| "GitHub has newer changes" | `gitship sync`, then try again |
| the first GitHub check run is red | normal once: open the run, read the failing step, fix it on a separate copy |
| something else went wrong, or looks like a bug | run `gitship report` (menu **M**, then **R**). It copies one block you can paste into an issue on the project's GitHub page. Your name, passwords and keys are left out - read it before you paste |

Uninstall: delete `%LOCALAPPDATA%\gitship` and remove that folder from your user PATH.
On macOS/Linux use PowerShell 7: `pwsh gitship.ps1`.

## 10. What has been tested - and what has not

Tested (181 automatic checks in `tests/run.sh`, plus the workflows checked with `actionlint`): finding the project type and creating
the files for Go, Node, Python, Apps Script, VERSION-file and tag-only projects; setting up against a stand-in for GitHub (the real
GitHub CLI's options were checked against its own help); save, start, finish (including GitHub's checks failing), sync, undo (all
three kinds), the menu and the which-project question (pasted paths, quoted paths, recent projects, a missing folder, a brand-new project, a folder inside a project, switching project, wrong numbers, input ending), the plain-language questions, every refusal
(secrets, downloads, unsaved changes, wrong place, GitHub ahead, failing tests, existing label, disagreeing version files), the release
script that runs on GitHub, and a run on a real Go project. Version 1.3.0 adds checks for the run log and report (including that your name and secrets are left out), the settings screen (including that a failed write puts the old file back) and the adapting menu.

**Not tested:** against the real GitHub (the first `setup` is the real test - nothing is created until you confirm), and in Windows
PowerShell 5.1 at run time (written to be compatible; syntax-checked in PowerShell 7). The run log, the report's clipboard copy and the hiding of Windows-style folder paths have only been run on Linux. If something looks odd, tell me what you
typed and what you saw and it gets fixed the same way.

## Files

`install.cmd` one-click install (puts the gitship icon on your Desktop) - `Start gitship.cmd` double-click to start - `gitship.cmd` the shortcut for the terminal - `Drop a project folder here.cmd` drag a folder onto it -
`gitship.ps1` the tool - `templates/` the CI and release workflows and security files it copies into projects (edit them if you like) -
`tests/` the test suite - `CHANGELOG.md`.
