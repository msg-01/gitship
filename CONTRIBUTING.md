# Contributing to gitship

Thank you for wanting to help. You do not need to know git well to take part: gitship exists for people who are new to GitHub, so a first contribution here is a good way to learn.

## Ways to help

- **Tell us what happened on your computer.** gitship has not been run on every Windows setup yet, so the most useful thing you can do right now is try it and report what worked and what did not. Use the *Windows test report* form.
- **Report a bug.** Something did not work as the guide says. Use the *Bug report* form. It asks for your gitship report (run `gitship report`, or choose `M` and then `R` in the menu), which leaves out passwords, keys and your user name.
- **Suggest a better view or wording.** A screen, message or menu line that could be clearer. Use the *Better view or wording* form. A screenshot or a sketch is plenty. [docs/DESIGN.md](docs/DESIGN.md) explains how gitship looks and talks, so your idea fits.
- **Suggest a feature.** Use the *Feature idea* form. Say what you were trying to do, not only what you want built.
- **Fix something or improve the docs.** Typos, unclear sentences and missing steps all count.

Start at [New issue](../../issues/new/choose) and pick the form that fits. Before you open one, have a quick look at the open issues in case someone has already said the same thing.

## Your first contribution, step by step

**A small change to a document** (you can do all of this in the browser):

1. Open the file on GitHub and click the pencil icon.
2. Make your change.
3. Click *Commit changes*, choose *Create a new branch*, and click *Propose changes*. GitHub then opens a pull request for you.

**A change on your computer:**

1. Click **Fork** at the top of the repository page. This makes your own copy.
2. Copy it to your computer: `git clone https://github.com/YOUR-USERNAME/gitship.git` and open that folder.
3. Make a separate copy to work in: `git switch -c fix-short-name`.
4. Change one thing. Small changes are easier to review.
5. Run the automatic checks (see [docs/TESTING.md](docs/TESTING.md); they need bash, so Linux, macOS or WSL): `bash gitship/tests/run.sh`. The last line should say `0 failed`.
6. Save it with a short line that starts with what kind of change it is: `git commit -am "fix: explain the message when a folder is missing"`.
7. Send it: `git push -u origin fix-short-name`. Git prints a link that opens the pull request.

**What happens next.** The automatic checks run on GitHub. A maintainer reads your change, may ask for adjustments, and merges it. Merged work is credited in the release notes.

## House rules for changes to the tool

These keep gitship safe and easy for newcomers. The pull request template repeats them as a checklist.

- **Plain words.** Messages are for people who are new to GitHub: no git jargon, say what is about to happen before it happens, and ask before changing anything. The words gitship uses (save, send, main copy, separate copy, review request) are in `gitship learn`.
- **Refuse and explain instead of guessing.** If something is unsafe or unclear, stop and say what to do next.
- **Never print or store a secret.** No passwords, keys, tokens, user names or private paths in files, logs, tests or screenshots.
- **Keep all three systems working.** The program is in `go/`; `go test ./...` there and the workflow on the `go` branch check Windows, macOS and Linux.
  - no `&&`, `||`, `??`, `?.` or the ternary operator;
  - `Join-Path` with two arguments only;
  - no `2>&1` on native commands (use `2>$null` or `*> $null`);
  - a function that returns a value must not leave stray output;
  - the helper is called `RunGit`, never `Git`;
  - files are UTF-8 without a byte order mark, and the script uses only plain ASCII characters;
  - no empty-string arguments to native commands;
  - check `$LASTEXITCODE` after every native call that matters.

  More detail is in [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).
- **Add a check for what you change.** Checks live in `gitship/tests/run.sh`. Make sure yours can fail (break the code on purpose and watch it go red), and add a line for it to [docs/WHAT-THE-TESTS-CHECK.md](docs/WHAT-THE-TESTS-CHECK.md).
- **Published versions stay as they are.** Never edit the files of a released version. Fixes go into the next version.
- **Commit lines** start with `feat:`, `fix:`, `docs:`, `refactor:`, `test:` or `ci:`, then a short plain sentence.

## How a change becomes a version

The maintainer collects merged changes into a version: version number, changelog entry, tag and a zip on the Releases page. Every release says what it improves on, and the release before it lists its "known limits" that the new one solves.

## Be kind, and keep it safe

The [code of conduct](CODE_OF_CONDUCT.md) applies everywhere in this project. If you find a security problem, please do not open a public issue; follow [SECURITY.md](SECURITY.md).
