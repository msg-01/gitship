# Changelog

## 1.0.0
First release.
- Commands: `install`, `doctor`, `init`, `setup`, `check`, `release current|patch|minor|major`, `status`.
- Looks at the project and writes `.gitship.json`: Go, Node, Python, Google Apps Script, or anything else (version kept in a `VERSION` file or only in git tags).
- Creates the files a project is missing without overwriting anything: `.gitignore` (secret patterns are added to an existing one), `.gitattributes`, CI workflow for the project type, release workflow, Dependabot, pull-request template, `SECURITY.md`, `CHANGELOG.md`.
- `setup`: GitHub sign-in through the browser, commit identity from the GitHub account (private e-mail), first commit, repository, branch protection, Dependabot, secret scanning, private vulnerability reporting.
- `release`: checks branch, clean tree and GitHub, runs the secret scan and the project's checks, writes the version files and the changelog, commits, tags, pushes; GitHub builds and publishes. `-DryRun` shows the plan.
- Safety: secret and download scan before the first commit and before every release (never prints the secret).
- Tests: 78 end-to-end checks (`tests/run.sh`).
