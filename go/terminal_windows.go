package main

import "syscall"

// terminal switches colour codes on for the Windows console; it fails when the output is not a console.
func terminal() bool {
	var mode uint32
	h := syscall.Handle(syscall.Stdout)
	if syscall.GetConsoleMode(h, &mode) != nil {
		return false
	}
	ok, _, _ := syscall.NewLazyDLL("kernel32.dll").NewProc("SetConsoleMode").Call(uintptr(h), uintptr(mode|0x0004))
	return ok != 0
}
