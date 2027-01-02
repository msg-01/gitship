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
	"strconv"
	"strings"
)

var (
	eof      bool
	private  bool
	public   bool
	repoName string
)

func warn(text string) {
	logLine("warning: " + text)
	paint("93", "!!  "+text)
}

func readLine(question string) string {
	fmt.Print(question + " ")
	line, err := input.ReadString('\n')
	if err != nil && line == "" {
		eof = true
		fmt.Println()
	}
	return strings.TrimSpace(line)
}

func prompt(question, fallback string) string {
	if fallback != "" {
		question += " [" + fallback + "]"
	}
	if a := readLine(question); a != "" {
		return a
	}
	return fallback
}

// choose returns the picked number, or 0 for an answer that is not on the list.
func choose(title string, options []string, fallback int) int {
	fmt.Println(title)
	for i, o := range options {
		fmt.Printf("  %d  %s\n", i+1, o)
	}
	if yes {
		return fallback
	}
	if paged {
		fmt.Println("\n  0  back")
	}
	answer := readLine(fmt.Sprintf("Your choice (number) [%d]", fallback))
	if paged && answer == "0" {
		return -1
	}
	if answer == "" {
		answer = strconv.Itoa(fallback)
	}
	n, err := strconv.Atoi(answer)
	if err != nil || n < 1 || n > len(options) {
		return 0
	}
	return n
}

func runGit(root string, args ...string) error {
	err := show(root, "git", append([]string{"-C", root}, args...)...)
	logStep("git "+strings.Join(args, " "), exitCode(err))
	if err != nil {
		return errors.New("git " + strings.Join(args, " ") + " failed")
	}
	return nil
}

func ghOut(dir string, args ...string) string {
	c := exec.Command("gh", args...)
	c.Dir, c.Stderr = dir, os.Stderr
	out, _ := c.Output()
	return strings.TrimSpace(string(out))
}

func ghSend(body any, args ...string) error {
	b, err := json.Marshal(body)
	if err != nil {
		return err
	}
	c := exec.Command("gh", args...)
	c.Stdin, c.Stderr = bytes.NewReader(b), os.Stderr
	return c.Run()
}

type obj = map[string]any

func repoSettings(slug string, c config) {
	step("Turning on GitHub protections (security alerts, secret scanning)")
	try := func(what string, args ...string) {
		err := show("", "gh", args...)
		logStep("gh "+strings.Join(args, " "), exitCode(err))
		if err != nil {
			warn("Could not set: " + what + " (your account or plan may not allow it - the rest goes on)")
		}
	}
	try("merge settings and topics", "repo", "edit", slug, "--delete-branch-on-merge", "--enable-squash-merge", "--enable-merge-commit=false", "--enable-rebase-merge=false", "--enable-wiki=false")
	try("Dependabot alerts", "api", "-X", "PUT", "repos/"+slug+"/vulnerability-alerts")
	try("Dependabot security updates", "api", "-X", "PUT", "repos/"+slug+"/automated-security-fixes")
	try("private vulnerability reporting", "api", "-X", "PUT", "repos/"+slug+"/private-vulnerability-reporting")
	on := obj{"status": "enabled"}
	err := ghSend(obj{"security_and_analysis": obj{"secret_scanning": on, "secret_scanning_push_protection": on}}, "api", "-X", "PATCH", "repos/"+slug, "--input", "-")
	logStep("gh api PATCH (secret scanning settings)", exitCode(err))
	if err != nil {
		warn("Could not set: secret scanning (your account or plan may not allow it - the rest goes on)")
	}
	step("Safety rules for the main copy (" + c.Branch + ")")
	var checks any
	if len(c.RequiredChecks) > 0 {
		checks = obj{"strict": false, "contexts": c.RequiredChecks}
	}
	rules := obj{"required_status_checks": checks, "enforce_admins": false, "restrictions": nil,
		"required_pull_request_reviews": obj{"required_approving_review_count": 0, "dismiss_stale_reviews": true},
		"required_linear_history":       true, "allow_force_pushes": false, "allow_deletions": false, "required_conversation_resolution": true}
	err = ghSend(rules, "api", "-X", "PUT", "repos/"+slug+"/branches/"+c.Branch+"/protection", "--input", "-")
	logStep("gh api PUT (rules for the main copy)", exitCode(err))
	if err != nil {
		warn("Could not set the branch rules (a private repository on a free plan cannot have them - make it public or upgrade).")
		return
	}
	fmt.Println("    changes to the main copy now go through a review request and must pass the checks; history cannot be force-overwritten.")
	fmt.Println("    You, as the owner, can still push directly in an emergency.")
}

func setup(root string) error {
	for _, tool := range []string{"git", "gh"} {
		if _, err := exec.LookPath(tool); err != nil {
			return errors.New(tool + " is not installed. See https://git-scm.com/downloads and https://cli.github.com")
		}
	}
	step("Signing in to GitHub")
	if exec.Command("gh", "auth", "status").Run() != nil {
		fmt.Println("    A browser window opens - sign in there. Nothing secret is typed here.")
		err := show("", "gh", "auth", "login", "--web", "--git-protocol", "https")
		logStep("gh auth login", exitCode(err))
		if err != nil {
			return errors.New("Sign-in did not finish.")
		}
	}
	if err := initProject(root, true); err != nil {
		return err
	}
	c, found, err := loadConfig(root)
	if err != nil {
		return err
	}
	if !found {
		return errors.New("This project has no .gitship.json yet. Run:  gitship init")
	}
	if !insideRepo(root) {
		step("Creating the local repository")
		if err := runGit(root, "init", "-b", c.Branch); err != nil {
			return err
		}
	}
	user, _ := git(root, "config", "user.name")
	mail, _ := git(root, "config", "user.email")
	if user == "" || mail == "" {
		step("Your name on commits")
		login, id, real := ghOut("", "api", "user", "--jq", ".login"), ghOut("", "api", "user", "--jq", ".id"), ghOut("", "api", "user", "--jq", ".name")
		if real == "" || real == "null" {
			real = login
		}
		if user == "" {
			err = runGit(root, "config", "user.name", real)
		}
		if mail == "" && err == nil {
			err = runGit(root, "config", "user.email", id+"+"+login+"@users.noreply.github.com")
		}
		if err != nil {
			return err
		}
		fmt.Println("    commits will say: " + real + " (the private GitHub address - your real e-mail stays hidden)")
	}
	if _, commits := git(root, "rev-parse", "--verify", "HEAD"); !commits {
		step("Safety scan before the first commit")
		if err := secretGuard(root, c); err != nil {
			return err
		}
		if err := downloadGuard(root, c); err != nil {
			return err
		}
		paint("92", "  ok  no secrets, downloads or huge files")
		if err := runGit(root, "add", "-A"); err != nil {
			return err
		}
		if err := runGit(root, "commit", "-q", "-m", "Initial commit"); err != nil {
			return err
		}
		fmt.Println("    committed: Initial commit")
	}
	if branch, _ := git(root, "branch", "--show-current"); branch != c.Branch {
		if err := runGit(root, "branch", "-M", c.Branch); err != nil {
			return err
		}
	}
	repo := repoName
	if repo == "" {
		repo = regexp.MustCompile(`[^A-Za-z0-9._-]`).ReplaceAllString(filepath.Base(root), "-")
	}
	if names, _ := git(root, "remote"); !strings.Contains("\n"+names+"\n", "\norigin\n") {
		step("Putting the project on GitHub")
		visibility, word := "--public", "public (everyone can see it)"
		if public {
			private = false
		}
		if !yes {
			if repoName == "" {
				repo = prompt("Name for the project on GitHub", repo)
			}
			if !private && !public {
				nextQuestion("name on GitHub: " + repo)
				suggested := 1
				if g, _ := loadGlobals(); g.Private {
					suggested = 2
				}
				switch choose("Who should be able to see this project on GitHub?", []string{"Everyone (public) - anyone can read the code", "Only me (private) - nobody else can see it"}, suggested) {
				case -1, 0:
					return errors.New("Stopped. Nothing was created.")
				case 1:
					private = false
				case 2:
					private = true
				}
			}
		} else if g, _ := loadGlobals(); g.Private && !public {
			private = true
		}
		if private {
			visibility, word = "--private", "private (only you can see it)"
		}
		// the first push carries every old save, so public gets the same check as "going public"
		if _, ok := git(root, "rev-parse", "HEAD"); ok && !private {
			n, err := lookThroughHistory(root, c)
			if err != nil {
				return err
			}
			if n > 0 && readLine("Type  revoked  only if you have cancelled them") != "revoked" {
				return errors.New("Stopped. Nothing was created. Choose private, or cancel those keys first.")
			}
		}
		if !ask("Create \"" + repo + "\" on GitHub as " + word + " and send the files there now?") {
			return errors.New("Stopped. Nothing was created.")
		}
		args := []string{"repo", "create", repo, visibility}
		if c.Description != "" {
			args = append(args, "--description", c.Description)
		}
		err := show("", "gh", append(args, "--source", root, "--remote", "origin", "--push")...)
		logStep("gh repo create "+repo+" "+visibility, exitCode(err))
		if err != nil {
			return errors.New("GitHub could not create the repository (is the name already used?). Try:  gitship setup -Name another-name")
		}
	} else {
		step("The repository already exists - pushing")
		if err := runGit(root, "push", "-u", "origin", c.Branch); err != nil {
			return err
		}
	}
	slug := ghOut(root, "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner")
	repoSettings(slug, c)
	fmt.Println()
	paint("92", "Done. Next:")
	fmt.Println("  1. GitHub is already checking your project - watch it at https://github.com/" + slug + "/actions")
	fmt.Println("  2. From now on:   gitship save   saves your work and sends it to GitHub.   Just type  gitship  for the menu.")
	fmt.Println("  3. When a version is ready:   gitship release minor   (or current / patch / major)")
	return nil
}
