package main

// Get a project from GitHub. Nothing that is downloaded runs by itself, and the
// commands it brings along are shown before anything can run them.

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

var repoRef = regexp.MustCompile(`^(?:https://github\.com/|git@github\.com:)?([A-Za-z0-9][\w.-]*)/([\w.-]+?)(?:\.git)?/?$`)

// cloneProject returns the new folder, or "" when the person went back.
func cloneProject(want string) (string, error) {
	if !have("git") || !have("gh") {
		return "", errors.New("git and the GitHub CLI are needed. See \"Is my computer ready?\"")
	}
	if want == "" {
		out, err := ghAnswer(".", "repo", "list", "--limit", "20", "--json", "nameWithOwner,visibility")
		if err != nil {
			return "", err
		}
		var mine []struct{ NameWithOwner, Visibility string }
		if err := json.Unmarshal(out, &mine); err != nil {
			return "", err
		}
		paint("96", "Your projects on GitHub, newest first")
		for i, r := range mine {
			fmt.Printf("%3d  %-44s%s\n", i+1, r.NameWithOwner, strings.ToLower(r.Visibility))
		}
		want = readLine("Number, owner/name or link (Enter goes back)")
		if n, err := strconv.Atoi(want); err == nil {
			if n < 1 || n > len(mine) {
				paint("93", "  That number is not on the list.")
				return "", nil
			}
			want = mine[n-1].NameWithOwner
		}
	}
	if want == "" {
		return "", nil
	}
	m := repoRef.FindStringSubmatch(strings.TrimSpace(want))
	if m == nil || m[2] == "." || m[2] == ".." {
		return "", errors.New("that is not a GitHub project. Use owner/name or its link")
	}
	nextQuestion("project: " + m[1] + "/" + m[2])
	base, _ := os.UserHomeDir()
	if recent := loadRecent(); len(recent) > 0 {
		base = filepath.Dir(recent[0])
	}
	suggested := filepath.Join(base, m[2])
	dir := cleanPath(readLine("Folder to put it in [" + suggested + "]"))
	if dir == "" {
		dir = suggested
	}
	dir, err := filepath.Abs(dir)
	if err != nil {
		return "", err
	}
	if entries, err := os.ReadDir(dir); len(entries) > 0 || (err != nil && !os.IsNotExist(err)) {
		return "", errors.New(dir + " is not an empty folder, so nothing was downloaded")
	}
	if _, err := ghAnswer(".", "repo", "clone", m[1]+"/"+m[2], dir); err != nil {
		return "", err
	}
	paint("92", "  ok  downloaded to "+dir)
	showCommands(dir)
	rememberProject(dir)
	return dir, nil
}

// showCommands lists what the downloaded settings would run on this computer.
func showCommands(dir string) {
	c, found, err := loadConfig(dir)
	if err != nil {
		paint("93", "!!  Its .gitship.json could not be read.")
		return
	}
	if !found {
		return
	}
	commands := append([]string{}, c.Checks...)
	if c.Build != nil && c.Build.Command != "" {
		commands = append(commands, c.Build.Command)
	}
	if c.AfterRelease != "" {
		commands = append(commands, c.AfterRelease)
	}
	if len(commands) == 0 {
		return
	}
	paint("93", "!!  It brings its own commands. They run on your computer when you save or publish:")
	for _, command := range commands {
		paint("93", "      "+command)
	}
	paint("93", "!!  If you do not know who wrote it, read them first.")
}
