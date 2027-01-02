package main

// History shows the last saves and brings one file back. It never rewrites history:
// a restored file is an ordinary change that is not saved yet.

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

func history(root string) error {
	none := errors.New("there is no history yet. Save your changes first")
	top, ok := git(root, "rev-parse", "--show-toplevel")
	if !ok {
		return none
	}
	for count := 10; ; {
		out, ok := git(top, "log", "--date=relative", "--format=%h%x09%ad%x09%s", "-n", strconv.Itoa(count))
		if !ok || out == "" {
			return none
		}
		lines := strings.Split(out, "\n")
		page(filepath.Base(top), "History")
		fmt.Println()
		paint("96", "=== History of "+filepath.Base(top)+" ===")
		for i, line := range lines {
			f := strings.SplitN(line+"\t\t", "\t", 3)
			fmt.Printf("%4d  %-16s%s\n", i+1, f[1], strings.TrimRight(f[2], "\t"))
		}
		answer := readLine("Look inside which save? (M for more, Enter goes back)")
		if strings.EqualFold(answer, "m") && !eof {
			count += 10
			continue
		}
		n, err := strconv.Atoi(answer)
		if err != nil || n < 1 || n > len(lines) {
			wentBack = true
			return nil
		}
		hash, _, _ := strings.Cut(lines[n-1], "\t")
		nextQuestion("save " + strconv.Itoa(n) + ": " + lines[n-1][strings.LastIndex(lines[n-1], "\t")+1:])
		return bringBack(top, hash)
	}
}

func bringBack(top, hash string) error {
	out, err := exec.Command("git", "-C", top, "show", "--first-parent", "-m", "--no-renames", "--name-status", "-z", "--format=", hash).Output()
	if err != nil {
		return err
	}
	parts := strings.Split(strings.Trim(string(out), "\x00\n"), "\x00")
	words := map[string]string{"A": "added", "D": "deleted"}
	var files []string
	for i := 0; i+1 < len(parts); i += 2 {
		word := words[strings.TrimSpace(parts[i])]
		if word == "" {
			word = "changed"
		}
		files = append(files, parts[i+1])
		fmt.Printf("%4d  %s   (%s)\n", len(files), parts[i+1], word)
	}
	if len(files) == 0 {
		fmt.Println("  That save changed no files.")
		return nil
	}
	n, err := strconv.Atoi(readLine("Bring back which file? (Enter goes back)"))
	if err != nil || n < 1 || n > len(files) {
		return nil
	}
	path := files[n-1]
	nextQuestion("file: " + path)
	rev, when := hash, "after it"
	switch choose("  Which version?", []string{"As it was before that save", "As it was right after it"}, 1) {
	case 1:
		rev, when = hash+"^", "before that save"
	case 2:
	default:
		return nothing()
	}
	if _, ok := git(top, "cat-file", "-e", rev+":"+path); !ok {
		fmt.Println("  " + path + " did not exist " + when + ", so there is nothing to bring back.")
		return nil
	}
	spec := ":(top,literal)" + path
	if info, err := os.Lstat(filepath.Join(top, filepath.FromSlash(path))); err == nil {
		if info.IsDir() {
			return errors.New(path + " is a folder now, so the old file cannot take its place. Nothing was changed")
		}
		// never write over something history cannot give back: unsaved edits, or an ignored file
		_, tracked := git(top, "ls-files", "--error-unmatch", "--", spec)
		status, _ := git(top, "status", "--porcelain", "--", spec)
		if !tracked || status != "" {
			return errors.New(path + " has content that is not saved. Save it or put it aside first. Nothing was changed")
		}
		if _, same := git(top, "diff", "--quiet", rev, "--", spec); same {
			fmt.Println("  It is already like that. Nothing changed.")
			return nil
		}
	}
	if why, err := exec.Command("git", "-C", top, "restore", "--source="+rev, "--worktree", "--", spec).CombinedOutput(); err != nil {
		return errors.New("git could not bring it back: " + strings.TrimSpace(string(why)))
	}
	paint("92", "  ok  "+path+" is back. It is not saved yet: look at it, then Save my changes.")
	return nil
}
