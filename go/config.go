package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

// list accepts one value where a list is expected, as the PowerShell version does.
type list[T any] []T

func (l *list[T]) UnmarshalJSON(b []byte) error {
	if b = bytes.TrimSpace(b); len(b) > 0 && b[0] != '[' && string(b) != "null" {
		b = append(append([]byte("["), b...), ']')
	}
	return json.Unmarshal(b, (*[]T)(l))
}

type versionFile struct {
	Path    string `json:"path"`
	Pattern string `json:"pattern"`
}

type config struct {
	Type, Branch, TagPrefix, Description, AfterRelease string
	Changelog                                          bool
	VersionFiles                                       list[versionFile]
	Checks, RequiredChecks, Allow                      list[string]
	Build                                              *build
}

type build struct {
	Command   string
	Artifacts list[string]
}

func defaults() config {
	return config{Type: "generic", Branch: "main", TagPrefix: "v", Changelog: true}
}

// readText drops the byte order mark Windows editors often add.
func readText(path string) (string, error) {
	b, err := os.ReadFile(path)
	return string(bytes.TrimPrefix(b, []byte("\xef\xbb\xbf"))), err
}

func loadConfig(root string) (config, bool, error) {
	c := defaults()
	text, err := readText(filepath.Join(root, ".gitship.json"))
	if errors.Is(err, os.ErrNotExist) {
		return c, false, nil
	}
	if err == nil {
		err = json.Unmarshal([]byte(text), &c)
	}
	if err != nil {
		return c, false, fmt.Errorf(".gitship.json is not valid JSON: %w", err)
	}
	for _, v := range c.VersionFiles {
		if v.Path == "" || v.Pattern == "" {
			return c, false, errors.New("Every entry of \"versionFiles\" in .gitship.json needs a \"path\" and a \"pattern\".")
		}
		rx, err := regexp.Compile(v.Pattern)
		if err != nil {
			return c, false, errors.New("The pattern for " + v.Path + " is not a valid regular expression.")
		}
		if rx.NumSubexp() != 1 {
			return c, false, errors.New("The pattern for " + v.Path + " must contain exactly one (group) around the version number.")
		}
	}
	return c, true, nil
}

func quote(s string) string {
	return `"` + strings.ReplaceAll(strings.ReplaceAll(s, `\`, `\\`), `"`, `\"`) + `"`
}

func block(items []string) string {
	if len(items) == 0 {
		return "[]"
	}
	return "[\n    " + strings.Join(items, ",\n    ") + "\n  ]"
}

func quoted(items []string) []string {
	out := []string{}
	for _, i := range items {
		out = append(out, quote(i))
	}
	return out
}

// writeConfig keeps the exact layout the PowerShell version writes.
func writeConfig(root string, c config) error {
	files := []string{}
	for _, v := range c.VersionFiles {
		files = append(files, `{ "path": `+quote(v.Path)+`, "pattern": `+quote(v.Pattern)+` }`)
	}
	out := []string{"{", `  "type": ` + quote(c.Type) + ",", `  "branch": ` + quote(c.Branch) + ",", `  "tagPrefix": ` + quote(c.TagPrefix) + ",", fmt.Sprintf(`  "changelog": %t,`, c.Changelog)}
	if c.Description != "" {
		out = append(out, `  "description": `+quote(c.Description)+",")
	}
	out = append(out, `  "versionFiles": `+block(files)+",", `  "checks": `+block(quoted(c.Checks))+",", `  "requiredChecks": `+block(quoted(c.RequiredChecks))+",")
	if c.Build != nil {
		out = append(out, `  "build": { "command": `+quote(c.Build.Command)+`, "artifacts": [`+strings.Join(quoted(c.Build.Artifacts), ", ")+`] },`)
	}
	if c.AfterRelease != "" {
		out = append(out, `  "afterRelease": `+quote(c.AfterRelease)+",")
	}
	out = append(out, `  "allow": `+block(quoted(c.Allow)), "}")
	return os.WriteFile(filepath.Join(root, ".gitship.json"), []byte(strings.Join(out, "\n")+"\n"), 0o644)
}
