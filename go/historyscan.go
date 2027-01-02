package main

// The secret scan of old saves. It reads every version of every file that the given
// commits brought in, with the same rules as the scan of today's files, and never
// prints a secret or changes history.

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"strconv"
	"strings"
)

var allHistory = []string{"--branches", "--remotes", "--tags", "HEAD"}

// scanHistory describes each secret once, at the oldest commit that holds it.
func scanHistory(top string, c config, revs []string) (found []string, err error) {
	args := []string{"-C", top, "-c", "core.quotepath=false", "log", "--reverse", "--raw", "--no-abbrev", "--no-renames", "-m", "--date=short", "--format=commit %H %ad"}
	out, err := exec.Command("git", append(append(args, revs...), "--")...).Output()
	if err != nil {
		return nil, errors.New("git could not list the old saves")
	}
	type version struct{ path, commit, sha string }
	var wanted []version
	var ids strings.Builder
	commit, seen := "", map[string]bool{}
	for _, line := range strings.Split(string(out), "\n") {
		if rest, ok := strings.CutPrefix(line, "commit "); ok {
			id, date, _ := strings.Cut(rest, " ")
			commit = fmt.Sprintf("%.7s %s", id, date)
			continue
		}
		meta, path, ok := strings.Cut(line, "\t")
		f := strings.Fields(meta)
		if !ok || len(f) != 5 || f[4] == "D" || f[1] == "160000" {
			continue
		}
		if plain, err := strconv.Unquote(path); err == nil {
			path = plain
		}
		if path == ".gitship.json" || allowed(c, path) || seen[f[3]+path] {
			continue
		}
		seen[f[3]+path] = true
		if secretName(path) && !seen["name "+path] {
			seen["name "+path] = true
			found = append(found, fmt.Sprintf("%s  %s  - a file that normally holds secrets", commit, path))
		}
		if !binaryExt.MatchString(path) {
			wanted = append(wanted, version{path, commit, f[3]})
			ids.WriteString(f[3] + "\n")
		}
	}
	cat := exec.Command("git", "-C", top, "cat-file", "--batch")
	cat.Stdin = strings.NewReader(ids.String())
	pipe, err := cat.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := cat.Start(); err != nil {
		return nil, err
	}
	in := bufio.NewReader(pipe)
	defer func() {
		io.Copy(io.Discard, in) // Wait hangs while git still has something to say
		cat.Wait()
	}()
	for _, v := range wanted {
		header, err := in.ReadString('\n')
		f := strings.Fields(header)
		if err != nil || len(f) != 3 {
			return nil, errors.New("an old version of " + v.path + " could not be read, so the check is not complete")
		}
		size, _ := strconv.Atoi(f[2])
		if size > 1<<20 {
			if _, err := io.CopyN(io.Discard, in, int64(size)+1); err != nil {
				return nil, err
			}
			continue
		}
		b := make([]byte, size+1)
		if _, err := io.ReadFull(in, b); err != nil {
			return nil, err
		}
		secretLines(b[:size], func(line int, kind, secret string) {
			if !seen["text "+v.path+secret] {
				seen["text "+v.path+secret] = true
				found = append(found, fmt.Sprintf("%s  %s:%d  - looks like %s", v.commit, v.path, line, kind))
			}
		})
	}
	return found, nil
}

func showLeaks(found []string) {
	for i, line := range found {
		if i == 20 {
			paint("93", fmt.Sprintf("!!  ... and %d more", len(found)-20))
			break
		}
		paint("93", "!!  "+line)
	}
}

// lookThroughHistory reports on every old save and returns how many secrets it saw.
func lookThroughHistory(root string, c config) (int, error) {
	if answer, _ := git(root, "rev-parse", "--is-shallow-repository"); answer == "true" {
		return 0, errors.New("this copy does not hold the whole history, so old saves cannot be checked")
	}
	count, _ := git(root, append([]string{"rev-list", "--count"}, allHistory...)...)
	word := " saves"
	if count == "1" {
		word = " save"
	}
	fmt.Println("  Looking through " + count + word + " on all branches...")
	found, err := scanHistory(root, c, allHistory)
	if err != nil {
		return 0, err
	}
	if len(found) == 0 {
		paint("92", "  ok  no secrets in old saves")
		return 0, nil
	}
	paint("93", "!!  Old saves hold what looks like keys or passwords:")
	showLeaks(found)
	fmt.Println("    Deleting a file now does not remove it from history.\n    Cancel that key or password where it came from.")
	return len(found), nil
}
