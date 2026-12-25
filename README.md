# GitShip

**Put your project on GitHub without learning git.**

gitship is a guided tool for Windows. It asks which project, asks what you want to do, explains it in plain words, and does the git and GitHub work safely.

```text
=== gitship ===
   1  Start a new GitHub repository for this project (first time)
   2  Make an update - save my changes with a comment and send them to GitHub
   3  Start a new change on a separate copy
   4  Finish my change (add it to the main copy)
   5  Publish a new version
   6  Get the latest from GitHub
   8  Undo something
   P  Work on a different project
  Suggested right now: 1
```

## Who it is for

People with a folder of work who are new to GitHub. It works for Go, Node.js, Python, Google Apps Script and any other kind of project.

## What you can do

- Put a project on GitHub for the first time, by answering a few questions
- Save your changes with a note and send them to GitHub
- Try a change on a separate copy before it touches the working version
- Publish a numbered version with release notes

## Get started

1. Install Git and the GitHub command-line tool. Open PowerShell and run:
   ```powershell
   winget install Git.Git
   winget install GitHub.cli
   ```
2. Download the newest `gitship-X.Y.Z.zip` from the [latest release](../../releases/latest) and unzip it.
3. Double-click `install.cmd`.
4. Double-click the **gitship** icon on your Desktop, paste your project folder, and choose what to do.

The full guide is in [gitship/README.md](gitship/README.md).

## Made to be safe

- Passwords, keys and big downloads are stopped before they reach GitHub
- Your main copy is protected, and undo never destroys your work
- You sign in on GitHub's own page. gitship never sees your password

## Versions

Every version is kept as its own [release](../../releases). Each one lists what it improves on and what its known limits are.

- **1.2.0** (latest): asks which project first, can start a brand-new project, Desktop icon
- **1.1.0**: guided menu, plain-language wording, everyday commands
- **1.0.0**: the first release

## Where it stands

Each version is tested with automatic checks (1.2.0: 129 pass). It has not been run on Windows or against the real GitHub yet. If something does not behave as the guide says, open an issue and paste what gitship printed. The manual Windows checklist is in [docs/TESTING.md](docs/TESTING.md).

## Contributing

Help is welcome and you do not need to know git well. You can tell us what happened on your computer, suggest a clearer screen or wording, ask for a feature, or fix something. Start with [CONTRIBUTING.md](CONTRIBUTING.md), or [open an issue](../../issues/new/choose) and pick the form that fits.

## Learn more

- [How it works](docs/HOW-IT-WORKS.md)
- [Contributing](CONTRIBUTING.md)
- [Testing](docs/TESTING.md)
- [What the automatic checks do](docs/WHAT-THE-TESTS-CHECK.md)
- [Changelog](gitship/CHANGELOG.md)
- [License](LICENSE) (MIT)
