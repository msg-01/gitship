package main

// One page at a time: in the menu, each step clears the window and says where you are.
// Commands typed directly, and anything piped, print as they always did.

import (
	"fmt"
	"os"
	"strings"
)

var (
	paged    bool
	wentBack bool // the job only showed a page and was left with "back": nothing to read
	here     []string
)

func interactive() bool {
	in, err := os.Stdin.Stat()
	return terminal() && err == nil && in.Mode()&os.ModeCharDevice != 0
}

// page starts a clean screen headed by where the person is.
func page(where ...string) {
	if !paged {
		return
	}
	here = where
	fmt.Print("\x1b[H\x1b[2J")
	paint("96", strings.Join(append([]string{"gitship"}, where...), "  >  "))
	paint("90", strings.Repeat("-", 62))
}

// nextQuestion is a clean page for the next question of the same job.
func nextQuestion(soFar ...string) {
	if paged {
		page(here...)
		fmt.Println("  So far: " + strings.Join(soFar, ", "))
		fmt.Println()
	}
}

// pause keeps a result on screen before the next page replaces it.
func pause() {
	if paged && !eof {
		fmt.Println()
		readLine("Press Enter to continue")
	}
}
