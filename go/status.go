package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// findRoot walks up to the nearest folder holding .gitship.json or .git; with neither, the start folder is the project.
func findRoot(start string) string {
	first, err := filepath.Abs(start)
	if err != nil {
		return start
	}
	for p := first; ; p = filepath.Dir(p) {
		for _, mark := range []string{".gitship.json", ".git"} {
			if _, err := os.Stat(filepath.Join(p, mark)); err == nil {
				return p
			}
		}
		if filepath.Dir(p) == p {
			return first
		}
	}
}

// git runs a quiet look-up; ok is false when git says no.
func git(root string, args ...string) (string, bool) {
	out, err := exec.Command("git", append([]string{"-C", root}, args...)...).Output()
	return strings.TrimSpace(string(out)), err == nil
}

// show runs a program in the project folder, writing straight to the screen. gh picks the repository from that folder.
func show(dir, name string, args ...string) error {
	c := exec.Command(name, args...)
	c.Dir = dir
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
	return c.Run()
}

func status(root string) error {
	if _, err := exec.LookPath("git"); err != nil {
		return errors.New("git is not installed. See https://git-scm.com/downloads")
	}
	st, err := projectState(root)
	if err != nil {
		return err
	}
	step("Where things stand")
	showState(root, st)
	if !st.repo || !st.commits {
		return nil
	}
	remote := st.remote

	step("Your latest saves")
	err = show(root, "git", "--no-pager", "-C", root, "log", "-n", "6", "--format=    %ar   %s")
	logStep("git log -n 6 --format=    %ar   %s", exitCode(err))
	if err != nil {
		return errors.New("git log failed")
	}
	step("Published versions")
	if tags, _ := git(root, "tag", "--sort=-creatordate"); tags == "" {
		fmt.Println("    (no version published yet)")
	} else {
		for i, t := range strings.Split(tags, "\n") {
			if i < 3 {
				fmt.Println("    " + t)
			}
		}
	}
	if _, err := exec.LookPath("gh"); err == nil && remote != "" {
		step("GitHub: latest check runs")
		_ = show(root, "gh", "run", "list", "--limit", "5")
		step("GitHub: published releases")
		_ = show(root, "gh", "release", "list", "--limit", "3")
	}
	return nil
}
