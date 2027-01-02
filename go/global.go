package main

// Settings for all my projects, kept in settings.json in gitship's own folder. They are used
// when you start something new and never change a project that already exists.

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

type globals struct {
	Private bool   `json:"newProjectsPrivate"`
	Branch  string `json:"mainBranch"`
	AskTry  bool   `json:"askPracticeRun"`
	Recent  int    `json:"recentProjects"`
	Packs   string `json:"packsFolder"`
}

func globalFile() string { return filepath.Join(dataDir(), "settings.json") }

// loadGlobals never fails: a missing or unreadable file, or an odd value, means the default.
func loadGlobals() (g globals, broken bool) {
	std := globals{Private: true, Branch: "main", AskTry: true, Recent: 8}
	g = std
	if text, err := readText(globalFile()); err == nil && json.Unmarshal([]byte(text), &g) != nil {
		return std, true
	}
	if !branchName(g.Branch) {
		g.Branch = std.Branch
	}
	if g.Recent < 1 || g.Recent > 20 {
		g.Recent = std.Recent
	}
	return g, false
}

func branchName(name string) bool {
	_, ok := git(".", "check-ref-format", "--branch", name)
	return ok && !strings.HasPrefix(name, "-") && !strings.ContainsAny(name, "@{")
}

func (g globals) packsFolder() string {
	if g.Packs != "" {
		return g.Packs
	}
	return filepath.Join(dataDir(), "my-packs")
}

func globalSettings() error {
	for {
		g, broken := loadGlobals()
		page("Settings for all my projects")
		fmt.Println()
		paint("96", "=== Settings for all my projects ===")
		if broken {
			paint("93", "!!  settings.json could not be read, so these are the defaults. A change replaces the file.")
		}
		see, try, packs := "private", "ask me", "(the default one)"
		if !g.Private {
			see = "public"
		}
		if !g.AskTry {
			try = "do not ask"
		}
		if g.Packs != "" {
			packs = g.Packs
		}
		for i, r := range [][2]string{
			{"New projects on GitHub are", see}, {"Main branch for new projects", g.Branch},
			{"Practice run before publishing", try}, {"Recent projects remembered", strconv.Itoa(g.Recent)},
			{"Folder of my own packs", packs},
		} {
			fmt.Printf("%4d  %-40s%s\n", i+1, r[0], r[1])
		}
		fmt.Println("   A  About gitship")
		fmt.Println("   0  Back")
		next := g
		choice := strings.ToLower(readLine("What do you want to change? (type a number)"))
		switch choice {
		case "1":
			now := 1
			if !g.Private {
				now = 2
			}
			if n := choose("  New projects on GitHub are:", []string{"Private (only you)", "Public (everyone)"}, now); n > 0 {
				next.Private = n == 1
			}
		case "2":
			name := readLine("Main branch for new projects (Enter keeps it)")
			if name != "" && !branchName(name) {
				paint("91", "Problem: that is not a usable branch name. Nothing was changed.")
			} else if name != "" {
				next.Branch = name
			}
		case "3":
			now := 1
			if !g.AskTry {
				now = 2
			}
			if n := choose("  Before publishing from the menu:", []string{"Ask me about a practice run", "Do not ask"}, now); n > 0 {
				next.AskTry = n == 1
			}
		case "4":
			text := readLine("How many recent projects to remember, 1 to 20 (Enter keeps it)")
			if n, err := strconv.Atoi(text); err == nil && n >= 1 && n <= 20 {
				next.Recent = n
			} else if text != "" {
				paint("91", "Problem: type a number from 1 to 20. Nothing was changed.")
			}
		case "5":
			paint("93", "  A pack's checks are commands that run on your computer. Only use packs you trust.")
			dir := strings.Trim(readLine("Folder path, or default (Enter keeps it)"), `"`)
			info, err := os.Stat(dir)
			switch {
			case strings.EqualFold(dir, "default"):
				next.Packs = ""
			case dir != "" && (err != nil || !info.IsDir() || !filepath.IsAbs(dir)):
				paint("91", "Problem: give the full path of a folder that exists. Nothing was changed.")
			case dir != "":
				next.Packs = dir
			}
		case "a":
			if err := about(); err != nil {
				return err
			}
		case "", "0", "q":
			return nil
		}
		if next != g && ask("Save it?") {
			b, _ := json.MarshalIndent(next, "", "  ")
			if err := os.WriteFile(globalFile(), append(b, '\n'), 0o644); err != nil {
				return err
			}
			paint("92", "  ok  saved. It applies to what you start from now on.")
		}
		if choice >= "1" && choice <= "5" {
			pause()
		}
	}
}
