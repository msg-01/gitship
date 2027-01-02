package main

import (
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
)

//go:embed learn.txt
var learnText string

func learn() {
	fmt.Println()
	paint("96", "The words, in plain language")
	fmt.Print(learnText)
}

var explicitPath bool

// ---- which project?

func recentFile() string { return filepath.Join(dataDir(), "projects.json") }

// loadRecent lists the projects used before, newest first, skipping folders that are gone.
func loadRecent() (out []string) {
	text, err := readText(recentFile())
	var saved list[string]
	if err != nil || json.Unmarshal([]byte(text), &saved) != nil {
		return nil
	}
	for _, p := range saved {
		if info, err := os.Stat(p); err == nil && info.IsDir() {
			out = append(out, p)
		}
	}
	return out
}

func rememberProject(dir string) {
	g, _ := loadGlobals()
	limit := g.Recent
	full, err := filepath.Abs(dir)
	if err != nil {
		return
	}
	all := []string{quote(full)}
	for _, p := range loadRecent() {
		if !strings.EqualFold(p, full) && len(all) < limit {
			all = append(all, quote(p))
		}
	}
	_ = os.WriteFile(recentFile(), []byte("["+strings.Join(all, ", ")+"]\n"), 0o644)
}

var percentName = regexp.MustCompile(`%([^%]+)%`)

func cleanPath(text string) string {
	t := strings.TrimSpace(strings.Trim(strings.Trim(strings.TrimSpace(text), `"`), "'"))
	home, _ := os.UserHomeDir()
	if t == "~" {
		return home
	}
	if strings.HasPrefix(t, "~/") || strings.HasPrefix(t, `~\`) {
		t = filepath.Join(home, t[2:])
	}
	return percentName.ReplaceAllStringFunc(t, func(m string) string {
		if v, ok := os.LookupEnv(m[1 : len(m)-1]); ok {
			return v
		}
		return m
	})
}

// projectTop offers the whole project's folder when the chosen one is inside it.
func projectTop(dir string) string {
	if !have("git") {
		return dir
	}
	if prefix, ok := git(dir, "rev-parse", "--show-prefix"); !ok || prefix == "" {
		return dir
	}
	top, _ := git(dir, "rev-parse", "--show-toplevel")
	if top != "" && ask("That folder is inside the project at "+top+". Use that project folder instead?") {
		if full, err := filepath.Abs(top); err == nil {
			return full
		}
	}
	return dir
}

// usePath turns what was typed into a project folder, or "" when it cannot be used.
func usePath(text string, create bool) (string, error) {
	t := cleanPath(text)
	if t == "" {
		return "", nil
	}
	full, err := filepath.Abs(t)
	if err != nil {
		paint("93", "  That does not look like a folder path.")
		return "", nil
	}
	info, err := os.Stat(full)
	if err == nil && !info.IsDir() {
		paint("93", "  That is a file. I need the folder of your project.")
		return "", nil
	}
	if err == nil {
		return projectTop(full), nil
	}
	if !create && !ask("  The folder \""+full+"\" does not exist. Create it as a new, empty project?") {
		return "", nil
	}
	if err := os.MkdirAll(full, 0o755); err != nil {
		return "", err
	}
	paint("92", "  Created. This is a brand-new project - choose 1 in the menu to put it on GitHub.")
	return full, nil
}

// chooseProject asks which project to work on; "" means quit.
func chooseProject() (string, error) {
	for {
		recent := loadRecent()
		var paths []string
		var note string
		if here, err := filepath.Abs("."); err == nil {
			exe, _ := os.Executable()
			known := slices.ContainsFunc(recent, func(p string) bool { return strings.EqualFold(p, here) })
			if has(here, ".git", ".gitship.json") && !known && !strings.EqualFold(here, filepath.Dir(exe)) {
				paths, note = []string{here}, "   (this folder)"
			}
		}
		paths = append(paths, recent...)
		labels := []string{"Another folder - I will type or paste its path", "Start a brand-new project in a new folder"}
		if canBrowse {
			labels = append(labels, "Browse for the folder in a window")
		}
		page("Choose a project")
		fmt.Println()
		paint("96", "Which project do you want to work on?")
		for i, p := range paths {
			extra := ""
			if i == 0 {
				extra = note
			}
			fmt.Printf("  %d  %s   %s%s\n", i+1, filepath.Base(p), p, extra)
		}
		for i, l := range labels {
			fmt.Printf("  %d  %s\n", len(paths)+i+1, l)
		}
		fmt.Println("  G  Get one from GitHub")
		fmt.Println("  0  Quit")
		question, fallback := "Type a number, or paste the folder path", ""
		if len(paths) > 0 {
			question, fallback = question+" [1]", "1"
		}
		answer := readLine(question)
		if eof {
			return "", nil
		}
		if answer == "" {
			answer = fallback
		}
		if answer == "" {
			continue
		}
		if answer == "0" || strings.EqualFold(answer, "q") {
			return "", nil
		}
		var picked string
		var err error
		if strings.EqualFold(answer, "g") {
			page("Get a project from GitHub")
			if picked, err = cloneProject(""); err != nil {
				paint("91", "Problem: "+err.Error())
				picked, err = "", nil
			}
			if picked != "" {
				pause() // what the download brought with it must be read
			}
		} else if n, parseErr := strconv.Atoi(answer); parseErr != nil {
			picked, err = usePath(answer, false)
		} else if n < 1 || n > len(paths)+len(labels) {
			paint("93", "  That number is not on the list.")
			pause()
			continue
		} else if n <= len(paths) {
			return projectTop(paths[n-1]), nil
		} else {
			switch n - len(paths) {
			case 1:
				picked, err = usePath(readLine("Paste the folder path (File Explorer: right-click the folder, Copy as path)"), false)
			case 2:
				picked, err = usePath(readLine("Paste the path of the NEW folder to create (for example C:\\Projects\\my-new-tool)"), true)
			case 3:
				picked, err = usePath(browseFolder(), false)
			}
		}
		if err != nil || eof || picked != "" {
			if eof {
				picked = ""
			}
			return picked, err
		}
		pause() // whatever was said stays until read
	}
}

// ---- the menu

type menuItem struct{ key, group, when, text string }

var menuItems = []menuItem{
	{"1", "Get started", "setup", "Start a new GitHub repository for this project (first time)"},
	{"2", "Every day", "github", "Make an update - save my changes with a comment and send them to GitHub"},
	{"3", "Every day", "github", "Start a new change on a separate copy"},
	{"4", "Every day", "github", "Finish my change (add it to the main copy)"},
	{"6", "Every day", "github", "Get the latest from GitHub"},
	{"5", "Versions", "github", "Publish a new version"},
	{"7", "This project", "github", "See what is going on"},
	{"8", "This project", "github", "Undo something"},
	{"9", "This project", "github", "Check my project for problems"},
	{"S", "This project", "github", "Settings - change how gitship treats this project"},
	{"H", "This project", "more", "History, and bring back a file"},
	{"10", "Help", "more", "Is my computer ready?"},
	{"11", "Help", "more", "Explain the words (commit, branch ...)"},
	{"R", "Help", "more", "Copy a report to paste into an issue when something goes wrong"},
}

func suggest(st state) string {
	switch {
	case !st.repo || st.remote == "":
		return "1"
	case st.changed > 0 || st.unsent > 0 || st.offGitHub:
		return "2"
	case st.branch != "" && st.branch != st.main:
		return "4"
	}
	return "3"
}

func runChoice(root, choice string) error {
	switch strings.ToUpper(choice) {
	case "1":
		return setup(root)
	case "2":
		return save(root)
	case "3":
		return start(root)
	case "4":
		return finish(root)
	case "5":
		if g, _ := loadGlobals(); g.AskTry && ask("Do a practice run first - it shows what would happen and changes nothing?") {
			dryRun = true
		}
		defer func() { dryRun = false }()
		return release(root)
	case "6":
		return syncProject(root)
	case "7":
		return status(root)
	case "8":
		return undo(root)
	case "9":
		return check(root)
	case "10":
		return doctor(root)
	case "11":
		learn()
	case "S":
		return settings(root)
	case "H":
		return history(root)
	case "R":
		return report(root)
	default:
		paint("93", "  That is not on the list - type a number from the menu.")
	}
	return nil
}

func menu(root string) error {
	if !have("git") {
		return errors.New("git is not installed. See https://git-scm.com/downloads")
	}
	paged = interactive()
	if !explicitPath {
		picked, err := chooseProject()
		if err != nil || picked == "" {
			return err
		}
		root = picked
	}
	rememberProject(root)
	all := false
	for {
		st, err := projectState(root)
		if err != nil {
			return err
		}
		onGitHub, next := st.repo && st.remote != "", suggest(st)
		page(filepath.Base(root))
		if !paged {
			fmt.Println()
			paint("96", "=== gitship "+version+" ===")
		}
		showState(root, st)
		fmt.Println()
		group := ""
		for _, m := range menuItems {
			if !all && !(m.when == "setup" && !onGitHub) && !(m.when == "github" && onGitHub) {
				continue
			}
			if m.group != group {
				paint("96", "  "+m.group)
				group = m.group
			}
			line := fmt.Sprintf("%4s  %s", m.key, m.text)
			if m.key == next {
				line += "   <- suggested"
			}
			fmt.Println(line)
		}
		fmt.Println()
		if all {
			fmt.Println("   M  Fewer choices")
		} else {
			fmt.Println("   M  More choices")
		}
		fmt.Println("   P  Work on a different project")
		fmt.Println("   0  Quit")
		paint("92", "  Suggested right now: "+next)
		choice := readLine("What do you want to do? (type a number or letter)")
		switch {
		case eof || choice == "0" || strings.EqualFold(choice, "q"):
			return nil
		case choice == "":
		case strings.EqualFold(choice, "p"):
			picked, err := chooseProject()
			if err != nil {
				return err
			}
			if picked != "" {
				root = picked
				rememberProject(root)
			}
			if eof {
				return nil
			}
		case strings.EqualFold(choice, "m"):
			all = !all
		default:
			kindArg, message, repoName = "", "", ""
			for _, m := range menuItems {
				if strings.EqualFold(m.key, choice) {
					title, _, _ := strings.Cut(m.text, " - ")
					page(filepath.Base(root), title)
				}
			}
			wentBack = false
			err = runChoice(root, choice)
			if paged && err == nil && wentBack {
				continue
			}
			if err != nil {
				fmt.Println()
				paint("91", "Problem: "+err.Error())
			}
			fmt.Println()
			readLine("Press Enter to go back to the menu...")
			if eof {
				return nil
			}
		}
	}
}
