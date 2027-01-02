package main

// The About screen, drawn as approved: one framed card, 64 columns, plain ASCII.

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
)

const home = "https://github.com/msg-01/gitship"

var ansi = regexp.MustCompile("\x1b\\[[0-9]*m")

var aboutTop = []string{
	"\u001b[36m+--------------------------------------------------------------+\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m            _ __       __    _      \u001b[0m     |\\      |\\          \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m     ____ _(_) /______/ /_  (_)___  \u001b[0m     | \\     | \\         \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m    / __ `/ / __/ ___/ __ \\/ / __ \\ \u001b[0m     |__\\    |__\\        \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m   / /_/ / / /_(__  ) / / / / /_/ / \u001b[0m\u001b[93m  ___|___|___|____\\___ \u001b[0m  \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m   \\__, /_/\\__/____/_/ /_/_/ .___/  \u001b[0m\u001b[93m  \\                   / \u001b[0m \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[96m  /____/                  /_/       \u001b[0m\u001b[93m   \\_________________/  \u001b[0m \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m \u001b[36m~^~~~~^~~~~^~~~^~~~~^~~~~^~~~^~~~~^~~~~^~~~^~~~~^~~~~^~~~\u001b[0m    \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m                                                              \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m   Put your project on GitHub without learning git.           \u001b[36m|\u001b[0m",
	"\u001b[36m|\u001b[0m                                                              \u001b[36m|\u001b[0m",
}

func toolVersion(name string) string {
	out, err := exec.Command(name, "--version").Output()
	if f := strings.Fields(string(out)); err == nil && len(f) > 2 {
		return f[2]
	}
	return "missing"
}

func about() error {
	tint := func(s string) string {
		if colour {
			return s
		}
		return ansi.ReplaceAllString(s, "")
	}
	edge := tint("\x1b[36m|\x1b[0m")
	row := func(label, value string) {
		if r := []rune(value); len(r) > 45 { // keep the frame closed
			value = "..." + string(r[len(r)-42:])
		}
		fmt.Printf("%s   %-13s%-46s%s\n", edge, label, value, edge)
	}
	dir := ""
	if exe, err := os.Executable(); err == nil {
		dir = filepath.Dir(exe)
	}
	if local := os.Getenv("LOCALAPPDATA"); local != "" && strings.HasPrefix(dir, local) {
		dir = "%LOCALAPPDATA%" + dir[len(local):]
	}
	system := map[string]string{"windows": "Windows", "darwin": "macOS", "linux": "Linux"}[runtime.GOOS]
	exe, _ := thisProgram()
	for {
		page("About")
		for _, line := range aboutTop {
			fmt.Println(tint(line))
		}
		row("Version", version)
		row("Made by", "MSG-01")
		row("Source", strings.TrimPrefix(home, "https://"))
		row("License", "MIT")
		row("Installed in", dir)
		row("Runs on", system+" ("+runtime.GOARCH+")")
		row("Tools", "git "+toolVersion("git")+" - gh "+toolVersion("gh"))
		row("", "")
		fmt.Println(tint("\x1b[36m+" + strings.Repeat("-", 62) + "+\x1b[0m"))
		old := previousVersion(exe)
		fmt.Println()
		fmt.Println("   1  Check for updates")
		fmt.Println("   2  What is new in this version")
		fmt.Println("   3  Open the project page in my browser")
		if old != "" {
			fmt.Println("   4  Go back to the previous version (" + old + ")")
		}
		fmt.Println("   0  Back")
		url := home
		var err error
		switch choice := readLine("Type a number"); {
		case choice == "1":
			err = checkForUpdates()
		case choice == "4" && old != "":
			err = goBack(exe, old)
		case choice == "2", choice == "3":
			if choice == "2" {
				if url += "/releases"; !strings.Contains(version, "-") {
					url += "/tag/v" + version
				}
			}
			fmt.Println("  Opening " + url)
			if openBrowser(url) != nil {
				paint("93", "!!  Could not open the browser. Copy the address above.")
			}
		default:
			return nil
		}
		if err != nil {
			paint("91", "Problem: "+err.Error())
		}
		pause()
	}
}

func openBrowser(url string) error {
	switch runtime.GOOS {
	case "windows":
		return exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
	case "darwin":
		return exec.Command("open", url).Start()
	}
	return exec.Command("xdg-open", url).Start()
}
