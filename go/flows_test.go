package main

// Whole flows, run with the built program and a stand-in for GitHub, so that the
// Windows, macOS and Linux runners check them too.

import (
	"archive/tar"
	"archive/zip"
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// TestMain lets a copy of this test program, named gh, answer in place of GitHub.
func TestMain(m *testing.M) {
	if dir := os.Getenv("FAKE_GITHUB"); dir != "" && strings.HasPrefix(filepath.Base(os.Args[0]), "gh") {
		os.Exit(fakeGitHub(dir, os.Args[1:]))
	}
	os.Exit(m.Run())
}

func fakeGitHub(dir string, args []string) int {
	log, _ := os.OpenFile(filepath.Join(dir, "calls"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	fmt.Fprintln(log, strings.Join(args, " "))
	log.Close()
	if len(args) < 2 {
		return 0
	}
	switch args[0] + " " + args[1] {
	case "repo view":
		fmt.Println(`{"nameWithOwner":"me/p","visibility":"PRIVATE","description":""}`)
	case "repo clone":
		if exec.Command("git", "clone", "-q", filepath.Join(dir, "src"), args[3]).Run() != nil {
			return 1
		}
	case "release view":
		fmt.Println(`{"tagName":"v9.9.9","publishedAt":"2027-01-01T00:00:00Z","body":"- newer"}`)
	case "release download":
		files, _ := os.ReadDir(filepath.Join(dir, "rel"))
		for _, f := range files {
			b, _ := os.ReadFile(filepath.Join(dir, "rel", f.Name()))
			os.WriteFile(filepath.Join(args[len(args)-1], f.Name()), b, 0o644)
		}
	}
	return 0
}

func exeName(name string) string {
	if runtime.GOOS == "windows" {
		return name + ".exe"
	}
	return name
}

type world struct {
	t   *testing.T
	dir string
}

func newWorld(t *testing.T) world {
	w := world{t, t.TempDir()}
	for k, v := range map[string]string{
		"HOME": w.path("home"), "USERPROFILE": w.path("home"), "LOCALAPPDATA": w.path("home"),
		"TMPDIR": w.path("tmp"), "TMP": w.path("tmp"), "NO_COLOR": "1", "FAKE_GITHUB": w.dir,
		"GIT_CONFIG_GLOBAL": os.DevNull, "GIT_CONFIG_NOSYSTEM": "1",
		"GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
		"GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com",
		"PATH": w.path("bin") + string(os.PathListSeparator) + os.Getenv("PATH"),
	} {
		t.Setenv(k, v)
	}
	os.MkdirAll(w.path("tmp"), 0o755)
	me, _ := os.Executable()
	b, err := os.ReadFile(me)
	if err != nil {
		t.Fatal(err)
	}
	w.write("bin/"+exeName("gh"), string(b))
	return w
}

func (w world) path(rel string) string { return filepath.Join(w.dir, filepath.FromSlash(rel)) }

func (w world) write(rel, text string) {
	os.MkdirAll(filepath.Dir(w.path(rel)), 0o755)
	if err := os.WriteFile(w.path(rel), []byte(text), 0o755); err != nil {
		w.t.Fatal(err)
	}
}

func (w world) read(rel string) string { b, _ := os.ReadFile(w.path(rel)); return string(b) }

func (w world) git(rel string, args ...string) string {
	out, err := exec.Command("git", append([]string{"-C", w.path(rel)}, args...)...).CombinedOutput()
	if err != nil {
		w.t.Fatalf("git %v: %s", args, out)
	}
	return strings.TrimSpace(string(out))
}

func (w world) build(version, rel string) string {
	out := w.path(rel)
	// go must see the real home, or it fills the test's own with its caches
	c := exec.Command("go", "build", "-ldflags", "-X main.version="+version, "-o", out, ".")
	c.Env = buildEnv
	if b, err := c.CombinedOutput(); err != nil {
		w.t.Fatalf("build: %s", b)
	}
	return out
}

var buildEnv = os.Environ()

func run(exe, input string, args ...string) (string, bool) {
	c := exec.Command(exe, args...)
	c.Stdin = strings.NewReader(input)
	out, err := c.CombinedOutput()
	return string(out), err == nil
}

func want(t *testing.T, out string, parts ...string) {
	t.Helper()
	for _, p := range parts {
		if !strings.Contains(out, p) {
			t.Fatalf("expected %q in:\n%s", p, out)
		}
	}
}

func pack(t *testing.T, program []byte, asset string) []byte {
	var out bytes.Buffer
	if strings.HasSuffix(asset, ".zip") {
		z := zip.NewWriter(&out)
		f, _ := z.Create(programName())
		f.Write(program)
		z.Close()
		return out.Bytes()
	}
	gz := gzip.NewWriter(&out)
	a := tar.NewWriter(gz)
	a.WriteHeader(&tar.Header{Name: programName(), Mode: 0o755, Size: int64(len(program))})
	io.Copy(a, bytes.NewReader(program))
	a.Close()
	gz.Close()
	return out.Bytes()
}

// The installed program replaces itself while it runs, which differs on Windows.
func TestFlowUpdate(t *testing.T) {
	w := newWorld(t)
	installed := "home/.local/bin/"
	if runtime.GOOS == "windows" {
		installed = "home/gitship/"
	}
	exe := w.build("1.9.0", installed+programName())
	newer, _ := os.ReadFile(w.build("9.9.9", "new/"+programName()))
	asset := assetName("9.9.9")
	archive := pack(t, newer, asset)
	w.write("rel/"+asset, string(archive))
	w.write("rel/SHA256SUMS.txt", fmt.Sprintf("%x  %s\n", sha256.Sum256(archive), asset))

	out, ok := run(exe, "1\ny\n", "about")
	if !ok {
		t.Fatal(out)
	}
	want(t, out, "updated to 9.9.9")
	if left, _ := filepath.Glob(w.path("tmp/gitship-update*")); len(left) > 0 {
		t.Error("the download was left in the temporary folder")
	}
	out, _ = run(exe, "0\n", "about")
	want(t, out, "Version      9.9.9")
	out, _ = run(exe, "4\ny\n", "about")
	want(t, out, "back on 1.9.0")
	out, _ = run(exe, "0\n", "about")
	want(t, out, "Version      1.9.0")
}

func TestVersionFileStaysInside(t *testing.T) {
	root := filepath.Join(t.TempDir(), "p")
	os.MkdirAll(root, 0o755)
	os.WriteFile(filepath.Join(root, "..", "outside.txt"), []byte("1.0.0"), 0o644)
	if _, _, err := findVersion(root, versionFile{Path: "../outside.txt", Pattern: `(\d+\.\d+\.\d+)`}); err == nil {
		t.Fatal("a version file outside the project was accepted")
	}
}
