package main

// Updating gitship, as approved: only when chosen, asks first, checks the
// download against the release checksums, and keeps the old copy to go back.

import (
	"archive/tar"
	"archive/zip"
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

const ownRepo = "msg-01/gitship"

func programName() string {
	if runtime.GOOS == "windows" {
		return "gitship.exe"
	}
	return "gitship"
}

// the names build.sh gives the release files
func assetName(v string) string {
	system := map[string]string{"windows": "windows", "darwin": "macos", "linux": "linux"}[runtime.GOOS]
	arch := strings.Replace(runtime.GOARCH, "amd64", "x64", 1)
	ext := ".tar.gz"
	if runtime.GOOS == "windows" {
		ext = ".zip"
	}
	return "gitship-" + v + "-" + system + "-" + arch + ext
}

// only the copy "gitship install" made may be replaced
func isInstalled(exe string) bool {
	dir := filepath.Join(os.Getenv("LOCALAPPDATA"), "gitship")
	if runtime.GOOS != "windows" {
		home, _ := os.UserHomeDir()
		dir = filepath.Join(home, ".local", "bin")
	}
	a, errA := os.Stat(dir)
	b, errB := os.Stat(filepath.Dir(exe))
	return errA == nil && errB == nil && os.SameFile(a, b)
}

func thisProgram() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(exe)
}

func checkForUpdates() error {
	fmt.Println("  Checking GitHub for a newer gitship...")
	var latest struct {
		TagName, Body string
		PublishedAt   time.Time
	}
	out, err := exec.Command("gh", "release", "view", "--repo", ownRepo, "--json", "tagName,publishedAt,body").Output()
	if err != nil || json.Unmarshal(out, &latest) != nil {
		paint("93", "!!  Could not reach GitHub (no internet, not signed in, or GitHub is busy).\n    Nothing was changed. Try again later.")
		return nil
	}
	base, _, _ := strings.Cut(version, "-")
	mine, ok1 := parseVersion(base)
	theirs, ok2 := parseVersion(strings.TrimPrefix(latest.TagName, "v"))
	if !ok1 || !ok2 {
		return errors.New("could not compare " + version + " with " + latest.TagName + ". Nothing was changed")
	}
	if !theirs.newer(mine) {
		paint("92", "  You are up to date. You have "+version+", the newest on GitHub.")
		return nil
	}
	fmt.Printf("\n  You have  %s\n  Newest    %s (released %s)\n\n  What is new in %s\n", version, theirs, latest.PublishedAt.Format("2006-01-02"), theirs)
	lines := strings.Split(strings.TrimSpace(latest.Body), "\n")
	for i, line := range lines {
		if i == 12 {
			fmt.Println("    ...")
			break
		}
		fmt.Println("    " + strings.TrimRight(line, "\r"))
	}
	fmt.Println("  More: " + home + "/releases/tag/" + latest.TagName)
	fmt.Println()
	exe, err := thisProgram()
	if err != nil {
		return err
	}
	if !isInstalled(exe) {
		fmt.Println("  This gitship runs from " + filepath.Dir(exe) + ", so it will not replace anything.")
		fmt.Println("  To update: download " + assetName(theirs.String()) + " from the page above, unpack it,")
		fmt.Println("  and run: gitship install")
		return nil
	}
	if !ask("Update now?") {
		fmt.Println("  Nothing was changed. Run this again any time.")
		return nil
	}
	tmp, err := os.MkdirTemp("", "gitship-update")
	if err != nil {
		return err
	}
	defer os.RemoveAll(tmp)
	asset := assetName(theirs.String())
	if err := exec.Command("gh", "release", "download", latest.TagName, "--repo", ownRepo, "--pattern", asset, "--pattern", "SHA256SUMS.txt", "--dir", tmp).Run(); err != nil {
		return errors.New("the download failed. Nothing was changed")
	}
	fresh, err := checkedProgram(tmp, asset)
	if err != nil {
		return fmt.Errorf("%w. Nothing was changed", err)
	}
	paint("92", "  ok  downloaded and checked "+asset)
	if err := replaceProgram(exe, fresh, version); err != nil {
		return fmt.Errorf("could not replace gitship (close other gitship windows and try again): %w", err)
	}
	paint("92", "  ok  updated to "+theirs.String()+". Your old version is kept: About, then 4.")
	fmt.Println("  Close this window and open gitship again to use it.")
	os.RemoveAll(tmp) // os.Exit skips the deferred one
	os.Exit(0)        // the file that is running is now the old one
	return nil
}

// checkedProgram returns the program inside the archive, only if the archive matches its checksum.
func checkedProgram(dir, asset string) ([]byte, error) {
	data, err := os.ReadFile(filepath.Join(dir, asset))
	sums, err2 := os.ReadFile(filepath.Join(dir, "SHA256SUMS.txt"))
	if err != nil || err2 != nil {
		return nil, errors.New("the download is not complete")
	}
	want := fmt.Sprintf("%x  %s", sha256.Sum256(data), asset)
	found := false
	for _, line := range strings.Split(string(sums), "\n") {
		found = found || strings.TrimSpace(line) == want
	}
	if !found {
		return nil, errors.New("the download does not match its checksum")
	}
	if strings.HasSuffix(asset, ".zip") {
		z, err := zip.NewReader(bytes.NewReader(data), int64(len(data)))
		if err != nil {
			return nil, err
		}
		f, err := z.Open(programName())
		if err != nil {
			return nil, err
		}
		defer f.Close()
		return io.ReadAll(f)
	}
	gz, err := gzip.NewReader(bytes.NewReader(data))
	if err != nil {
		return nil, err
	}
	for t := tar.NewReader(gz); ; {
		h, err := t.Next()
		if err != nil {
			return nil, errors.New("there is no gitship inside the download")
		}
		if h.Name == programName() {
			return io.ReadAll(t)
		}
	}
}

// replaceProgram writes the new file beside the old one first, then renames.
// A running program can be renamed on Windows, but not overwritten.
func replaceProgram(exe string, fresh []byte, oldVersion string) error {
	next, prev := exe+".new", exe+".previous"
	if err := os.WriteFile(next, fresh, 0o755); err != nil {
		return err
	}
	defer os.Remove(next)
	if err := os.Remove(prev); err != nil && !os.IsNotExist(err) {
		return err
	}
	if err := os.Rename(exe, prev); err != nil {
		return err
	}
	if err := os.Rename(next, exe); err != nil {
		return errors.Join(err, os.Rename(prev, exe))
	}
	return os.WriteFile(prev+".version", []byte(oldVersion), 0o644)
}

// swapPrevious exchanges the program with the kept copy, so it can be undone too.
func swapPrevious(exe, current string) error {
	prev, held := exe+".previous", exe+".swap"
	if err := os.Rename(exe, held); err != nil {
		return err
	}
	if err := os.Rename(prev, exe); err != nil {
		return errors.Join(err, os.Rename(held, exe))
	}
	if err := os.Rename(held, prev); err != nil {
		return err
	}
	return os.WriteFile(prev+".version", []byte(current), 0o644)
}

// previousVersion is empty when there is nothing to go back to.
func previousVersion(exe string) string {
	if _, err := os.Stat(exe + ".previous"); err != nil || !isInstalled(exe) {
		return ""
	}
	v, _ := os.ReadFile(exe + ".previous.version")
	return strings.TrimSpace(string(v))
}

func goBack(exe, old string) error {
	if !ask("Go back to version " + old + "?") {
		fmt.Println("  Nothing was changed.")
		return nil
	}
	if err := swapPrevious(exe, version); err != nil {
		return fmt.Errorf("could not go back (close other gitship windows and try again): %w", err)
	}
	paint("92", "  ok  back on "+old+". Close this window and open gitship again to use it.")
	os.Exit(0)
	return nil
}
