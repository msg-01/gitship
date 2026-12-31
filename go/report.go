package main

import (
	"bytes"
	"fmt"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
	"unicode/utf16"
)

var itoa = strconv.Itoa

func have(tool string) bool { _, err := exec.LookPath(tool); return err == nil }

func versionOf(tool string) string {
	out, _ := exec.Command(tool, "--version").Output()
	first, _, _ := strings.Cut(string(out), "\n")
	return strings.TrimSpace(first)
}

func signedIn() bool { return exec.Command("gh", "auth", "status").Run() == nil }

func good(text string) { paint("92", "  ok  "+text) }

func doctor(root string) error {
	problems := 0
	bad := func(text string) { paint("91", "  --  "+text); problems++ }
	step("Is this computer ready?")
	fmt.Println("    gitship " + version + "   (" + runtime.GOOS + "/" + runtime.GOARCH + ")")
	if have("git") {
		good(versionOf("git"))
	} else {
		bad("git is missing - install it from https://git-scm.com/downloads")
	}
	if have("gh") {
		v := versionOf("gh")
		if v == "" {
			v = "GitHub CLI found"
		}
		good(v)
		if signedIn() {
			good("signed in to GitHub as " + ghOut("", "api", "user", "--jq", ".login"))
		} else {
			bad("not signed in - run:  gh auth login --web")
		}
	} else {
		bad("GitHub CLI is missing - install it from https://cli.github.com")
	}
	if have("git") {
		if n, _ := git(root, "config", "--global", "user.name"); n != "" {
			good("name on commits: " + n)
		} else {
			warn("no global name on commits - gitship setup sets one for each project from your GitHub account")
		}
	}
	step("This folder: " + root)
	c, found, err := loadConfig(root)
	if err != nil {
		return err
	}
	if found {
		good(".gitship.json found (type: " + c.Type + ")")
	} else {
		warn("no .gitship.json yet - run:  gitship init")
	}
	_, broken := allKinds()
	for _, p := range broken {
		warn("skipped a " + p)
	}
	if have("git") && insideRepo(root) {
		good("it is a git repository")
		if hasRemote(root) {
			url, _ := git(root, "remote", "get-url", "origin")
			good("connected to " + url)
		} else {
			warn("not on GitHub yet - run:  gitship setup")
		}
	}
	fmt.Println()
	if problems == 0 {
		paint("92", "Ready.")
	} else {
		paint("93", itoa(problems)+" thing(s) to fix first (see above).")
	}
	return nil
}

func reportText(root string) string {
	r := []string{"=== gitship report ===", "gitship        " + version, "System         " + runtime.GOOS + "/" + runtime.GOARCH}
	if have("git") {
		r = append(r, "git            "+strings.TrimPrefix(versionOf("git"), "git version "))
	} else {
		r = append(r, "git            missing")
	}
	if have("gh") {
		v := strings.TrimPrefix(versionOf("gh"), "gh version ")
		if v == "" {
			v = "found"
		}
		if signedIn() {
			v += ", signed in"
		} else {
			v += ", not signed in"
		}
		r = append(r, "gh             "+v)
	} else {
		r = append(r, "gh             missing")
	}
	c, found, err := loadConfig(root)
	switch {
	case err != nil:
		r = append(r, "Project type   none found here  ("+err.Error()+")")
	case !found:
		r = append(r, "Project type   none found here")
	default:
		r = append(r, "Project type   "+kindOf(c.Type).name)
	}
	r = append(r, "Folder         "+root)
	switch {
	case !have("git") || !insideRepo(root):
		r = append(r, "Repository     not a git repository")
	case hasRemote(root):
		r = append(r, "Repository     connected to GitHub")
	default:
		r = append(r, "Repository     not on GitHub yet")
	}
	r = append(r, "", "Last steps (newest last)")
	tail := logTail(25)
	if len(tail) == 0 {
		r = append(r, "  (no steps recorded yet)")
	}
	for _, l := range tail {
		r = append(r, "  "+l)
	}
	return redact(strings.Join(r, "\n"))
}

// toClipboard uses whatever this system has for copying text.
func toClipboard(text string) bool {
	tools := [][]string{{"wl-copy"}, {"xclip", "-selection", "clipboard"}}
	data := []byte(text)
	switch runtime.GOOS {
	case "darwin":
		tools = [][]string{{"pbcopy"}}
	case "windows":
		tools = [][]string{{"clip.exe"}}
		// clip.exe reads UTF-16 correctly; plain bytes would garble non-English folder names
		data = []byte{0xff, 0xfe}
		for _, u := range utf16.Encode([]rune(text)) {
			data = append(data, byte(u), byte(u>>8))
		}
	}
	for _, t := range tools {
		if have(t[0]) {
			c := exec.Command(t[0], t[1:]...)
			c.Stdin = bytes.NewReader(data)
			if c.Run() == nil {
				return true
			}
		}
	}
	return false
}

func report(root string) error {
	text := reportText(root)
	fmt.Println("\n" + text + "\n")
	if toClipboard(text) {
		good("Copied to the clipboard. Look it over, then paste it into your issue.")
	} else {
		fmt.Println("Select the text above, look it over, then paste it into your issue.")
	}
	return nil
}
