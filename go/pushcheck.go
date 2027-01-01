package main

// The optional check on a plain "git push": a pre-push hook that only this computer has.

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const hookMark = "# added by gitship: checks what a plain git push sends"

func hookFile(root string) (string, error) {
	if !insideRepo(root) {
		return "", errors.New("this folder is not set up with git yet")
	}
	if shared, ok := git(root, "config", "core.hooksPath"); ok && shared != "" {
		return "", errors.New("git uses a shared hooks folder here (core.hooksPath), so gitship leaves it alone")
	}
	dir, ok := git(root, "rev-parse", "--git-path", "hooks")
	if !ok {
		return "", errors.New("git could not say where its hooks are")
	}
	if !filepath.IsAbs(dir) {
		dir = filepath.Join(root, dir)
	}
	return filepath.Join(dir, "pre-push"), nil
}

func pushCheckState(root string) string {
	file, err := hookFile(root)
	if err != nil {
		return "off"
	}
	text, err := os.ReadFile(file)
	switch {
	case err != nil:
		return "off"
	case strings.Contains(string(text), hookMark):
		return "on"
	}
	return "off (the project has its own hook)"
}

func hookScript(program string) string {
	quoted := "'" + strings.ReplaceAll(filepath.ToSlash(program), "'", `'\''`) + "'"
	return "#!/bin/sh\n" + hookMark + "\ng=" + quoted + "\n[ -x \"$g\" ] || g=$(command -v gitship)\n" +
		"if [ -z \"$g\" ]; then echo 'gitship: not found, so this push is not checked.' >&2; exit 0; fi\nexec \"$g\" check-push \"$1\"\n"
}

func togglePushCheck(root string) error {
	file, err := hookFile(root)
	if err != nil {
		return err
	}
	switch pushCheckState(root) {
	case "on":
		if !ask("Turn the check off?") {
			return nothing()
		}
		if err := os.Remove(file); err != nil {
			return err
		}
		paint("92", "  ok  off")
	case "off":
		fmt.Println("  gitship will check what you send, even when you type\n  git push yourself. Only on this computer.")
		if !ask("Turn it on?") {
			return nothing()
		}
		program, err := thisProgram()
		if err != nil {
			return err
		}
		if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(file, []byte(hookScript(program)), 0o755); err != nil {
			return err
		}
		paint("92", "  ok  on")
	default:
		fmt.Println("  This project already has its own pre-push hook, so gitship leaves it alone.")
	}
	return nil
}

// checkPush is what the hook runs. git sends one line per branch or tag being pushed.
func checkPush(root, remote string, in io.Reader) error {
	var send, have []string
	for scan := bufio.NewScanner(in); scan.Scan(); {
		f := strings.Fields(scan.Text()) // local ref, local id, remote ref, remote id
		if len(f) != 4 || strings.Trim(f[1], "0") == "" {
			continue // a deletion sends nothing
		}
		send = append(send, f[1])
		if _, ok := git(root, "cat-file", "-e", f[3]); ok {
			have = append(have, f[3])
		}
	}
	if len(send) == 0 {
		return nil
	}
	revs := append(append(send, "--not", "--remotes="+remote), have...)
	count, _ := git(root, append([]string{"rev-list", "--count"}, revs...)...)
	word := " saves"
	if count == "1" {
		word = " save"
	}
	fmt.Println("  gitship: checking " + count + word + " before they leave...")
	c, found, err := loadConfig(root)
	if err != nil || !found {
		c = defaults()
	}
	leaks, err := scanHistory(root, c, revs)
	if err != nil {
		return fmt.Errorf("%w. Nothing was sent. To send anyway: git push --no-verify", err)
	}
	if len(leaks) == 0 {
		return nil
	}
	showLeaks(leaks)
	return errors.New("nothing was sent. To send anyway: git push --no-verify")
}
