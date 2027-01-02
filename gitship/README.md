# gitship - GitHub made easy

gitship puts any project on GitHub and helps you look after it. **You do not need to know git.** It asks which project,
then what you want to do, and says what will happen before it changes anything.

This is the guide for gitship 2.x (Windows, macOS, Linux).

## 1. Set up (once)

1. Install [git](https://git-scm.com/downloads) and the [GitHub CLI](https://cli.github.com).
   On Windows: `winget install Git.Git` and `winget install GitHub.cli`.
2. Download gitship for your system from [Releases](https://github.com/msg-01/gitship/releases), unpack it, and in that
   folder run `.\gitship.exe install` (Windows) or `./gitship install` (macOS, Linux).
3. Open a **new** terminal and run `gitship doctor`. If you are not signed in: `gh auth login --web`.

The downloads are not signed, so Windows or macOS may warn you the first time.
You need a free GitHub account. Never type a password or token into gitship.

## 2. Start

Type `gitship` (on Windows you can also use the Desktop icon). Then:

- pick a recent project, paste a folder path, or start a brand-new project in a new folder;
- or press **G** to get a project from GitHub (`gitship clone owner/name`).

In scripts, `gitship setup -Yes` follows your default (private); add `-Public` for a public project.

gitship never downloads into a folder that already has files. A downloaded project may bring its own commands;
gitship lists them. They run on your computer when you save or publish, so read them if you do not know the author.

For a project that is not on GitHub yet, choose **1**. gitship adds the standard files it is missing, checks for secrets,
asks who may see it, and creates it on GitHub.

## 3. The menu

Each step has its own page, and the top line says where you are. A result stays until you press Enter.
On a numbered question, **0** goes back without changing anything.

| Choice | Command | What it does |
|---|---|---|
| 2 | `gitship save "what I did"` | check, save and send your changes |
| 3 | `gitship start "short name"` | begin a change on a separate copy |
| 4 | `gitship finish` | GitHub checks it, then it joins the main copy |
| 6 | `gitship sync` | get the latest from GitHub |
| 5 | `gitship release patch\|minor\|major\|current` | publish a version (`-DryRun` to practice) |
| 7 | `gitship status` | where things stand |
| 8 | `gitship undo aside\|back\|last` | put changes aside, bring them back, undo the last save |
| 9 | `gitship check` | secrets, big files, your project's tests |
| S | `gitship settings` | settings for this project |

**M** shows more: **1** set up, **10** is this computer ready, **11** words explained, **H** history, **R** report.
**P** switches project.

### History: bring back a file

**H** (or `gitship history`) lists your saves. Pick one, then a file, then the version before or after that save.
The file comes back as an unsaved change. History is never rewritten, and content that is not saved is never written over.

## 4. Publish a version

`patch` is a small fix, `minor` a new feature, `major` a big change, `current` publishes the number already in the project.
gitship checks everything first, writes the number, updates `CHANGELOG.md`, tags, and sends. GitHub builds the release.

## 5. Safety

Before every save and release gitship stops if it finds a file that normally holds secrets (`.env`, `*.pem`, `id_rsa`,
`credentials.json` ...), text that looks like a key or password, or downloads and very large files.
It names the file and line, never the secret. A harmless example can be listed under `"allow"` in `.gitship.json`.

- **Old saves.** `gitship check` offers to look through all of them, and gitship always does before making a project
  public. It skips files over 1 MB and cannot see closed pull requests. It only knows common kinds of keys.
- **If a key was ever sent:** cancel it where it came from. Deleting the file does not remove it from history.
- **Plain `git push`.** Settings row **13** checks that too, on this computer only. A push hook the project already
  has is left alone. `git push --no-verify` skips the check.

## 6. Settings

`gitship settings` (**S**) changes this project: type, main branch, version tags, changelog, checks, build, release files,
safety-scan skip list, and:

- **11** who can see it on GitHub. Going public needs your copy to match GitHub's main copy, and runs the secret checks.
- **12** the short description.
- **13** the check on a plain `git push`.
- **G** settings for all your projects: new projects private or public (**private** unless you change it), main branch,
  whether to ask about a practice run, how many recent projects to keep, your packs folder.
  These never change a project that already exists.
- **A** about gitship.

## 7. Updating

`gitship about`, then **1**. It shows what is new, asks, checks the download, and keeps your old version
(**4** goes back). Only the installed copy updates itself.

## 8. Kinds of project

Go, Node.js, Python and Google Apps Script are recognised first, then Java (Maven), .NET, PHP, Rust, and Docker last.
Anything else works as a general project. The tools a project needs (go, node, cargo, dotnet, mvn, composer) must be installed.
For .NET, the version is read only from a `.csproj` in the top folder; Java and Docker keep versions in tags.
For Rust, publishing updates `Cargo.toml` but not `Cargo.lock`.

### Add your own kind (a pack)

Make a folder in `my-packs` with `pack.json` and `ci.yml` (the GitHub workflow; `__BRANCH__` is replaced; name the job `Checks`):

```json
{
  "id": "zig",
  "name": "Zig",
  "detect": { "files": ["build.zig"] },
  "version": [{ "path": "build.zig.zon", "pattern": "\\.version = \"(\\d+\\.\\d+\\.\\d+)\"" }],
  "checks": ["zig build test"],
  "ignore": ["zig-out/"]
}
```

Optional: `dependabot` (its ecosystem name) and `ci` (another file name). A pack with the id of a built-in pack replaces it.
A broken pack is skipped, and `gitship doctor` says why. **A pack's checks run on your computer: use packs you trust.**

## 9. Files

gitship keeps its own files in `%LOCALAPPDATA%\gitship` (Windows) or `~/.config/gitship`: recent projects, settings,
the run log and `my-packs`. A project's settings are in its `.gitship.json`.

Uninstall: turn row 13 off in projects where you turned it on. Then delete gitship's folder and Desktop shortcut and
remove it from your PATH (macOS, Linux: delete `~/.local/bin/gitship*` and `~/.config/gitship`).

## 10. If something goes wrong

Run `gitship report` (**M**, then **R**) and paste the block into an issue. Read it first; user names, passwords and keys
are left out.

The 1.x PowerShell version is still in this folder. Its changes are listed in [CHANGELOG.md](CHANGELOG.md).
