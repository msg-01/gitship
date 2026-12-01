<#
.SYNOPSIS
  gitship - puts any project on GitHub and publishes versions of it, with checks and safety built in.

.DESCRIPTION
  install            Copies gitship to your computer and puts it on the PATH, so "gitship" works in every folder.
  doctor             Checks your computer is ready (git, GitHub CLI, sign-in, name on commits).
  init               Looks at the project and writes .gitship.json plus the standard files it is missing
                     (.gitignore, CI workflow, release workflow, security files). Never overwrites your files.
  setup              Creates the repository on GitHub, pushes, switches on branch rules and security features.
  check              Runs the project's checks and the secret scan.
  release current    Publishes the version already written in the project (the first release).
  release patch      1.2.3 -> 1.2.4      release minor   1.2.3 -> 1.3.0      release major   1.2.3 -> 2.0.0
  status             Branch, last commits, tags, GitHub runs and releases.

  Run it inside the project folder. Your GitHub password or token is never typed into gitship: "gh auth login"
  signs you in through the browser.

.EXAMPLE
  gitship doctor
  gitship setup
  gitship release minor -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('help', 'install', 'doctor', 'init', 'setup', 'check', 'release', 'status')][string]$Command = 'help',
    [Parameter(Position = 1)][string]$Kind,
    [string]$Path = '.',
    [string]$Name,
    [string]$To,
    [switch]$Private,
    [switch]$DryRun,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
$script:Version = '1.0.0'
$script:Here = $PSScriptRoot
$script:IsWin = ([System.Environment]::OSVersion.Platform -eq 'Win32NT')

function Step($text) { Write-Host ('==> ' + $text) -ForegroundColor Cyan }
function Good($text) { Write-Host ('  ok  ' + $text) -ForegroundColor Green }
function Bad($text) { Write-Host (' FAIL ' + $text) -ForegroundColor Red }
function Warn($text) { Write-Host ('!!  ' + $text) -ForegroundColor Yellow }
function Fail($text) { throw $text }
function Have($name) { return [bool](Get-Command $name -ErrorAction SilentlyContinue) }

function Ask($question) {
    if ($Yes) { return $true }
    $answer = Read-Host ($question + ' [y/N]')
    return ($answer -match '^(y|yes)$')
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

if ($Command -in @('init', 'setup')) { $script:Root = [System.IO.Path]::GetFullPath($Path) } else { $script:Root = FindRoot $Path }
$script:Root = $script:Root.TrimEnd('\', '/')
if ($script:Root -eq '') { $script:Root = '/' }

# ------------------------------------------------------------ git and gh helpers

function RunGit {
    & git -C $script:Root @args
    if ($LASTEXITCODE -ne 0) { Fail ('git ' + ($args -join ' ') + ' failed') }
}

function GitOut {
    $out = & git -C $script:Root @args
    if ($LASTEXITCODE -ne 0) { Fail ('git ' + ($args -join ' ') + ' failed') }
    if ($null -eq $out) { return '' }
    return (($out | Out-String).Trim())
}

function TryGh($what) {
    & gh @args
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
    $has = { param($n) Test-Path (Join-Path $script:Root $n) }

    if (& $has 'go.mod') {
        $cfg.type = 'go'
        $pat = '(?m)^\s*(?:const|var)\s+version\s*=\s*"(\d+\.\d+\.\d+)"'
        $m = FirstVersionMatch $pat { param($f) $f -like '*.go' -and $f -notlike '*_test.go' }
        if ($m) { $cfg.versionFiles += $m }
        $cfg.checks = @('go-fmt', 'go vet ./...', 'go test ./...')
    }
    elseif (& $has 'package.json') {
        $cfg.type = 'node'
        $pj = (ReadText (Join-Path $script:Root 'package.json')) | ConvertFrom-Json
        $cfg.versionFiles += @{ path = 'package.json'; pattern = '"version"\s*:\s*"(\d+\.\d+\.\d+)"' }
        if (& $has 'package-lock.json') { $cfg.versionFiles += @{ path = 'package-lock.json'; pattern = '"version"\s*:\s*"(\d+\.\d+\.\d+)"' } }
        if ($pj.PSObject.Properties.Name -contains 'scripts' -and $pj.scripts) {
            $s = $pj.scripts
            if ($s.PSObject.Properties.Name -contains 'lint') { $cfg.checks += 'npm run lint' }
            if ($s.PSObject.Properties.Name -contains 'test' -and ([string]$s.test) -notmatch 'no test specified') { $cfg.checks += 'npm test' }
            if ($s.PSObject.Properties.Name -contains 'build') { $cfg.checks += 'npm run build' }
        }
    }
    elseif ((& $has 'pyproject.toml') -or (& $has 'setup.py') -or (& $has 'requirements.txt')) {
        $cfg.type = 'python'
        if (& $has 'pyproject.toml') {
            $pat = '(?m)^version\s*=\s*"(\d+\.\d+\.\d+)"'
            if ([regex]::Match((ReadText (Join-Path $script:Root 'pyproject.toml')), $pat).Success) { $cfg.versionFiles += @{ path = 'pyproject.toml'; pattern = $pat } }
        }
        $tests = @(ListFiles $script:Root 4 | Where-Object { (Split-Path -Leaf $_) -match '^(test_.*|.*_test)\.py$' })
        if ($tests.Count -gt 0) { $cfg.checks = @('python -m pytest') }
    }
    elseif ((& $has '.clasp.json') -or (@(ListFiles $script:Root 3 | Where-Object { $_ -like '*.gs' }).Count -gt 0)) {
        $cfg.type = 'appsscript'
        $pat = '(?m)^\s*(?:const|var|let)\s+VERSION\s*=\s*[''"](\d+\.\d+\.\d+)[''"]'
        $m = FirstVersionMatch $pat { param($f) $f -like '*.gs' -or $f -like '*.js' }
        if ($m) { $cfg.versionFiles += $m }
    }

    if ((& $has 'VERSION') -and ($cfg.versionFiles.Count -eq 0)) {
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

function UpdateChangelog($cfg, $newText, $lastTag) {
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
    if (-not $DryRun) { WriteText $path $text }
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
function SecretGuard($cfg) {
    $problems = @()
    foreach ($rel in (CandidateFiles)) {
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

function DownloadGuard($cfg) {
    $bad = @()
    foreach ($rel in (CandidateFiles)) {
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
    Good 'no secrets found in the files'
    foreach ($c in @($cfg.checks)) {
        if (-not $c) { continue }
        Step ('check: ' + $c)
        if ($c -eq 'go-fmt') {
            Push-Location $script:Root
            try { $bad = (& gofmt -l . | Out-String).Trim() } finally { Pop-Location }
            if ($bad) { Fail ("These files need gofmt -w:`n" + $bad) }
            continue
        }
        $code = InShell $c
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

$script:SecretIgnore = @('.env', '.env.*', '!.env.example', '!.env.sample', '.clasprc.json', '*.pem', '*.key', '*.p12', '*.pfx', '*.jks', '*.keystore', 'id_rsa', 'id_ed25519', 'credentials.json', 'service-account*.json', '*.tfstate', '.htpasswd')

function IgnoreFor($type) {
    $lines = @('# never commit secrets (added by gitship)') + $script:SecretIgnore + @('', '# system files', '.DS_Store', 'Thumbs.db', '')
    switch ($type) {
        'go' { $lines += @('# go', '/dist/', '*.exe', '*.test', '/' + (Split-Path -Leaf $script:Root)) }
        'node' { $lines += @('# node', 'node_modules/', '*.log') }
        'python' { $lines += @('# python', '__pycache__/', '*.pyc', '.venv/', 'venv/') }
        'appsscript' { $lines += @('# apps script', 'node_modules/') }
    }
    return (($lines -join "`n") + "`n")
}

function AttributesFor($type) {
    return ("* text=auto`n*.sh text eol=lf`n*.go text eol=lf`n*.cmd text eol=crlf`n*.bat text eol=crlf`n*.png binary`n*.jpg binary`n*.ico binary`n")
}

function DependabotFor($type) {
    $eco = @{ go = 'gomod'; node = 'npm'; python = 'pip' }
    $t = "version: 2`nupdates:`n  - package-ecosystem: github-actions`n    directory: /`n    schedule:`n      interval: weekly`n"
    if ($eco.ContainsKey($type)) { $t += ("  - package-ecosystem: " + $eco[$type] + "`n    directory: /`n    schedule:`n      interval: weekly`n") }
    return $t
}

function CiTemplateFor($type) {
    $known = @('go', 'node', 'python', 'appsscript')
    if ($known -contains $type) { return ('ci-' + $type + '.yml') }
    return 'ci-generic.yml'
}

function DoInit([bool]$quiet) {
    $cfg = LoadConfig
    $fresh = $false
    if ($cfg) {
        Step 'Using the existing .gitship.json'
    } else {
        Step 'Looking at the project'
        $cfg = DetectProject
        $fresh = $true
        Write-Host ('    type            : ' + $cfg.type)
        if ($cfg.versionFiles.Count -gt 0) { foreach ($v in $cfg.versionFiles) { Write-Host ('    version stored in: ' + $v.path) } }
        else { Write-Host '    version         : kept in git tags only (no version file found)' }
        if ($cfg.checks.Count -gt 0) { Write-Host ('    checks          : ' + ($cfg.checks -join ', ')) } else { Write-Host '    checks          : none (CI still checks the basics)' }
    }

    $wf = Join-Path $script:Root '.github/workflows'
    $haveWorkflows = (Test-Path $wf) -and (@(Get-ChildItem $wf -Filter *.yml -ErrorAction SilentlyContinue).Count -gt 0)
    $haveRelease = (Test-Path $wf) -and (@(Get-ChildItem $wf -Filter 'release*.yml' -ErrorAction SilentlyContinue).Count -gt 0)
    if ($fresh -and -not $haveWorkflows) { $cfg.requiredChecks = @('Checks') }

    if ($fresh) {
        if (-not (Ask 'Create .gitship.json and the standard files that are missing (nothing existing is overwritten)?')) { Fail 'Stopped. Nothing was written.' }
        WriteConfig $cfg
    }

    $made = New-Object System.Collections.ArrayList
    if ($fresh) { $made.Add('.gitship.json') | Out-Null }
    $glob = $cfg.tagPrefix + '*'
    $branch = $cfg.branch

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
    Step 'Repository settings'
    TryGh 'merge settings and topics' repo edit $slug --delete-branch-on-merge --enable-squash-merge --enable-merge-commit=false --enable-rebase-merge=false --enable-wiki=false
    TryGh 'Dependabot alerts' api -X PUT ("repos/$slug/vulnerability-alerts")
    TryGh 'Dependabot security updates' api -X PUT ("repos/$slug/automated-security-fixes")
    TryGh 'private vulnerability reporting' api -X PUT ("repos/$slug/private-vulnerability-reporting")

    $scan = @{ security_and_analysis = @{ secret_scanning = @{ status = 'enabled' }; secret_scanning_push_protection = @{ status = 'enabled' } } }
    ($scan | ConvertTo-Json -Depth 6 -Compress) | & gh api -X PATCH "repos/$slug" --input - | Out-Null
    if ($LASTEXITCODE -ne 0) { Warn 'Could not set: secret scanning (your account or plan may not allow it - the rest goes on)' }

    Step ('Rules for the ' + $cfg.branch + ' branch')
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
    if ($LASTEXITCODE -ne 0) { Warn 'Could not set the branch rules (a private repository on a free plan cannot have them - make it public or upgrade).' }
    else { Write-Host '    changes need a pull request and green checks; no force-push; you (the owner) can still push directly in an emergency' }
}

function DoSetup {
    NeedTools $true
    Step 'Signing in to GitHub'
    & gh auth status *> $null
    if ($LASTEXITCODE -ne 0) {
        Write-Host '    A browser window opens - sign in there. Nothing secret is typed here.'
        & gh auth login --web --git-protocol https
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

    $repoName = $Name
    if (-not $repoName) { $repoName = (Split-Path -Leaf $script:Root) -replace '[^A-Za-z0-9._-]', '-' }
    if (-not (HasRemote)) {
        Step ('Creating ' + $repoName + ' on GitHub and pushing')
        $visibility = '--public'
        if ($Private) { $visibility = '--private' }
        if (-not (Ask ('Create the GitHub repository "' + $repoName + '" (' + $visibility.TrimStart('-') + ') and push now?'))) { Fail 'Stopped. Nothing was created.' }
        $extra = @()
        if ($cfg.description) { $extra = @('--description', [string]$cfg.description) }
        & gh repo create $repoName $visibility @extra --source $script:Root --remote origin --push
        if ($LASTEXITCODE -ne 0) { Fail 'GitHub could not create the repository (is the name already used?). Try:  gitship setup -Name another-name' }
    } else {
        Step 'The repository already exists - pushing'
        RunGit push -u origin $cfg.branch
    }

    $slug = (& gh repo view --json nameWithOwner --jq .nameWithOwner | Out-String).Trim()
    RepoSettings $slug $cfg

    Write-Host ''
    Write-Host 'Done. Next:' -ForegroundColor Green
    Write-Host ('  1. Open https://github.com/' + $slug + '/actions  - the first check run has already started.')
    Write-Host '  2. Work on branches and merge pull requests (see README.md, "Every day").'
    Write-Host '  3. Publish a version when you are ready:   gitship release minor   (or current / patch / major)'
}

# ------------------------------------------------------------ release

function DoRelease {
    $cfg = NeedConfig
    if (@('current', 'patch', 'minor', 'major') -notcontains $Kind) { Fail 'Say which kind:  gitship release current | patch | minor | major' }
    NeedTools $false
    if (-not (InsideRepo) -or -not (HasCommits)) { Fail 'This folder is not a repository with commits yet. Run:  gitship setup' }
    if (-not (HasRemote)) { Fail 'There is no GitHub remote yet. Run:  gitship setup' }

    $branch = CurrentBranch
    if ($branch -ne $cfg.branch) { Fail ("You are on '" + $branch + "'. Releases are made from " + $cfg.branch + ' (merge your work first).') }
    $dirty = GitOut status --porcelain
    if ($dirty) { Fail ("There are changes that are not committed:`n" + $dirty) }

    Step 'Comparing with GitHub'
    RunGit fetch origin $cfg.branch --tags --quiet
    $behind = [int](GitOut rev-list --count ('HEAD..origin/' + $cfg.branch))
    if ($behind -gt 0) { Fail ('GitHub has ' + $behind + ' newer commit(s) on ' + $cfg.branch + '. Run  git pull  first.') }

    $cur = CurrentVersion $cfg
    if ($Kind -eq 'current' -and -not $cur.fromFiles) { Fail 'This project keeps no version number in a file, so there is no "current" version. Start with:  gitship release minor  (0.1.0)  or  major  (1.0.0)' }
    $new = NextVersion $cur.version $Kind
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

    if ($Kind -eq 'current' -and $cfg.changelog) {
        $cl = Join-Path $script:Root 'CHANGELOG.md'
        if (-not (Test-Path $cl) -or -not ((ReadText $cl) -match ('(?m)^## ' + [regex]::Escape($newText) + '\s*$'))) { Fail ('CHANGELOG.md has no "## ' + $newText + '" section. Write what this version contains, commit it, and run again.') }
    }

    if ($DryRun) {
        Write-Host ''
        Write-Host 'Dry run - this is what would happen (nothing was changed):' -ForegroundColor Green
        Write-Host '  - safety scan and checks run first'
        if ($Kind -ne 'current') {
            foreach ($v in $cfg.versionFiles) { Write-Host ('  - set the version to ' + $newText + ' in ' + $v.path) }
            if ($cfg.changelog) { Write-Host ('  - CHANGELOG.md: ' + (UpdateChangelog $cfg $newText $lastTag) + ' the section for ' + $newText) }
            if ($cfg.versionFiles.Count -gt 0 -or $cfg.changelog) { Write-Host ('  - commit "chore: release ' + $tag + '"') }
        }
        Write-Host ('  - tag ' + $tag + ' and push ' + $cfg.branch + ' + the tag; GitHub builds and publishes the release')
        return
    }

    Step 'Safety scan and checks'
    DownloadGuard $cfg
    RunChecks $cfg

    if (-not (Ask ('Publish ' + $tag + ' now? This cannot be taken back quietly.'))) { Fail 'Stopped. Nothing was changed.' }

    if ($Kind -ne 'current') {
        Step 'Writing the version and the changelog'
        SetVersionFiles $cfg $newText
        $paths = @($cfg.versionFiles | ForEach-Object { $_.path })
        if ($cfg.changelog) {
            Write-Host ('    CHANGELOG.md: ' + (UpdateChangelog $cfg $newText $lastTag))
            $paths += 'CHANGELOG.md'
        }
        if ($paths.Count -gt 0) {
            RunGit add @paths
            & git -C $script:Root diff --cached --quiet
            if ($LASTEXITCODE -ne 0) { RunGit commit -q -m ('chore: release ' + $tag) }
        }
    }

    Step ('Tagging and pushing ' + $tag)
    RunGit tag -a $tag -m ($tag)
    RunGit push --atomic origin $cfg.branch $tag

    if ($cfg.afterRelease) {
        Step 'Running your afterRelease command'
        $line = ([string]$cfg.afterRelease).Replace('{version}', $newText).Replace('{tag}', $tag)
        $code = InShell $line
        if ($code -ne 0) { Warn ('The release is published, but the afterRelease command failed (exit code ' + $code + '): ' + $line) }
    }

    Write-Host ''
    Write-Host ($tag + ' is on GitHub. It now builds and publishes the release by itself (a few minutes).') -ForegroundColor Green
    if (Have 'gh') {
        $url = (& gh repo view --json url --jq .url | Out-String).Trim()
        if ($url) { Write-Host ('  Watch it: ' + $url + '/actions') }
    }
}

# ------------------------------------------------------------ status, check, doctor

function DoStatus {
    NeedTools $false
    if (-not (InsideRepo)) { Fail 'This folder is not a git repository yet. Run:  gitship setup' }
    $cfg = LoadConfig
    if ($cfg) { Write-Host ('project: ' + (Split-Path -Leaf $script:Root) + '   type: ' + $cfg.type + '   branch: ' + $cfg.branch) }
    Step 'Branch and changes'
    RunGit status -sb
    if (HasCommits) {
        Step 'Last commits'
        RunGit log --oneline -n 8
        Step 'Latest tags'
        $tags = @(& git -C $script:Root tag --sort=-creatordate | Select-Object -First 3)
        if ($tags.Count -eq 0) { Write-Host '    (no release yet)' } else { $tags | ForEach-Object { Write-Host ('    ' + $_) } }
    }
    if ((Have 'gh') -and (HasRemote)) {
        Step 'GitHub: latest check runs'
        & gh run list --limit 5
        Step 'GitHub: releases'
        & gh release list --limit 3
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

function DoDoctor {
    $problems = 0
    Step 'Is this computer ready?'
    Write-Host ('    PowerShell ' + $PSVersionTable.PSVersion.ToString() + '   gitship ' + $script:Version)
    if (Have 'git') { Good ((& git --version) + '') } else { Bad 'git is missing - install:  winget install Git.Git'; $problems++ }
    if (Have 'gh') {
        Good ((& gh --version | Select-Object -First 1) + '')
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
        foreach ($f in @('gitship.ps1', 'gitship.cmd', 'README.md', 'CHANGELOG.md')) {
            if (Test-Path (Join-Path $script:Here $f)) { Copy-Item -LiteralPath (Join-Path $script:Here $f) -Destination $dest -Force }
        }
        Copy-Item -LiteralPath (Join-Path $script:Here 'templates') -Destination $dest -Recurse -Force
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
        Write-Host 'Open a NEW terminal window, go to any project folder and type:  gitship doctor' -ForegroundColor Green
    } else {
        Write-Host ''
        Write-Host ('Run it with:  pwsh ' + (Join-Path $dest 'gitship.ps1') + ' doctor') -ForegroundColor Green
        Write-Host ('Or add to your shell profile:  alias gitship=''pwsh ' + (Join-Path $dest 'gitship.ps1') + '''')
    }
}

function ShowHelp {
    Write-Host ('gitship ' + $script:Version + ' - puts any project on GitHub and publishes versions of it')
    Write-Host ''
    Write-Host '  gitship install               put gitship on your PATH (once per computer)'
    Write-Host '  gitship doctor                is this computer ready? (git, GitHub CLI, sign-in)'
    Write-Host '  gitship init                  look at the project, write .gitship.json and the missing standard files'
    Write-Host '  gitship setup                 create the GitHub repository, push, switch on protections'
    Write-Host '  gitship check                 run the project checks and the secret scan'
    Write-Host '  gitship release current       publish the version already in the project (first release)'
    Write-Host '  gitship release patch|minor|major   next version, changelog, tag, push'
    Write-Host '  gitship status                where things stand'
    Write-Host ''
    Write-Host '  -DryRun  show what a release would do     -Yes  do not ask for confirmation     -Private  private repository'
    Write-Host '  -Name x  repository name (default: the folder name)     -Path dir  project folder (default: here)'
    Write-Host '  More:  README.md next to this script'
}

try {
    switch ($Command) {
        'install' { DoInstall }
        'doctor'  { DoDoctor }
        'init'    { NeedTools $false; DoInit $false }
        'setup'   { DoSetup }
        'check'   { DoCheck }
        'release' { DoRelease }
        'status'  { DoStatus }
        default   { ShowHelp }
    }
} catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
}
