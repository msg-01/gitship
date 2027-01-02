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
	// "oldgh": answer like a GitHub CLI that does not know the confirmation flag
	if _, err := os.Stat(filepath.Join(dir, "oldgh")); err == nil && args[len(args)-1] == "--accept-visibility-change-consequences" {
		fmt.Fprintln(os.Stderr, "unknown flag: --accept-visibility-change-consequences")
		return 1
	}
	switch args[0] + " " + args[1] {
	case "api user":
		fmt.Println("me")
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

func TestFlowDownloadedProject(t *testing.T) {
	w := newWorld(t)
	exe := w.build("9.0.0", exeName("gitship"))
	key := "ghp_" + strings.Repeat("a", 36)
	w.write("src/.gitship.json", `{"type":"generic","branch":"main","checks":["echo from-the-download"]}`)
	w.write("src/a.txt", "one")
	exec.Command("git", "init", "-q", "-b", "main", w.path("src")).Run()
	save := func(msg string) { w.git("src", "add", "-A"); w.git("src", "commit", "-qm", msg) }
	save("first")
	w.write("src/config.py", `t = "`+key+`"`)
	save("key")
	os.Remove(w.path("src/config.py"))
	save("key removed")
	w.write("src/a.txt", "two")
	save("second")

	out, _ := run(exe, w.path("got")+"\n", "clone", "me/src")
	want(t, out, "downloaded", "echo from-the-download")
	project := []string{"-Path", w.path("got")}

	out, _ = run(exe, "1\n1\n1\n", append([]string{"history"}, project...)...)
	want(t, out, "is back")
	if w.read("got/a.txt") != "one" {
		t.Fatal("not brought back")
	}
	out, _ = run(exe, "1\n1\n2\n", append([]string{"history"}, project...)...)
	want(t, out, "not saved")
	w.git("got", "checkout", "-q", "--", ".")

	head := w.git("got", "rev-parse", "HEAD")
	c := exec.Command(exe, "check-push", "elsewhere")
	c.Dir = w.path("got")
	c.Stdin = strings.NewReader("refs/heads/main " + head + " refs/heads/main " + strings.Repeat("0", 40) + "\n")
	leak, err := c.CombinedOutput()
	if err == nil || strings.Contains(string(leak), key) {
		t.Fatal("the push check let a key through, or printed it:\n" + string(leak))
	}
	want(t, string(leak), "config.py:1")

	settings := append([]string{"settings"}, project...)
	out, _ = run(exe, "11\n2\nyes\n0\n", settings...)
	want(t, out, "stays private")
	if strings.Contains(w.read("calls"), "repo edit") {
		t.Fatal("changed GitHub without the word")
	}
	run(exe, "11\n2\nrevoked\ny\n0\n", settings...)
	want(t, w.read("calls"), "repo edit me/p --visibility public")
	w.write("oldgh", "")
	out, _ = run(exe, "11\n2\nrevoked\ny\n0\n", settings...)
	want(t, out, "now public")
	want(t, w.read("calls"), "repo edit me/p --visibility public\n")
	// creating a public repository uploads every old save, so the same rule applies
	os.Remove(w.path("calls"))
	create := []string{"setup", "-Path", w.path("src")}
	out, _ = run(exe, "\n1\nno\ny\n", create...)
	want(t, out, "config.py:1", "cancel those keys first")
	if strings.Contains(w.read("calls"), "repo create") {
		t.Fatal("made a public repository over an old key")
	}
	out, _ = run(exe, "\n1\nrevoked\ny\n", create...)
	want(t, w.read("calls"), "repo create src --public")
	// a fork also has an "upstream" remote, so GitHub must be asked about origin by name
	run(exe, "0\n", settings...)
	want(t, w.read("calls"), "repo view "+w.git("got", "remote", "get-url", "origin")+" --json")
}

func TestFlowPushHook(t *testing.T) {
	w := newWorld(t)
	exe := w.build("9.0.0", exeName("gitship"))
	exec.Command("git", "init", "-q", "--bare", w.path("remote.git")).Run()
	exec.Command("git", "init", "-q", "-b", "main", w.path("p")).Run()
	w.git("p", "remote", "add", "origin", w.path("remote.git"))
	push := func() error { return exec.Command("git", "-C", w.path("p"), "push", "-q", "origin", "main").Run() }
	w.write("p/.gitship.json", `{"type":"generic","branch":"main"}`)
	w.git("p", "add", "-A")
	w.git("p", "commit", "-qm", "one")
	w.write("p/.git/hooks/pre-push", "#!/bin/sh\nexit 1\n")
	if push() == nil {
		t.Skip("git here does not run hooks")
	}
	os.Remove(w.path("p/.git/hooks/pre-push"))
	run(exe, "13\ny\n0\n", "settings", "-Path", w.path("p"))
	if err := push(); err != nil {
		t.Fatal("a clean push was stopped", err)
	}
	w.write("p/config.py", `t = "ghp_`+strings.Repeat("b", 36)+`"`)
	w.git("p", "add", "-A")
	w.git("p", "commit", "-qm", "two")
	if push() == nil {
		t.Fatal("a key was pushed")
	}
}

func TestVersionFileStaysInside(t *testing.T) {
	root := filepath.Join(t.TempDir(), "p")
	os.MkdirAll(root, 0o755)
	os.WriteFile(filepath.Join(root, "..", "outside.txt"), []byte("1.0.0"), 0o644)
	if _, _, err := findVersion(root, versionFile{Path: "../outside.txt", Pattern: `(\d+\.\d+\.\d+)`}); err == nil {
		t.Fatal("a version file outside the project was accepted")
	}
}

// New projects are private by default, so a script needs a way to say public.
func TestFlowPublicSetup(t *testing.T) {
	w := newWorld(t)
	exe := w.build("9.0.0", exeName("gitship"))
	w.write("p/.gitship.json", `{"type":"generic","branch":"main"}`)
	for flag, visibility := range map[string]string{"": "--private", "-Public": "--public"} {
		os.Remove(w.path("calls"))
		args := []string{"setup", "-Yes", "-Path", w.path("p")}
		if flag != "" {
			args = append(args, flag)
		}
		run(exe, "", args...)
		want(t, w.read("calls"), "repo create p "+visibility)
	}
}
