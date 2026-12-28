package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// A check from the project's settings must reach the shell unchanged, quotes included, on every system.
func TestInShell(t *testing.T) {
	dir := t.TempDir()
	if code := inShell(dir, "exit 3"); code != 3 {
		t.Errorf("exit code: got %d, want 3", code)
	}
	if code := inShell(dir, `git config -f "my file.cfg" a.b "two words" && git config -f "my file.cfg" a.c done`); code != 0 {
		t.Fatalf("quoted command failed with %d", code)
	}
	b, err := os.ReadFile(filepath.Join(dir, "my file.cfg"))
	if err != nil || !strings.Contains(string(b), "b = two words") || !strings.Contains(string(b), "c = done") {
		t.Errorf("wrong result: %q %v", b, err)
	}
}
