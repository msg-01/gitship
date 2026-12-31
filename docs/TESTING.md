# Testing gitship

## Automatic tests
- `cd go && go test ./...` - unit tests (packs, settings, replacing the program and going back).
  It also runs whole flows with a stand-in for GitHub: updating and going back, downloading a project, history,
  going public, and the push check (skipped where git does not run hooks).
- `bash go/parity.sh <built gitship> pwsh` and `bash go/parity-everyday.sh <built gitship> pwsh` - the Go program and the 1.3.1
  script are given the same input with a stand-in for GitHub, and compared. Lines for new features are left out.
- `bash gitship/tests/run.sh` - the 1.x script's own checks, described in [WHAT-THE-TESTS-CHECK.md](WHAT-THE-TESTS-CHECK.md).

The comparisons do **not** test the new features (clone, history, updates, visibility, old-save scan, push check).

## Not covered
The real GitHub, a real update, the `cargo`, `dotnet`, `mvn` and `composer` checks, and anything done by hand on Windows.

## Windows checklist (throw-away project)
1. Unpack, run `.\gitship.exe install`, open a new terminal, `gitship doctor`. All `ok`?
2. `gitship`, new folder in `C:\Temp`, choose **1**, private. Is the project on GitHub and the Actions run green?
3. Edit a file, **2**. Sent to GitHub?
4. **3**, edit, **2**, **4**. Does it wait for checks and merge?
5. **M**, **H**: bring an older version of the file back.
6. **5**: practice run, then publish. Release on GitHub?
7. Add `ghp_` followed by 36 letters to a file, **2**. It must stop and not print it. Delete the line.
8. **S**, **13** on, commit a fake key with `git commit`, then `git push`. It must stop.
9. **S**, **11** public and back; **12** a description. Check on GitHub.
10. **G** on the start screen: download one of your projects.
11. `gitship about`, **1**: it should say you are up to date, or offer the newer version.
12. Delete the test repository and folders. Note every step that behaved differently.
