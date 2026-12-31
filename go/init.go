package main

import (
	"bufio"
	"cmp"
	"embed"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"unicode"
)

//go:embed all:templates
var templates embed.FS

var (
	yes   bool
	input = bufio.NewReader(os.Stdin)
)

func ask(question string) bool {
	if yes {
		return true
	}
	a := strings.ToLower(readLine(question + " [y/N]"))
	return a == "y" || a == "yes"
}

func detect(root string) (config, error) {
	c := defaults()
	all, problems := allKinds()
	for _, p := range problems {
		paint("93", "!!  Skipped a "+p)
		logLine("skipped a " + p)
	}
	for _, k := range all {
		if k.detect(root) {
			c.Type = k.id
			if err := k.fill(root, &c); err != nil {
				return c, err
			}
			break
		}
	}
	const plain = `(\d+\.\d+\.\d+)`
	if len(c.VersionFiles) == 0 {
		if text, err := readText(filepath.Join(root, "VERSION")); err == nil && regexp.MustCompile(plain).MatchString(text) {
			c.VersionFiles = append(c.VersionFiles, versionFile{"VERSION", plain})
		}
	}
	return c, nil
}

var secretIgnore = []string{".env", ".env.*", "!.env.example", "!.env.sample", ".clasprc.json", "*.pem", "*.key", "*.p12", "*.pfx", "*.jks", "*.keystore", "id_rsa", "id_ed25519", "credentials.json", "service-account*.json", "client_secret*.json", "*.tfstate", ".htpasswd"}

const attributes = "* text=auto\n*.sh text eol=lf\n*.go text eol=lf\n*.cmd text eol=crlf\n*.bat text eol=crlf\n*.png binary\n*.jpg binary\n*.ico binary\n"

const weekly = "\n    directory: /\n    schedule:\n      interval: weekly\n"

func ignoreFor(root string, k kind) string {
	lines := append([]string{"# never commit secrets (added by gitship)"}, secretIgnore...)
	lines = append(lines, "", "# system files", ".DS_Store", "Thumbs.db", "")
	lines = append(lines, k.ignore...)
	if k.id == "go" {
		lines = append(lines, "/"+filepath.Base(root))
	}
	return strings.Join(lines, "\n") + "\n"
}

// matching reports whether a folder holds a file whose lower-case name matches.
func matching(dir, rx string) bool {
	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if regexp.MustCompile(rx).MatchString(strings.ToLower(e.Name())) {
			return true
		}
	}
	return false
}

// brokenIgnore is what 1.0.0 to 1.3.0 wrote: "/" and the folder name on two lines, which hid cmd/<name>.
var brokenIgnore = regexp.MustCompile(`(?m)^(\*\.test\r?\n/)\r?\n([^#!\r\n])`)

func repairIgnore(root string) error {
	path := filepath.Join(root, ".gitignore")
	old, err := readText(path)
	if err != nil || !brokenIgnore.MatchString(old) {
		return nil
	}
	paint("93", "!!  Fixed .gitignore: an older gitship hid every file or folder named like your project. Your next save includes them.")
	return os.WriteFile(path, []byte(brokenIgnore.ReplaceAllString(old, "${1}${2}")), 0o644)
}

func initProject(root string, quiet bool) error {
	c, existing, err := loadConfig(root)
	if err != nil {
		return err
	}
	if existing {
		step("Using the existing .gitship.json")
	} else {
		step("Looking at your project")
		if c, err = detect(root); err != nil {
			return err
		}
		g, _ := loadGlobals()
		c.Branch = g.Branch // for new projects only
		fmt.Println("    It looks like a " + kindOf(c.Type).name + " project.")
		for _, v := range c.VersionFiles {
			fmt.Println("    The version number is written in: " + v.Path)
		}
		if len(c.VersionFiles) == 0 {
			fmt.Println("    No version number found in the files - versions will be tracked with labels (tags) only.")
		}
		if len(c.Checks) > 0 {
			fmt.Println("    Before publishing I will run: " + strings.Join(c.Checks, ", "))
		} else {
			fmt.Println("    No test commands found (GitHub will still check the basics).")
		}
	}
	flows := filepath.Join(root, ".github", "workflows")
	haveFlows, haveRelease := matching(flows, `\.yml$`), matching(flows, `^release.*\.yml$`)
	made := []string{}
	if !existing {
		if !haveFlows {
			c.RequiredChecks = list[string]{"Checks"}
		}
		fmt.Println("\n    I will add the standard files your project is missing: a .gitignore that keeps passwords out,\n    automatic checks, a security note, a changelog and my settings file (.gitship.json).\n    Nothing you already have is changed.")
		if !ask("Go ahead?") {
			return errors.New("Stopped. Nothing was written.")
		}
		if err := writeConfig(root, c); err != nil {
			return err
		}
		made = append(made, ".gitship.json")
	}

	var failed error
	write := func(rel, text string) {
		full := filepath.Join(root, filepath.FromSlash(rel))
		if failed = errors.Join(failed, os.MkdirAll(filepath.Dir(full), 0o755), os.WriteFile(full, []byte(text), 0o644)); failed == nil {
			made = append(made, rel)
		}
	}
	add := func(rel, text string) {
		if !has(root, filepath.FromSlash(rel)) {
			write(rel, text)
		}
	}
	template := func(name string) string {
		b, err := templates.ReadFile("templates/" + name)
		failed = errors.Join(failed, err)
		return string(b)
	}
	k := kindOf(c.Type)

	failed = errors.Join(failed, repairIgnore(root))
	if old, err := readText(filepath.Join(root, ".gitignore")); err == nil {
		have := strings.Split(strings.ReplaceAll(old, "\r\n", "\n"), "\n")
		missing := []string{}
	next:
		for _, s := range secretIgnore {
			for _, h := range have {
				if strings.EqualFold(s, h) {
					continue next
				}
			}
			missing = append(missing, s)
		}
		if len(missing) > 0 {
			write(".gitignore", strings.TrimRightFunc(old, unicode.IsSpace)+"\n\n# never commit secrets (added by gitship)\n"+strings.Join(missing, "\n")+"\n")
			made[len(made)-1] += " (secret patterns added)"
		}
	} else {
		add(".gitignore", ignoreFor(root, k))
	}
	add(".gitattributes", attributes)
	if !matching(root, `^readme`) {
		add("README.md", "# "+filepath.Base(root)+"\n\nDescribe your project here.\n")
	}
	if !haveFlows {
		flow := k.workflow
		if flow == "" {
			flow = template(cmp.Or(k.ci, "ci-generic.yml"))
		}
		add(".github/workflows/ci.yml", strings.ReplaceAll(flow, "__BRANCH__", c.Branch))
	}
	if !haveRelease {
		add(".github/workflows/release.yml", strings.ReplaceAll(template("release.yml"), "__TAG_GLOB__", c.TagPrefix+"*"))
		add(".github/gitship-release.py", template("gitship-release.py"))
	}
	deps := "version: 2\nupdates:\n  - package-ecosystem: github-actions" + weekly
	if k.dependabot != "" {
		deps += "  - package-ecosystem: " + k.dependabot + weekly
	}
	add(".github/dependabot.yml", deps)
	add(".github/PULL_REQUEST_TEMPLATE.md", template("PULL_REQUEST_TEMPLATE.md"))
	add("SECURITY.md", template("SECURITY.md"))
	if c.Changelog {
		add("CHANGELOG.md", "# Changelog\n\n")
	}
	if failed != nil {
		return failed
	}

	if len(made) == 0 {
		fmt.Println("    nothing to add - the project already has everything")
	}
	for _, m := range made {
		paint("92", "  ok  created "+m)
	}
	if haveFlows {
		paint("93", "!!  Your own workflows were kept. Branch rules wait for the job names listed under \"requiredChecks\" in .gitship.json - add yours there (or leave it empty).")
	}
	if !quiet {
		paint("92", "\nNext:  gitship setup      (creates the GitHub repository)")
	}
	return nil
}
