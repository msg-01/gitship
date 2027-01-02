# GitShip

**Put your project on GitHub without learning git.**

gitship is a guided tool for Windows, macOS and Linux. It asks which project, asks what you want to do, explains it in plain words, and does the git and GitHub work safely. It is one small program (under 3 MB): you need only Git and the GitHub tool beside it.

```text
=== gitship ===
  Get started
   1  Start a new GitHub repository for this project (first time)   <- suggested

   M  More choices
   P  Work on a different project
   0  Quit
  Suggested right now: 1
```

## Who it is for

People with a folder of work who are new to GitHub. It works for Go, Node.js, Python, Google Apps Script and any other kind of project.

## What you can do

- Put a project on GitHub for the first time, by answering a few questions
- Save your changes with a note and send them to GitHub
- Try a change on a separate copy before it touches the working version
- Publish a numbered version with release notes
- Download one of your projects from GitHub, look at past saves and bring a file back
- Make a project public or private, after a check for passwords and keys in its whole history
- Keep gitship itself up to date

## Get started

**1. Install Git and the GitHub tool.**

| System | How |
|---|---|
| Windows | `winget install Git.Git` and `winget install GitHub.cli` |
| macOS | `brew install git gh` |
| Linux | from your package manager: see [git-scm.com](https://git-scm.com/downloads) and [cli.github.com](https://cli.github.com) |

**2. Download the file for your system** from the [latest release](../../releases/latest).

| System | File ends with |
|---|---|
| Windows | `windows-x64.zip` |
| Mac with an Apple chip (M1 or newer) | `macos-arm64.tar.gz` |
| Mac with an Intel chip | `macos-x64.tar.gz` |
| Linux, most PCs | `linux-x64.tar.gz` |
| Linux on ARM (for example Raspberry Pi 64-bit) | `linux-arm64.tar.gz` |

**3. Install it.** Unpack the file, open a terminal in that folder and run:

```
.\gitship.exe install        (Windows)
./gitship install            (macOS and Linux)
```

The files are not signed. If Windows says it protected your PC, choose **More info**, then **Run anyway**. If macOS refuses to open it, run `xattr -d com.apple.quarantine gitship` first.

**4. Start it.** On Windows, double-click the **gitship** icon on your Desktop. On macOS and Linux, open a new terminal and type `gitship`.

To check a download, compare its SHA-256 with `SHA256SUMS.txt` in the same release.

The commands are explained in [the guide](gitship/README.md).

It works with Go, Node.js, Python, Google Apps Script, Rust, .NET, Java (Maven), PHP and Docker projects, and any other folder.

## Coming from 1.x

Your projects and their `.gitship.json` files work as before. Run `install` and the new version takes over. One difference: a version pattern you wrote yourself cannot use look-ahead or back-references.

## Made to be safe

- Passwords, keys and big downloads are stopped before they reach GitHub
- Your main copy is protected, and undo never destroys your work
- You sign in on GitHub's own page. gitship never sees your password

## Versions

Every version is kept as its own [release](../../releases). Each one lists what it improves on and what its known limits are.

- **2.1.1** (latest): `setup -Public` for scripts, and up-to-date pages
- **2.1.0**: get a project from GitHub, history, more project types, old-save key checks, public or private
- **2.0.1**: About screen, check for updates
- **2.0.0**: rewritten as one small program for Windows, macOS and Linux; same commands
- **1.3.1**: fixes Go projects leaving `cmd/<name>` source off GitHub, and commands run from another folder looking at the wrong repository. Please update.
- **1.3.0**: a menu that adapts to your project, a settings screen, a run log and `gitship report` for bug reports, and two more safety rules
- **1.2.0**: asks which project first, can start a brand-new project, Desktop icon
- **1.1.0**: guided menu, plain-language wording, everyday commands
- **1.0.0**: the first release

## Where it stands

Every change is tested on Windows, macOS and Linux. The 2.0.0 program is compared screen for screen and file for file with 1.3.1, using a stand-in for GitHub. It has had little use with the real GitHub or on real people's computers, so if something is not as the guide says, run `gitship report` and [open an issue](../../issues/new/choose).

## Contributing

Help is welcome and you do not need to know git well. You can tell us what happened on your computer, suggest a clearer screen or wording, ask for a feature, or fix something. Start with [CONTRIBUTING.md](CONTRIBUTING.md), or [open an issue](../../issues/new/choose) and pick the form that fits.

## Learn more

- [How it works](docs/HOW-IT-WORKS.md)
- [Contributing](CONTRIBUTING.md)
- [Testing](docs/TESTING.md)
- [What the automatic checks do](docs/WHAT-THE-TESTS-CHECK.md)
- [Changelog](gitship/CHANGELOG.md)
- [License](LICENSE) (MIT)
