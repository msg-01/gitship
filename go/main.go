// gitship in Go. The PowerShell version in ../gitship stays the released one until this passes the same checks.
package main

import (
	_ "embed"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// version is set by build.sh when the downloads are made.
var version = "2.0.0-dev"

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

func main() {
	// Show the real folder, as the PowerShell version does, not the link that led there (macOS /var, for one).
	os.Unsetenv("PWD")
	command, path := "", "."
	args := os.Args[1:]
	for i := 0; i < len(args); i++ {
		switch a := strings.ToLower(args[i]); {
		case a == "-dryrun":
			dryRun = true
		case a == "-to" && i+1 < len(args):
			i++
			toDir = args[i]
		case a == "-public":
			public = true
		case a == "-private":
			private = true
		case a == "-name" && i+1 < len(args):
			i++
			repoName = args[i]
		case a == "-yes":
			yes = true
		case a == "-path" && i+1 < len(args):
			i++
			explicitPath = true
			path = args[i]
		case a == "-message" && i+1 < len(args):
			i++
			message = args[i]
		case strings.HasPrefix(a, "-"):
		case command == "":
			command = a
		case kindArg == "":
			kindArg = args[i]
		}
	}
	if command == "" {
		command = "menu"
	}
	var err error
	if command != "" && command != "help" && command != "learn" && command != "report" {
		root := findRoot(path)
		if command == "init" || command == "setup" {
			root, _ = filepath.Abs(path)
		}
		if command == "menu" && !explicitPath {
			root = ""
		}
		logStart(command, root)
	}
	switch {
	case command == "status":
		err = status(findRoot(path))
	case command == "init":
		root, _ := filepath.Abs(path)
		err = initProject(root, false)
	case command == "setup":
		root, _ := filepath.Abs(path)
		err = setup(root)
	case command == "save":
		err = save(findRoot(path))
	case command == "sync":
		err = syncProject(findRoot(path))
	case command == "start":
		err = start(findRoot(path))
	case command == "finish":
		err = finish(findRoot(path))
	case command == "undo":
		err = undo(findRoot(path))
	case command == "release":
		err = release(findRoot(path))
	case command == "check":
		err = check(findRoot(path))
	case command == "doctor":
		err = doctor(findRoot(path))
	case command == "report":
		err = report(findRoot(path))
	case command == "settings":
		err = settings(findRoot(path))
	case command == "check-push": // run by the pre-push hook
		err = checkPush(findRoot(path), kindArg, os.Stdin)
	case command == "history":
		err = history(findRoot(path))
	case command == "clone":
		_, err = cloneProject(kindArg)
	case command == "about":
		err = about()
	case command == "menu":
		err = menu(findRoot(path))
	case command == "learn":
		learn()
	case command == "install":
		err = install()
	default:
		showHelp()
	}
	if err != nil {
		logLine("FAILED: " + err.Error())
		fmt.Println()
		paint("91", "ERROR: "+err.Error())
		os.Exit(1)
	}
}
