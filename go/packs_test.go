package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestPacks(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("LOCALAPPDATA", home)
	write := func(path, text string) {
		os.MkdirAll(filepath.Dir(path), 0o755)
		os.WriteFile(path, []byte(text), 0o644)
	}
	mine := func(rel, text string) { write(filepath.Join(dataDir(), "my-packs", rel), text) }
	mine("zig/pack.json", `{"id":"zig","name":"Zig","detect":{"files":["*.zig"]},"checks":["zig build test"]}`)
	mine("zig/ci.yml", "on: push\n")
	mine("rust/pack.json", `{"id":"rust","name":"My Rust","detect":{"files":["Cargo.toml"]}}`)
	mine("rust/ci.yml", "on: push\n")
	mine("broken/pack.json", "{")
	mine("outside/pack.json", `{"id":"o","name":"O","detect":{"files":["a"]},"version":[{"path":"../x","pattern":"(1)"}]}`)
	all, problems := allKinds()
	names := map[string]string{}
	for _, k := range all {
		names[k.id] = k.name
	}
	if names["rust"] != "My Rust" || names["zig"] != "Zig" || names["o"] != "" || len(problems) != 2 {
		t.Fatal(names, problems)
	}
	project := t.TempDir()
	write(filepath.Join(project, "main.zig"), "")
	if c, err := detect(project); err != nil || c.Type != "zig" || len(c.Checks) != 1 {
		t.Fatal(c.Type, c.Checks, err)
	}
}
