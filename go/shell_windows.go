package main

import (
	"os/exec"
	"syscall"
)

// cmd.exe does not understand Go's usual quoting, so the command line is written out as it must arrive.
func shellCommand(line string) *exec.Cmd {
	c := exec.Command("cmd.exe")
	c.SysProcAttr = &syscall.SysProcAttr{CmdLine: `cmd.exe /d /s /c "` + line + `"`}
	return c
}
