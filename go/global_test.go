package main

import (
	"os"
	"testing"
)

func TestGlobals(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("LOCALAPPDATA", home)
	if g, broken := loadGlobals(); broken || !g.Private || g.Branch != "main" || !g.AskTry || g.Recent != 8 {
		t.Fatal(g)
	}
	os.WriteFile(globalFile(), []byte(`{"newProjectsPrivate":false,"mainBranch":"-x","recentProjects":99}`), 0o644)
	if g, _ := loadGlobals(); g.Private || g.Branch != "main" || g.Recent != 8 || !g.AskTry {
		t.Fatal(g)
	}
	os.WriteFile(globalFile(), []byte(`{`), 0o644)
	if g, broken := loadGlobals(); !broken || !g.Private {
		t.Fatal(g)
	}
}
