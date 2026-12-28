//go:build !windows

package main

const canBrowse = false

func browseFolder() string { return "" }
