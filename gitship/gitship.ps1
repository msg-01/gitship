<#
.SYNOPSIS
  gitship - an easy way to put any project on GitHub, keep your work saved and organised, and publish versions.

.DESCRIPTION
  Just type  gitship : it asks which project (a folder path, or one of your recent projects), then what you want to do.

  First time on a computer:  gitship install      then   gitship doctor
  First time for a project:  gitship setup
  Every day:                 gitship save         (save your changes and send them to GitHub)
                             gitship start        (start a change on a separate copy, the safe way)
                             gitship finish       (check it on GitHub and add it to the main copy)
                             gitship sync         (get the latest from GitHub)
                             gitship undo         (put changes aside, bring them back, undo the last save)
  When you are ready:        gitship release minor        (patch / minor / major / current)
  Looking around:            gitship status      gitship check      gitship learn (the words explained)

  Your GitHub password or token is never typed into gitship: "gh auth login" signs you in through the browser.

.EXAMPLE
  gitship
  gitship save "fixed the login page"
  gitship release minor -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('menu', 'help', 'learn', 'install', 'doctor', 'init', 'setup', 'save', 'start', 'finish', 'sync', 'undo', 'check', 'release', 'status', 'report', 'settings')][string]$Command = 'menu',
    [Parameter(Position = 1)][string]$Kind,
    [string]$Path = '.',
    [string]$Name,
    [string]$Message,
    [string]$To,
    [switch]$Private,
    [switch]$DryRun,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$script:Version = '1.3.1'
$script:Kind = $Kind
$script:Message = $Message
$script:Name = $Name
$script:Eof = $false
$script:ExplicitPath = $PSBoundParameters.ContainsKey('Path')
$script:Here = $PSScriptRoot
$script:IsWin = ([System.Environment]::OSVersion.Platform -eq 'Win32NT')

function Step($text) { Write-Host ('==> ' + $text) -ForegroundColor Cyan }
function Good($text) { Write-Host ('  ok  ' + $text) -ForegroundColor Green }
function Bad($text) { Write-Host (' FAIL ' + $text) -ForegroundColor Red }
function Warn($text) { LogLine ('warning: ' + $text); Write-Host ('!!  ' + $text) -ForegroundColor Yellow }
function Fail($text) { throw $text }
function Have($name) { return [bool](Get-Command $name -ErrorAction SilentlyContinue) }

# ------------------------------------------------------------ run log
# One line per step gitship takes (commits, pushes, tags, repository changes, checks), every warning and the
# error that stopped a run. Quiet look-ups are not logged. Tokens, keys and your user name are removed before
# a line is written. "gitship report" shows the latest lines. Logging can never stop a command.
function Redact($text) {
    $s = [string]$text
    if (-not $s) { return $s }
    foreach ($rule in $script:SecretContentRules) { $s = [regex]::Replace($s, $rule.rx, '[removed]') }
    $s = [regex]::Replace($s, '(user\.(?:name|email))[ =][^\r\n]*', '$1 [hidden]')
    foreach ($h in @($env:USERPROFILE, $HOME)) {
        if ($h -and $h.Length -gt 3) {
            foreach ($form in @($h, $h.Replace('\', '/'))) { $s = $s.Replace($form, '%USERPROFILE%') }
        }
    }
    foreach ($n in @($env:USERNAME, $env:USER)) {
        if ($n -and $n.Length -gt 2 -and (@('user', 'root', 'runner', 'admin', 'administrator') -notcontains $n.ToLower())) {
            $s = [regex]::Replace($s, '(?<![A-Za-z0-9])' + [regex]::Escape($n) + '(?![A-Za-z0-9])', '[user]', 'IgnoreCase')
        }
    }
    return $s
}
function LogFile { return (Join-Path (DataDir) 'gitship.log') }
function LogLine($text) {
    try {
        $one = (Redact (([string]$text) -replace '[\r\n]+', ' ')).Trim()
        if ($one.Length -gt 300) { $one = $one.Substring(0, 300) + '...' }
        $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $one + "`n"
        [System.IO.File]::AppendAllText((LogFile), $line, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}
function LogStep($what, $code) {
    $mark = 'ok   '; $tail = ''
    if ($code -ne 0) { $mark = 'FAIL '; $tail = '   (exit ' + $code + ')' }
    LogLine ($mark + $what + $tail)
}
function LogStart($command) {
    try {
        $f = LogFile
        if ((Test-Path -LiteralPath $f) -and ((New-Object System.IO.FileInfo $f).Length -gt 204800)) {
            $keep = @([System.IO.File]::ReadAllLines($f) | Select-Object -Last 400)
            [System.IO.File]::WriteAllLines($f, $keep, (New-Object System.Text.UTF8Encoding($false)))
        }
    } catch { }
    LogLine ('---- gitship ' + $script:Version + '  ' + $command + '  in ' + $script:Root)
}

# Reads one line the person types. At the end of piped input it returns '' and remembers that input has ended.
function ReadLine($prompt) {
    Write-Host ($prompt + ' ') -NoNewline
    $line = [Console]::In.ReadLine()
    if ($null -eq $line) { $script:Eof = $true; Write-Host ''; return '' }
    return $line.Trim()
}

# Asks a question with a default (shown in brackets); Enter keeps the default.
function Prompt($question, $default) {
    $shown = $question
    if ($default) { $shown = $question + ' [' + $default + ']' }
    $answer = ReadLine $shown
    if (-not $answer) { return $default }
    return $answer
}

# Shows numbered options and returns the number picked (1-based), or 0 when nothing valid was picked.
function Choose($title, $options, $default) {
    Write-Host $title
    for ($i = 0; $i -lt $options.Count; $i++) { Write-Host ('  ' + ($i + 1) + '  ' + $options[$i]) }
    if ($Yes) { return $default }
    $answer = Prompt 'Your choice (number)' ([string]$default)
    $n = 0
    if ([int]::TryParse($answer, [ref]$n) -and $n -ge 1 -and $n -le $options.Count) { return $n }
    return 0
}

function Ask($question) {
    if ($Yes) { return $true }
    $answer = ReadLine ($question + ' [y/N]')
    return ($answer -match '^(y|yes)$')
}

# ------------------------------------------------------------ project types
# Everything gitship knows about a kind of project is in this one table: how to recognise it, its name,
# what it adds to .gitignore, its Dependabot ecosystem and its CI file (templates\<ci>).
# Order matters: the first entry that recognises the folder wins. A folder no entry recognises is "general".
# To add a kind of project: add one entry here and one templates\ci-<id>.yml file.
function RootHas($name) { return (Test-Path (Join-Path $script:Root $name)) }

$script:Types = @(
    @{
        id = 'go'; name = 'Go'; ci = 'ci-go.yml'; dependabot = 'gomod'
        ignore = { @('# go', '/dist/', '*.exe', '*.test', ('/' + (Split-Path -Leaf $script:Root))) }
        detect = { RootHas 'go.mod' }
        fill = { param($cfg)
            $pat = '(?m)^\s*(?:const|var)\s+version\s*=\s*"(\d+\.\d+\.\d+)"'
            $m = FirstVersionMatch $pat { param($f) $f -like '*.go' -and $f -notlike '*_test.go' }
            if ($m) { $cfg.versionFiles += $m }
            $cfg.checks = @('go-fmt', 'go vet ./...', 'go test ./...')
        }
    },
    @{
        id = 'node'; name = 'Node.js'; ci = 'ci-node.yml'; dependabot = 'npm'
        ignore = { @('# node', 'node_modules/', '*.log') }
        detect = { RootHas 'package.json' }
        fill = { param($cfg)
            $pj = (ReadText (Join-Path $script:Root 'package.json')) | ConvertFrom-Json
            $cfg.versionFiles += @{ path = 'package.json'; pattern = '"version"\s*:\s*"(\d+\.\d+\.\d+)"' }
            if (RootHas 'package-lock.json') { $cfg.versionFiles += @{ path = 'package-lock.json'; pattern = '"version"\s*:\s*"(\d+\.\d+\.\d+)"' } }
            if ($pj.PSObject.Properties.Name -contains 'scripts' -and $pj.scripts) {
                $s = $pj.scripts
                if ($s.PSObject.Properties.Name -contains 'lint') { $cfg.checks += 'npm run lint' }
                if ($s.PSObject.Properties.Name -contains 'test' -and ([string]$s.test) -notmatch 'no test specified') { $cfg.checks += 'npm test' }
                if ($s.PSObject.Properties.Name -contains 'build') { $cfg.checks += 'npm run build' }
            }
        }
    },
    @{
        id = 'python'; name = 'Python'; ci = 'ci-python.yml'; dependabot = 'pip'
        ignore = { @('# python', '__pycache__/', '*.pyc', '.venv/', 'venv/') }
        detect = { (RootHas 'pyproject.toml') -or (RootHas 'setup.py') -or (RootHas 'requirements.txt') }
        fill = { param($cfg)
            if (RootHas 'pyproject.toml') {
                $pat = '(?m)^version\s*=\s*"(\d+\.\d+\.\d+)"'
                if ([regex]::Match((ReadText (Join-Path $script:Root 'pyproject.toml')), $pat).Success) { $cfg.versionFiles += @{ path = 'pyproject.toml'; pattern = $pat } }
            }
            $tests = @(ListFiles $script:Root 4 | Where-Object { (Split-Path -Leaf $_) -match '^(test_.*|.*_test)\.py$' })
            if ($tests.Count -gt 0) { $cfg.checks = @('python -m pytest') }
        }
    },
    @{
        id = 'appsscript'; name = 'Google Apps Script'; ci = 'ci-appsscript.yml'; dependabot = $null
        ignore = { @('# apps script', 'node_modules/') }
        detect = { (RootHas '.clasp.json') -or (@(ListFiles $script:Root 3 | Where-Object { $_ -like '*.gs' }).Count -gt 0) }
        fill = { param($cfg)
            $pat = '(?m)^\s*(?:const|var|let)\s+VERSION\s*=\s*[''"](\d+\.\d+\.\d+)[''"]'
            $m = FirstVersionMatch $pat { param($f) $f -like '*.gs' -or $f -like '*.js' }
            if ($m) { $cfg.versionFiles += $m }
        }
    }
)

function TypeName($type) {
    foreach ($t in $script:Types) { if ($t.id -eq $type) { return $t.name } }
    if ($type -eq 'generic') { return 'general' }
    return $type
}

function ReadText($path) { return [System.IO.File]::ReadAllText($path) }
function WriteText($path, $text) { [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false))) }
function Rel($full) { return ($full.Substring($script:Root.Length).TrimStart('\', '/') -replace '\\', '/') }

# ------------------------------------------------------------ where is the project

function FindRoot($start) {
    $probe = [System.IO.Path]::GetFullPath($start)
    $first = $probe
    while ($probe) {
        if ((Test-Path (Join-Path $probe '.gitship.json')) -or (Test-Path (Join-Path $probe '.git'))) { return $probe }
        $parent = Split-Path -Parent $probe
        if (-not $parent -or $parent -eq $probe) { break }
        $probe = $parent
    }
    return $first
}

if ($Command -in @('init', 'setup')) { $script:Root = [System.IO.Path]::GetFullPath($Path) }
elseif ($Command -eq 'menu' -and -not $script:ExplicitPath) { $script:Root = '' }   # the menu asks which project
else { $script:Root = FindRoot $Path }
function SetRoot($dir) {
    $r = ([string]$dir).TrimEnd('\', '/')
    if ($r -eq '') { $r = '/' }
    $script:Root = $r
}
if ($script:Root) { SetRoot $script:Root }

# ------------------------------------------------------------ git and gh helpers

function RunGit {
    & git -C $script:Root @args
    $code = $LASTEXITCODE
    LogStep ('git ' + ($args -join ' ')) $code
    if ($code -ne 0) { Fail ('git ' + ($args -join ' ') + ' failed') }
}

function GitOut {
    $out = & git -C $script:Root @args
    if ($LASTEXITCODE -ne 0) { LogStep ('git ' + ($args -join ' ')) $LASTEXITCODE; Fail ('git ' + ($args -join ' ') + ' failed') }
    if ($null -eq $out) { return '' }
    return (($out | Out-String).Trim())
}

# gh works out which repository is meant from the current folder, so these questions are asked in the project folder.
function GhHere {
    Push-Location -LiteralPath $script:Root
    try { & gh @args } finally { Pop-Location }
}

function TryGh($what) {
    & gh @args
    LogStep ('gh ' + ($args -join ' ')) $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { Warn ('Could not set: ' + $what + ' (your account or plan may not allow it - the rest goes on)') }
}

function NeedTools([bool]$ghToo) {
    if (-not (Have 'git')) { Fail 'git is not installed. Install it with:  winget install Git.Git   (then open a new terminal window)' }
    if ($ghToo -and -not (Have 'gh')) { Fail 'The GitHub CLI is not installed. Install it with:  winget install GitHub.cli   (then open a new terminal window)' }
}

# True when the project folder itself is the top of a git repository (not a folder inside someone else's).
function InsideRepo {
    $prefix = & git -C $script:Root rev-parse --show-prefix 2>$null
    if ($LASTEXITCODE -ne 0) { return $false }
    return (-not (($prefix | Out-String).Trim()))
}

function HasRemote { return [bool](& git -C $script:Root remote 2>$null | Where-Object { $_ -eq 'origin' }) }

function HasCommits {
    & git -C $script:Root rev-parse --verify HEAD *> $null
    return ($LASTEXITCODE -eq 0)
}

function CurrentBranch { return ((& git -C $script:Root branch --show-current | Out-String).Trim()) }

# Runs one command line of the project's checks in the project folder with the system shell.
function InShell($line) {
    Push-Location $script:Root
    try {
        if ($script:IsWin) { & cmd.exe /d /s /c $line | Out-Host } else { & sh -c $line | Out-Host }
        return $LASTEXITCODE
    } finally { Pop-Location }
}

# ------------------------------------------------------------ configuration (.gitship.json)

function J($s) { return '"' + (([string]$s) -replace '\\', '\\' -replace '"', '\"') + '"' }

function JList($items, $each) {
    $items = @($items)
    if ($items.Count -eq 0) { return '[]' }
    $lines = @()
    foreach ($i in $items) { $lines += ('    ' + (& $each $i)) }
    return ('[' + "`n" + ($lines -join (',' + "`n")) + "`n" + '  ]')
}

function ConfigPath { return (Join-Path $script:Root '.gitship.json') }

function WriteConfig($cfg) {
    $bool = 'false'
    if ($cfg.changelog) { $bool = 'true' }
    $out = @('{')
    $out += ('  "type": ' + (J $cfg.type) + ',')
    $out += ('  "branch": ' + (J $cfg.branch) + ',')
    $out += ('  "tagPrefix": ' + (J $cfg.tagPrefix) + ',')
    $out += ('  "changelog": ' + $bool + ',')
    if ($cfg.description) { $out += ('  "description": ' + (J $cfg.description) + ',') }
    $out += ('  "versionFiles": ' + (JList $cfg.versionFiles { param($v) '{ "path": ' + (J $v.path) + ', "pattern": ' + (J $v.pattern) + ' }' }) + ',')
    $out += ('  "checks": ' + (JList $cfg.checks { param($c) J $c }) + ',')
    $out += ('  "requiredChecks": ' + (JList $cfg.requiredChecks { param($c) J $c }) + ',')
    if ($cfg.build) {
        $out += ('  "build": { "command": ' + (J $cfg.build.command) + ', "artifacts": [' + ((@($cfg.build.artifacts) | ForEach-Object { J $_ }) -join ', ') + '] },')
    }
    if ($cfg.afterRelease) { $out += ('  "afterRelease": ' + (J $cfg.afterRelease) + ',') }
    $out += ('  "allow": ' + (JList $cfg.allow { param($a) J $a }))
    $out += '}'
    WriteText (ConfigPath) (($out -join "`n") + "`n")
}

function LoadConfig {
    $p = ConfigPath
    if (-not (Test-Path $p)) { return $null }
    try { $c = (ReadText $p) | ConvertFrom-Json } catch { Fail ('.gitship.json is not valid JSON: ' + $_.Exception.Message) }
    $cfg = @{ type = 'generic'; branch = 'main'; tagPrefix = 'v'; changelog = $true; description = ''; versionFiles = @(); checks = @(); requiredChecks = @(); build = $null; afterRelease = ''; allow = @() }
    foreach ($k in @($cfg.Keys)) {
        if ($c.PSObject.Properties.Name -contains $k) { $cfg[$k] = $c.$k }
    }
    $cfg.versionFiles = @($cfg.versionFiles)
    $cfg.checks = @($cfg.checks)
    $cfg.requiredChecks = @($cfg.requiredChecks)
    $cfg.allow = @($cfg.allow)
    foreach ($v in $cfg.versionFiles) {
        if (-not $v.path -or -not $v.pattern) { Fail 'Every entry of "versionFiles" in .gitship.json needs a "path" and a "pattern".' }
        try { $rx = New-Object System.Text.RegularExpressions.Regex([string]$v.pattern) } catch { Fail ('The pattern for ' + $v.path + ' is not a valid regular expression.') }
        if ($rx.GetGroupNumbers().Count -ne 2) { Fail ('The pattern for ' + $v.path + ' must contain exactly one (group) around the version number.') }
    }
    return $cfg
}

function NeedConfig {
    $cfg = LoadConfig
    if (-not $cfg) { Fail 'This project has no .gitship.json yet. Run:  gitship init' }
    return $cfg
}

# ------------------------------------------------------------ looking at the project

$script:SkipDirs = @('.git', 'node_modules', 'vendor', 'dist', 'build', '.venv', 'venv', '__pycache__', '.idea')

function ListFiles($dir, $depth) {
    $found = @()
    foreach ($item in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
        if ($item.PSIsContainer) {
            if ($depth -gt 0 -and ($script:SkipDirs -notcontains $item.Name)) { $found += ListFiles $item.FullName ($depth - 1) }
        } else { $found += $item.FullName }
    }
    return $found
}

function FirstVersionMatch($pattern, $filter) {
    foreach ($f in (ListFiles $script:Root 5)) {
        if (-not (& $filter $f)) { continue }
        $m = [regex]::Match((ReadText $f), $pattern)
        if ($m.Success) { return @{ path = (Rel $f); pattern = $pattern } }
    }
    return $null
}

function DetectProject {
    $cfg = @{ type = 'generic'; branch = 'main'; tagPrefix = 'v'; changelog = $true; description = ''; versionFiles = @(); checks = @(); requiredChecks = @(); build = $null; afterRelease = ''; allow = @() }
    foreach ($t in $script:Types) {
        if (& $t.detect) { $cfg.type = $t.id; & $t.fill $cfg; break }
    }

    if ((RootHas 'VERSION') -and ($cfg.versionFiles.Count -eq 0)) {
        if ([regex]::Match((ReadText (Join-Path $script:Root 'VERSION')), '(\d+\.\d+\.\d+)').Success) { $cfg.versionFiles += @{ path = 'VERSION'; pattern = '(\d+\.\d+\.\d+)' } }
    }
    return $cfg
}

# ------------------------------------------------------------ versions

function VersionOfFile($v) {
    $full = Join-Path $script:Root $v.path
    if (-not (Test-Path $full)) { Fail ('The version file ' + $v.path + ' (from .gitship.json) does not exist.') }
    $m = [regex]::Match((ReadText $full), [string]$v.pattern)
    if (-not $m.Success) { Fail ('No version found in ' + $v.path + ' with the pattern from .gitship.json.') }
    return $m.Groups[1].Value
}

function ParseVersion($text) {
    $m = [regex]::Match($text, '^(\d+)\.(\d+)\.(\d+)$')
    if (-not $m.Success) { return $null }
    return @([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value)
}

function VersionText($v) { return ('{0}.{1}.{2}' -f $v[0], $v[1], $v[2]) }

function Newer($a, $b) {
    for ($i = 0; $i -lt 3; $i++) {
        if ($a[$i] -gt $b[$i]) { return $true }
        if ($a[$i] -lt $b[$i]) { return $false }
    }
    return $false
}

function LatestTagVersion($cfg) {
    $best = $null
    $tags = @(& git -C $script:Root tag --list ($cfg.tagPrefix + '*') 2>$null)
    foreach ($t in $tags) {
        $v = ParseVersion $t.Substring($cfg.tagPrefix.Length)
        if ($v -and (($null -eq $best) -or (Newer $v $best))) { $best = $v }
    }
    return $best
}

# The version the project has now: the version files (they must agree), or else the newest tag, or else 0.0.0.
function CurrentVersion($cfg) {
    $seen = @{}
    foreach ($v in $cfg.versionFiles) { $seen[$v.path] = VersionOfFile $v }
    if ($seen.Count -gt 0) {
        $distinct = @($seen.Values | Select-Object -Unique)
        if ($distinct.Count -gt 1) { Fail ("The version files disagree:`n  " + (($seen.GetEnumerator() | ForEach-Object { $_.Key + ' = ' + $_.Value }) -join "`n  ") + "`nMake them equal and commit, then run again.") }
        $p = ParseVersion $distinct[0]
        if (-not $p) { Fail ('"' + $distinct[0] + '" is not a version like 1.2.3.') }
        return @{ version = $p; fromFiles = $true }
    }
    $t = LatestTagVersion $cfg
    if ($t) { return @{ version = $t; fromFiles = $false } }
    return @{ version = @(0, 0, 0); fromFiles = $false }
}

function NextVersion($v, $kind) {
    switch ($kind) {
        'major' { return @(($v[0] + 1), 0, 0) }
        'minor' { return @($v[0], ($v[1] + 1), 0) }
        'patch' { return @($v[0], $v[1], ($v[2] + 1)) }
        default { return @($v[0], $v[1], $v[2]) }
    }
}

function SetVersionFiles($cfg, $newText) {
    foreach ($v in $cfg.versionFiles) {
        $full = Join-Path $script:Root $v.path
        $text = ReadText $full
        $m = [regex]::Match($text, [string]$v.pattern)
        $g = $m.Groups[1]
        WriteText $full ($text.Substring(0, $g.Index) + $newText + $text.Substring($g.Index + $g.Length))
    }
}

# ------------------------------------------------------------ changelog

# Returns 'kept' (the section already exists) or 'written'. Only changes the file when $write is true.
function UpdateChangelog($cfg, $newText, $lastTag, [bool]$write) {
    $path = Join-Path $script:Root 'CHANGELOG.md'
    $text = '# Changelog' + "`n`n"
    if (Test-Path $path) { $text = ReadText $path }
    if ($text -match ('(?m)^## ' + [regex]::Escape($newText) + '\s*$')) { return 'kept' }
    $nl = "`n"
    if ($text.Contains("`r`n")) { $nl = "`r`n" }
    $range = 'HEAD'
    if ($lastTag) { $range = $lastTag + '..HEAD' }
    $subjects = @(& git -C $script:Root log $range --no-merges '--pretty=format:%s' 2>$null | Where-Object { $_ -and $_ -notmatch '^chore: release' })
    if ($subjects.Count -eq 0) { $subjects = @('Maintenance release') }
    $entry = '## ' + $newText + $nl + (($subjects | ForEach-Object { '- ' + $_ }) -join $nl) + $nl + $nl
    $first = [regex]::Match($text, '(?m)^## ')
    if ($first.Success) { $text = $text.Insert($first.Index, $entry) } else { $text = $text.TrimEnd() + $nl + $nl + $entry }
    if ($write) { WriteText $path $text }
    return 'written'
}

# ------------------------------------------------------------ safety: secrets and downloads

$script:SecretFileRules = @(
    '(^|/)\.env($|\.(?!example$|sample$|template$))',
    '(^|/)\.clasprc\.json$',
    '(^|/)id_(rsa|dsa|ecdsa|ed25519)$',
    '\.(pem|p12|pfx|jks|keystore)$',
    '(^|/)credentials\.json$',
    '(^|/)service[-_]?account[^/]*\.json$',
    '(^|/)client_secret[^/]*\.json$',
    '\.tfstate(\.backup)?$',
    '(^|/)\.htpasswd$'
)

$script:SecretContentRules = @(
    @{ name = 'a private key'; rx = '-----BEGIN (?:[A-Z]+ )?PRIVATE KEY-----' },
    @{ name = 'an AWS access key id'; rx = '\bAKIA[0-9A-Z]{16}\b' },
    @{ name = 'a GitHub token'; rx = '\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{40,})' },
    @{ name = 'a Slack token'; rx = '\bxox[baprs]-[A-Za-z0-9-]{10,}' },
    @{ name = 'a Google API key'; rx = '\bAIza[0-9A-Za-z_\-]{35}' },
    @{ name = 'a Google access token'; rx = '\bya29\.[0-9A-Za-z_\-]{20,}' },
    @{ name = 'an OAuth refresh token'; rx = '"refresh_token"\s*:\s*"[^"]{20,}"' },
    @{ name = 'an API key (sk-...)'; rx = '\bsk-(?:ant-)?[A-Za-z0-9_\-]{32,}' },
    @{ name = 'a Stripe live key'; rx = '\b[sr]k_live_[A-Za-z0-9]{16,}' },
    @{ name = 'a password inside a web address'; rx = '://[^/\s:@]+:[^/\s:@]{4,}@' }
)

$script:BinaryExt = '\.(png|jpe?g|gif|webp|ico|pdf|zip|gz|tgz|7z|rar|exe|dll|so|dylib|bin|woff2?|ttf|otf|mp[34]|mov|avi|class|jar)$'
$script:DownloadExt = '\.(zip|exe|tar\.gz|tgz|dmg|msi|iso|7z|rar)$'

function CandidateFiles {
    if (InsideRepo) {
        $a = @(& git -C $script:Root -c core.quotepath=false ls-files)
        $b = @(& git -C $script:Root -c core.quotepath=false ls-files --others --exclude-standard)
        return @($a + $b | Where-Object { $_ } | Select-Object -Unique)
    }
    return @(ListFiles $script:Root 8 | ForEach-Object { Rel $_ })
}

function IsAllowed($cfg, $rel) {
    foreach ($a in @($cfg.allow)) { if ($a -and ($rel -like $a)) { return $true } }
    return $false
}

# Stops (Fail) when files look like secrets or like downloads. Never prints the secret itself.
function FilesToScan($only) {
    if ($only) { return @($only) }
    return (CandidateFiles)
}

function SecretGuard($cfg, $only) {
    $problems = @()
    foreach ($rel in (FilesToScan $only)) {
        if ($rel -eq '.gitship.json' -or (IsAllowed $cfg $rel)) { continue }
        $full = Join-Path $script:Root $rel
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        foreach ($rule in $script:SecretFileRules) {
            if ($rel -match $rule) { $problems += ($rel + '  - a file that normally holds secrets'); break }
        }
        if ($rel -match $script:BinaryExt) { continue }
        $size = (New-Object System.IO.FileInfo $full).Length
        if ($size -gt 1048576) { continue }
        $n = 0
        foreach ($line in ([System.IO.File]::ReadAllLines($full))) {
            $n++
            foreach ($rule in $script:SecretContentRules) {
                if ($line -match $rule.rx) { $problems += ($rel + ':' + $n + '  - looks like ' + $rule.name); break }
            }
            if ($n -gt 20000) { break }
        }
    }
    if ($problems.Count -gt 0) {
        $list = (($problems | Select-Object -First 20) -join "`n  ")
        Fail ("Possible secrets - nothing was committed or published:`n  " + $list + "`nMove them out of the project (use .gitignore, an environment variable, or Apps Script's Script Properties).`nIf a line is a harmless example, list that file under ""allow"" in .gitship.json.")
    }
}

function DownloadGuard($cfg, $only) {
    $bad = @()
    foreach ($rel in (FilesToScan $only)) {
        if (IsAllowed $cfg $rel) { continue }
        $full = Join-Path $script:Root $rel
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        if (($rel -match $script:DownloadExt) -or ((New-Object System.IO.FileInfo $full).Length -gt 10485760)) { $bad += $rel }
    }
    if ($bad.Count -gt 0) {
        Fail ("These look like downloads or very large files - they belong in GitHub Releases, not in the repository:`n  " + ($bad -join "`n  ") + "`nMove them out of the folder, add them to .gitignore, or list them under ""allow"" in .gitship.json.")
    }
}

# ------------------------------------------------------------ checks

function RunChecks($cfg) {
    SecretGuard $cfg
    LogStep 'safety scan: no secrets found' 0
    Good 'no secrets found in the files'
    foreach ($c in @($cfg.checks)) {
        if (-not $c) { continue }
        Step ('check: ' + $c)
        if ($c -eq 'go-fmt') {
            Push-Location $script:Root
            try { $bad = (& gofmt -l . | Out-String).Trim() } finally { Pop-Location }
            if ($bad) { LogStep 'check: go-fmt' 1; Fail ("These files need gofmt -w:`n" + $bad) }
            LogStep 'check: go-fmt' 0
            continue
        }
        $code = InShell $c
        LogStep ('check: ' + $c) $code
        if ($code -ne 0) { Fail ('The check failed (exit code ' + $code + '): ' + $c) }
    }
}

# ------------------------------------------------------------ init: the standard files

function TemplateText($file) {
    $p = Join-Path (Join-Path $script:Here 'templates') $file
    if (-not (Test-Path $p)) { Fail ('A template is missing: ' + $p + ' - reinstall gitship.') }
    return (ReadText $p)
}

function MakeFile($rel, $text, $made) {
    $full = Join-Path $script:Root $rel
    if (Test-Path $full) { return }
    $dir = Split-Path -Parent $full
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    WriteText $full $text
    $made.Add($rel) | Out-Null
}

$script:SecretIgnore = @('.env', '.env.*', '!.env.example', '!.env.sample', '.clasprc.json', '*.pem', '*.key', '*.p12', '*.pfx', '*.jks', '*.keystore', 'id_rsa', 'id_ed25519', 'credentials.json', 'service-account*.json', 'client_secret*.json', '*.tfstate', '.htpasswd')

function IgnoreFor($type) {
    $lines = @('# never commit secrets (added by gitship)') + $script:SecretIgnore + @('', '# system files', '.DS_Store', 'Thumbs.db', '')
    foreach ($t in $script:Types) { if ($t.id -eq $type) { $lines += @(& $t.ignore) } }
    return (($lines -join "`n") + "`n")
}

function AttributesFor($type) {
    return ("* text=auto`n*.sh text eol=lf`n*.go text eol=lf`n*.cmd text eol=crlf`n*.bat text eol=crlf`n*.png binary`n*.jpg binary`n*.ico binary`n")
}

function DependabotFor($type) {
    $text = "version: 2`nupdates:`n  - package-ecosystem: github-actions`n    directory: /`n    schedule:`n      interval: weekly`n"
    foreach ($t in $script:Types) {
        if ($t.id -eq $type -and $t.dependabot) { $text += ("  - package-ecosystem: " + $t.dependabot + "`n    directory: /`n    schedule:`n      interval: weekly`n") }
    }
    return $text
}

function CiTemplateFor($type) {
    foreach ($t in $script:Types) { if ($t.id -eq $type) { return $t.ci } }
    return 'ci-generic.yml'
}

# 1.0.0 to 1.3.0 wrote "/" and the folder name on two lines, which hid every file or folder with that name
# (such as cmd/<name>). Only that exact pair, straight after "*.test", is joined back into one line.
function RepairIgnore {
    $p = Join-Path $script:Root '.gitignore'
    if (-not (Test-Path -LiteralPath $p)) { return }
    $old = ReadText $p
    $new = [regex]::Replace($old, '(?m)^(\*\.test\r?\n/)\r?\n(?=[^#!\r\n])', '$1')
    if ($new -ceq $old) { return }
    WriteText $p $new
    Warn 'Fixed .gitignore: an older gitship hid every file or folder named like your project. Your next save includes them.'
}

function DoInit([bool]$quiet) {
    $cfg = LoadConfig
    $fresh = $false
    if ($cfg) {
        Step 'Using the existing .gitship.json'
    } else {
        Step 'Looking at your project'
        $cfg = DetectProject
        $fresh = $true
        Write-Host ('    It looks like a ' + (TypeName $cfg.type) + ' project.')
        if ($cfg.versionFiles.Count -gt 0) { foreach ($v in $cfg.versionFiles) { Write-Host ('    The version number is written in: ' + $v.path) } }
        else { Write-Host '    No version number found in the files - versions will be tracked with labels (tags) only.' }
        if ($cfg.checks.Count -gt 0) { Write-Host ('    Before publishing I will run: ' + ($cfg.checks -join ', ')) } else { Write-Host '    No test commands found (GitHub will still check the basics).' }
    }

    $wf = Join-Path $script:Root '.github/workflows'
    $haveWorkflows = (Test-Path $wf) -and (@(Get-ChildItem $wf -Filter *.yml -ErrorAction SilentlyContinue).Count -gt 0)
    $haveRelease = (Test-Path $wf) -and (@(Get-ChildItem $wf -Filter 'release*.yml' -ErrorAction SilentlyContinue).Count -gt 0)
    if ($fresh -and -not $haveWorkflows) { $cfg.requiredChecks = @('Checks') }

    if ($fresh) {
        Write-Host ''
        Write-Host '    I will add the standard files your project is missing: a .gitignore that keeps passwords out,'
        Write-Host '    automatic checks, a security note, a changelog and my settings file (.gitship.json).'
        Write-Host '    Nothing you already have is changed.'
        if (-not (Ask 'Go ahead?')) { Fail 'Stopped. Nothing was written.' }
        WriteConfig $cfg
    }

    $made = New-Object System.Collections.ArrayList
    if ($fresh) { $made.Add('.gitship.json') | Out-Null }
    $glob = $cfg.tagPrefix + '*'
    $branch = $cfg.branch

    RepairIgnore
    if (Test-Path (Join-Path $script:Root '.gitignore')) {
        $existing = (ReadText (Join-Path $script:Root '.gitignore')) -split "`r?`n"
        $missing = @($script:SecretIgnore | Where-Object { $existing -notcontains $_ })
        if ($missing.Count -gt 0) {
            $add = "`n# never commit secrets (added by gitship)`n" + ($missing -join "`n") + "`n"
            WriteText (Join-Path $script:Root '.gitignore') ((ReadText (Join-Path $script:Root '.gitignore')).TrimEnd() + "`n" + $add)
            $made.Add('.gitignore (secret patterns added)') | Out-Null
        }
    } else { MakeFile '.gitignore' (IgnoreFor $cfg.type) $made }
    MakeFile '.gitattributes' (AttributesFor $cfg.type) $made
    if (@(Get-ChildItem -LiteralPath $script:Root -Filter 'README*' -File -ErrorAction SilentlyContinue).Count -eq 0) {
        MakeFile 'README.md' ('# ' + (Split-Path -Leaf $script:Root) + "`n`nDescribe your project here.`n") $made
    }
    if (-not $haveWorkflows) { MakeFile '.github/workflows/ci.yml' ((TemplateText (CiTemplateFor $cfg.type)).Replace('__BRANCH__', $branch)) $made }
    if (-not $haveRelease) {
        MakeFile '.github/workflows/release.yml' ((TemplateText 'release.yml').Replace('__TAG_GLOB__', $glob)) $made
        MakeFile '.github/gitship-release.py' (TemplateText 'gitship-release.py') $made
    }
    MakeFile '.github/dependabot.yml' (DependabotFor $cfg.type) $made
    MakeFile '.github/PULL_REQUEST_TEMPLATE.md' (TemplateText 'PULL_REQUEST_TEMPLATE.md') $made
    MakeFile 'SECURITY.md' (TemplateText 'SECURITY.md') $made
    if ($cfg.changelog) { MakeFile 'CHANGELOG.md' ("# Changelog`n`n") $made }

    if ($made.Count -eq 0) { Write-Host '    nothing to add - the project already has everything' }
    else { foreach ($m in $made) { Good ('created ' + $m) } }
    if ($haveWorkflows) { Warn 'Your own workflows were kept. Branch rules wait for the job names listed under "requiredChecks" in .gitship.json - add yours there (or leave it empty).' }
    if (-not $quiet) {
        Write-Host ''
        Write-Host 'Next:  gitship setup      (creates the GitHub repository)' -ForegroundColor Green
    }
}

# ------------------------------------------------------------ setup

function RepoSettings($slug, $cfg) {
    Step 'Turning on GitHub protections (security alerts, secret scanning)'
    TryGh 'merge settings and topics' repo edit $slug --delete-branch-on-merge --enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false --enable-wiki=false
    TryGh 'Dependabot alerts' api -X PUT ("repos/$slug/vulnerability-alerts")
    TryGh 'Dependabot security updates' api -X PUT ("repos/$slug/automated-security-fixes")
    TryGh 'private vulnerability reporting' api -X PUT ("repos/$slug/private-vulnerability-reporting")

    $scan = @{ security_and_analysis = @{ secret_scanning = @{ status = 'enabled' }; secret_scanning_push_protection = @{ status = 'enabled' } } }
    ($scan | ConvertTo-Json -Depth 6 -Compress) | & gh api -X PATCH "repos/$slug" --input - | Out-Null
    LogStep 'gh api PATCH (secret scanning settings)' $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { Warn 'Could not set: secret scanning (your account or plan may not allow it - the rest goes on)' }

    Step ('Safety rules for the main copy (' + $cfg.branch + ')')
    $checks = $null
    if (@($cfg.requiredChecks).Count -gt 0) { $checks = @{ strict = $false; contexts = @($cfg.requiredChecks) } }
    $rules = @{
        required_status_checks           = $checks
        enforce_admins                   = $false
        required_pull_request_reviews    = @{ required_approving_review_count = 0; dismiss_stale_reviews = $true }
        restrictions                     = $null
        required_linear_history          = $true
        allow_force_pushes               = $false
        allow_deletions                  = $false
        required_conversation_resolution = $true
    }
    ($rules | ConvertTo-Json -Depth 6 -Compress) | & gh api -X PUT ("repos/$slug/branches/" + $cfg.branch + '/protection') --input - | Out-Null
    LogStep 'gh api PUT (rules for the main copy)' $LASTEXITCODE
    if ($LASTEXITCODE -ne 0) { Warn 'Could not set the branch rules (a private repository on a free plan cannot have them - make it public or upgrade).' }
    else { Write-Host '    changes to the main copy now go through a review request and must pass the checks; history cannot be force-overwritten.'
        Write-Host '    You, as the owner, can still push directly in an emergency.' }
}

function DoSetup {
    NeedTools $true
    Step 'Signing in to GitHub'
    & gh auth status *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host '    A browser window opens - sign in there. Nothing secret is typed here.'
        & gh auth login --web --git-protocol https
        LogStep 'gh auth login' $LASTEXITCODE
        if ($LASTEXITCODE -ne 0) { Fail 'Sign-in did not finish.' }
    }

    DoInit $true   # creates only what is missing; keeps the secret patterns in .gitignore up to date
    $cfg = NeedConfig

    if (-not (InsideRepo)) {
        Step 'Creating the local repository'
        RunGit init -b $cfg.branch
    }

    $nameSet = (& git -C $script:Root config user.name)
    $mailSet = (& git -C $script:Root config user.email)
    if (-not $nameSet -or -not $mailSet) {
        Step 'Your name on commits'
        $login = (& gh api user --jq .login | Out-String).Trim()
        $id = (& gh api user --jq .id | Out-String).Trim()
        $real = (& gh api user --jq .name | Out-String).Trim()
        if (-not $real -or $real -eq 'null') { $real = $login }
        if (-not $nameSet) { RunGit config user.name $real }
        if (-not $mailSet) { RunGit config user.email ($id + '+' + $login + '@users.noreply.github.com') }
        Write-Host ('    commits will say: ' + $real + ' (the private GitHub address - your real e-mail stays hidden)')
    }

    if (-not (HasCommits)) {
        Step 'Safety scan before the first commit'
        SecretGuard $cfg
        DownloadGuard $cfg
        Good 'no secrets, downloads or huge files'
        RunGit add -A
        RunGit commit -q -m 'Initial commit'
        Write-Host '    committed: Initial commit'
    }
    if ((CurrentBranch) -ne $cfg.branch) { RunGit branch -M $cfg.branch }

    $repoName = $script:Name
    if (-not $repoName) { $repoName = (Split-Path -Leaf $script:Root) -replace '[^A-Za-z0-9._-]', '-' }
    if (-not (HasRemote)) {
        Step 'Putting the project on GitHub'
        $visibility = '--public'
        if ($Private) { $visibility = '--private' }
        if (-not $Yes) {
            if (-not $script:Name) { $repoName = Prompt 'Name for the project on GitHub' $repoName }
            if (-not $Private) {
                $pick = Choose 'Who should be able to see this project on GitHub?' @('Everyone (public) - anyone can read the code', 'Only me (private) - nobody else can see it') 1
                if ($pick -eq 0) { Fail 'Stopped. Nothing was created.' }
                if ($pick -eq 2) { $visibility = '--private' }
            }
        }
        $word = 'public (everyone can see it)'
        if ($visibility -eq '--private') { $word = 'private (only you can see it)' }
        if (-not (Ask ('Create "' + $repoName + '" on GitHub as ' + $word + ' and send the files there now?'))) { Fail 'Stopped. Nothing was created.' }
        $extra = @()
        if ($cfg.description) { $extra = @('--description', [string]$cfg.description) }
        & gh repo create $repoName $visibility @extra --source $script:Root --remote origin --push
        LogStep ('gh repo create ' + $repoName + ' ' + $visibility) $LASTEXITCODE
        if ($LASTEXITCODE -ne 0) { Fail 'GitHub could not create the repository (is the name already used?). Try:  gitship setup -Name another-name' }
    } else {
        Step 'The repository already exists - pushing'
        RunGit push -u origin $cfg.branch
    }

    $slug = (GhHere repo view --json nameWithOwner --jq .nameWithOwner | Out-String).Trim()
    RepoSettings $slug $cfg

    Write-Host ''
    Write-Host 'Done. Next:' -ForegroundColor Green
    Write-Host ('  1. GitHub is already checking your project - watch it at https://github.com/' + $slug + '/actions')
    Write-Host '  2. From now on:   gitship save   saves your work and sends it to GitHub.   Just type  gitship  for the menu.'
    Write-Host '  3. When a version is ready:   gitship release minor   (or current / patch / major)'
}

# ------------------------------------------------------------ release

function AskReleaseKind($cfg) {
    $cur = $null
    try { $cur = CurrentVersion $cfg } catch { $cur = $null }
    $labels = @('A small fix (bug fixes only)', 'A new feature', 'A big change (things now work differently)')
    if ($cur) {
        $t = VersionText $cur.version
        $labels = @(('A small fix (bug fixes only):  ' + $t + ' -> ' + (VersionText (NextVersion $cur.version 'patch'))),
                    ('A new feature:  ' + $t + ' -> ' + (VersionText (NextVersion $cur.version 'minor'))),
                    ('A big change (things now work differently):  ' + $t + ' -> ' + (VersionText (NextVersion $cur.version 'major'))))
    }
    $kinds = @('patch', 'minor', 'major')
    if ($cur -and $cur.fromFiles) {
        $labels += 'Publish the version that is already in the project (the first release)'
        $kinds += 'current'
    }
    $pick = Choose 'What kind of release is this?' $labels 0
    if ($pick -eq 0) { return '' }
    return $kinds[$pick - 1]
}

function DoRelease {
    $cfg = NeedConfig
    $releaseKind = $script:Kind
    if (-not $releaseKind) { $releaseKind = AskReleaseKind $cfg }
    if (@('current', 'patch', 'minor', 'major') -notcontains $releaseKind) { Fail 'Say which kind:  gitship release current | patch | minor | major' }
    NeedTools $false
    if (-not (InsideRepo) -or -not (HasCommits)) { Fail 'This folder is not a repository with commits yet. Run:  gitship setup' }
    if (-not (HasRemote)) { Fail 'There is no GitHub remote yet. Run:  gitship setup' }

    $branch = CurrentBranch
    if ($branch -ne $cfg.branch) { Fail ("You are on '" + $branch + "'. Releases are made from " + $cfg.branch + ' (merge your work first).') }
    $dirty = GitOut status --porcelain
    if ($dirty) { Fail ("There are changes that are not committed:`n" + $dirty) }

    Step 'Making sure everything is in order'
    RunGit fetch origin $cfg.branch --tags --quiet
    $behind = [int](GitOut rev-list --count ('HEAD..origin/' + $cfg.branch))
    if ($behind -gt 0) { Fail ('GitHub has ' + $behind + ' newer commit(s) on ' + $cfg.branch + '. Run  git pull  first.') }

    $cur = CurrentVersion $cfg
    if ($releaseKind -eq 'current' -and -not $cur.fromFiles) { Fail 'This project keeps no version number in a file, so there is no "current" version. Start with:  gitship release minor  (0.1.0)  or  major  (1.0.0)' }
    $new = NextVersion $cur.version $releaseKind
    $newText = VersionText $new
    $tag = $cfg.tagPrefix + $newText
    if (& git -C $script:Root tag -l $tag) { Fail ('The tag ' + $tag + ' already exists. Use patch, minor or major to move on.') }
    $latest = LatestTagVersion $cfg
    if ($latest -and -not (Newer $new $latest)) { Fail ('Version ' + $newText + ' is not newer than the latest tag ' + $cfg.tagPrefix + (VersionText $latest) + '. Fix the version files or choose a bigger step.') }
    $lastTag = ''
    if ($latest) { $lastTag = $cfg.tagPrefix + (VersionText $latest) }

    Write-Host ('    version now  : ' + (VersionText $cur.version))
    Write-Host ('    this release : ' + $newText + '  (tag ' + $tag + ')')
    if ($lastTag) { Write-Host ('    since ' + $lastTag + ' : ' + (GitOut rev-list --count ($lastTag + '..HEAD')) + ' commit(s)') }

    if ($releaseKind -eq 'current' -and $cfg.changelog) {
        $cl = Join-Path $script:Root 'CHANGELOG.md'
        if (-not (Test-Path $cl) -or -not ((ReadText $cl) -match ('(?m)^## ' + [regex]::Escape($newText) + '\s*$'))) { Fail ('CHANGELOG.md has no "## ' + $newText + '" section. Write what this version contains, commit it, and run again.') }
    }

    $changelogHow = ''
    if ($releaseKind -ne 'current' -and $cfg.changelog) { $changelogHow = UpdateChangelog $cfg $newText $lastTag $false }
    $plan = @()
    if ($releaseKind -ne 'current') {
        foreach ($v in $cfg.versionFiles) { $plan += ('write version ' + $newText + ' into ' + $v.path) }
        if ($cfg.changelog) {
            if ($changelogHow -eq 'kept') { $plan += ('CHANGELOG.md already has a section for ' + $newText + ' - it is kept as you wrote it') }
            else { $plan += ('add a section for ' + $newText + ' to CHANGELOG.md, built from your saves since the last version') }
        }
        if ($cfg.versionFiles.Count -gt 0 -or $cfg.changelog) { $plan += ('save that as "chore: release ' + $tag + '"') }
    }
    $plan += ('label this point of your project ' + $tag + ' and send it to GitHub')
    $plan += 'GitHub then runs its checks, builds your downloads and publishes the release'

    Write-Host ''
    if ($DryRun) { Write-Host 'Practice run - this is what WOULD happen (nothing is changed):' -ForegroundColor Green }
    else { Write-Host 'This is what will happen:' -ForegroundColor Green }
    $n = 0
    foreach ($line in $plan) { $n++; Write-Host ('  ' + $n + '. ' + $line) }
    if ($DryRun) { Write-Host ''; Write-Host 'Run the same command without -DryRun to do it for real.'; return }

    Step 'Safety scan and checks'
    DownloadGuard $cfg
    RunChecks $cfg

    if (-not (Ask ('Publish ' + $tag + ' now? This cannot be taken back quietly.'))) { Fail 'Stopped. Nothing was changed.' }

    if ($releaseKind -ne 'current') {
        Step 'Updating the version number and the changelog'
        SetVersionFiles $cfg $newText
        $paths = @($cfg.versionFiles | ForEach-Object { $_.path })
        if ($cfg.changelog) {
            Write-Host ('    CHANGELOG.md: ' + (UpdateChangelog $cfg $newText $lastTag $true))
            $paths += 'CHANGELOG.md'
        }
        if ($paths.Count -gt 0) {
            RunGit add @paths
            & git -C $script:Root diff --cached --quiet
            if ($LASTEXITCODE -ne 0) { RunGit commit -q -m ('chore: release ' + $tag) }
        }
    }

    Step ('Publishing ' + $tag)
    RunGit tag -a $tag -m ($tag)
    RunGit push -q --atomic origin $cfg.branch $tag

    if ($cfg.afterRelease) {
        Step 'Running your afterRelease command'
        $line = ([string]$cfg.afterRelease).Replace('{version}', $newText).Replace('{tag}', $tag)
        $code = InShell $line
        if ($code -ne 0) { Warn ('The release is published, but the afterRelease command failed (exit code ' + $code + '): ' + $line) }
    }

    Write-Host ''
    Write-Host ($tag + ' is on GitHub. GitHub now builds and publishes the release by itself (a few minutes).') -ForegroundColor Green
    if (Have 'gh') {
        $url = (GhHere repo view --json url --jq .url | Out-String).Trim()
        if ($url) { Write-Host ('  Watch it: ' + $url + '/actions') }
    }
}


# ------------------------------------------------------------ which project? (the menu asks)

function DataDir {
    if ($script:IsWin) { $base = $env:LOCALAPPDATA } else { $base = Join-Path $HOME '.config' }
    $d = Join-Path $base 'gitship'
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

# The projects used before (newest first); folders that no longer exist are skipped.
function LoadRecent {
    $file = Join-Path (DataDir) 'projects.json'
    if (-not (Test-Path $file)) { return @() }
    try { $list = @((ReadText $file) | ConvertFrom-Json) } catch { return @() }
    return @($list | Where-Object { $_ -and (Test-Path -LiteralPath ([string]$_) -PathType Container) } | ForEach-Object { [string]$_ })
}

function RememberProject($dir) {
    try {
        $full = [System.IO.Path]::GetFullPath($dir)
        $list = @($full) + @(LoadRecent | Where-Object { $_ -ne $full })
        $list = @($list | Select-Object -First 8)
        $json = '[' + (($list | ForEach-Object { J $_ }) -join ', ') + ']'
        WriteText (Join-Path (DataDir) 'projects.json') ($json + "`n")
    } catch { }
}

function LooksLikeProject($dir) {
    return ((Test-Path (Join-Path $dir '.git')) -or (Test-Path (Join-Path $dir '.gitship.json')))
}

function CleanPath($text) {
    $t = ([string]$text).Trim().Trim('"').Trim("'").Trim()
    if ($t -eq '~') { return $HOME }
    if ($t.StartsWith('~/') -or $t.StartsWith('~\')) { $t = Join-Path $HOME $t.Substring(2) }
    return [Environment]::ExpandEnvironmentVariables($t)
}

# If the folder is inside a bigger git project, offer that project's top folder instead.
function ProjectTop($dir) {
    if (-not (Have 'git')) { return $dir }
    $prefix = & git -C $dir rev-parse --show-prefix 2>$null
    if ($LASTEXITCODE -ne 0) { return $dir }
    if (-not (($prefix | Out-String).Trim())) { return $dir }
    $top = (& git -C $dir rev-parse --show-toplevel | Out-String).Trim()
    if ($top -and (Ask ('That folder is inside the project at ' + $top + '. Use that project folder instead?'))) { return [System.IO.Path]::GetFullPath($top) }
    return $dir
}

# Turns what the person typed into a project folder ('' when it cannot be used). $create: make a missing folder without asking.
function UsePath($text, [bool]$create) {
    $t = CleanPath $text
    if (-not $t) { return '' }
    try { $full = [System.IO.Path]::GetFullPath($t) } catch { Write-Host '  That does not look like a folder path.' -ForegroundColor Yellow; return '' }
    if (Test-Path -LiteralPath $full -PathType Leaf) { Write-Host '  That is a file. I need the folder of your project.' -ForegroundColor Yellow; return '' }
    if (-not (Test-Path -LiteralPath $full)) {
        if (-not $create -and -not (Ask ('  The folder "' + $full + '" does not exist. Create it as a new, empty project?'))) { return '' }
        New-Item -ItemType Directory -Path $full -Force | Out-Null
        Write-Host '  Created. This is a brand-new project - choose 1 in the menu to put it on GitHub.' -ForegroundColor Green
        return $full
    }
    return (ProjectTop $full)
}

function BrowseFolder {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = 'Choose your project folder'
        if ($d.ShowDialog() -eq 'OK') { return $d.SelectedPath }
    } catch { Write-Host '  Could not open the folder window - paste the path instead.' -ForegroundColor Yellow }
    return ''
}

# Asks which project to work on. Returns the folder, or '' to quit.
function ChooseProject {
    while ($true) {
        $options = @()
        $recent = @(LoadRecent)
        $here = ''
        try { $here = [System.IO.Path]::GetFullPath('.').TrimEnd('\', '/') } catch { $here = '' }
        if ($here -and (LooksLikeProject $here) -and ($recent -notcontains $here) -and ($here -ine ([System.IO.Path]::GetFullPath($script:Here)).TrimEnd('\', '/'))) {
            $options += @{ kind = 'project'; path = $here; note = '(this folder)' }
        }
        foreach ($r in $recent) { $options += @{ kind = 'project'; path = $r; note = '' } }
        $projects = $options.Count
        $options += @{ kind = 'type'; label = 'Another folder - I will type or paste its path' }
        $options += @{ kind = 'new'; label = 'Start a brand-new project in a new folder' }
        if ($script:IsWin) { $options += @{ kind = 'browse'; label = 'Browse for the folder in a window' } }

        Write-Host ''
        Write-Host 'Which project do you want to work on?' -ForegroundColor Cyan
        for ($i = 0; $i -lt $options.Count; $i++) {
            $o = $options[$i]
            if ($o.kind -eq 'project') {
                $line = ('  ' + ($i + 1) + '  ' + (Split-Path -Leaf $o.path) + '   ' + $o.path)
                if ($o.note) { $line += '   ' + $o.note }
                Write-Host $line
            } else { Write-Host ('  ' + ($i + 1) + '  ' + $o.label) }
        }
        Write-Host '  0  Quit'
        $default = ''
        if ($projects -gt 0) { $default = '1' }
        $prompt = 'Type a number, or paste the folder path'
        if ($default) { $prompt += ' [1]' }
        $answer = ReadLine $prompt
        if ($script:Eof) { return '' }
        if (-not $answer) { $answer = $default }
        if (-not $answer) { continue }
        if ($answer -eq '0' -or $answer -ieq 'q') { return '' }

        $n = 0
        if ([int]::TryParse($answer, [ref]$n)) {
            if ($n -lt 1 -or $n -gt $options.Count) { Write-Host '  That number is not on the list.' -ForegroundColor Yellow; continue }
            $o = $options[$n - 1]
            switch ($o.kind) {
                'project' { return (ProjectTop $o.path) }
                'type' {
                    $r = UsePath (ReadLine 'Paste the folder path (File Explorer: right-click the folder, Copy as path)') $false
                    if ($script:Eof) { return '' }
                    if ($r) { return $r }
                }
                'new' {
                    $r = UsePath (ReadLine 'Paste the path of the NEW folder to create (for example C:\Projects\my-new-tool)') $true
                    if ($script:Eof) { return '' }
                    if ($r) { return $r }
                }
                'browse' {
                    $r = UsePath (BrowseFolder) $false
                    if ($r) { return $r }
                }
            }
            continue
        }
        $r = UsePath $answer $false
        if ($script:Eof) { return '' }
        if ($r) { return $r }
    }
}

# ------------------------------------------------------------ everyday work: look, save, sync, start, finish, undo

# Every changed file as @{ word = 'new'|'changed'|'deleted'; path = '...' } (always wrap the call in @( ) ).
function ChangedFiles {
    $out = @()
    $lines = @(& git -C $script:Root -c core.quotepath=false status --porcelain -uall)
    foreach ($l in $lines) {
        if (-not $l -or $l.Length -lt 4) { continue }
        $code = $l.Substring(0, 2)
        $path = $l.Substring(3).Trim('"')
        if ($path -match ' -> ') { $path = ($path -split ' -> ')[-1].Trim('"') }
        $word = 'changed'
        if ($code -eq '??' -or $code.Contains('A')) { $word = 'new' } elseif ($code.Contains('D')) { $word = 'deleted' }
        $out += @{ word = $word; path = $path }
    }
    return $out
}

function ProjectState {
    $st = @{ repo = $false; config = $false; remote = ''; branch = ''; changed = 0; unsent = 0; offGitHub = $false; lastTag = ''; main = 'main'; type = '' }
    $cfg = LoadConfig
    if ($cfg) { $st.config = $true; $st.main = $cfg.branch; $st.type = $cfg.type }
    if (-not (Have 'git')) { return $st }
    if (-not (InsideRepo)) { return $st }
    $st.repo = $true
    if (-not (HasCommits)) { return $st }
    $st.branch = CurrentBranch
    $st.changed = @(ChangedFiles).Count
    if (HasRemote) {
        $st.remote = ((& git -C $script:Root remote get-url origin 2>$null) | Out-String).Trim()
        & git -C $script:Root rev-parse --abbrev-ref '@{u}' *> $null
        if ($LASTEXITCODE -eq 0) { $st.unsent = [int](GitOut rev-list --count '@{u}..HEAD') } else { $st.offGitHub = $true }
    }
    $st.lastTag = ((& git -C $script:Root describe --tags --abbrev=0 2>$null) | Out-String).Trim()
    return $st
}

# The menu number that makes the most sense right now.
function Suggest($st) {
    if (-not $st.repo -or -not $st.remote) { return 1 }
    if ($st.changed -gt 0 -or $st.unsent -gt 0 -or $st.offGitHub) { return 2 }
    if ($st.branch -and $st.branch -ne $st.main) { return 4 }
    return 3
}

function ShowState($st) {
    $kind = ''
    if ($st.type) { $kind = '  (' + (TypeName $st.type) + ')' }
    Write-Host ('  Project      : ' + (Split-Path -Leaf $script:Root) + $kind)
    Write-Host ('  Folder       : ' + $script:Root)
    if (-not $st.repo) { Write-Host '  GitHub       : not set up yet'; return }
    if (-not $st.remote) { Write-Host '  GitHub       : not on GitHub yet' } else { Write-Host ('  GitHub       : ' + $st.remote) }
    if ($st.branch) {
        if ($st.branch -eq $st.main) { Write-Host ('  Working on   : ' + $st.branch + ' (the main copy of your project)') }
        else { Write-Host ('  Working on   : ' + $st.branch + ' (a separate copy for one change)') }
        if ($st.changed -gt 0) { Write-Host ('  Not saved    : ' + $st.changed + ' file(s) changed since your last save') } else { Write-Host '  Not saved    : nothing - everything is saved' }
        if ($st.remote) {
            if ($st.offGitHub) { Write-Host '  Sent         : this copy is not on GitHub yet' }
            elseif ($st.unsent -gt 0) { Write-Host ('  Sent         : ' + $st.unsent + ' save(s) are only on this computer so far') }
            else { Write-Host '  Sent         : everything is on GitHub' }
        }
        if ($st.lastTag) { Write-Host ('  Published    : ' + $st.lastTag) } else { Write-Host '  Published    : no version published yet' }
    }
}

function NeedProject {
    NeedTools $false
    if (-not (InsideRepo) -or -not (HasCommits)) { Fail 'This project is not set up yet. Run  gitship setup  first (menu choice 1).' }
}

function DoSave {
    NeedProject
    $cfg = NeedConfig
    RepairIgnore
    $files = @(ChangedFiles)
    $hadChanges = ($files.Count -gt 0)
    if ($hadChanges) {
        Step 'These files changed since your last save'
        foreach ($f in ($files | Select-Object -First 15)) { Write-Host ('    ' + $f.word + ' : ' + $f.path) }
        if ($files.Count -gt 15) { Write-Host ('    ... and ' + ($files.Count - 15) + ' more') }
        Step 'Safety check (passwords, keys, downloads)'
        $paths = @($files | ForEach-Object { $_.path } | Where-Object { $_ -notmatch '/$' })
        SecretGuard $cfg $paths
        DownloadGuard $cfg $paths
        Good 'nothing risky found'
        $msg = $script:Message
        if (-not $msg) { $msg = $script:Kind }
        if (-not $msg) {
            if ($Yes) { Fail 'Say what you changed:  gitship save "what you changed"' }
            $msg = Prompt 'What did you change? (one short line)' ''
            if (-not $msg) { Fail 'Nothing was saved: a save needs a short description.' }
        }
        if (($msg -notmatch '^(feat|fix|docs|chore|refactor|test|style|perf)(\([^)]+\))?!?:') -and -not $Yes) {
            $pick = Choose 'What kind of change is this?' @('A fix - something was broken', 'A new feature', 'Notes or documentation', 'Something else') 0
            $prefix = @('', 'fix: ', 'feat: ', 'docs: ', '')[$pick]
            $msg = $prefix + $msg
        }
        RunGit add -A
        RunGit commit -q -m $msg
        Good ('saved: ' + $msg)
    } else {
        Write-Host '    Nothing new to save - everything is already saved.'
    }

    if (-not (HasRemote)) {
        Warn 'Saved on this computer only. The project is not on GitHub yet (gitship setup).'
        return
    }
    $st = ProjectState
    if ($hadChanges -or $st.unsent -gt 0 -or $st.offGitHub) {
        Step 'Sending to GitHub'
        try { RunGit push -q -u origin (CurrentBranch) } catch { Fail 'Your work is saved on this computer, but sending it to GitHub did not work (GitHub may have newer changes). Try  gitship sync  and then  gitship save  again.' }
        Good 'sent to GitHub'
    }
    Write-Host ''
    if ((CurrentBranch) -ne $cfg.branch) { Write-Host 'When this change is ready, type:  gitship finish' -ForegroundColor Green }
    else { Write-Host 'Tip: for bigger changes, work on a separate copy first with  gitship start  - the main copy stays safe.' }
}

function DoSync {
    NeedProject
    if (-not (HasRemote)) { Fail 'The project is not on GitHub yet, so there is nothing to get. Run  gitship setup .' }
    if (@(ChangedFiles).Count -gt 0) { Fail 'You have changes that are not saved yet. Save them first (gitship save) or put them aside (gitship undo aside).' }
    Step 'Getting the latest from GitHub'
    RunGit fetch origin --quiet
    & git -C $script:Root rev-parse --abbrev-ref '@{u}' *> $null
    if ($LASTEXITCODE -ne 0) { Write-Host '    This copy is not on GitHub yet - nothing to get.'; return }
    try { RunGit pull --rebase --quiet } catch { Fail 'GitHub has changes that could not be combined with yours automatically. Run  git status  to see which files, or ask for help before saving anything else.' }
    Good 'you have the latest from GitHub'
}

function DoStart {
    NeedProject
    $cfg = NeedConfig
    $branch = CurrentBranch
    if ($branch -ne $cfg.branch) { Fail ("You are already working on a separate copy ('" + $branch + "'). Save it and finish it first:  gitship finish") }
    $what = $script:Kind
    if (-not $what) { $what = $script:Name }
    if (-not $what) { $what = Prompt 'Describe the change in a few words (for example: login page fix)' '' }
    $slug = (($what.ToLower() -replace '[^a-z0-9]+', '-').Trim('-'))
    if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).Trim('-') }
    if (-not $slug) { Fail 'A change needs a name, for example:  gitship start "login page fix"' }
    $new = 'change/' + $slug
    if (& git -C $script:Root branch --list $new) { Fail ('A separate copy called ' + $new + ' already exists. Pick another name.') }
    if (HasRemote) {
        Step 'Getting the latest main copy'
        & git -C $script:Root pull --ff-only --quiet 2>$null
        LogStep 'git pull --ff-only' $LASTEXITCODE
        if ($LASTEXITCODE -ne 0) { Warn 'Could not update from GitHub - starting from what is on this computer.' }
    }
    RunGit switch -c $new
    Write-Host ''
    Write-Host ('Started a separate copy called  ' + $new) -ForegroundColor Green
    Write-Host '  Make your changes, then:  gitship save     When it is ready:  gitship finish'
    Write-Host ('  The main copy (' + $cfg.branch + ') is untouched until you finish.')
}

function DoFinish {
    NeedTools $true
    NeedProject
    $cfg = NeedConfig
    $branch = CurrentBranch
    if ($branch -eq $cfg.branch) { Fail ('You are on the main copy (' + $cfg.branch + '), so there is nothing to finish. Start a change with  gitship start .') }
    if (-not (HasRemote)) { Fail 'The project is not on GitHub yet. Run  gitship setup  first.' }
    if (@(ChangedFiles).Count -gt 0) { Fail 'You have changes that are not saved yet. Save them first:  gitship save' }

    Step 'Sending your change to GitHub'
    RunGit fetch origin --quiet
    RunGit push -q -u origin $branch
    $subjects = @((GitOut log ('origin/' + $cfg.branch + '..HEAD') --reverse '--format=%s') -split "`n" | Where-Object { $_ })
    if ($subjects.Count -eq 0) { Fail 'There is nothing new on this copy compared with the main copy, so nothing to finish.' }
    $title = $script:Message
    if (-not $title) { $title = $script:Kind }
    if (-not $title) { $title = $subjects[0].Trim() }
    $body = (($subjects | ForEach-Object { '- ' + $_.Trim() }) -join "`n")

    Push-Location $script:Root
    try {
        & gh pr view *> $null
        if ($LASTEXITCODE -ne 0) {
            Step 'Asking GitHub to add it to the main copy (a "pull request")'
            & gh pr create --base $cfg.branch --title $title --body $body
            LogStep 'gh pr create' $LASTEXITCODE
            if ($LASTEXITCODE -ne 0) { Fail 'GitHub did not accept the request. Run  gitship doctor  to check your sign-in.' }
        } else { Write-Host '    A request for this change already exists on GitHub - using it.' }

        if (@($cfg.requiredChecks).Count -gt 0) {
            Step 'Waiting for GitHub to check your change (usually 1 to 3 minutes)'
            for ($i = 0; $i -lt 12; $i++) {
                $old = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try { $probe = (& gh pr checks 2>&1 | Out-String) } finally { $ErrorActionPreference = $old }
                if ($probe -notmatch 'no checks reported') { break }
                Start-Sleep -Seconds 5
            }
            & gh pr checks --watch --fail-fast
            LogStep 'gh pr checks --watch' $LASTEXITCODE
            if ($LASTEXITCODE -ne 0) { Fail 'GitHub found a problem with the change, so it was NOT added. Open the request on GitHub to see which check failed, fix it, then  gitship save  and  gitship finish  again.' }
        }

        Step 'Adding it to the main copy'
        & gh pr merge --squash --delete-branch
        LogStep 'gh pr merge --squash --delete-branch' $LASTEXITCODE
        if ($LASTEXITCODE -ne 0) { Fail 'GitHub did not add the change (it may still be checking). Wait a minute and run  gitship finish  again.' }
    } finally { Pop-Location }

    if ((CurrentBranch) -ne $cfg.branch) { RunGit switch $cfg.branch }
    & git -C $script:Root pull --ff-only --quiet 2>$null
    LogStep 'git pull --ff-only' $LASTEXITCODE
    if (& git -C $script:Root branch --list $branch) { & git -C $script:Root branch -D $branch *> $null; LogStep ('git branch -D ' + $branch) $LASTEXITCODE }
    Write-Host ''
    Write-Host ('Done. Your change is now part of the main copy (' + $cfg.branch + ') and this folder is back on it.') -ForegroundColor Green
    Write-Host '  Next change:  gitship start      Publish a version:  gitship release minor'
}

function DoUndo {
    NeedProject
    $what = $script:Kind
    if (-not $what) {
        $pick = Choose 'What do you want to undo?' @('Put my unsaved changes aside (nothing is deleted)', 'Bring back the changes I put aside', 'Undo my last save') 0
        $what = @('', 'aside', 'back', 'last')[$pick]
        if (-not $what) { Fail 'Nothing was undone.' }
    }
    switch ($what) {
        'aside' {
            if (@(ChangedFiles).Count -eq 0) { Write-Host '    There are no unsaved changes to put aside.'; return }
            RunGit stash push -u -m ('gitship ' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
            Write-Host 'Your unsaved changes are put aside safely - nothing was deleted.' -ForegroundColor Green
            Write-Host '  To bring them back:  gitship undo back'
        }
        'back' {
            $list = @(& git -C $script:Root stash list)
            if ($list.Count -eq 0) { Write-Host '    Nothing is put aside.'; return }
            Write-Host ('    Bringing back: ' + $list[0])
            try { RunGit stash pop } catch { Fail 'The changes could not be put back automatically (they clash with newer work). They are still safe in the stash: run  git stash list  to see them.' }
            Write-Host 'Your changes are back.' -ForegroundColor Green
        }
        'last' {
            if (@(ChangedFiles).Count -gt 0) { Fail 'You have unsaved changes. Save them or put them aside first (gitship undo aside).' }
            $subject = GitOut log -1 '--format=%s'
            if (& git -C $script:Root tag --points-at HEAD) { Fail ('The last save ("' + $subject + '") is a published version. Publish a new version instead of undoing it.') }
            & git -C $script:Root rev-parse --verify 'HEAD~1' *> $null
            if ($LASTEXITCODE -ne 0) { Fail 'That is the very first save of the project - it cannot be undone.' }
            $pushed = $false
            & git -C $script:Root rev-parse --abbrev-ref '@{u}' *> $null
            if ($LASTEXITCODE -eq 0) { $pushed = ([int](GitOut rev-list --count '@{u}..HEAD') -eq 0) }
            if ($pushed) {
                if (-not (Ask ('Undo your last save "' + $subject + '"? It is already on GitHub, so a new save that reverses it is added (nothing is lost).'))) { Fail 'Nothing was undone.' }
                RunGit revert --no-edit HEAD
                RunGit push -q
                Write-Host 'The last save is reversed on GitHub.' -ForegroundColor Green
            } else {
                if (-not (Ask ('Undo your last save "' + $subject + '"? Your files stay exactly as they are; the changes just become "not saved" again.'))) { Fail 'Nothing was undone.' }
                RunGit reset --soft 'HEAD~1'
                Write-Host 'The last save is undone. Your files are unchanged.' -ForegroundColor Green
            }
        }
        default { Fail 'Say what to undo:  gitship undo aside | back | last' }
    }
}

function DoLearn {
    Write-Host ''
    Write-Host 'The words, in plain language' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '  git          the program that remembers every version of your files, so you can go back and see who changed what.'
    Write-Host '  GitHub       a website that keeps a copy of your project online (backup, history, sharing).'
    Write-Host '  repository   one project and its whole history. "repo" for short.'
    Write-Host '  save         (called a "commit") a snapshot of your files with a short note about what you changed.'
    Write-Host '  send         (called a "push") copy your saves from this computer to GitHub.'
    Write-Host '  get          (called a "pull") copy newer saves from GitHub to this computer.'
    Write-Host '  main copy    (called the "main branch") the official, working version of your project.'
    Write-Host '  separate copy (a "branch") a safe place to try a change without touching the main copy.'
    Write-Host '  review request (a "pull request") asking GitHub to add your separate copy to the main copy after checking it.'
    Write-Host '  checks       (called "CI") tests GitHub runs by itself on every change.'
    Write-Host '  version      a numbered release such as 1.2.3 - first number: big change, second: new feature, third: small fix.'
    Write-Host '  tag          the label that marks a published version in the history (v1.2.3).'
    Write-Host '  release      a published version on GitHub with notes and downloads.'
    Write-Host ''
    Write-Host 'A normal day:' -ForegroundColor Cyan
    Write-Host '  gitship start "short name"   begin a change on a separate copy'
    Write-Host '  gitship save "what I did"    save it and send it to GitHub (as often as you like)'
    Write-Host '  gitship finish               GitHub checks it, then it joins the main copy'
    Write-Host '  gitship release minor        publish a new version when you are ready'
    Write-Host ''
    Write-Host 'Working alone on something small? You can skip start/finish and just use  gitship save  on the main copy.'
}

# The menu. One table drives what is shown. A key always means the same thing; only what is visible changes.
# when: 'setup' = only before the project is on GitHub, 'github' = only after, 'always', 'more' = only under "More choices".
$script:MenuItems = @(
    @{ key = '1';  group = 'Get started';  when = 'setup';  text = 'Start a new GitHub repository for this project (first time)' },
    @{ key = '2';  group = 'Every day';    when = 'github'; text = 'Make an update - save my changes with a comment and send them to GitHub' },
    @{ key = '3';  group = 'Every day';    when = 'github'; text = 'Start a new change on a separate copy' },
    @{ key = '4';  group = 'Every day';    when = 'github'; text = 'Finish my change (add it to the main copy)' },
    @{ key = '6';  group = 'Every day';    when = 'github'; text = 'Get the latest from GitHub' },
    @{ key = '5';  group = 'Versions';     when = 'github'; text = 'Publish a new version' },
    @{ key = '7';  group = 'This project'; when = 'github'; text = 'See what is going on' },
    @{ key = '8';  group = 'This project'; when = 'github'; text = 'Undo something' },
    @{ key = '9';  group = 'This project'; when = 'github'; text = 'Check my project for problems' },
    @{ key = 'S';  group = 'This project'; when = 'github'; text = 'Settings - change how gitship treats this project' },
    @{ key = '10'; group = 'Help';         when = 'more';   text = 'Is my computer ready?' },
    @{ key = '11'; group = 'Help';         when = 'more';   text = 'Explain the words (commit, branch ...)' },
    @{ key = 'R';  group = 'Help';         when = 'more';   text = 'Copy a report to paste into an issue when something goes wrong' }
)
function MenuVisible($item, $onGitHub, $showAll) {
    if ($showAll) { return $true }
    switch ($item.when) {
        'always' { return $true }
        'setup'  { return (-not $onGitHub) }
        'github' { return $onGitHub }
        default  { return $false }
    }
}

function DoMenu {
    NeedTools $false
    if (-not $script:ExplicitPath) {
        $picked = ChooseProject
        if (-not $picked) { return }
        SetRoot $picked
    }
    RememberProject $script:Root
    $showAll = $false
    while ($true) {
        $st = ProjectState
        $onGitHub = ($st.repo -and [bool]$st.remote)
        $suggest = Suggest $st
        Write-Host ''
        Write-Host ('=== gitship ' + $script:Version + ' ===') -ForegroundColor Cyan
        ShowState $st
        Write-Host ''
        $lastGroup = ''
        foreach ($item in $script:MenuItems) {
            if (-not (MenuVisible $item $onGitHub $showAll)) { continue }
            if ($item.group -ne $lastGroup) { Write-Host ('  ' + $item.group) -ForegroundColor Cyan; $lastGroup = $item.group }
            $line = ('{0,4}  {1}' -f $item.key, $item.text)
            if ([string]$suggest -eq $item.key) { $line += '   <- suggested' }
            Write-Host $line
        }
        Write-Host ''
        if ($showAll) { Write-Host '   M  Fewer choices' } else { Write-Host '   M  More choices' }
        Write-Host '   P  Work on a different project'
        Write-Host '   0  Quit'
        Write-Host ('  Suggested right now: ' + $suggest) -ForegroundColor Green
        $choice = ReadLine 'What do you want to do? (type a number or letter)'
        if ($script:Eof -or $choice -eq '0' -or $choice -ieq 'q') { return }
        if (-not $choice) { continue }
        if ($choice -ieq 'p') {
            $picked = ChooseProject
            if ($picked) { SetRoot $picked; RememberProject $script:Root }
            if ($script:Eof) { return }
            continue
        }
        if ($choice -ieq 'm') { $showAll = -not $showAll; continue }
        $script:Kind = ''
        $script:Message = ''
        $script:Name = ''
        try {
            switch ($choice) {
                '1' { DoSetup }
                '2' { DoSave }
                '3' { DoStart }
                '4' { DoFinish }
                '5' {
                    if (Ask 'Do a practice run first - it shows what would happen and changes nothing?') { $script:DryRun = [switch]$true }
                    try { DoRelease } finally { $script:DryRun = [switch]$false }
                }
                '6' { DoSync }
                '7' { DoStatus }
                '8' { DoUndo }
                '9' { DoCheck }
                '10' { DoDoctor }
                '11' { DoLearn }
                'S' { DoSettings }
                'R' { DoReport }
                default { Write-Host '  That is not on the list - type a number from the menu.' -ForegroundColor Yellow }
            }
        } catch {
            Write-Host ''
            Write-Host ('Problem: ' + $_.Exception.Message) -ForegroundColor Red
        }
        Write-Host ''
        [void](ReadLine 'Press Enter to go back to the menu...')
        if ($script:Eof) { return }
    }
}

# ------------------------------------------------------------ status, check, doctor

function DoStatus {
    NeedTools $false
    $st = ProjectState
    Step 'Where things stand'
    ShowState $st
    if ($st.repo -and (HasCommits)) {
        Step 'Your latest saves'
        RunGit log -n 6 '--format=    %ar   %s'
        Step 'Published versions'
        $tags = @(& git -C $script:Root tag --sort=-creatordate | Select-Object -First 3)
        if ($tags.Count -eq 0) { Write-Host '    (no version published yet)' } else { $tags | ForEach-Object { Write-Host ('    ' + $_) } }
    }
    if ((Have 'gh') -and $st.remote) {
        Step 'GitHub: latest check runs'
        GhHere run list --limit 5
        Step 'GitHub: published releases'
        GhHere release list --limit 3
    }
}

function DoCheck {
    $cfg = NeedConfig
    Step 'Checks'
    RunChecks $cfg
    DownloadGuard $cfg
    Write-Host ''
    Write-Host 'All checks passed.' -ForegroundColor Green
}

# ------------------------------------------------------------ settings
# Changes the settings in .gitship.json in plain words. Every change says what it does and asks first.
# gitship writes the file in its own format, then reads it back; if it cannot, the old file is put back.
# A file with entries gitship does not know is never rewritten here (they would be lost): edit it by hand.
$script:ConfigKeys = @('type', 'branch', 'tagPrefix', 'changelog', 'description', 'versionFiles', 'checks', 'requiredChecks', 'build', 'afterRelease', 'allow')

function OneLine($text, $what) {
    $s = ([string]$text).Trim()
    if ($s -match '[\x00-\x1F\x7F]') { Fail ($what + ' cannot contain tabs or other control characters.') }
    if ($s.Length -gt 300) { Fail ($what + ' is too long (300 characters at most).') }
    return $s
}
function ListText($items, $none) {
    $items = @($items)
    if ($items.Count -eq 0) { return $none }
    $s = ($items -join ', ')
    if ($s.Length -gt 46) { $s = $s.Substring(0, 43) + '...' }
    return $s
}
function SameList($a, $b) { return ((@($a) -join "`n") -eq (@($b) -join "`n")) }
function ConfigUnknownKeys {
    $c = (ReadText (ConfigPath)) | ConvertFrom-Json
    return @($c.PSObject.Properties.Name | Where-Object { $script:ConfigKeys -notcontains $_ })
}
function SaveSettings($cfg, $what) {
    $backup = ReadText (ConfigPath)
    WriteConfig $cfg
    try { [void](LoadConfig) } catch {
        WriteText (ConfigPath) $backup
        Fail 'That change would have made .gitship.json unreadable, so nothing was changed.'
    }
    LogLine ('settings: ' + $what)
    Good ('Saved. (' + $what + ')')
}
# Shows a list and lets the person add or remove lines. Returns the new list.
function EditList($title, $items, $explain, $warn) {
    $items = @($items)
    while ($true) {
        Write-Host ''
        Write-Host $title -ForegroundColor Cyan
        if ($explain) { Write-Host ('  ' + $explain) }
        if ($items.Count -eq 0) { Write-Host '    (none)' }
        for ($i = 0; $i -lt $items.Count; $i++) { Write-Host ('  ' + ($i + 1) + '  ' + $items[$i]) }
        $a = ReadLine 'Type a number to remove that line, A to add one, or press Enter when done'
        if ($script:Eof -or -not $a) { return @($items) }
        $n = 0
        if ($a -ieq 'a') {
            $new = OneLine (ReadLine 'Type the new line') 'A line'
            if (-not $new) { continue }
            if ($warn) {
                Write-Host ('  ' + $warn) -ForegroundColor Yellow
                if (-not (Ask 'Add it anyway?')) { continue }
            }
            $items = @($items) + $new
        } elseif ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $items.Count) {
            $k = $n - 1
            $items = @(for ($j = 0; $j -lt $items.Count; $j++) { if ($j -ne $k) { $items[$j] } })
        } else { Write-Host '  Type a number from the list, A, or just press Enter.' -ForegroundColor Yellow }
    }
}

function DoSettings {
    if (-not (LoadConfig)) { Fail 'This project has no .gitship.json yet. Run  gitship setup  first (menu choice 1).' }
    $unknown = @(ConfigUnknownKeys)
    if ($unknown.Count -gt 0) {
        Fail ('.gitship.json has entries gitship does not know (' + ($unknown -join ', ') + '). Changing settings here would remove them, so edit the file by hand instead.')
    }
    while ($true) {
        $cfg = LoadConfig
        $arts = @(); $buildText = '(nothing)'
        if ($cfg.build) { $buildText = [string]$cfg.build.command; $arts = @($cfg.build.artifacts) }
        $after = '(nothing)'; if ($cfg.afterRelease) { $after = [string]$cfg.afterRelease }
        $log = 'yes'; if (-not $cfg.changelog) { $log = 'no' }
        $prefix = '(nothing)'; if ($cfg.tagPrefix) { $prefix = [string]$cfg.tagPrefix }
        $rows = @(
            @('1', 'Project type', (TypeName $cfg.type)),
            @('2', 'Main branch', [string]$cfg.branch),
            @('3', 'Version tags start with', $prefix),
            @('4', 'Keep a changelog', $log),
            @('5', 'Checks before save and publish', (ListText $cfg.checks '(none)')),
            @('6', 'GitHub checks the main copy waits for', (ListText $cfg.requiredChecks '(none)')),
            @('7', 'Build when publishing', $buildText),
            @('8', 'Files to attach to a release', (ListText $arts '(none)')),
            @('9', 'Run after publishing', $after),
            @('10', 'Files the safety scan may skip', (ListText $cfg.allow '(none)'))
        )
        Write-Host ''
        Write-Host ('=== Settings for ' + (Split-Path -Leaf $script:Root) + ' ===') -ForegroundColor Cyan
        foreach ($r in $rows) { Write-Host ('{0,4}  {1,-40}{2}' -f $r[0], $r[1], $r[2]) }
        Write-Host ('      {0,-40}{1}' -f 'Version number lives in', (ListText @($cfg.versionFiles | ForEach-Object { $_.path }) '(none found)'))
        Write-Host '      (to change where the version number lives, edit .gitship.json by hand - see the guide)' -ForegroundColor DarkGray
        Write-Host '   0  Back'
        $choice = ReadLine 'What do you want to change? (type a number)'
        if ($script:Eof -or -not $choice -or $choice -eq '0' -or $choice -ieq 'q') { return }
        try {
            switch ($choice) {
                '1' {
                    $ids = @(); $names = @()
                    foreach ($t in $script:Types) { $ids += $t.id; $names += $t.name }
                    $ids += 'generic'; $names += 'general (anything else)'
                    $cur = [array]::IndexOf($ids, [string]$cfg.type) + 1
                    if ($cur -lt 1) { $cur = $ids.Count }
                    $n = Choose 'Which kind of project is this?' $names $cur
                    if ($n -lt 1 -or $ids[$n - 1] -eq $cfg.type) { Write-Host '  Nothing changed.'; break }
                    Write-Host '  This changes how gitship names and treats the project (for example which CI file new projects get). Your files are not touched.'
                    if (Ask 'Change it?') { $cfg.type = $ids[$n - 1]; SaveSettings $cfg ('project type is now ' + $names[$n - 1]) }
                }
                '2' {
                    $v = OneLine (ReadLine ('Name of the main copy (now: ' + $cfg.branch + ') - press Enter to keep it')) 'The name'
                    if (-not $v -or $v -eq $cfg.branch) { Write-Host '  Nothing changed.'; break }
                    & git check-ref-format --branch $v *> $null
                    if ($LASTEXITCODE -ne 0) { Fail ('"' + $v + '" is not a name git accepts for a branch.') }
                    Write-Host '  gitship will treat this as the main copy. It does not rename anything on GitHub, so make sure it matches.'
                    if (Ask 'Change it?') { $cfg.branch = $v; SaveSettings $cfg ('main branch is now ' + $v) }
                }
                '3' {
                    $v = OneLine (ReadLine ('Version tags start with (now: ' + $prefix + ') - type the new start, or  none  for nothing, Enter keeps it')) 'The start'
                    if (-not $v) { Write-Host '  Nothing changed.'; break }
                    if ($v -ieq 'none') { $v = '' }
                    if ($v -notmatch '^[A-Za-z0-9._-]{0,20}$') { Fail 'Use only letters, numbers, dots, dashes and underscores (20 at most).' }
                    if ($v -ceq [string]$cfg.tagPrefix) { Write-Host '  Nothing changed.'; break }
                    Write-Host '  New versions will be tagged like this start + the number (for example v1.4.0). Tags already on GitHub are not renamed.'
                    if (Ask 'Change it?') { $cfg.tagPrefix = $v; SaveSettings $cfg 'version tag start changed' }
                }
                '4' {
                    if ($cfg.changelog) {
                        Write-Host '  gitship adds a section to CHANGELOG.md every time you publish a version.'
                        if (Ask 'Turn the changelog off?') { $cfg.changelog = $false; SaveSettings $cfg 'changelog is now off' }
                    } else {
                        Write-Host '  gitship will add a section to CHANGELOG.md every time you publish a version.'
                        if (Ask 'Turn the changelog on?') { $cfg.changelog = $true; SaveSettings $cfg 'changelog is now on' }
                    }
                }
                '5' {
                    $new = @(EditList 'Checks before every save and publish' $cfg.checks 'Commands that must succeed, for example  npm test. The name  go-fmt  is a built-in check.' '')
                    if (SameList $new $cfg.checks) { Write-Host '  Nothing changed.'; break }
                    if (Ask 'Save these changes?') { $cfg.checks = $new; SaveSettings $cfg 'checks changed' }
                }
                '6' {
                    $new = @(EditList 'GitHub checks the main copy waits for' $cfg.requiredChecks 'Names of the GitHub Actions jobs that must pass before a change joins the main copy. Leave empty if unsure.' '')
                    if (SameList $new $cfg.requiredChecks) { Write-Host '  Nothing changed.'; break }
                    if (Ask 'Save these changes?') { $cfg.requiredChecks = $new; SaveSettings $cfg 'required GitHub checks changed' }
                }
                '7' {
                    $v = OneLine (ReadLine ('Command that builds your release files (now: ' + $buildText + ') - type  none  to remove it, Enter keeps it')) 'The command'
                    if (-not $v) { Write-Host '  Nothing changed.'; break }
                    if ($v -ieq 'none') {
                        if (-not $cfg.build) { Write-Host '  Nothing changed.'; break }
                        Write-Host '  This also clears the list of files to attach to a release.'
                        if (Ask 'Remove the build?') { $cfg.build = $null; SaveSettings $cfg 'build removed' }
                    } else {
                        Write-Host '  gitship runs this command when you publish a version, then attaches the files listed under choice 8.'
                        if (Ask 'Save it?') { $cfg.build = [pscustomobject]@{ command = $v; artifacts = @($arts) }; SaveSettings $cfg 'build command changed' }
                    }
                }
                '8' {
                    if (-not $cfg.build) { Fail 'Set a build command first (choice 7).' }
                    $new = @(EditList 'Files to attach to a release' $arts 'Paths inside the project, for example  dist/tool.zip.' '')
                    if (SameList $new $arts) { Write-Host '  Nothing changed.'; break }
                    if (Ask 'Save these changes?') { $cfg.build = [pscustomobject]@{ command = [string]$cfg.build.command; artifacts = @($new) }; SaveSettings $cfg 'release files changed' }
                }
                '9' {
                    $v = OneLine (ReadLine ('Command to run after publishing (now: ' + $after + ') - type  none  to remove it, Enter keeps it')) 'The command'
                    if (-not $v) { Write-Host '  Nothing changed.'; break }
                    if ($v -ieq 'none') { $v = '' }
                    if ($v -ceq [string]$cfg.afterRelease) { Write-Host '  Nothing changed.'; break }
                    Write-Host '  gitship runs this once, after a version has been published.'
                    if (Ask 'Save it?') { $cfg.afterRelease = $v; SaveSettings $cfg 'after-publishing command changed' }
                }
                '10' {
                    $new = @(EditList 'Files the safety scan may skip' $cfg.allow 'File names or patterns such as  docs/example.env  or  *.sample.' 'Files listed here are NOT checked for passwords and keys.')
                    if (SameList $new $cfg.allow) { Write-Host '  Nothing changed.'; break }
                    if (Ask 'Save these changes?') { $cfg.allow = $new; SaveSettings $cfg 'safety scan skip list changed' }
                }
                default { Write-Host '  That is not on the list - type a number from the menu.' -ForegroundColor Yellow }
            }
        } catch {
            Write-Host ''
            Write-Host ('Problem: ' + $_.Exception.Message) -ForegroundColor Red
        }
    }
}

function ReportText {
    $r = @('=== gitship report ===')
    $r += ('gitship        ' + $script:Version)
    $r += ('PowerShell     ' + $PSVersionTable.PSVersion.ToString() + ' (' + $PSVersionTable.PSEdition + ')')
    if ($script:IsWin) { $sys = 'Windows ' + [System.Environment]::OSVersion.Version.ToString() } else { $sys = [System.Environment]::OSVersion.VersionString }
    $r += ('System         ' + $sys)
    if (Have 'git') { $r += ('git            ' + ((((& git --version) + '') -replace '^git version ', '').Trim())) } else { $r += 'git            missing' }
    if (Have 'gh') {
        $v = ((((& gh --version | Select-Object -First 1) + '') -replace '^gh version ', '').Trim())
        if (-not $v) { $v = 'found' }
        & gh auth status *> $null
        if ($LASTEXITCODE -eq 0) { $v += ', signed in' } else { $v += ', not signed in' }
        $r += ('gh             ' + $v)
    } else { $r += 'gh             missing' }
    $cfg = $null; $note = ''
    try { $cfg = LoadConfig } catch { $note = '  (' + $_.Exception.Message + ')' }
    if ($cfg) { $r += ('Project type   ' + (TypeName $cfg.type)) } else { $r += ('Project type   none found here' + $note) }
    $r += ('Folder         ' + $script:Root)
    if ((Have 'git') -and (InsideRepo)) {
        if (HasRemote) { $r += 'Repository     connected to GitHub' } else { $r += 'Repository     not on GitHub yet' }
    } else { $r += 'Repository     not a git repository' }
    $r += ''
    $r += 'Last steps (newest last)'
    $tail = @()
    $f = LogFile
    if (Test-Path -LiteralPath $f) { $tail = @([System.IO.File]::ReadAllLines($f) | Select-Object -Last 25) }
    if ($tail.Count -eq 0) { $r += '  (no steps recorded yet)' } else { foreach ($l in $tail) { $r += ('  ' + $l) } }
    return (Redact ($r -join "`n"))
}

# One block a person can paste into an issue. Their user name, tokens and keys are removed.
function DoReport {
    $text = ReportText
    Write-Host ''
    Write-Host $text
    Write-Host ''
    $copied = $false
    try {
        Set-Clipboard -Value $text -ErrorAction Stop
        $back = ([string](Get-Clipboard -Raw -ErrorAction Stop)) -replace "`r`n", "`n"
        if ($back.Trim() -eq $text.Trim()) { $copied = $true }
    } catch { }
    if ($copied) { Good 'Copied to the clipboard. Look it over, then paste it into your issue.' }
    else { Write-Host 'Select the text above, look it over, then paste it into your issue.' }
}

function DoDoctor {
    $problems = 0
    Step 'Is this computer ready?'
    Write-Host ('    PowerShell ' + $PSVersionTable.PSVersion.ToString() + '   gitship ' + $script:Version)
    if (Have 'git') { Good ((& git --version) + '') } else { Bad 'git is missing - install:  winget install Git.Git'; $problems++ }
    if (Have 'gh') {
        $ghv = ((& gh --version | Select-Object -First 1) + '').Trim()
        if (-not $ghv) { $ghv = 'GitHub CLI found' }
        Good $ghv
        & gh auth status *> $null
        if ($LASTEXITCODE -eq 0) { Good ('signed in to GitHub as ' + (& gh api user --jq .login | Out-String).Trim()) } else { Bad 'not signed in - run:  gh auth login --web'; $problems++ }
    } else { Bad 'GitHub CLI is missing - install:  winget install GitHub.cli'; $problems++ }
    if (Have 'git') {
        $n = (& git config --global user.name)
        if ($n) { Good ('name on commits: ' + $n) } else { Warn 'no global name on commits - gitship setup sets one for each project from your GitHub account' }
    }
    Step ('This folder: ' + $script:Root)
    $cfg = LoadConfig
    if ($cfg) { Good ('.gitship.json found (type: ' + $cfg.type + ')') } else { Warn 'no .gitship.json yet - run:  gitship init' }
    if ((Have 'git') -and (InsideRepo)) {
        Good 'it is a git repository'
        if (HasRemote) { Good ('connected to ' + (GitOut remote get-url origin)) } else { Warn 'not on GitHub yet - run:  gitship setup' }
    }
    Write-Host ''
    if ($problems -eq 0) { Write-Host 'Ready.' -ForegroundColor Green } else { Write-Host ($problems.ToString() + ' thing(s) to fix first (see above).') -ForegroundColor Yellow }
}

# ------------------------------------------------------------ install

function DoInstall {
    $dest = $To
    if (-not $dest) {
        if ($script:IsWin) { $dest = Join-Path $env:LOCALAPPDATA 'gitship' } else { $dest = Join-Path $HOME '.local/share/gitship' }
    }
    $dest = [System.IO.Path]::GetFullPath($dest)
    Step ('Installing gitship to ' + $dest)
    if ($dest -ne [System.IO.Path]::GetFullPath($script:Here)) {
        if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
        foreach ($f in @('gitship.ps1', 'gitship.cmd', 'Start gitship.cmd', 'Drop a project folder here.cmd', 'README.md', 'CHANGELOG.md')) {
            if (Test-Path (Join-Path $script:Here $f)) { Copy-Item -LiteralPath (Join-Path $script:Here $f) -Destination $dest -Force }
        }
        Copy-Item -LiteralPath (Join-Path $script:Here 'templates') -Destination $dest -Recurse -Force
    }
    $desktop = $env:GITSHIP_DESKTOP
    if (-not $desktop -and $script:IsWin) { $desktop = [Environment]::GetFolderPath('Desktop') }
    if ($desktop -and (Test-Path $desktop)) {
        $launcher = "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"" + (Join-Path $dest 'gitship.ps1') + "`" menu`r`necho.`r`npause`r`n"
        [System.IO.File]::WriteAllText((Join-Path $desktop 'gitship.cmd'), $launcher, (New-Object System.Text.ASCIIEncoding))
        Good 'put a gitship shortcut on your Desktop - double-click it any time'
    }
    if ($script:IsWin) {
        try { Get-ChildItem -LiteralPath $dest -Recurse -File | Unblock-File } catch { }
        $user = [Environment]::GetEnvironmentVariable('Path', 'User')
        $parts = @()
        if ($user) { $parts = $user -split ';' | Where-Object { $_ } }
        if (@($parts | Where-Object { $_.TrimEnd('\') -ieq $dest.TrimEnd('\') }).Count -eq 0) {
            [Environment]::SetEnvironmentVariable('Path', ((@($parts) + $dest) -join ';'), 'User')
            Good 'added to your PATH'
        } else { Good 'already on your PATH' }
        Write-Host ''
        Write-Host 'Next: double-click the gitship icon on your Desktop (or open a NEW terminal and type  gitship doctor ).' -ForegroundColor Green
    } else {
        Write-Host ''
        Write-Host ('Run it with:  pwsh ' + (Join-Path $dest 'gitship.ps1') + ' doctor') -ForegroundColor Green
        Write-Host ('Or add to your shell profile:  alias gitship=''pwsh ' + (Join-Path $dest 'gitship.ps1') + '''')
    }
}

function ShowHelp {
    Write-Host ('gitship ' + $script:Version + ' - an easy way to put any project on GitHub and keep it organised')
    Write-Host ''
    Write-Host '  gitship                 start here: it asks which project (a folder path or a recent one), then what you want to do'
    Write-Host ''
    Write-Host 'First time'
    Write-Host '  gitship install         put gitship on your PATH (once per computer)'
    Write-Host '  gitship doctor          is this computer ready? (git, GitHub CLI, sign-in)'
    Write-Host '  gitship setup           put this project on GitHub (once per project)'
    Write-Host ''
    Write-Host 'Every day'
    Write-Host '  gitship save "what I did"     save your changes and send them to GitHub'
    Write-Host '  gitship start "short name"    begin a change on a separate copy (the safe way)'
    Write-Host '  gitship finish                GitHub checks it, then it joins the main copy'
    Write-Host '  gitship sync                  get the latest from GitHub'
    Write-Host '  gitship undo [aside|back|last]   put changes aside / bring them back / undo the last save'
    Write-Host ''
    Write-Host 'When a version is ready'
    Write-Host '  gitship release patch|minor|major|current     (add -DryRun to practice)'
    Write-Host ''
    Write-Host 'Looking around'
    Write-Host '  gitship status          where things stand      gitship check     look for problems'
    Write-Host '  gitship init            write .gitship.json and the standard files (setup does this too)'
    Write-Host '  gitship settings        change how gitship treats this project, in plain words'
    Write-Host '  gitship report          a block to paste into an issue when something goes wrong (no passwords or keys)'
    Write-Host '  gitship learn           the words explained (commit, branch, pull request ...)'
    Write-Host ''
    Write-Host '  Options:  -DryRun practice a release   -Yes do not ask   -Private private repository   -Name x repository name   -Path dir other folder'
    Write-Host '  More:  README.md next to this script'
}

try {
    if (@('help', 'learn', 'report') -notcontains $Command) { LogStart $Command }
    switch ($Command) {
        'menu'    { DoMenu }
        'help'    { ShowHelp }
        'learn'   { DoLearn }
        'install' { DoInstall }
        'doctor'  { DoDoctor }
        'init'    { NeedTools $false; DoInit $false }
        'setup'   { DoSetup }
        'save'    { DoSave }
        'start'   { DoStart }
        'finish'  { DoFinish }
        'sync'    { DoSync }
        'undo'    { DoUndo }
        'check'   { DoCheck }
        'release' { DoRelease }
        'status'  { DoStatus }
        'report'  { DoReport }
        'settings' { DoSettings }
        default   { ShowHelp }
    }
} catch {
    LogLine ('FAILED: ' + $_.Exception.Message)
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
