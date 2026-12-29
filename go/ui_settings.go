package main

// The Settings window: the same ten settings and the same rules as "gitship settings".

import (
	"errors"
	"os/exec"
	"regexp"
	"slices"
	"strings"
)

type uiSettings struct {
	Type, Branch, TagPrefix, Build, AfterRelease string
	Changelog                                    bool
	Checks, RequiredChecks, Artifacts, Allow     []string
}

var tagStart = regexp.MustCompile(`^[A-Za-z0-9._-]{0,20}$`)

func readSettings(root string) (map[string]any, error) {
	c, err := needConfig(root)
	if err != nil {
		return nil, err
	}
	if u := unknownKeys(root); len(u) > 0 {
		return nil, errors.New(".gitship.json has entries gitship does not know (" + strings.Join(u, ", ") + "). Edit the file by hand instead.")
	}
	types := []map[string]string{}
	for _, k := range kinds {
		types = append(types, map[string]string{"id": k.id, "name": k.name})
	}
	types = append(types, map[string]string{"id": "generic", "name": "general (anything else)"})
	build, artifacts := "", []string{}
	if c.Build != nil {
		build, artifacts = c.Build.Command, append(artifacts, c.Build.Artifacts...)
	}
	full := func(v []string) []string { return append([]string{}, v...) }
	return map[string]any{"types": types, "type": c.Type, "branch": c.Branch, "tagPrefix": c.TagPrefix, "changelog": c.Changelog,
		"checks": full(c.Checks), "requiredChecks": full(c.RequiredChecks), "build": build, "artifacts": artifacts,
		"afterRelease": c.AfterRelease, "allow": full(c.Allow)}, nil
}

// writeSettings checks every value before anything is written, and says what changed.
func writeSettings(root string, n uiSettings) (string, error) {
	if _, err := readSettings(root); err != nil {
		return "", err
	}
	c, _, err := loadConfig(root)
	if err != nil {
		return "", err
	}
	line := func(s *string, what string) {
		if err == nil {
			*s, err = oneLine(*s, what)
		}
	}
	lines := func(v []string) {
		for i := range v {
			line(&v[i], "A line")
		}
	}
	line(&n.Branch, "The name")
	line(&n.TagPrefix, "The start")
	line(&n.Build, "The command")
	line(&n.AfterRelease, "The command")
	for _, v := range [][]string{n.Checks, n.RequiredChecks, n.Artifacts, n.Allow} {
		lines(v)
	}
	switch {
	case err != nil:
		return "", err
	case kindOf(n.Type).id != n.Type || (n.Type != "generic" && kindOf(n.Type).detect == nil):
		return "", errors.New("Unknown project type.")
	case n.Branch == "" || exec.Command("git", "check-ref-format", "--branch", n.Branch).Run() != nil:
		return "", errors.New("\"" + n.Branch + "\" is not a name git accepts for a branch.")
	case !tagStart.MatchString(n.TagPrefix):
		return "", errors.New("Version tags can start with letters, numbers, dots, dashes and underscores only (20 at most).")
	case n.Build == "" && len(n.Artifacts) > 0:
		return "", errors.New("Set a build command before adding release files.")
	}
	var changed []string
	note := func(differs bool, what string) {
		if differs {
			changed = append(changed, what)
		}
	}
	oldBuild, oldArtifacts := "", []string(nil)
	if c.Build != nil {
		oldBuild, oldArtifacts = c.Build.Command, c.Build.Artifacts
	}
	note(n.Type != c.Type, "project type")
	note(n.Branch != c.Branch, "main branch")
	note(n.TagPrefix != c.TagPrefix, "version tag start")
	note(n.Changelog != c.Changelog, "changelog")
	note(!slices.Equal(n.Checks, c.Checks), "checks")
	note(!slices.Equal(n.RequiredChecks, c.RequiredChecks), "required GitHub checks")
	note(n.Build != oldBuild, "build command")
	note(!slices.Equal(n.Artifacts, oldArtifacts), "release files")
	note(n.AfterRelease != c.AfterRelease, "after-publishing command")
	note(!slices.Equal(n.Allow, c.Allow), "safety scan skip list")
	if len(changed) == 0 {
		return "Nothing changed.", nil
	}
	c.Type, c.Branch, c.TagPrefix, c.Changelog, c.AfterRelease = n.Type, n.Branch, n.TagPrefix, n.Changelog, n.AfterRelease
	c.Checks, c.RequiredChecks, c.Allow = n.Checks, n.RequiredChecks, n.Allow
	c.Build = nil
	if n.Build != "" {
		c.Build = &build{Command: n.Build, Artifacts: n.Artifacts}
	}
	what := "changed: " + strings.Join(changed, ", ")
	if err := saveSettings(root, c, what); err != nil {
		return "", err
	}
	return "Saved (" + what + ").", nil
}
