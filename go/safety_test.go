package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"unicode/utf16"
)

func TestSecretGuard(t *testing.T) {
	root := t.TempDir()
	key := "AIza" + strings.Repeat("0", 35) // built here so this file holds no key-shaped text
	wide := []byte{0xff, 0xfe}
	for _, u := range utf16.Encode([]rune("k = " + key)) {
		wide = append(wide, byte(u), byte(u>>8))
	}
	for name, data := range map[string][]byte{".env": []byte("A=1"), ".env.example": []byte("A="), "sub/a.txt": []byte(key), "wide.txt": wide} {
		full := filepath.Join(root, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	err := secretGuard(root, defaults())
	if err == nil {
		t.Fatal("secrets were not found")
	}
	said := err.Error()
	for _, want := range []string{".env  - ", "sub/a.txt:1", "wide.txt:1"} {
		if !strings.Contains(said, want) {
			t.Errorf("missing %q in %s", want, said)
		}
	}
	if strings.Contains(said, ".env.example") || strings.Contains(said, key) {
		t.Errorf("flagged the example file or printed the key: %s", said)
	}
}

// A report is pasted into public issues, so nothing personal may survive.
func TestRedact(t *testing.T) {
	t.Setenv("HOME", "/home/mona.lee")
	t.Setenv("USERPROFILE", `C:\Users\mona.lee`)
	t.Setenv("USERNAME", "mona.lee")
	t.Setenv("USER", "mona.lee")
	key := "AIza" + strings.Repeat("0", 35)
	in := "at C:\\Users\\mona.lee\\x and /home/mona.lee/y by mona.lee mona.lee; git config user.email a@b.c\n" + key
	out := redact(in)
	for _, leak := range []string{"mona.lee", "a@b.c", key} {
		if strings.Contains(out, leak) {
			t.Errorf("%q survived: %s", leak, out)
		}
	}
}
