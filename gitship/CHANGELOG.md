# Changelog

## 2.1.1
- The menu shows one page at a time, each headed by where you are. `0` goes back from a numbered question.
- `setup -Public` creates a public project from a script (new projects are private by default).
- The front page, the technical pages and the issue forms are up to date.

## 2.1.0
- Creating a **public** repository now checks every old save for keys first.
- Making a project public or private also works with older GitHub CLI versions.
- Project packs: a kind of project is now a folder with `pack.json` and `ci.yml`. Put your own in `my-packs` in gitship's folder.
- Rust, .NET, Java (Maven), PHP and Docker projects are recognised.
- Get a project from GitHub (`G` on the start screen, or `gitship clone`).
- History, and bring back a file (`gitship history`).
- Secret scan of every old save: offered by Check, and always before going public.
- Optional check on a plain `git push` (Settings, 13).
- Settings: make a project public or private (public is checked for secrets first), and set its short description.
- Settings for all your projects (`G` in Settings).
- Changed: new projects on GitHub are private unless you choose otherwise.

## 2.0.1
- **About screen:** `gitship about`, or `A` in Settings: version, who made it, what is new, and the project page.
- **Check for updates** there. It asks first, verifies the download, and keeps your old version so you can go back.
- Issue forms accept 2.x.

If you have 2.0.0, download this one by hand once; from then on gitship can update itself.

## 2.0.0
- Rewritten in Go as one small program for Windows, macOS and Linux. Same commands, screens and settings.
- The workflows gitship writes use actions that run on Node 24.
- `report` no longer says it copied to the clipboard when it did not.

## 1.3.1
Two fixes. Please update.
- **Go projects could leave source code off GitHub.** `init` wrote the project's name on its own line in `.gitignore`, so git ignored folders such as `cmd/<name>`. `save` and `init` now repair that line in existing projects and tell you.
- **Commands run from another folder could look at the wrong repository** (`-Path`, or a project picked in the menu). `setup` could apply its settings and branch rules to that other repository; `status` and `release` could show its information.
- 189 automatic checks.

## 1.3.0
Easier to read, safer, and ready for bug reports.
- **A menu that adapts.** Choices are grouped (Every day, Versions, This project) and only what fits the project is shown: before it is on GitHub you see the first step and More. **M** shows every choice, **R** copies a report, **S** opens Settings. Every number keeps the meaning it had in 1.2.0, and the suggested step is marked.
- **Settings screen** (`gitship settings`, menu **S**): change the project type, main branch, version tag start, changelog, checks, GitHub checks, build, release files, the after-publishing command and the safety scan skip list in plain words. Every change says what it does and asks first. The file is read back after saving (the old one is put back if it cannot be read), and a file with entries gitship does not know is never rewritten.
- **Run log and `gitship report`**: gitship keeps a short log of its steps, warnings and the error that stopped a run (`%LOCALAPPDATA%\gitship\gitship.log`). `gitship report` turns it into one block to paste into an issue. Tokens, keys, your git name and e-mail, your home folder and your user name are left out.
- **Safety scan**: also stops Stripe live keys (`sk_live_...`, `rk_live_...`) and Google OAuth `client_secret*.json` files; the generated `.gitignore` lists `client_secret*.json`.
- Every kind of project now lives in one table inside the script (no change in behaviour: the same files are written and the same text is shown).
- 181 automatic checks.

## 1.2.0
It asks which project, then what to do - no need to open a terminal inside the project.
- Starting `gitship` first asks **which project**: paste a folder path (quotes from "Copy as path" are fine), pick one of your last 8 projects (Enter picks the first), type another folder, or - on Windows - browse for it in a window.
- A folder that does not exist can be created on the spot as a brand-new project; a new empty folder gets a README and everything else, so "start a new repository" works from nothing.
- A folder inside a bigger project offers that project's top folder instead.
- Menu choice **P** switches to a different project; the menu shows the project's folder.
- Menu wording says what it does: "Start a new GitHub repository for this project", "Make an update - save my changes with a comment and send them to GitHub".
- `install` puts a double-click **gitship** launcher on the Desktop; new `Start gitship.cmd`.
- `init` adds a README.md when a project has none.
- 129 automatic checks.

## 1.1.0
Friendlier, and ready for everyday use.
- Type `gitship` for a guided menu in plain words; it shows where the project stands, suggests the next step, and asks before changing anything.
- New everyday commands: `save` (save + safety check + send to GitHub), `start` / `finish` (a change on a separate copy, checked by GitHub, then added to the main copy), `sync`, `undo` (put aside / bring back / undo the last save), `learn` (the words explained).
- `setup` and `release` ask their questions in plain language (name, who may see the project, what kind of release with the new version numbers shown) and show "what will happen" before the final question; answering no changes nothing.
- Wording everywhere moved away from git jargon; `gitship learn` explains the words that remain.
- "Drop a project folder here.cmd": drag a project folder onto it to open the menu for that project.
- Quieter output (no raw git progress lines), clearer messages when a check or a push fails.
- 115 automatic checks.

## 1.0.0
First release.
- Commands: `install`, `doctor`, `init`, `setup`, `check`, `release current|patch|minor|major`, `status`.
- Looks at the project and writes `.gitship.json`: Go, Node, Python, Google Apps Script, or anything else (version kept in a `VERSION` file or only in git tags).
- Creates the files a project is missing without overwriting anything: `.gitignore` (secret patterns are added to an existing one), `.gitattributes`, CI workflow for the project type, release workflow, Dependabot, pull-request template, `SECURITY.md`, `CHANGELOG.md`.
- `setup`: GitHub sign-in through the browser, commit identity from the GitHub account (private e-mail), first commit, repository, branch protection, Dependabot, secret scanning, private vulnerability reporting.
- `release`: checks branch, clean tree and GitHub, runs the secret scan and the project's checks, writes the version files and the changelog, commits, tags, pushes; GitHub builds and publishes. `-DryRun` shows the plan.
- Safety: secret and download scan before the first commit and before every release (never prints the secret).
