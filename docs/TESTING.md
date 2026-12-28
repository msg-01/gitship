# Testing gitship

> Written for the 1.x PowerShell version. The 2.0 program behaves the same; this page has not been rewritten yet.

## Automatic tests: `gitship/tests/run.sh`  (189 checks, all passing at v1.3.1)
A plain-words explanation of every check is in [WHAT-THE-TESTS-CHECK.md](WHAT-THE-TESTS-CHECK.md).
Needs: bash, git, go (Go projects are part of the scenarios), node + npm, python3, PowerShell 7 (`pwsh`). Optional: `actionlint`
(`ACTIONLINT=/path/to/actionlint`) to validate every generated workflow.
```
bash gitship/tests/run.sh            # PW=/path/to/pwsh if pwsh is not on the PATH
```
It works in `/tmp/gitship-test` (recreated every run), isolates git (`HOME`, `GIT_CONFIG_GLOBAL/SYSTEM` point away), puts a **fake `gh`** first on the PATH
(`tests/bin/gh`: records every call in `gh.log`, answers `auth status`, `api user`, `repo create` (creates a bare repository and pushes to it), `repo view`,
`pr view/create/checks/merge` (merge = fast-forward the bare main; `GS_FAKE_CHECKS=fail` makes the checks fail), `release create`) and a local **bare repository** as "GitHub".
Every check runs in a subshell (a test can never change the working directory of the suite); `gs` runs gitship with input closed, `gsi` / `gsc` feed typed answers.

| Section | Checks | What it proves |
|---|---|---|
| A. init looks at the project | 14 | detection and files for Go, Node, Python, Apps Script, VERSION-file, tags-only; edited files are never overwritten; an existing `.gitignore` is extended; own workflows are kept and `requiredChecks` stays empty |
| B. generated workflows are valid | 9 | `actionlint` on ci + release for 5 project kinds; no placeholder left; release script is valid Python; the Apps Script CI commands pass on a good file and catch a syntax error |
| C. setup | 11 | first commit, branch, identity, repo name/visibility, protection waits for `Checks`, security features, second run harmless, `-Private -Name`, `-Path` |
| D. releases | 15 | `current` (needs a changelog section), dry run, patch/minor/major, version/changelog/commit/tag/push, **declining changes nothing**, refusals (uncommitted, wrong branch, GitHub ahead, failing checks, tag exists, version not newer than a tag), hand-written changelog kept |
| E. other project types | 8 | Node (two files, still valid JSON), disagreeing version files stop it, Python, Apps Script (quotes kept, `afterRelease` hook), VERSION file, tags-only (`current` explained, minor starts at 0.1.0) |
| F. safety guards | 15 | Stripe live key and Google `client_secret` file (new in 1.3.0), Google key / private key / password-in-URL are caught, the secret is not printed, nothing is committed, `allow` works, `.env`/`credentials.json` ignored, zip refused, odd binary files do not break the scan |
| G. the release script that runs on GitHub | 5 | notes from the changelog, mismatching tag refused, commit not on main refused, build + artifacts attached, empty build stops the release |
| H. doctor, status, install, help | 8 | reports, status, help grouped by situation, release without kind, release before init, install copies tool + templates, installed copy works, PowerShell parses |
| I. everyday commands | 24 | save (message, kind question, description question, secret stop), start/finish (including failing checks and reuse of the open request), sync, undo aside/back/last (unpushed, pushed, published refused) |
| J. menu and guide | 19 | the grouped menu that adapts (before and after setup, `M` shows everything, `R`, the suggested marker, a hidden number still works), menu with a project, suggestions, wrong number, save from the menu, not-set-up project, words explained, plain-language questions in setup and release, `-Yes` never guesses |
| K. the menu asks which project | 14 | pasted and quoted paths, recent list, wrong number, a file, missing folder (no / yes), brand-new project end to end, `P` switches, folder inside a project, input ending, `-Path` skips the question, Desktop launcher |
| L. run log and report | 12 | the log gets steps and failures, secrets never reach it, `report` hides your user name, home folder, git name and e-mail, works without a project or with a broken settings file, an old long log is cut down |
| M. the settings screen | 27 | every setting can be changed after saying what it does; bad input, a file gitship cannot rewrite safely and a failed write all leave the file unchanged; the menu offers it |

Also verified by hand: the real GitHub CLI (`gh` 2.63.2) accepts every option gitship uses (`gh repo create/edit`, `gh api`, `gh pr create/merge/checks`, `gh release create`); `gitship check`, `setup`
and the menu were run on a copy of a real project; the PowerShell parser reports no errors. For 1.3.0 each new safety behaviour was proved by breaking the code on purpose and watching its check fail.

## Not covered by automatic tests (be honest about these)
- **The real GitHub.** Branch protection, security switches, pull requests and releases were only exercised against the fake `gh`; the real API may reject a call (gitship turns those into warnings, never a crash).
- **Windows PowerShell 5.1 at run time** (only parsed, and run in PowerShell 7). **Windows itself**: `install.cmd`, the PATH change, `Unblock-File`, the Desktop launcher, `[Environment]::GetFolderPath`, `cmd /c` for checks, backslash paths.
- **The Browse window** (`FolderBrowserDialog`).
- **The run log and report on Windows**: the log location (`%LOCALAPPDATA%\gitship\gitship.log`), the hiding of Windows-style folder paths and `%USERPROFILE%`, and the clipboard copy (`Set-Clipboard`) were only run on Linux.
- **The settings screen in Windows PowerShell 5.1** (the file is written the same way as before, but only a run on Windows shows it for sure).
- `afterRelease` with `clasp` (only an `echo` hook is tested).
- A real GitHub Actions run of the generated workflows (they are validated with `actionlint` and their commands run locally).

## Manual first-run checklist on Windows (do this once with a throw-away project)
1. `winget install Git.Git`, `winget install GitHub.cli`; new PowerShell window. Unzip, double-click `install.cmd`. Expect: "added to your PATH", "put a gitship shortcut on your Desktop".
2. New PowerShell window: `gitship doctor`. Expect all `ok`; if not signed in, `gh auth login --web` and run doctor again.
3. Make a folder `C:\Temp\gitship-test` with one text file. Double-click the Desktop icon. Expect "Which project do you want to work on?". Paste `"C:\Temp\gitship-test"` (with quotes). Expect the menu with "not on GitHub yet" and "Suggested right now: 1".
4. Choose **1**. Answer the questions: name `gitship-test`, **private**, yes. Expect: standard files created, "no secrets...", "Initial commit", repository created, protections (a private repo on a free plan shows a warning for the branch rules - that is expected).
5. Open the repository in the browser: files are there, the **Actions** tab shows a CI run. Note whether it is green.
6. Edit the text file. Menu **2**: expect the changed file listed, the safety check, the comment question, the kind question, "sent to GitHub". Check the commit on GitHub.
7. Put a fake key in a new file (`const k = "AIza" + 35 letters`) and choose **2**: expect it to stop and name the file/line without printing the key. Delete the file.
8. Menu **S** (or `gitship settings`): turn **Keep a changelog** off and back on, then open `.gitship.json` in Notepad: expect it is still valid and tidy. Try choice **2** with the name `bad~name`: expect it to be refused. Choose **0** to go back.
9. Menu **M**, then **R** (or `gitship report`): expect a block with your versions, the project type and the last steps, and a line saying it was copied to the clipboard. Paste it into Notepad: expect **no** user name, no git name or e-mail and no keys (your folder shows as `%USERPROFILE%\...`). Note if the clipboard line did not appear.
10. Menu **3** "test change" -> edit -> **2** -> **4**. Expect a review request on GitHub, the wait for checks, the merge, back on `main`.
11. Menu **5** -> practice run first (y): read the plan; run it for real as "a new feature"; check **Releases** on GitHub after a few minutes (notes, downloads if configured).
12. Make an edit, save it with `gitship save "x"`, then menu **8** -> "Undo my last save" and answer yes. Expect: the change is back as an unsaved change. Then menu **8** -> "Put my unsaved changes aside" and "Bring back".
13. Menu **P**, choose the Browse option (if it fails, note the message), pick another folder.
14. Delete the test repository on GitHub (Settings -> Danger zone) and the folder. Report every step that did not behave as described.
