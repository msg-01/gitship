package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var kindArg, message string

type change struct{ word, path string }

func changedFiles(root string) (out []change) {
	raw, _ := exec.Command("git", "-C", root, "-c", "core.quotepath=false", "status", "--porcelain", "-uall").Output()
	for _, l := range strings.Split(string(raw), "\n") {
		if len(l) < 4 {
			continue
		}
		code, path := l[:2], strings.Trim(l[3:], `"`)
		if i := strings.LastIndex(path, " -> "); i >= 0 {
			path = strings.Trim(path[i+4:], `"`)
		}
		word := "changed"
		if code == "??" || strings.Contains(code, "A") {
			word = "new"
		} else if strings.Contains(code, "D") {
			word = "deleted"
		}
		out = append(out, change{word, path})
	}
	return out
}

func current(root string) string {
	b, _ := git(root, "branch", "--show-current")
	return b
}

func hasRemote(root string) bool {
	names, _ := git(root, "remote")
	return strings.Contains("\n"+names+"\n", "\norigin\n")
}

// upstream says whether this copy is on GitHub, and how many saves are not there yet.
func upstream(root string) (unsent int, known bool) {
	if _, ok := git(root, "rev-parse", "--abbrev-ref", "@{u}"); !ok {
		return 0, false
	}
	n, _ := git(root, "rev-list", "--count", "@{u}..HEAD")
	unsent, _ = strconv.Atoi(n)
	return unsent, true
}

// quietly runs git, keeping its normal output and dropping its complaints.
func quietly(root string, args ...string) error {
	c := exec.Command("git", append([]string{"-C", root}, args...)...)
	c.Stdout = os.Stdout
	return c.Run()
}

func needProject(root string) error {
	if _, err := exec.LookPath("git"); err != nil {
		return errors.New("git is not installed. See https://git-scm.com/downloads")
	}
	if _, commits := git(root, "rev-parse", "--verify", "HEAD"); !insideRepo(root) || !commits {
		return errors.New("This project is not set up yet. Run  gitship setup  first (menu choice 1).")
	}
	return nil
}

func needConfig(root string) (config, error) {
	c, found, err := loadConfig(root)
	if err == nil && !found {
		err = errors.New("This project has no .gitship.json yet. Run:  gitship init")
	}
	return c, err
}

func save(root string) error {
	if err := needProject(root); err != nil {
		return err
	}
	c, err := needConfig(root)
	if err != nil {
		return err
	}
	if err := repairIgnore(root); err != nil {
		return err
	}
	files := changedFiles(root)
	if len(files) > 0 {
		step("These files changed since your last save")
		var paths []string
		for i, f := range files {
			if i < 15 {
				fmt.Println("    " + f.word + " : " + f.path)
			}
			if !strings.HasSuffix(f.path, "/") {
				paths = append(paths, f.path)
			}
		}
		if len(files) > 15 {
			fmt.Printf("    ... and %d more\n", len(files)-15)
		}
		step("Safety check (passwords, keys, downloads)")
		if err := secretGuard(root, c, paths...); err != nil {
			return err
		}
		if err := downloadGuard(root, c, paths...); err != nil {
			return err
		}
		paint("92", "  ok  nothing risky found")
		msg := message
		if msg == "" {
			msg = kindArg
		}
		if msg == "" {
			if yes {
				return errors.New("Say what you changed:  gitship save \"what you changed\"")
			}
			if msg = prompt("What did you change? (one short line)", ""); msg == "" {
				return errors.New("Nothing was saved: a save needs a short description.")
			}
		}
		if !regexp.MustCompile(`(?i)^(feat|fix|docs|chore|refactor|test|style|perf)(\([^)]+\))?!?:`).MatchString(msg) && !yes {
			nextQuestion("safety check passed", "\""+msg+"\"")
			pick := choose("What kind of change is this?", []string{"A fix - something was broken", "A new feature", "Notes or documentation", "Something else"}, 0)
			if pick < 0 {
				return nothing()
			}
			msg = []string{"", "fix: ", "feat: ", "docs: ", ""}[pick] + msg
		}
		if err := runGit(root, "add", "-A"); err != nil {
			return err
		}
		if err := runGit(root, "commit", "-q", "-m", msg); err != nil {
			return err
		}
		paint("92", "  ok  saved: "+msg)
	} else {
		fmt.Println("    Nothing new to save - everything is already saved.")
	}
	if !hasRemote(root) {
		warn("Saved on this computer only. The project is not on GitHub yet (gitship setup).")
		return nil
	}
	if unsent, known := upstream(root); len(files) > 0 || unsent > 0 || !known {
		step("Sending to GitHub")
		if runGit(root, "push", "-q", "-u", "origin", current(root)) != nil {
			return errors.New("Your work is saved on this computer, but sending it to GitHub did not work (GitHub may have newer changes). Try  gitship sync  and then  gitship save  again.")
		}
		paint("92", "  ok  sent to GitHub")
	}
	fmt.Println()
	if current(root) != c.Branch {
		paint("92", "When this change is ready, type:  gitship finish")
	} else {
		fmt.Println("Tip: for bigger changes, work on a separate copy first with  gitship start  - the main copy stays safe.")
	}
	return nil
}

func syncProject(root string) error {
	if err := needProject(root); err != nil {
		return err
	}
	if !hasRemote(root) {
		return errors.New("The project is not on GitHub yet, so there is nothing to get. Run  gitship setup .")
	}
	if len(changedFiles(root)) > 0 {
		return errors.New("You have changes that are not saved yet. Save them first (gitship save) or put them aside (gitship undo aside).")
	}
	step("Getting the latest from GitHub")
	if err := runGit(root, "fetch", "origin", "--quiet"); err != nil {
		return err
	}
	if _, known := upstream(root); !known {
		fmt.Println("    This copy is not on GitHub yet - nothing to get.")
		return nil
	}
	if runGit(root, "pull", "--rebase", "--quiet") != nil {
		return errors.New("GitHub has changes that could not be combined with yours automatically. Run  git status  to see which files, or ask for help before saving anything else.")
	}
	paint("92", "  ok  you have the latest from GitHub")
	return nil
}

func start(root string) error {
	if err := needProject(root); err != nil {
		return err
	}
	c, err := needConfig(root)
	if err != nil {
		return err
	}
	if b := current(root); b != c.Branch {
		return errors.New("You are already working on a separate copy ('" + b + "'). Save it and finish it first:  gitship finish")
	}
	what := kindArg
	if what == "" {
		what = repoName
	}
	if what == "" {
		what = prompt("Describe the change in a few words (for example: login page fix)", "")
	}
	slug := strings.Trim(regexp.MustCompile(`[^a-z0-9]+`).ReplaceAllString(strings.ToLower(what), "-"), "-")
	if len(slug) > 40 {
		slug = strings.Trim(slug[:40], "-")
	}
	if slug == "" {
		return errors.New("A change needs a name, for example:  gitship start \"login page fix\"")
	}
	branch := "change/" + slug
	if found, _ := git(root, "branch", "--list", branch); found != "" {
		return errors.New("A separate copy called " + branch + " already exists. Pick another name.")
	}
	if hasRemote(root) {
		step("Getting the latest main copy")
		err := quietly(root, "pull", "--ff-only", "--quiet")
		logStep("git pull --ff-only", exitCode(err))
		if err != nil {
			warn("Could not update from GitHub - starting from what is on this computer.")
		}
	}
	if err := runGit(root, "switch", "-c", branch); err != nil {
		return err
	}
	fmt.Println()
	paint("92", "Started a separate copy called  "+branch)
	fmt.Println("  Make your changes, then:  gitship save     When it is ready:  gitship finish")
	fmt.Println("  The main copy (" + c.Branch + ") is untouched until you finish.")
	return nil
}

func finish(root string) error {
	if _, err := exec.LookPath("gh"); err != nil {
		return errors.New("The GitHub CLI is not installed. See https://cli.github.com")
	}
	if err := needProject(root); err != nil {
		return err
	}
	c, err := needConfig(root)
	if err != nil {
		return err
	}
	branch := current(root)
	if branch == c.Branch {
		return errors.New("You are on the main copy (" + c.Branch + "), so there is nothing to finish. Start a change with  gitship start .")
	}
	if !hasRemote(root) {
		return errors.New("The project is not on GitHub yet. Run  gitship setup  first.")
	}
	if len(changedFiles(root)) > 0 {
		return errors.New("You have changes that are not saved yet. Save them first:  gitship save")
	}
	step("Sending your change to GitHub")
	if err := runGit(root, "fetch", "origin", "--quiet"); err != nil {
		return err
	}
	if err := runGit(root, "push", "-q", "-u", "origin", branch); err != nil {
		return err
	}
	log, ok := git(root, "log", "origin/"+c.Branch+"..HEAD", "--reverse", "--format=%s")
	if !ok {
		return errors.New("git log failed")
	}
	if log == "" {
		return errors.New("There is nothing new on this copy compared with the main copy, so nothing to finish.")
	}
	subjects := strings.Split(log, "\n")
	title := message
	if title == "" {
		title = kindArg
	}
	if title == "" {
		title = strings.TrimSpace(subjects[0])
	}
	body := ""
	for i, s := range subjects {
		if i > 0 {
			body += "\n"
		}
		body += "- " + strings.TrimSpace(s)
	}
	probe := func() (string, error) {
		p := exec.Command("gh", "pr", "checks")
		p.Dir = root
		out, err := p.CombinedOutput()
		return string(out), err
	}
	view := exec.Command("gh", "pr", "view")
	view.Dir = root
	if view.Run() != nil {
		step("Asking GitHub to add it to the main copy (a \"pull request\")")
		err := show(root, "gh", "pr", "create", "--base", c.Branch, "--title", title, "--body", body)
		logStep("gh pr create", exitCode(err))
		if err != nil {
			return errors.New("GitHub did not accept the request. Run  gitship doctor  to check your sign-in.")
		}
	} else {
		fmt.Println("    A request for this change already exists on GitHub - using it.")
	}
	if len(c.RequiredChecks) > 0 {
		step("Waiting for GitHub to check your change (usually 1 to 3 minutes)")
		for i := 0; i < 12; i++ {
			if out, _ := probe(); !strings.Contains(strings.ToLower(out), "no checks reported") {
				break
			}
			time.Sleep(5 * time.Second)
		}
		err := show(root, "gh", "pr", "checks", "--watch", "--fail-fast")
		logStep("gh pr checks --watch", exitCode(err))
		if err != nil {
			return errors.New("GitHub found a problem with the change, so it was NOT added. Open the request on GitHub to see which check failed, fix it, then  gitship save  and  gitship finish  again.")
		}
	}
	step("Adding it to the main copy")
	err = show(root, "gh", "pr", "merge", "--squash", "--delete-branch")
	logStep("gh pr merge --squash --delete-branch", exitCode(err))
	if err != nil {
		return errors.New("GitHub did not add the change (it may still be checking). Wait a minute and run  gitship finish  again.")
	}
	if current(root) != c.Branch {
		if err := runGit(root, "switch", c.Branch); err != nil {
			return err
		}
	}
	logStep("git pull --ff-only", exitCode(quietly(root, "pull", "--ff-only", "--quiet")))
	if found, _ := git(root, "branch", "--list", branch); found != "" {
		logStep("git branch -D "+branch, exitCode(exec.Command("git", "-C", root, "branch", "-D", branch).Run()))
	}
	fmt.Println()
	paint("92", "Done. Your change is now part of the main copy ("+c.Branch+") and this folder is back on it.")
	fmt.Println("  Next change:  gitship start      Publish a version:  gitship release minor")
	return nil
}

func undo(root string) error {
	if err := needProject(root); err != nil {
		return err
	}
	what := strings.ToLower(kindArg)
	if what == "" {
		pick := choose("What do you want to undo?", []string{"Put my unsaved changes aside (nothing is deleted)", "Bring back the changes I put aside", "Undo my last save"}, 0)
		if what = []string{"", "aside", "back", "last"}[max(pick, 0)]; what == "" {
			return errors.New("Nothing was undone.")
		}
	}
	switch what {
	case "aside":
		if len(changedFiles(root)) == 0 {
			fmt.Println("    There are no unsaved changes to put aside.")
			return nil
		}
		if err := runGit(root, "stash", "push", "-u", "-m", "gitship "+time.Now().Format("2006-01-02 15:04")); err != nil {
			return err
		}
		paint("92", "Your unsaved changes are put aside safely - nothing was deleted.")
		fmt.Println("  To bring them back:  gitship undo back")
	case "back":
		list, _ := git(root, "stash", "list")
		if list == "" {
			fmt.Println("    Nothing is put aside.")
			return nil
		}
		first, _, _ := strings.Cut(list, "\n")
		fmt.Println("    Bringing back: " + first)
		if runGit(root, "stash", "pop") != nil {
			return errors.New("The changes could not be put back automatically (they clash with newer work). They are still safe in the stash: run  git stash list  to see them.")
		}
		paint("92", "Your changes are back.")
	case "last":
		if len(changedFiles(root)) > 0 {
			return errors.New("You have unsaved changes. Save them or put them aside first (gitship undo aside).")
		}
		subject, ok := git(root, "log", "-1", "--format=%s")
		if !ok {
			return errors.New("git log failed")
		}
		if tags, _ := git(root, "tag", "--points-at", "HEAD"); tags != "" {
			return errors.New("The last save (\"" + subject + "\") is a published version. Publish a new version instead of undoing it.")
		}
		if _, ok := git(root, "rev-parse", "--verify", "HEAD~1"); !ok {
			return errors.New("That is the very first save of the project - it cannot be undone.")
		}
		if unsent, known := upstream(root); known && unsent == 0 {
			if !ask("Undo your last save \"" + subject + "\"? It is already on GitHub, so a new save that reverses it is added (nothing is lost).") {
				return errors.New("Nothing was undone.")
			}
			if err := runGit(root, "revert", "--no-edit", "HEAD"); err != nil {
				return err
			}
			if err := runGit(root, "push", "-q"); err != nil {
				return err
			}
			paint("92", "The last save is reversed on GitHub.")
		} else {
			if !ask("Undo your last save \"" + subject + "\"? Your files stay exactly as they are; the changes just become \"not saved\" again.") {
				return errors.New("Nothing was undone.")
			}
			if err := runGit(root, "reset", "--soft", "HEAD~1"); err != nil {
				return err
			}
			paint("92", "The last save is undone. Your files are unchanged.")
		}
	default:
		return errors.New("Say what to undo:  gitship undo aside | back | last")
	}
	return nil
}
