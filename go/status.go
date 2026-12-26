package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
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
	cfg, hasConfig, err := loadConfig(root)
	if err != nil {
		return err
	}
	step("Where things stand")
	kind := ""
	if hasConfig && cfg.Type != "" {
		kind = "  (" + kindOf(cfg.Type).name + ")"
	}
	fmt.Println("  Project      : " + filepath.Base(root) + kind)
	fmt.Println("  Folder       : " + root)

	// a folder inside someone else's repository does not count as set up
	prefix, inside := git(root, "rev-parse", "--show-prefix")
	if !inside || prefix != "" {
		fmt.Println("  GitHub       : not set up yet")
		return nil
	}
	_, commits := git(root, "rev-parse", "--verify", "HEAD")
	remote := ""
	if names, _ := git(root, "remote"); commits && strings.Contains("\n"+names+"\n", "\norigin\n") {
		remote, _ = git(root, "remote", "get-url", "origin")
	}
	if remote == "" {
		fmt.Println("  GitHub       : not on GitHub yet")
	} else {
		fmt.Println("  GitHub       : " + remote)
	}
	if !commits {
		return nil
	}

	if branch, _ := git(root, "branch", "--show-current"); branch != "" {
		if branch == cfg.Branch {
			fmt.Println("  Working on   : " + branch + " (the main copy of your project)")
		} else {
			fmt.Println("  Working on   : " + branch + " (a separate copy for one change)")
		}
		changed := 0
		out, _ := git(root, "-c", "core.quotepath=false", "status", "--porcelain", "-uall")
		if out != "" {
			changed = len(strings.Split(out, "\n"))
		}
		if changed > 0 {
			fmt.Printf("  Not saved    : %d file(s) changed since your last save\n", changed)
		} else {
			fmt.Println("  Not saved    : nothing - everything is saved")
		}
		if remote != "" {
			if _, up := git(root, "rev-parse", "--abbrev-ref", "@{u}"); !up {
				fmt.Println("  Sent         : this copy is not on GitHub yet")
			} else {
				count, _ := git(root, "rev-list", "--count", "@{u}..HEAD")
				if n, _ := strconv.Atoi(count); n > 0 {
					fmt.Printf("  Sent         : %d save(s) are only on this computer so far\n", n)
				} else {
					fmt.Println("  Sent         : everything is on GitHub")
				}
			}
		}
		if tag, ok := git(root, "describe", "--tags", "--abbrev=0"); ok {
			fmt.Println("  Published    : " + tag)
		} else {
			fmt.Println("  Published    : no version published yet")
		}
	}

	step("Your latest saves")
	if err := show(root, "git", "--no-pager", "-C", root, "log", "-n", "6", "--format=    %ar   %s"); err != nil {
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
