// gitship in Go. The PowerShell version in ../gitship stays the released one until this passes the same checks.
package main

import (
	_ "embed"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const version = "2.0.0-dev"

//go:embed help.txt
var helpText string

var colour = os.Getenv("NO_COLOR") == "" && terminal()

func paint(code, text string) {
	if colour {
		text = "\x1b[" + code + "m" + text + "\x1b[0m"
	}
	fmt.Println(text)
}
func step(text string) { paint("96", "==> "+text) }

func showHelp() {
	fmt.Println("gitship " + version + " - an easy way to put any project on GitHub and keep it organised")
	fmt.Print(helpText)
}

// Commands the PowerShell version has that are not written here yet.
var notYet = "menu learn install doctor save start finish sync undo check release report settings"

func main() {
	// Show the real folder, as the PowerShell version does, not the link that led there (macOS /var, for one).
	os.Unsetenv("PWD")
	command, path := "help", "."
	args := os.Args[1:]
	for i := 0; i < len(args); i++ {
		switch a := strings.ToLower(args[i]); {
		case a == "-private":
			private = true
		case a == "-name" && i+1 < len(args):
			i++
			repoName = args[i]
		case a == "-yes":
			yes = true
		case a == "-path" && i+1 < len(args):
			i++
			path = args[i]
		case i == 0:
			command = a
		}
	}
	var err error
	switch {
	case command == "status":
		err = status(findRoot(path))
	case command == "init":
		root, _ := filepath.Abs(path)
		err = initProject(root, false)
	case command == "setup":
		root, _ := filepath.Abs(path)
		err = setup(root)
	case strings.Contains(" "+notYet+" ", " "+command+" "):
		err = fmt.Errorf("\"%s\" is not in the Go version yet. Use the PowerShell gitship for it.", command)
	default:
		showHelp()
	}
	if err != nil {
		fmt.Println()
		paint("91", "ERROR: "+err.Error())
		os.Exit(1)
	}
}
