package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The window must refuse what the terminal refuses, and leave the file alone when it does.
func TestWriteSettings(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	t.Setenv("LOCALAPPDATA", t.TempDir())
	root := t.TempDir()
	path := filepath.Join(root, ".gitship.json")
	if err := writeConfig(root, defaults()); err != nil {
		t.Fatal(err)
	}
	before, _ := os.ReadFile(path)
	good := uiSettings{Type: "go", Branch: "main", TagPrefix: "v", Changelog: true}
	for _, bad := range []func(*uiSettings){
		func(s *uiSettings) { s.Branch = "a b" }, func(s *uiSettings) { s.TagPrefix = "v v" }, func(s *uiSettings) { s.Type = "cobol" },
		func(s *uiSettings) { s.Artifacts = []string{"x.zip"} }, func(s *uiSettings) { s.Checks = []string{"a\tb"} },
	} {
		s := good
		bad(&s)
		if _, err := writeSettings(root, s); err == nil {
			t.Errorf("accepted %+v", s)
		}
	}
	if after, _ := os.ReadFile(path); string(after) != string(before) {
		t.Fatal("a refused change was written")
	}
	good.Checks = []string{`echo "a"`}
	said, err := writeSettings(root, good)
	c, _, _ := loadConfig(root)
	if err != nil || !strings.Contains(said, "checks") || c.Type != "go" || len(c.Checks) != 1 || c.Checks[0] != `echo "a"` {
		t.Errorf("not saved: %q %v %+v", said, err, c)
	}
}
