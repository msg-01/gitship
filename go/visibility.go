package main

// Who can see the project, and its short description. Both change GitHub, so each
// one explains, asks and says what happened. If GitHub says no, nothing changes.

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"strings"
)

type ghRepo struct{ NameWithOwner, Visibility, Description string }

func ghAnswer(root string, args ...string) ([]byte, error) {
	var why bytes.Buffer
	c := exec.Command("gh", args...)
	c.Dir, c.Stderr = root, &why
	out, err := c.Output()
	if err != nil {
		return nil, errors.New("GitHub said no: " + strings.TrimSpace(why.String()) + ". Nothing was changed")
	}
	return out, nil
}

// onGitHub returns nil, nil for a project that is not on GitHub yet.
func onGitHub(root string) (*ghRepo, error) {
	origin, ok := git(root, "remote", "get-url", "origin")
	if !ok || !insideRepo(root) {
		return nil, nil
	}
	out, err := ghAnswer(root, "repo", "view", origin, "--json", "nameWithOwner,visibility,description")
	if err != nil {
		return nil, err
	}
	r := &ghRepo{}
	return r, json.Unmarshal(out, r)
}

// safeToPublish checks that the files here are the files on GitHub, and that they hold no secrets.
func safeToPublish(root string, c config) error {
	if _, ok := git(root, "fetch", "--quiet", "--tags", "origin"); !ok {
		return errors.New("could not reach GitHub. Nothing was changed")
	}
	here, _ := git(root, "rev-parse", "HEAD")
	there, ok := git(root, "rev-parse", "origin/"+c.Branch)
	if !ok || here != there {
		return errors.New("your copy and GitHub's main copy differ. Save or get the latest on the main copy first, so that what I check is what becomes public")
	}
	if err := secretGuard(root, c); err != nil {
		return err
	}
	n, err := lookThroughHistory(root, c)
	if err != nil {
		return err
	}
	if n > 0 && readLine("Type  revoked  only if you have cancelled them") != "revoked" {
		return errors.New("the project stays private")
	}
	return nil
}

func changeVisibility(root string, c config, r *ghRepo) error {
	now := 1
	if strings.EqualFold(r.Visibility, "public") {
		now = 2
	}
	n := choose("  Who can see this project on GitHub? (now: "+strings.ToLower(r.Visibility)+")", []string{"Only me (private)", "Everyone (public)"}, now)
	if n < 1 || n == now {
		return nothing()
	}
	to := "private"
	if n == 2 {
		to = "public"
		if err := safeToPublish(root, c); err != nil {
			return err
		}
		paint("93", "  Everyone on the internet will be able to read every file\n  and the whole history.\n  gitship checked the files you have now: nothing that looks like\n  a password or a key.\n  It looked at every save it has, but not at closed pull requests,\n  and it only knows common kinds of keys.")
	} else {
		fmt.Println("  Others will no longer see it. GitHub removes its stars and watchers.")
	}
	// typed every time, even with -Yes
	if a := strings.ToLower(readLine("Make it " + to + "? [y/N]")); a != "y" && a != "yes" {
		return nothing()
	}
	edit := []string{"repo", "edit", r.NameWithOwner, "--visibility", to}
	_, err := ghAnswer(root, append(edit, "--accept-visibility-change-consequences")...)
	if err != nil && strings.Contains(err.Error(), "unknown flag") {
		_, err = ghAnswer(root, edit...) // an older GitHub CLI has no such flag and needs none
	}
	if err != nil {
		return err
	}
	r.Visibility = strings.ToUpper(to)
	paint("92", "  ok  the project is now "+to)
	return nil
}

func changeDescription(root string, c config, r *ghRepo) error {
	fmt.Println("  Short description (now: " + orNothing(r.Description) + ")")
	fmt.Println("  Type the new one, or none to remove it. Enter keeps it.")
	text := readLine(">")
	if text == "" {
		return nothing()
	}
	if strings.EqualFold(text, "none") {
		text = ""
	}
	if len([]rune(text)) > 350 {
		return errors.New("GitHub allows 350 characters at most. Nothing was changed")
	}
	fmt.Println("  It shows under the project name on GitHub and is saved\n  in .gitship.json.")
	if !ask("Save it?") {
		return nothing()
	}
	if _, err := ghAnswer(root, "repo", "edit", r.NameWithOwner, "--description="+text); err != nil {
		return err
	}
	r.Description, c.Description = text, text
	return saveSettings(root, c, "description changed on GitHub and in .gitship.json")
}
