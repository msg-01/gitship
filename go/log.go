package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"
)

func exitCode(err error) int {
	if err == nil {
		return 0
	}
	var exit *exec.ExitError
	if errors.As(err, &exit) {
		return exit.ExitCode()
	}
	return 1
}

func logFile() string { return filepath.Join(dataDir(), "gitship.log") }

func dataDir() string {
	base := os.Getenv("LOCALAPPDATA")
	if runtime.GOOS != "windows" {
		home, _ := os.UserHomeDir()
		base = filepath.Join(home, ".config")
	}
	dir := filepath.Join(base, "gitship")
	_ = os.MkdirAll(dir, 0o755)
	return dir
}

var (
	gitIdentity = regexp.MustCompile(`(user\.(?:name|email))[ =][^\r\n]*`)
	lineBreaks  = regexp.MustCompile(`[\r\n]+`)
)

// redact removes keys, your git name and e-mail, your home folder and your user name. Reports get pasted in public.
func redact(s string) string {
	for _, rx := range secretText {
		s = rx.ReplaceAllString(s, "[removed]")
	}
	s = gitIdentity.ReplaceAllString(s, "${1} [hidden]")
	for _, home := range []string{os.Getenv("USERPROFILE"), os.Getenv("HOME")} {
		if len(home) > 3 {
			s = strings.ReplaceAll(strings.ReplaceAll(s, home, "%USERPROFILE%"), strings.ReplaceAll(home, `\`, "/"), "%USERPROFILE%")
		}
	}
	for _, name := range []string{os.Getenv("USERNAME"), os.Getenv("USER")} {
		common := map[string]bool{"user": true, "root": true, "runner": true, "admin": true, "administrator": true}
		if len(name) <= 2 || common[strings.ToLower(name)] {
			continue
		}
		rx := regexp.MustCompile(`(?i)(^|[^A-Za-z0-9])` + regexp.QuoteMeta(name) + `($|[^A-Za-z0-9])`)
		for next := rx.ReplaceAllString(s, "${1}[user]${2}"); next != s; next = rx.ReplaceAllString(s, "${1}[user]${2}") {
			s = next
		}
	}
	return s
}

// logLine never stops the work: a log that cannot be written is skipped.
func logLine(text string) {
	one := []rune(strings.TrimSpace(redact(lineBreaks.ReplaceAllString(text, " "))))
	if len(one) > 300 {
		one = append(one[:300], '.', '.', '.')
	}
	if f, err := os.OpenFile(logFile(), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600); err == nil {
		defer f.Close()
		_, _ = f.WriteString(time.Now().Format("2006-01-02 15:04:05") + "  " + string(one) + "\n")
	}
}

func logStep(what string, code int) {
	if code != 0 {
		logLine("FAIL " + what + "   (exit " + itoa(code) + ")")
		return
	}
	logLine("ok   " + what)
}

func logTail(n int) []string {
	b, err := os.ReadFile(logFile())
	if err != nil || len(b) == 0 {
		return nil
	}
	all := strings.Split(strings.TrimRight(strings.ReplaceAll(string(b), "\r\n", "\n"), "\n"), "\n")
	if len(all) > n {
		all = all[len(all)-n:]
	}
	return all
}

func logStart(command, root string) {
	if info, err := os.Stat(logFile()); err == nil && info.Size() > 200<<10 {
		_ = os.WriteFile(logFile(), []byte(strings.Join(logTail(400), "\n")+"\n"), 0o600)
	}
	logLine("---- gitship " + version + "  " + command + "  in " + root)
}
