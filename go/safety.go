package main

import (
	"encoding/binary"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"unicode/utf16"
)

// Patterns ignore letter case, as the PowerShell version does.
func insensitive(patterns ...string) (out []*regexp.Regexp) {
	for _, p := range patterns {
		out = append(out, regexp.MustCompile("(?i)"+p))
	}
	return out
}

var (
	envFile     = regexp.MustCompile(`(?i)(^|/)\.env($|\.)`)
	secretFiles = insensitive(`(^|/)\.clasprc\.json$`, `(^|/)id_(rsa|dsa|ecdsa|ed25519)$`, `\.(pem|p12|pfx|jks|keystore)$`, `(^|/)credentials\.json$`,
		`(^|/)service[-_]?account[^/]*\.json$`, `(^|/)client_secret[^/]*\.json$`, `\.tfstate(\.backup)?$`, `(^|/)\.htpasswd$`)
	secretKinds = []string{"a private key", "an AWS access key id", "a GitHub token", "a Slack token", "a Google API key", "a Google access token", "an OAuth refresh token", "an API key (sk-...)", "a Stripe live key", "a password inside a web address"}
	secretText  = insensitive(`-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----`, `\bAKIA[0-9A-Z]{16}\b`, `\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})`,
		`\bxox[baprs]-[A-Za-z0-9-]{10,}`, `\bAIza[0-9A-Za-z_\-]{35}`, `\bya29\.[0-9A-Za-z_\-]{20,}`, `"refresh_token"\s*:\s*"[^"]{20,}"`,
		`\bsk-(?:ant-)?[A-Za-z0-9_\-]{32,}`, `\b[sr]k_live_[A-Za-z0-9]{16,}`, `://[^/\s:@]+:[^/\s:@]{4,}@`)
	binaryExt   = insensitive(`\.(png|jpe?g|gif|webp|ico|pdf|zip|gz|tgz|7z|rar|exe|dll|so|dylib|bin|woff2?|ttf|otf|mp[34]|mov|avi|class|jar)$`)[0]
	downloadExt = insensitive(`\.(zip|exe|tar\.gz|tgz|dmg|msi|iso|7z|rar)$`)[0]
	lineEnd     = regexp.MustCompile("\r\n|\r|\n")
)

// secretName reports files that normally hold secrets. .env.example and its like are meant to be shared.
func secretName(rel string) bool {
	for _, m := range envFile.FindAllStringIndex(rel, -1) {
		rest := strings.ToLower(rel[m[1]:])
		if rel[m[1]-1] != '.' || (rest != "example" && rest != "sample" && rest != "template") {
			return true
		}
	}
	for _, rx := range secretFiles {
		if rx.MatchString(rel) {
			return true
		}
	}
	return false
}

// lines reads UTF-8 and also UTF-16, which Windows editors can save: a key in such a file must still be seen.
func lines(b []byte) []string {
	var order binary.ByteOrder
	if len(b) >= 2 && b[0] == 0xff && b[1] == 0xfe {
		order = binary.LittleEndian
	} else if len(b) >= 2 && b[0] == 0xfe && b[1] == 0xff {
		order = binary.BigEndian
	}
	text := strings.TrimPrefix(string(b), "\ufeff")
	if order != nil {
		units := make([]uint16, 0, len(b)/2)
		for i := 2; i+1 < len(b); i += 2 {
			units = append(units, order.Uint16(b[i:]))
		}
		text = string(utf16.Decode(units))
	}
	return lineEnd.Split(text, -1)
}

func insideRepo(root string) bool {
	prefix, ok := git(root, "rev-parse", "--show-prefix")
	return ok && prefix == ""
}

func candidateFiles(root string) []string {
	var found []string
	if !insideRepo(root) {
		for _, f := range listFiles(root, 8) {
			rel, _ := filepath.Rel(root, f)
			found = append(found, filepath.ToSlash(rel))
		}
		return found
	}
	tracked, _ := git(root, "-c", "core.quotepath=false", "ls-files")
	others, _ := git(root, "-c", "core.quotepath=false", "ls-files", "--others", "--exclude-standard")
	seen := map[string]bool{}
	for _, f := range strings.Split(tracked+"\n"+others, "\n") {
		if f != "" && !seen[f] {
			seen[f] = true
			found = append(found, f)
		}
	}
	return found
}

// allowed matches the wildcards of the "allow" list: * and ? and [..].
func allowed(c config, rel string) bool {
	for _, a := range c.Allow {
		p := strings.NewReplacer(`\*`, ".*", `\?`, ".", `\[`, "[", `\]`, "]").Replace(regexp.QuoteMeta(a))
		if rx, err := regexp.Compile("(?is)^" + p + "$"); a != "" && err == nil && rx.MatchString(rel) {
			return true
		}
	}
	return false
}

// secretLines calls found for every line that looks like it holds a secret.
func secretLines(b []byte, found func(line int, kind, secret string)) {
	for i, line := range lines(b) {
		for k, rx := range secretText {
			if secret := rx.FindString(line); secret != "" {
				found(i+1, secretKinds[k], secret)
				break
			}
		}
		if i >= 20000 {
			break
		}
	}
}

// secretGuard stops when files look like they hold secrets. It never prints the secret itself.
func secretGuard(root string, c config, only ...string) error {
	if len(only) == 0 {
		only = candidateFiles(root)
	}
	var problems []string
	for _, rel := range only {
		full := filepath.Join(root, filepath.FromSlash(rel))
		info, err := os.Stat(full)
		if rel == ".gitship.json" || allowed(c, rel) || err != nil || info.IsDir() {
			continue
		}
		if secretName(rel) {
			problems = append(problems, rel+"  - a file that normally holds secrets")
		}
		if binaryExt.MatchString(rel) || info.Size() > 1<<20 {
			continue
		}
		b, err := os.ReadFile(full)
		if err != nil {
			return fmt.Errorf("Could not check %s for secrets: %w", rel, err)
		}
		secretLines(b, func(line int, kind, _ string) {
			problems = append(problems, fmt.Sprintf("%s:%d  - looks like %s", rel, line, kind))
		})
	}
	if len(problems) == 0 {
		return nil
	}
	if len(problems) > 20 {
		problems = problems[:20]
	}
	return errors.New("Possible secrets - nothing was committed or published:\n  " + strings.Join(problems, "\n  ") +
		"\nMove them out of the project (use .gitignore, an environment variable, or Apps Script's Script Properties).\nIf a line is a harmless example, list that file under \"allow\" in .gitship.json.")
}

func downloadGuard(root string, c config, only ...string) error {
	if len(only) == 0 {
		only = candidateFiles(root)
	}
	var bad []string
	for _, rel := range only {
		info, err := os.Stat(filepath.Join(root, filepath.FromSlash(rel)))
		if !allowed(c, rel) && err == nil && !info.IsDir() && (downloadExt.MatchString(rel) || info.Size() > 10<<20) {
			bad = append(bad, rel)
		}
	}
	if len(bad) == 0 {
		return nil
	}
	return errors.New("These look like downloads or very large files - they belong in GitHub Releases, not in the repository:\n  " +
		strings.Join(bad, "\n  ") + "\nMove them out of the folder, add them to .gitignore, or list them under \"allow\" in .gitship.json.")
}
