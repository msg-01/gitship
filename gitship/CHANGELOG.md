# Changelog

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
