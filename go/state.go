package main

import (
	"fmt"
	"path/filepath"
	"strconv"
)

type state struct {
	repo, config, commits, offGitHub bool
	remote, branch, lastTag, main    string
	kind                             string
	changed, unsent                  int
}

func projectState(root string) (state, error) {
	st := state{main: "main"}
	c, found, err := loadConfig(root)
	if err != nil {
		return st, err
	}
	if found {
		st.config, st.main, st.kind = true, c.Branch, c.Type
	}
	if !have("git") || !insideRepo(root) {
		return st, nil
	}
	st.repo = true
	if _, st.commits = git(root, "rev-parse", "--verify", "HEAD"); !st.commits {
		return st, nil
	}
	st.branch, st.changed = current(root), len(changedFiles(root))
	if hasRemote(root) {
		st.remote, _ = git(root, "remote", "get-url", "origin")
		n, known := upstream(root)
		st.unsent, st.offGitHub = n, !known
	}
	st.lastTag, _ = git(root, "describe", "--tags", "--abbrev=0")
	return st, nil
}

func showState(root string, st state) {
	kind := ""
	if st.kind != "" {
		kind = "  (" + kindOf(st.kind).name + ")"
	}
	fmt.Println("  Project      : " + filepath.Base(root) + kind)
	fmt.Println("  Folder       : " + root)
	if !st.repo {
		fmt.Println("  GitHub       : not set up yet")
		return
	}
	if st.remote == "" {
		fmt.Println("  GitHub       : not on GitHub yet")
	} else {
		fmt.Println("  GitHub       : " + st.remote)
	}
	if st.branch == "" {
		return
	}
	if st.branch == st.main {
		fmt.Println("  Working on   : " + st.branch + " (the main copy of your project)")
	} else {
		fmt.Println("  Working on   : " + st.branch + " (a separate copy for one change)")
	}
	if st.changed > 0 {
		fmt.Println("  Not saved    : " + strconv.Itoa(st.changed) + " file(s) changed since your last save")
	} else {
		fmt.Println("  Not saved    : nothing - everything is saved")
	}
	switch {
	case st.remote == "":
	case st.offGitHub:
		fmt.Println("  Sent         : this copy is not on GitHub yet")
	case st.unsent > 0:
		fmt.Println("  Sent         : " + strconv.Itoa(st.unsent) + " save(s) are only on this computer so far")
	default:
		fmt.Println("  Sent         : everything is on GitHub")
	}
	if st.lastTag != "" {
		fmt.Println("  Published    : " + st.lastTag)
	} else {
		fmt.Println("  Published    : no version published yet")
	}
}
