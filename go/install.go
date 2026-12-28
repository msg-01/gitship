package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
)

var toDir string

// powershell asks Windows itself for things Go has no built-in way to do. Values go in through the environment.
func powershell(script string, env ...string) (string, error) {
	c := exec.Command("powershell", "-NoProfile", "-Command", "[Console]::OutputEncoding = [Text.Encoding]::UTF8; "+script)
	c.Env = append(os.Environ(), env...)
	out, err := c.Output()
	return strings.TrimSpace(string(out)), err
}

// install copies this one program to a folder on your PATH.
func install() error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	windows := runtime.GOOS == "windows"
	name, dest := "gitship", toDir
	if windows {
		name = "gitship.exe"
	}
	if dest == "" && windows {
		dest = filepath.Join(os.Getenv("LOCALAPPDATA"), "gitship")
	} else if dest == "" {
		dest = filepath.Join(home, ".local", "bin")
	}
	if dest, err = filepath.Abs(dest); err != nil {
		return err
	}
	step("Installing gitship to " + dest)
	target := filepath.Join(dest, name)
	mine, err := os.Stat(self)
	if err != nil {
		return err
	}
	if there, err := os.Stat(target); err != nil || !os.SameFile(mine, there) {
		data, err := os.ReadFile(self)
		if err == nil {
			err = os.MkdirAll(dest, 0o755)
		}
		if err == nil {
			err = os.WriteFile(target+".new", data, 0o755)
		}
		if err == nil {
			err = os.Rename(target+".new", target)
		}
		if err != nil {
			return errors.New("Could not copy gitship there. Close any open gitship window and run install again. (" + err.Error() + ")")
		}
	}
	good("copied to " + target)
	if !windows {
		if !slices.Contains(filepath.SplitList(os.Getenv("PATH")), dest) {
			warn(dest + " is not on your PATH yet. Add this line to your shell profile:  export PATH=\"" + dest + ":$PATH\"")
		}
		if has(home, ".local/share/gitship/gitship.ps1") {
			warn("The older PowerShell gitship is still in ~/.local/share/gitship. Remove its alias from your shell profile.")
		}
		fmt.Println()
		paint("92", "Next: open a new terminal and type  gitship doctor")
		return nil
	}
	// PowerShell runs gitship.ps1 before gitship.exe, so the old version must leave the default folder.
	if toDir == "" && has(dest, "gitship.ps1") {
		for _, old := range []string{"gitship.ps1", "gitship.cmd", "Start gitship.cmd", "Drop a project folder here.cmd", "templates"} {
			if err := os.RemoveAll(filepath.Join(dest, old)); err != nil {
				warn("Could not remove the old " + old + " - delete it by hand from " + dest)
			}
		}
		good("removed the older PowerShell version from that folder")
	}
	desktop := os.Getenv("GITSHIP_DESKTOP")
	if desktop == "" {
		desktop, _ = powershell("[Environment]::GetFolderPath('Desktop')")
	}
	if info, err := os.Stat(desktop); desktop != "" && err == nil && info.IsDir() {
		// chcp 65001 lets the launcher name a folder with non-English letters
		launcher := "@echo off\r\nchcp 65001 >nul\r\n\"" + target + "\" menu\r\necho.\r\npause\r\n"
		if err := os.WriteFile(filepath.Join(desktop, "gitship.cmd"), []byte(launcher), 0o755); err != nil {
			return err
		}
		good("put a gitship shortcut on your Desktop - double-click it any time")
	}
	said, err := powershell(`$d = $env:GS_DEST; $user = [Environment]::GetEnvironmentVariable('Path', 'User'); $parts = @($user -split ';' | Where-Object { $_ }); `+
		`if (@($parts | Where-Object { $_.TrimEnd('\') -ieq $d.TrimEnd('\') }).Count) { 'already on your PATH' } else { [Environment]::SetEnvironmentVariable('Path', ((@($parts) + $d) -join ';'), 'User'); 'added to your PATH' }`, "GS_DEST="+dest)
	if err != nil || said == "" {
		warn("Could not change your PATH. Add this folder to it by hand: " + dest)
	} else {
		good(said)
	}
	fmt.Println()
	paint("92", "Next: double-click the gitship icon on your Desktop (or open a NEW terminal and type  gitship doctor ).")
	return nil
}
