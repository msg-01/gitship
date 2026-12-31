package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
)

var dryRun bool

// inShell runs a command from the project's settings in the project folder.
func inShell(root, line string) int {
	c := shellCommand(line)
	c.Dir, c.Stdin, c.Stdout, c.Stderr = root, os.Stdin, os.Stdout, os.Stderr
	if err := c.Run(); err != nil {
		var exit *exec.ExitError
		if errors.As(err, &exit) {
			return exit.ExitCode()
		}
		return 1
	}
	return 0
}

func runChecks(root string, c config) error {
	if err := secretGuard(root, c); err != nil {
		return err
	}
	logStep("safety scan: no secrets found", 0)
	good("no secrets found in the files")
	for _, check := range c.Checks {
		if check == "" {
			continue
		}
		step("check: " + check)
		if check == "go-fmt" {
			cmd := exec.Command("gofmt", "-l", ".")
			cmd.Dir, cmd.Stderr = root, os.Stderr
			out, err := cmd.Output()
			if errors.Is(err, exec.ErrNotFound) {
				return errors.New("gofmt is not installed. Install Go from https://go.dev/dl")
			}
			if bad := strings.TrimSpace(string(out)); bad != "" {
				logStep("check: go-fmt", 1)
				return errors.New("These files need gofmt -w:\n" + bad)
			}
			logStep("check: go-fmt", 0)
		} else {
			code := inShell(root, check)
			logStep("check: "+check, code)
			if code != 0 {
				return fmt.Errorf("The check failed (exit code %d): %s", code, check)
			}
		}
	}
	return nil
}

func check(root string) error {
	c, err := needConfig(root)
	if err != nil {
		return err
	}
	step("Checks")
	if err := runChecks(root, c); err != nil {
		return err
	}
	if err := downloadGuard(root, c); err != nil {
		return err
	}
	fmt.Println()
	paint("92", "All checks passed.")
	if _, ok := git(root, "rev-parse", "HEAD"); ok && ask("Also look through every old save? It can take a while.") {
		if _, err := lookThroughHistory(root, c); err != nil {
			paint("93", "!!  "+err.Error())
		}
	}
	return nil
}

type semver [3]int

var plainVersion = regexp.MustCompile(`^(\d+)\.(\d+)\.(\d+)$`)

func parseVersion(text string) (v semver, ok bool) {
	m := plainVersion.FindStringSubmatch(text)
	for i := range v {
		if m == nil {
			return v, false
		}
		v[i], _ = strconv.Atoi(m[i+1])
	}
	return v, true
}

func (v semver) String() string { return fmt.Sprintf("%d.%d.%d", v[0], v[1], v[2]) }

func (v semver) newer(o semver) bool {
	for i := range v {
		if v[i] != o[i] {
			return v[i] > o[i]
		}
	}
	return false
}

func (v semver) next(kind string) semver {
	switch kind {
	case "major":
		return semver{v[0] + 1, 0, 0}
	case "minor":
		return semver{v[0], v[1] + 1, 0}
	case "patch":
		return semver{v[0], v[1], v[2] + 1}
	}
	return v
}

// findVersion returns a version file's text and where the number sits in it.
func findVersion(root string, f versionFile) (string, []int, error) {
	// the settings may come from a downloaded project, so never leave its folder
	if !filepath.IsLocal(f.Path) {
		return "", nil, errors.New("The version file " + f.Path + " (from .gitship.json) is outside the project.")
	}
	text, err := readText(filepath.Join(root, f.Path))
	if errors.Is(err, os.ErrNotExist) {
		return "", nil, errors.New("The version file " + f.Path + " (from .gitship.json) does not exist.")
	}
	if err != nil {
		return "", nil, err
	}
	rx, err := regexp.Compile(f.Pattern)
	if err != nil {
		return "", nil, err
	}
	at := rx.FindStringSubmatchIndex(text)
	if at == nil || at[2] < 0 {
		return "", nil, errors.New("No version found in " + f.Path + " with the pattern from .gitship.json.")
	}
	return text, at[2:4], nil
}

func latestTagVersion(root string, c config) (best semver, found bool) {
	tags, _ := git(root, "tag", "--list", c.TagPrefix+"*")
	for _, t := range strings.Split(tags, "\n") {
		if len(t) < len(c.TagPrefix) {
			continue
		}
		if v, ok := parseVersion(t[len(c.TagPrefix):]); ok && (!found || v.newer(best)) {
			best, found = v, true
		}
	}
	return best, found
}

// currentVersion comes from the version files (they must agree), or else the newest tag, or else 0.0.0.
func currentVersion(root string, c config) (semver, bool, error) {
	var texts, listed []string
	for _, f := range c.VersionFiles {
		text, at, err := findVersion(root, f)
		if err != nil {
			return semver{}, false, err
		}
		texts = append(texts, text[at[0]:at[1]])
		listed = append(listed, f.Path+" = "+text[at[0]:at[1]])
	}
	if len(texts) == 0 {
		v, _ := latestTagVersion(root, c)
		return v, false, nil
	}
	for _, t := range texts {
		if t != texts[0] {
			return semver{}, false, errors.New("The version files disagree:\n  " + strings.Join(listed, "\n  ") + "\nMake them equal and commit, then run again.")
		}
	}
	v, ok := parseVersion(texts[0])
	if !ok {
		return v, false, errors.New("\"" + texts[0] + "\" is not a version like 1.2.3.")
	}
	return v, true, nil
}

func setVersionFiles(root string, c config, next string) error {
	for _, f := range c.VersionFiles {
		text, at, err := findVersion(root, f)
		if err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(root, f.Path), []byte(text[:at[0]]+next+text[at[1]:]), 0o644); err != nil {
			return err
		}
	}
	return nil
}

func hasSection(text, ver string) bool {
	return regexp.MustCompile(`(?m)^## ` + regexp.QuoteMeta(ver) + `\s*$`).MatchString(text)
}

// updateChangelog says "kept" when the section already exists, and changes the file only when write is true.
func updateChangelog(root, ver, lastTag string, write bool) (string, error) {
	path := filepath.Join(root, "CHANGELOG.md")
	text, err := readText(path)
	if errors.Is(err, os.ErrNotExist) {
		text = "# Changelog\n\n"
	} else if err != nil {
		return "", err
	}
	if hasSection(text, ver) {
		return "kept", nil
	}
	nl := "\n"
	if strings.Contains(text, "\r\n") {
		nl = "\r\n"
	}
	span := "HEAD"
	if lastTag != "" {
		span = lastTag + "..HEAD"
	}
	log, _ := git(root, "log", span, "--no-merges", "--pretty=format:%s")
	entry := "## " + ver + nl
	var subjects []string
	for _, s := range strings.Split(log, "\n") {
		if s != "" && !strings.HasPrefix(strings.ToLower(s), "chore: release") {
			subjects = append(subjects, "- "+s)
		}
	}
	if len(subjects) == 0 {
		subjects = []string{"- Maintenance release"}
	}
	entry += strings.Join(subjects, nl) + nl + nl
	if at := regexp.MustCompile(`(?m)^## `).FindStringIndex(text); at != nil {
		text = text[:at[0]] + entry + text[at[0]:]
	} else {
		text = strings.TrimRight(text, " \t\r\n") + nl + nl + entry
	}
	if write {
		return "written", os.WriteFile(path, []byte(text), 0o644)
	}
	return "written", nil
}

func askReleaseKind(root string, c config) string {
	labels := []string{"A small fix (bug fixes only)", "A new feature", "A big change (things now work differently)"}
	kinds := []string{"patch", "minor", "major"}
	if v, fromFiles, err := currentVersion(root, c); err == nil {
		for i, k := range kinds {
			labels[i] += ":  " + v.String() + " -> " + v.next(k).String()
		}
		if fromFiles {
			labels = append(labels, "Publish the version that is already in the project (the first release)")
			kinds = append(kinds, "current")
		}
	}
	if pick := choose("What kind of release is this?", labels, 0); pick > 0 {
		return kinds[pick-1]
	}
	return ""
}

func release(root string) error {
	c, err := needConfig(root)
	if err != nil {
		return err
	}
	kind := strings.ToLower(kindArg)
	if kind == "" {
		kind = askReleaseKind(root, c)
	}
	if kind != "current" && kind != "patch" && kind != "minor" && kind != "major" {
		return errors.New("Say which kind:  gitship release current | patch | minor | major")
	}
	if _, commits := git(root, "rev-parse", "--verify", "HEAD"); !insideRepo(root) || !commits {
		return errors.New("This folder is not a repository with commits yet. Run:  gitship setup")
	}
	if !hasRemote(root) {
		return errors.New("There is no GitHub remote yet. Run:  gitship setup")
	}
	if b := current(root); b != c.Branch {
		return errors.New("You are on '" + b + "'. Releases are made from " + c.Branch + " (merge your work first).")
	}
	if dirty, _ := git(root, "status", "--porcelain"); dirty != "" {
		return errors.New("There are changes that are not committed:\n" + dirty)
	}
	step("Making sure everything is in order")
	if err := runGit(root, "fetch", "origin", c.Branch, "--tags", "--quiet"); err != nil {
		return err
	}
	if n, _ := git(root, "rev-list", "--count", "HEAD..origin/"+c.Branch); n != "0" && n != "" {
		return errors.New("GitHub has " + n + " newer commit(s) on " + c.Branch + ". Run  git pull  first.")
	}
	cur, fromFiles, err := currentVersion(root, c)
	if err != nil {
		return err
	}
	if kind == "current" && !fromFiles {
		return errors.New("This project keeps no version number in a file, so there is no \"current\" version. Start with:  gitship release minor  (0.1.0)  or  major  (1.0.0)")
	}
	next := cur.next(kind)
	ver := next.String()
	tag := c.TagPrefix + ver
	if found, _ := git(root, "tag", "-l", tag); found != "" {
		return errors.New("The tag " + tag + " already exists. Use patch, minor or major to move on.")
	}
	latest, tagged := latestTagVersion(root, c)
	lastTag := ""
	if tagged {
		lastTag = c.TagPrefix + latest.String()
		if !next.newer(latest) {
			return errors.New("Version " + ver + " is not newer than the latest tag " + lastTag + ". Fix the version files or choose a bigger step.")
		}
	}
	fmt.Println("    version now  : " + cur.String())
	fmt.Println("    this release : " + ver + "  (tag " + tag + ")")
	if tagged {
		n, _ := git(root, "rev-list", "--count", lastTag+"..HEAD")
		fmt.Println("    since " + lastTag + " : " + n + " commit(s)")
	}
	if kind == "current" && c.Changelog {
		if text, err := readText(filepath.Join(root, "CHANGELOG.md")); err != nil || !hasSection(text, ver) {
			return errors.New("CHANGELOG.md has no \"## " + ver + "\" section. Write what this version contains, commit it, and run again.")
		}
	}
	var plan []string
	if kind != "current" {
		for _, f := range c.VersionFiles {
			plan = append(plan, "write version "+ver+" into "+f.Path)
		}
		if c.Changelog {
			how, err := updateChangelog(root, ver, lastTag, false)
			if err != nil {
				return err
			}
			if how == "kept" {
				plan = append(plan, "CHANGELOG.md already has a section for "+ver+" - it is kept as you wrote it")
			} else {
				plan = append(plan, "add a section for "+ver+" to CHANGELOG.md, built from your saves since the last version")
			}
		}
		if len(c.VersionFiles) > 0 || c.Changelog {
			plan = append(plan, "save that as \"chore: release "+tag+"\"")
		}
	}
	plan = append(plan, "label this point of your project "+tag+" and send it to GitHub", "GitHub then runs its checks, builds your downloads and publishes the release")
	fmt.Println()
	if dryRun {
		paint("92", "Practice run - this is what WOULD happen (nothing is changed):")
	} else {
		paint("92", "This is what will happen:")
	}
	for i, line := range plan {
		fmt.Printf("  %d. %s\n", i+1, line)
	}
	if dryRun {
		fmt.Println("\nRun the same command without -DryRun to do it for real.")
		return nil
	}
	step("Safety scan and checks")
	if err := downloadGuard(root, c); err != nil {
		return err
	}
	if err := runChecks(root, c); err != nil {
		return err
	}
	if !ask("Publish " + tag + " now? This cannot be taken back quietly.") {
		return errors.New("Stopped. Nothing was changed.")
	}
	if kind != "current" {
		step("Updating the version number and the changelog")
		if err := setVersionFiles(root, c, ver); err != nil {
			return err
		}
		var paths []string
		for _, f := range c.VersionFiles {
			paths = append(paths, f.Path)
		}
		if c.Changelog {
			how, err := updateChangelog(root, ver, lastTag, true)
			if err != nil {
				return err
			}
			fmt.Println("    CHANGELOG.md: " + how)
			paths = append(paths, "CHANGELOG.md")
		}
		if len(paths) > 0 {
			if err := runGit(root, append([]string{"add"}, paths...)...); err != nil {
				return err
			}
			if _, clean := git(root, "diff", "--cached", "--quiet"); !clean {
				if err := runGit(root, "commit", "-q", "-m", "chore: release "+tag); err != nil {
					return err
				}
			}
		}
	}
	step("Publishing " + tag)
	if err := runGit(root, "tag", "-a", tag, "-m", tag); err != nil {
		return err
	}
	if err := runGit(root, "push", "-q", "--atomic", "origin", c.Branch, tag); err != nil {
		return err
	}
	if c.AfterRelease != "" {
		step("Running your afterRelease command")
		line := strings.ReplaceAll(strings.ReplaceAll(c.AfterRelease, "{version}", ver), "{tag}", tag)
		if code := inShell(root, line); code != 0 {
			warn(fmt.Sprintf("The release is published, but the afterRelease command failed (exit code %d): %s", code, line))
		}
	}
	fmt.Println()
	paint("92", tag+" is on GitHub. GitHub now builds and publishes the release by itself (a few minutes).")
	if _, err := exec.LookPath("gh"); err == nil {
		if url := ghOut(root, "repo", "view", "--json", "url", "--jq", ".url"); url != "" {
			fmt.Println("  Watch it: " + url + "/actions")
		}
	}
	return nil
}
