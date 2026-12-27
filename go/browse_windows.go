package main

import (
	"os/exec"
	"strings"
)

const canBrowse = true

// The folder window comes from Windows itself, asked for through the PowerShell every Windows has.
func browseFolder() string {
	out, err := exec.Command("powershell", "-NoProfile", "-STA", "-Command",
		`[Console]::OutputEncoding = [Text.Encoding]::UTF8; Add-Type -AssemblyName System.Windows.Forms; $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'Choose your project folder'; if ($d.ShowDialog() -eq 'OK') { $d.SelectedPath }`).Output()
	if err != nil {
		paint("93", "  Could not open the folder window - paste the path instead.")
	}
	return strings.TrimSpace(string(out))
}
