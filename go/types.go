package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// kind is everything gitship knows about one kind of project. The first one that recognises a folder wins.
type kind struct {
	id, name, ci, dependabot string
	ignore                   []string
	detect                   func(root string) bool
	fill                     func(root string, c *config) error
	workflow                 string // a pack's own CI file; empty means templates/<ci>
}

var skipDirs = map[string]bool{".git": true, "node_modules": true, "vendor": true, "dist": true, "build": true, ".venv": true, "venv": true, "__pycache__": true, ".idea": true}

func has(root string, names ...string) bool {
	for _, n := range names {
		if _, err := os.Stat(filepath.Join(root, n)); err == nil {
			return true
		}
	}
	return false
}

// listFiles lists folders' contents first, then files, each in name order, like the PowerShell version.
func listFiles(dir string, depth int) []string {
	entries, _ := os.ReadDir(dir)
	sort.SliceStable(entries, func(i, j int) bool {
		a, b := entries[i], entries[j]
		if a.IsDir() != b.IsDir() {
			return a.IsDir()
		}
		return strings.ToLower(a.Name()) < strings.ToLower(b.Name())
	})
	var found []string
	for _, e := range entries {
		full := filepath.Join(dir, e.Name())
		if !e.IsDir() {
			found = append(found, full)
		} else if depth > 0 && !skipDirs[strings.ToLower(e.Name())] {
			found = append(found, listFiles(full, depth-1)...)
		}
	}
	return found
}

func anyFile(root string, depth int, rx string) bool {
	re := regexp.MustCompile(rx)
	for _, f := range listFiles(root, depth) {
		if re.MatchString(filepath.Base(f)) {
			return true
		}
	}
	return false
}

// firstVersion records the first file with a matching name that holds a version number.
func firstVersion(root string, c *config, pattern, names, except string) {
	re := regexp.MustCompile(pattern)
	for _, f := range listFiles(root, 5) {
		base := strings.ToLower(filepath.Base(f))
		if !regexp.MustCompile(names).MatchString(base) || (except != "" && strings.HasSuffix(base, except)) {
			continue
		}
		if text, err := readText(f); err == nil && re.MatchString(text) {
			rel, _ := filepath.Rel(root, f)
			c.VersionFiles = append(c.VersionFiles, versionFile{filepath.ToSlash(rel), pattern})
			return
		}
	}
}

const (
	jsonVersion = `"version"\s*:\s*"(\d+\.\d+\.\d+)"`
	tomlVersion = `(?m)^version\s*=\s*"(\d+\.\d+\.\d+)"`
)

var kinds = []kind{
	{"go", "Go", "ci-go.yml", "gomod", []string{"# go", "/dist/", "*.exe", "*.test"},
		func(r string) bool { return has(r, "go.mod") },
		func(r string, c *config) error {
			firstVersion(r, c, `(?m)^\s*(?:const|var)\s+version\s*=\s*"(\d+\.\d+\.\d+)"`, `\.go$`, "_test.go")
			c.Checks = list[string]{"go-fmt", "go vet ./...", "go test ./..."}
			return nil
		}, ""},
	{"node", "Node.js", "ci-node.yml", "npm", []string{"# node", "node_modules/", "*.log"},
		func(r string) bool { return has(r, "package.json") },
		func(r string, c *config) error {
			text, err := readText(filepath.Join(r, "package.json"))
			var p struct{ Scripts map[string]any }
			if err == nil {
				err = json.Unmarshal([]byte(text), &p)
			}
			if err != nil {
				return err
			}
			c.VersionFiles = append(c.VersionFiles, versionFile{"package.json", jsonVersion})
			if has(r, "package-lock.json") {
				c.VersionFiles = append(c.VersionFiles, versionFile{"package-lock.json", jsonVersion})
			}
			if _, ok := p.Scripts["lint"]; ok {
				c.Checks = append(c.Checks, "npm run lint")
			}
			if t, ok := p.Scripts["test"]; ok {
				if s, _ := t.(string); !strings.Contains(strings.ToLower(s), "no test specified") {
					c.Checks = append(c.Checks, "npm test")
				}
			}
			if _, ok := p.Scripts["build"]; ok {
				c.Checks = append(c.Checks, "npm run build")
			}
			return nil
		}, ""},
	{"python", "Python", "ci-python.yml", "pip", []string{"# python", "__pycache__/", "*.pyc", ".venv/", "venv/"},
		func(r string) bool { return has(r, "pyproject.toml", "setup.py", "requirements.txt") },
		func(r string, c *config) error {
			if text, err := readText(filepath.Join(r, "pyproject.toml")); err == nil && regexp.MustCompile(tomlVersion).MatchString(text) {
				c.VersionFiles = append(c.VersionFiles, versionFile{"pyproject.toml", tomlVersion})
			}
			if anyFile(r, 4, `(?i)^(test_.*|.*_test)\.py$`) {
				c.Checks = list[string]{"python -m pytest"}
			}
			return nil
		}, ""},
	{"appsscript", "Google Apps Script", "ci-appsscript.yml", "", []string{"# apps script", "node_modules/"},
		func(r string) bool { return has(r, ".clasp.json") || anyFile(r, 3, `(?i)\.gs$`) },
		func(r string, c *config) error {
			firstVersion(r, c, `(?m)^\s*(?:const|var|let)\s+VERSION\s*=\s*['"](\d+\.\d+\.\d+)['"]`, `\.(gs|js)$`, "")
			return nil
		}, ""},
}

func kindOf(id string) kind {
	all, _ := allKinds()
	for _, k := range all {
		if k.id == id {
			return k
		}
	}
	name := id
	if id == "generic" {
		name = "general"
	}
	return kind{id: id, name: name, ci: "ci-generic.yml"}
}
