package main

// A pack is a kind of project as data: a folder holding pack.json and its GitHub workflow.
// Some are built in; yours go in "my-packs" in gitship's own folder, which updates never touch.

import (
	"bytes"
	"embed"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
)

//go:embed all:packs
var builtInPacks embed.FS

var plainWord = regexp.MustCompile(`^[a-z0-9][a-z0-9-]*$`)

func readPack(dir fs.FS, folder string) (kind, error) {
	var p struct {
		ID, Name, Dependabot, CI string
		Detect                   struct{ Files []string }
		Version                  []versionFile
		Checks, Ignore           []string
	}
	none := kind{}
	raw, err := fs.ReadFile(dir, path.Join(folder, "pack.json"))
	if err != nil {
		return none, errors.New("there is no pack.json")
	}
	if err := json.Unmarshal(bytes.TrimPrefix(raw, []byte("\ufeff")), &p); err != nil {
		return none, errors.New("pack.json is not valid: " + err.Error())
	}
	if !plainWord.MatchString(p.ID) || p.ID == "generic" || p.Name == "" {
		return none, errors.New(`"id" (small letters, digits, -) and "name" are needed`)
	}
	if p.Dependabot != "" && !plainWord.MatchString(p.Dependabot) {
		return none, errors.New(`"dependabot" must be one word`)
	}
	if len(p.Detect.Files) == 0 {
		return none, errors.New(`"detect.files" is empty`)
	}
	for _, pattern := range p.Detect.Files {
		if _, err := path.Match(pattern, ""); err != nil || strings.ContainsAny(pattern, `/\`) {
			return none, errors.New(`"detect.files" can only name files in the project's top folder`)
		}
	}
	for _, v := range p.Version {
		re, err := regexp.Compile(v.Pattern)
		if err != nil || re.NumSubexp() < 1 || !filepath.IsLocal(v.Path) {
			return none, errors.New(`"version" needs a path inside the project and a pattern with one (group)`)
		}
	}
	if p.CI == "" {
		p.CI = "ci.yml"
	}
	flow, err := fs.ReadFile(dir, path.Join(folder, p.CI))
	if err != nil || strings.ContainsAny(p.CI, `/\`) {
		return none, errors.New("the workflow file " + p.CI + " is missing from the pack folder")
	}
	return kind{
		id: p.ID, name: p.Name, dependabot: p.Dependabot, workflow: string(flow),
		ignore: append([]string{"# " + strings.ToLower(p.Name)}, p.Ignore...),
		detect: func(root string) bool {
			entries, _ := os.ReadDir(root)
			return slices.ContainsFunc(entries, func(e os.DirEntry) bool {
				return !e.IsDir() && slices.ContainsFunc(p.Detect.Files, func(pattern string) bool {
					ok, _ := path.Match(pattern, e.Name())
					return ok
				})
			})
		},
		fill: func(root string, c *config) error {
			entries, _ := os.ReadDir(root)
			for _, v := range p.Version {
				files := []string{v.Path}
				if strings.ContainsAny(v.Path, "*?[") { // a name pattern, for the top folder
					files = nil
					for _, e := range entries {
						if ok, _ := path.Match(v.Path, e.Name()); ok {
							files = append(files, e.Name())
						}
					}
				}
				for _, file := range files {
					if text, err := readText(filepath.Join(root, file)); err == nil && regexp.MustCompile(v.Pattern).MatchString(text) {
						c.VersionFiles = append(c.VersionFiles, versionFile{Path: file, Pattern: v.Pattern})
					}
				}
			}
			c.Checks = append(c.Checks, p.Checks...)
			return nil
		},
	}, nil
}

// allKinds is the kinds written in code first, then packs by name. A broken pack is
// skipped and described in problems. Your pack wins over a built-in one with the same id.
func allKinds() (all []kind, problems []string) {
	packs := map[string]kind{}
	load := func(dir fs.FS, root, where string) {
		entries, _ := fs.ReadDir(dir, root)
		for _, e := range entries {
			if !e.IsDir() {
				continue
			}
			if k, err := readPack(dir, path.Join(root, e.Name())); err != nil {
				problems = append(problems, where+e.Name()+": "+err.Error())
			} else {
				packs[k.id] = k
			}
		}
	}
	load(builtInPacks, "packs", "built-in pack ")
	g, _ := loadGlobals()
	mine := g.packsFolder()
	load(os.DirFS(mine), ".", "pack "+mine+string(filepath.Separator))
	all = slices.Clone(kinds)
	for i, k := range all {
		if own, ok := packs[k.id]; ok {
			all[i] = own
			delete(packs, k.id)
		}
	}
	first := len(all)
	for _, k := range packs {
		all = append(all, k)
	}
	sort.Slice(all[first:], func(i, j int) bool {
		a, b := all[first+i], all[first+j]
		if (a.id == "docker") != (b.id == "docker") {
			return b.id == "docker" // many projects have a Dockerfile, so it is tried last
		}
		return a.name < b.name
	})
	return all, problems
}
