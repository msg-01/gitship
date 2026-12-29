package main

// gitship ui: the same commands as a page in your browser. Every button runs this program again with the
// command it names, so the safety checks are exactly those of the terminal.

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

//go:embed ui.html
var uiPage []byte

type uiRequest struct {
	Path, Action, Text, Kind  string
	Practice, Private, Create bool
	Settings                  uiSettings
}

type uiServer struct {
	token, host string
	busy        sync.Mutex
	running     atomic.Bool
	seen        atomic.Int64
	quit        chan struct{}
	once        sync.Once
}

// uiArgs turns a button into the command it stands for. Typed text only ever follows a flag that takes it as is.
func uiArgs(q uiRequest) ([]string, error) {
	text := strings.TrimSpace(q.Text)
	oneOf := func(v ...string) bool { return slices.Contains(v, q.Kind) }
	var a []string
	switch {
	case q.Action == "save" && text != "":
		a = []string{"save", "-Yes", "-Message", text}
	case q.Action == "start" && text != "":
		a = []string{"start", "-Yes", "-Name", text}
	case q.Action == "finish":
		a = []string{"finish", "-Yes"}
	case q.Action == "release" && oneOf("patch", "minor", "major", "current"):
		a = []string{"release", q.Kind, "-Yes"}
		if q.Practice {
			a = append(a, "-DryRun")
		}
	case q.Action == "undo" && oneOf("aside", "back", "last"):
		a = []string{"undo", q.Kind, "-Yes"}
	case q.Action == "setup":
		a = []string{"setup", "-Yes"}
		if q.Private {
			a = append(a, "-Private")
		}
		if text != "" {
			a = append(a, "-Name", text)
		}
	case slices.Contains([]string{"sync", "check", "report", "learn"}, q.Action):
		a = []string{q.Action}
	default:
		return nil, errors.New("Something is missing for that action.")
	}
	return append(a, "-Path", q.Path), nil
}

// openProject accepts a folder for the page to work on, and remembers it.
func openProject(text string, create bool) (string, error) {
	t := cleanPath(text)
	if t == "" {
		return "", errors.New("Type or paste a folder path.")
	}
	full, err := filepath.Abs(t)
	if err != nil {
		return "", errors.New("That does not look like a folder path.")
	}
	info, err := os.Stat(full)
	if err != nil && create {
		err = os.MkdirAll(full, 0o755)
	} else if err == nil && !info.IsDir() {
		return "", errors.New("That is a file. Choose the folder of your project.")
	}
	if err != nil {
		return "", errors.New("That folder does not exist. To make it, use \"Start a new project\".")
	}
	if prefix, ok := git(full, "rev-parse", "--show-prefix"); ok && prefix != "" {
		top, _ := git(full, "rev-parse", "--show-toplevel")
		return "", errors.New("That folder is inside the project at " + top + ". Open that folder instead.")
	}
	rememberProject(full)
	return full, nil
}

func uiState(path string) (map[string]any, error) {
	st, err := projectState(path)
	if err != nil {
		return nil, err
	}
	changed := []map[string]string{}
	if st.repo {
		for _, f := range changedFiles(path) {
			changed = append(changed, map[string]string{"word": f.word, "path": f.path})
		}
	}
	out := map[string]any{"name": filepath.Base(path), "path": path, "setUp": st.repo && st.remote != "", "remote": st.remote,
		"branch": st.branch, "main": st.main, "changed": changed, "unsent": st.unsent, "offGitHub": st.offGitHub, "lastTag": st.lastTag,
		"suggest": map[string]string{"1": "setup", "2": "save", "3": "start", "4": "finish"}[suggest(st)]}
	if c, found, err := loadConfig(path); err == nil && found {
		out["kind"] = kindOf(c.Type).name
		if v, fromFiles, err := currentVersion(path, c); err == nil {
			out["versions"] = map[string]any{"now": v.String(), "patch": v.next("patch").String(), "minor": v.next("minor").String(), "major": v.next("major").String(), "current": fromFiles}
		}
	}
	return out, nil
}

// uiScan runs the safety checks on the changed files, so the Save window can say what it found.
func uiScan(path string) error {
	c, err := needConfig(path)
	if err != nil {
		return err
	}
	var files []string
	for _, f := range changedFiles(path) {
		if !strings.HasSuffix(f.path, "/") {
			files = append(files, f.path)
		}
	}
	if len(files) == 0 {
		return nil
	}
	if err := secretGuard(path, c, files...); err != nil {
		return err
	}
	return downloadGuard(path, c, files...)
}

func (s *uiServer) run(q uiRequest) (bool, string, error) {
	args, err := uiArgs(q)
	if err != nil {
		return false, "", err
	}
	if q.Action == "setup" && !signedIn() {
		return false, "", errors.New("Sign in to GitHub first: open a terminal and type  gh auth login --web")
	}
	if !s.busy.TryLock() {
		return false, "", errors.New("gitship is still busy with the last action.")
	}
	defer s.busy.Unlock()
	s.running.Store(true)
	defer s.running.Store(false)
	self, err := os.Executable()
	if err != nil {
		return false, "", err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Minute)
	defer cancel()
	c := exec.CommandContext(ctx, self, args...)
	c.Env = append(os.Environ(), "NO_COLOR=1", "GIT_TERMINAL_PROMPT=0")
	out, err := c.CombinedOutput() // no input: any question the command asks is answered "no"
	return err == nil, string(out), nil
}

// ServeHTTP serves the page to anyone on this computer, and everything else only to the page holding the token.
func (s *uiServer) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	h := w.Header()
	h.Set("Cache-Control", "no-store")
	h.Set("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'")
	h.Set("Referrer-Policy", "no-referrer")
	// a web site that points its own name at this computer arrives with another Host
	if r.Host != s.host {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	if r.URL.Path == "/" && r.Method == http.MethodGet {
		h.Set("Content-Type", "text/html; charset=utf-8")
		_, _ = w.Write(uiPage)
		return
	}
	reply := func(code int, v any) {
		h.Set("Content-Type", "application/json")
		w.WriteHeader(code)
		_ = json.NewEncoder(w).Encode(v)
	}
	fail := func(err error) { reply(http.StatusBadRequest, map[string]string{"error": err.Error()}) }
	if subtle.ConstantTimeCompare([]byte(r.Header.Get("X-Gitship-Token")), []byte(s.token)) != 1 {
		reply(http.StatusUnauthorized, map[string]string{"error": "Start the page again with: gitship ui"})
		return
	}
	s.seen.Store(time.Now().Unix())
	var q uiRequest
	if r.Method == http.MethodPost {
		if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10)).Decode(&q); err != nil && !errors.Is(err, io.EOF) { // no body is an empty request
			fail(errors.New("Bad request."))
			return
		}
	}
	switch r.Method + " " + r.URL.Path {
	case "GET /api/projects":
		list := []map[string]string{}
		for _, p := range loadRecent() {
			list = append(list, map[string]string{"name": filepath.Base(p), "path": p})
		}
		reply(200, map[string]any{"recent": list, "browse": canBrowse})
	case "GET /api/state", "GET /api/scan":
		path := r.URL.Query().Get("path")
		if info, err := os.Stat(path); err != nil || !info.IsDir() || !filepath.IsAbs(path) {
			fail(errors.New("That project folder is not there any more."))
		} else if r.URL.Path == "/api/scan" {
			// finding something is an answer, not a failed request
			found := ""
			if err := uiScan(path); err != nil {
				found = err.Error()
			}
			reply(200, map[string]any{"ok": found == "", "found": found})
		} else if st, err := uiState(path); err != nil {
			fail(err)
		} else {
			reply(200, st)
		}
	case "GET /api/settings":
		if v, err := readSettings(r.URL.Query().Get("path")); err != nil {
			fail(err)
		} else {
			reply(200, v)
		}
	case "POST /api/settings":
		if !s.busy.TryLock() {
			fail(errors.New("gitship is still busy with the last action."))
			return
		}
		defer s.busy.Unlock()
		if said, err := writeSettings(q.Path, q.Settings); err != nil {
			fail(err)
		} else {
			reply(200, map[string]string{"said": said})
		}
	case "POST /api/open":
		if path, err := openProject(q.Path, q.Create); err != nil {
			fail(err)
		} else {
			reply(200, map[string]string{"path": path})
		}
	case "POST /api/browse":
		reply(200, map[string]string{"path": browseFolder()})
	case "POST /api/run":
		if info, err := os.Stat(q.Path); err != nil || !info.IsDir() || !filepath.IsAbs(q.Path) {
			fail(errors.New("That project folder is not there any more."))
		} else if ok, out, err := s.run(q); err != nil {
			fail(err)
		} else {
			reply(200, map[string]any{"ok": ok, "output": out})
		}
	case "POST /api/quit":
		reply(200, map[string]bool{"ok": true})
		s.once.Do(func() { close(s.quit) })
	default:
		reply(http.StatusNotFound, map[string]string{"error": "Not found."})
	}
}

func openBrowser(url string) error {
	switch runtime.GOOS {
	case "windows":
		return exec.Command("rundll32", "url.dll,FileProtocolHandler", url).Start()
	case "darwin":
		return exec.Command("open", url).Start()
	}
	return exec.Command("xdg-open", url).Start()
}

func ui() error {
	if !have("git") {
		return errors.New("git is not installed. See https://git-scm.com/downloads")
	}
	raw := make([]byte, 24)
	if _, err := rand.Read(raw); err != nil {
		return err
	}
	// this computer only, on a free port
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return err
	}
	s := &uiServer{token: hex.EncodeToString(raw), host: l.Addr().String(), quit: make(chan struct{})}
	s.seen.Store(time.Now().Unix())
	url := "http://" + s.host + "/?t=" + s.token
	server := &http.Server{Handler: s, ReadHeaderTimeout: 10 * time.Second}
	go func() { _ = server.Serve(l) }()
	step("gitship is open in your browser")
	fmt.Println("    If nothing opened, paste this address into it:\n    " + url)
	fmt.Println("    Keep this window open. Press Ctrl+C, or Quit on the page, to stop.")
	if os.Getenv("GITSHIP_NO_BROWSER") == "" && openBrowser(url) != nil {
		warn("Could not open a browser by itself - use the address above.")
	}
	for {
		select {
		case <-s.quit:
			time.Sleep(200 * time.Millisecond) // let the answer to Quit arrive
			return server.Close()
		case <-time.After(30 * time.Second):
			if !s.running.Load() && time.Now().Unix()-s.seen.Load() > 600 {
				return server.Close() // the page has been gone for ten minutes
			}
		}
	}
}
