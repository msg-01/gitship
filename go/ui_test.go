package main

import (
	"net/http/httptest"
	"slices"
	"testing"
)

// The page can push code, so only the page started by this run, on this computer, may ask for anything.
func TestUIGate(t *testing.T) {
	s := &uiServer{token: "secret", host: "127.0.0.1:5000", quit: make(chan struct{})}
	for _, c := range []struct {
		host, path, token string
		want              int
	}{
		{"127.0.0.1:5000", "/", "", 200},
		{"evil.example:5000", "/", "", 403},
		{"127.0.0.1:5000", "/api/projects", "", 401},
		{"127.0.0.1:5000", "/api/projects", "wrong", 401},
		{"evil.example:5000", "/api/projects", "secret", 403},
		{"127.0.0.1:5000", "/api/projects", "secret", 200},
	} {
		r := httptest.NewRequest("GET", "http://"+c.host+c.path, nil)
		r.Header.Set("X-Gitship-Token", c.token)
		w := httptest.NewRecorder()
		s.ServeHTTP(w, r)
		if w.Code != c.want {
			t.Errorf("%s %s %q: got %d, want %d", c.host, c.path, c.token, w.Code, c.want)
		}
	}
}

// Quit sends nothing, which must count as an empty request.
func TestUIQuitWithoutBody(t *testing.T) {
	s := &uiServer{token: "secret", host: "127.0.0.1:5000", quit: make(chan struct{})}
	r := httptest.NewRequest("POST", "http://127.0.0.1:5000/api/quit", nil)
	r.Header.Set("X-Gitship-Token", "secret")
	w := httptest.NewRecorder()
	s.ServeHTTP(w, r)
	if w.Code != 200 {
		t.Errorf("got %d: %s", w.Code, w.Body)
	}
}

// Typed text must never be read as a flag.
func TestUIArgs(t *testing.T) {
	got, err := uiArgs(uiRequest{Action: "save", Text: "-Path /etc", Path: "/p"})
	if want := []string{"save", "-Yes", "-Message", "-Path /etc", "-Path", "/p"}; err != nil || !slices.Equal(got, want) {
		t.Errorf("got %v %v", got, err)
	}
	for _, bad := range []uiRequest{{Action: "save"}, {Action: "release", Kind: "-Yes"}, {Action: "install"}, {Action: "undo"}} {
		if _, err := uiArgs(bad); err == nil {
			t.Errorf("accepted %+v", bad)
		}
	}
}
