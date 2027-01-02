package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode"
)

// Changes .gitship.json in plain words. A file with entries gitship does not know is never rewritten here.
var configKeys = []string{"type", "branch", "tagPrefix", "changelog", "description", "versionFiles", "checks", "requiredChecks", "build", "afterRelease", "allow"}

func oneLine(text, what string) (string, error) {
	s := strings.TrimSpace(text)
	if strings.IndexFunc(s, unicode.IsControl) >= 0 {
		return "", errors.New(what + " cannot contain tabs or other control characters.")
	}
	if len([]rune(s)) > 300 {
		return "", errors.New(what + " is too long (300 characters at most).")
	}
	return s, nil
}

func listText(items []string, none string) string {
	if len(items) == 0 {
		return none
	}
	s := []rune(strings.Join(items, ", "))
	if len(s) > 46 {
		return string(s[:43]) + "..."
	}
	return string(s)
}

func sameList(a, b []string) bool {
	return strings.EqualFold(strings.Join(a, "\n"), strings.Join(b, "\n"))
}

// unknownKeys lists top-level entries gitship would lose, in the order the file has them.
func unknownKeys(root string) (out []string) {
	text, _ := readText(filepath.Join(root, ".gitship.json"))
	d := json.NewDecoder(bytes.NewReader([]byte(text)))
	if _, err := d.Token(); err != nil {
		return nil
	}
	for d.More() {
		key, err := d.Token()
		var skip json.RawMessage
		if err != nil || d.Decode(&skip) != nil {
			return out
		}
		name, _ := key.(string)
		if !slices.ContainsFunc(configKeys, func(k string) bool { return strings.EqualFold(k, name) }) {
			out = append(out, name)
		}
	}
	return out
}

// saveSettings writes the file, reads it back, and puts the old one back if that fails.
func saveSettings(root string, c config, what string) error {
	path := filepath.Join(root, ".gitship.json")
	backup, err := readText(path)
	if err != nil {
		return err
	}
	if err := writeConfig(root, c); err != nil {
		return err
	}
	if _, _, err := loadConfig(root); err != nil {
		_ = os.WriteFile(path, []byte(backup), 0o644)
		return errors.New("That change would have made .gitship.json unreadable, so nothing was changed.")
	}
	logLine("settings: " + what)
	good("Saved. (" + what + ")")
	return nil
}

// editList shows a list and lets the person add or remove lines.
func editList(title string, items []string, explain, warning string) ([]string, error) {
	items = slices.Clone(items)
	for {
		fmt.Println()
		paint("96", title)
		if explain != "" {
			fmt.Println("  " + explain)
		}
		if len(items) == 0 {
			fmt.Println("    (none)")
		}
		for i, it := range items {
			fmt.Printf("  %d  %s\n", i+1, it)
		}
		a := readLine("Type a number to remove that line, A to add one, or press Enter when done")
		if a == "" {
			return items, nil
		}
		if strings.EqualFold(a, "a") {
			line, err := oneLine(readLine("Type the new line"), "A line")
			if err != nil {
				return nil, err
			}
			if line == "" {
				continue
			}
			if warning != "" {
				paint("93", "  "+warning)
				if !ask("Add it anyway?") {
					continue
				}
			}
			items = append(items, line)
		} else if n, err := strconv.Atoi(a); err == nil && n >= 1 && n <= len(items) {
			items = slices.Delete(items, n-1, n)
		} else {
			paint("93", "  Type a number from the list, A, or just press Enter.")
		}
	}
}

func orNothing(s string) string {
	if s == "" {
		return "(nothing)"
	}
	return s
}

func settings(root string) error {
	if _, found, err := loadConfig(root); err != nil {
		return err
	} else if !found {
		return errors.New("This project has no .gitship.json yet. Run  gitship setup  first (menu choice 1).")
	}
	if u := unknownKeys(root); len(u) > 0 {
		return errors.New(".gitship.json has entries gitship does not know (" + strings.Join(u, ", ") + "). Changing settings here would remove them, so edit the file by hand instead.")
	}
	var hub *ghRepo
	var hubErr error
	asked := false
	for {
		c, _, err := loadConfig(root)
		if err != nil {
			return err
		}
		buildText, arts := "", []string(nil)
		if c.Build != nil {
			buildText, arts = c.Build.Command, c.Build.Artifacts
		}
		var files []string
		for _, f := range c.VersionFiles {
			files = append(files, f.Path)
		}
		keep := "yes"
		if !c.Changelog {
			keep = "no"
		}
		fmt.Println()
		page(filepath.Base(root), "Settings")
		paint("96", "=== Settings for "+filepath.Base(root)+" ===")
		for i, r := range [][2]string{
			{"Project type", kindOf(c.Type).name}, {"Main branch", c.Branch}, {"Version tags start with", orNothing(c.TagPrefix)},
			{"Keep a changelog", keep}, {"Checks before save and publish", listText(c.Checks, "(none)")},
			{"GitHub checks the main copy waits for", listText(c.RequiredChecks, "(none)")}, {"Build when publishing", orNothing(buildText)},
			{"Files to attach to a release", listText(arts, "(none)")}, {"Run after publishing", orNothing(c.AfterRelease)},
			{"Files the safety scan may skip", listText(c.Allow, "(none)")},
		} {
			fmt.Printf("%4d  %-40s%s\n", i+1, r[0], r[1])
		}
		// asked once per visit; a change updates what we hold
		if !asked {
			hub, hubErr = onGitHub(root)
			asked = true
		}
		see, about1 := "(not on GitHub yet)", orNothing(c.Description)
		if hubErr != nil {
			see = "(could not ask GitHub)"
		} else if hub != nil {
			see, about1 = strings.ToLower(hub.Visibility), orNothing(hub.Description)
		}
		fmt.Printf("%4d  %-40s%s\n", 11, "Who can see it on GitHub", see)
		fmt.Printf("%4d  %-40s%s\n", 12, "Short description", about1)
		fmt.Printf("%4d  %-40s%s\n", 13, "Check a plain git push too", pushCheckState(root))
		fmt.Printf("      %-40s%s\n", "Version number lives in", listText(files, "(none found)"))
		paint("90", "      (to change where the version number lives, edit .gitship.json by hand - see the guide)")
		fmt.Println("   G  Settings for all my projects")
		fmt.Println("   A  About gitship")
		fmt.Println("   0  Back")
		choice := readLine("What do you want to change? (type a number)")
		if strings.EqualFold(choice, "g") {
			if err := globalSettings(); err != nil {
				return err
			}
			continue
		}
		if strings.EqualFold(choice, "a") {
			if err := about(); err != nil {
				return err
			}
			continue
		}
		if choice == "" || choice == "0" || strings.EqualFold(choice, "q") {
			wentBack = true
			return nil
		}
		change := func() error { return changeSetting(root, choice, c, buildText, arts) }
		if choice == "11" || choice == "12" {
			change = func() error {
				switch {
				case hubErr != nil:
					return hubErr
				case hub == nil:
					fmt.Println("  This project is not on GitHub yet, so there is nothing to\n  change there. Start with menu choice 1.")
					return nil
				case choice == "11":
					return changeVisibility(root, c, hub)
				}
				return changeDescription(root, c, hub)
			}
		}
		if choice == "13" {
			change = func() error { return togglePushCheck(root) }
		}
		if err := change(); err != nil {
			fmt.Println()
			paint("91", "Problem: "+err.Error())
		}
		pause()
	}
}

func nothing() error {
	fmt.Println("  Nothing changed.")
	return nil
}

func changeSetting(root, choice string, c config, buildText string, arts []string) error {
	save := func(question, what string) error {
		if !ask(question) {
			return nil
		}
		return saveSettings(root, c, what)
	}
	edit := func(target *list[string], title, explain, warning, question, what string) error {
		now, err := editList(title, *target, explain, warning)
		if err != nil {
			return err
		}
		if sameList(now, *target) {
			return nothing()
		}
		*target = now
		return save(question, what)
	}
	answer := func(question, what string) (string, error) { return oneLine(readLine(question), what) }
	switch choice {
	case "1":
		var ids, names []string
		all, _ := allKinds()
		for _, k := range all {
			ids, names = append(ids, k.id), append(names, k.name)
		}
		ids, names = append(ids, "generic"), append(names, "general (anything else)")
		cur := slices.Index(ids, c.Type) + 1
		if cur < 1 {
			cur = len(ids)
		}
		n := choose("Which kind of project is this?", names, cur)
		if n < 1 || strings.EqualFold(ids[n-1], c.Type) {
			return nothing()
		}
		fmt.Println("  This changes how gitship names and treats the project (for example which CI file new projects get). Your files are not touched.")
		c.Type = ids[n-1]
		return save("Change it?", "project type is now "+names[n-1])
	case "2":
		v, err := answer("Name of the main copy (now: "+c.Branch+") - press Enter to keep it", "The name")
		if err != nil {
			return err
		}
		if v == "" || strings.EqualFold(v, c.Branch) {
			return nothing()
		}
		if exec.Command("git", "check-ref-format", "--branch", v).Run() != nil {
			return errors.New("\"" + v + "\" is not a name git accepts for a branch.")
		}
		fmt.Println("  gitship will treat this as the main copy. It does not rename anything on GitHub, so make sure it matches.")
		c.Branch = v
		return save("Change it?", "main branch is now "+v)
	case "3":
		v, err := answer("Version tags start with (now: "+orNothing(c.TagPrefix)+") - type the new start, or  none  for nothing, Enter keeps it", "The start")
		if err != nil {
			return err
		}
		if v == "" {
			return nothing()
		}
		if strings.EqualFold(v, "none") {
			v = ""
		}
		if !regexp.MustCompile(`^[A-Za-z0-9._-]{0,20}$`).MatchString(v) {
			return errors.New("Use only letters, numbers, dots, dashes and underscores (20 at most).")
		}
		if v == c.TagPrefix {
			return nothing()
		}
		fmt.Println("  New versions will be tagged like this start + the number (for example v1.4.0). Tags already on GitHub are not renamed.")
		c.TagPrefix = v
		return save("Change it?", "version tag start changed")
	case "4":
		if c.Changelog {
			fmt.Println("  gitship adds a section to CHANGELOG.md every time you publish a version.")
			c.Changelog = false
			return save("Turn the changelog off?", "changelog is now off")
		}
		fmt.Println("  gitship will add a section to CHANGELOG.md every time you publish a version.")
		c.Changelog = true
		return save("Turn the changelog on?", "changelog is now on")
	case "5":
		return edit(&c.Checks, "Checks before every save and publish", "Commands that must succeed, for example  npm test. The name  go-fmt  is a built-in check.", "", "Save these changes?", "checks changed")
	case "6":
		return edit(&c.RequiredChecks, "GitHub checks the main copy waits for", "Names of the GitHub Actions jobs that must pass before a change joins the main copy. Leave empty if unsure.", "", "Save these changes?", "required GitHub checks changed")
	case "7":
		v, err := answer("Command that builds your release files (now: "+orNothing(buildText)+") - type  none  to remove it, Enter keeps it", "The command")
		if err != nil {
			return err
		}
		if v == "" || (strings.EqualFold(v, "none") && c.Build == nil) {
			return nothing()
		}
		if strings.EqualFold(v, "none") {
			fmt.Println("  This also clears the list of files to attach to a release.")
			c.Build = nil
			return save("Remove the build?", "build removed")
		}
		fmt.Println("  gitship runs this command when you publish a version, then attaches the files listed under choice 8.")
		c.Build = &build{Command: v, Artifacts: arts}
		return save("Save it?", "build command changed")
	case "8":
		if c.Build == nil {
			return errors.New("Set a build command first (choice 7).")
		}
		return edit(&c.Build.Artifacts, "Files to attach to a release", "Paths inside the project, for example  dist/tool.zip.", "", "Save these changes?", "release files changed")
	case "9":
		v, err := answer("Command to run after publishing (now: "+orNothing(c.AfterRelease)+") - type  none  to remove it, Enter keeps it", "The command")
		if err != nil {
			return err
		}
		if v == "" {
			return nothing()
		}
		if strings.EqualFold(v, "none") {
			v = ""
		}
		if v == c.AfterRelease {
			return nothing()
		}
		fmt.Println("  gitship runs this once, after a version has been published.")
		c.AfterRelease = v
		return save("Save it?", "after-publishing command changed")
	case "10":
		return edit(&c.Allow, "Files the safety scan may skip", "File names or patterns such as  docs/example.env  or  *.sample.", "Files listed here are NOT checked for passwords and keys.", "Save these changes?", "safety scan skip list changed")
	}
	paint("93", "  That is not on the list - type a number from the menu.")
	return nil
}
