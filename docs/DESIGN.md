# How gitship looks and talks

> Written for the 1.x PowerShell version. The 2.0 program behaves the same; this page has not been rewritten yet.

For anyone suggesting a "better view" or changing a message. gitship is a console tool, so its design is words, layout and a few colours.

## Who it is for

People who are new to GitHub and may be nervous about breaking something. Every screen should make them feel safe and in control.

## Wording

- **Plain words, no jargon.** Use the gitship words: *save* (commit), *send* (push), *get* (pull), *main copy* (main branch), *separate copy* (branch), *review request* (pull request), *checks* (CI), *version*. `gitship learn` shows them all.
- **Say what is about to happen before it happens**, then ask. Nothing changes until the person says yes.
- **One question at a time**, with the usual answer shown in brackets so Enter keeps it.
- **When something is wrong, say what to do next**, not only what failed. A hidden choice, a missing folder or an unsafe request is explained, never just refused.
- **Never print a secret.** Say which file and line, not what is in it.
- **Short lines.** The menu keeps lines under about 80 characters.
- **Plain ASCII only** (no curly quotes or emoji): Windows PowerShell 5.1 reads the script as plain text.

## Colours

| Colour | Used for |
|---|---|
| Cyan | headings, group names and steps (`==>`) |
| Green | something went well (`ok`), the suggested step |
| Yellow | a warning that does not stop anything (`!!`) |
| Red | something failed (`FAIL`, `Problem:`, `ERROR:`) |
| Dark grey | small hints |

Colour is never the only signal: the words `ok`, `!!` and `FAIL` say the same thing, so it still works for people who cannot see the colours.

## The menu

- Choices are grouped by situation (Every day, Versions, This project, Help) and only what fits the project right now is shown. `M` shows everything.
- A number always keeps its meaning between versions.
- The next sensible step is named on the last line and marked `<- suggested`.

## How to propose a change

Show the screen as it is now and as you would like it. Pasted text or a screenshot is enough, and a hand sketch is welcome. Use the *Better view or wording* issue form.
