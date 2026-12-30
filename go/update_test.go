package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestReplaceAndGoBack(t *testing.T) {
	exe := filepath.Join(t.TempDir(), "gitship")
	read := func(p string) string { b, _ := os.ReadFile(p); return string(b) }
	os.WriteFile(exe, []byte("old"), 0o755)
	if err := replaceProgram(exe, []byte("new"), "1.0.0"); err != nil || read(exe) != "new" || read(exe+".previous") != "old" {
		t.Fatal("replace", err)
	}
	if err := swapPrevious(exe, "2.0.0"); err != nil || read(exe) != "old" || read(exe+".previous.version") != "2.0.0" {
		t.Fatal("go back", err)
	}
}
