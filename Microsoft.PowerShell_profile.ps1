#requires -Version 7.2
# Supercharged PowerShell profile (v2)
# Developer environment: git helpers, system utilities, safer network tools, and a command registry.
#
# Toggles (environment variables):
#   PROFILE_TIMING=1      print profile load time on startup
#   SC_ASCII=1            ASCII icons instead of Nerd Font glyphs
#   NO_COLOR=1            disable colors
#   PROFILE_FORCE_LOAD=1  load even in a non-interactive session (testing)

# =============================================================================
# >>>  0. GATE: do nothing for non-interactive sessions                      <<<
# =============================================================================
# `pwsh -c ...`, CI, scheduled tasks and redirected output never need prompts, themes or banners.
$script:ProfileTimer = [System.Diagnostics.Stopwatch]::StartNew()
$script:Interactive = [Environment]::UserInteractive -and
    -not [Console]::IsOutputRedirected -and
    -not ([Environment]::GetCommandLineArgs() | Where-Object { $_ -match '^-(?i:noni\w*)$' })
if ($env:PROFILE_FORCE_LOAD) { $script:Interactive = $true }
if (-not $script:Interactive) { return }

# Per-step load timing (shown by PROFILE_TIMING=1 and by `doctor`).
$script:LapTimer = [System.Diagnostics.Stopwatch]::StartNew()
$script:StepTimes = [System.Collections.Generic.List[object]]::new()
function Add-ProfileLap {
    param([string]$Name)
    $script:StepTimes.Add([pscustomobject]@{ Step = $Name; Ms = $script:LapTimer.ElapsedMilliseconds })
    $script:LapTimer.Restart()
}

$Global:ProfileSourcePath = if ($PSCommandPath) { $PSCommandPath } else { $PROFILE }

# =============================================================================
# >>>  1. CONFIG & ENVIRONMENT                                               <<<
# =============================================================================
$script:Config = @{
    Repo         = 'Primer0x41/supercharged-terminal'
    ThemeName    = 'montys'
    FallbackName = 'jandedobbeleer'
    Ascii        = [bool]$env:SC_ASCII
    ShowLoadTime = [bool]$env:PROFILE_TIMING
    CacheDir     = Join-Path ($env:LOCALAPPDATA ?? $HOME) 'pwsh-profile-cache'
}

try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8   # can throw when there is no real console handle
    $OutputEncoding = [System.Text.Encoding]::UTF8
}
catch { }

if (-not $env:POSH_THEMES_PATH -and $env:LOCALAPPDATA) {
    $env:POSH_THEMES_PATH = Join-Path $env:LOCALAPPDATA 'Programs\oh-my-posh\themes'
}
if ($env:NO_COLOR) { $PSStyle.OutputRendering = 'PlainText' }

# =============================================================================
# >>>  2. INTERFACE & FEEDBACK SYSTEM                                        <<<
# =============================================================================
$script:Icon = if ($script:Config.Ascii) {
    @{ Ok = '+'; Info = 'i'; Warn = '!'; Fail = 'x'; Busy = '~'; Arrow = '>'; File = '#'; Line = '-' }
}
else {
    @{
        Ok    = [char]::ConvertFromUtf32(0xF012C); Info = [char]::ConvertFromUtf32(0xF02FD)
        Warn  = [char]::ConvertFromUtf32(0xF11CE); Fail = [char]::ConvertFromUtf32(0xF0156)
        Busy  = [char]::ConvertFromUtf32(0xF1454); Arrow = [string][char]0x279C
        File  = [char]::ConvertFromUtf32(0xF012F); Line = [string][char]0x2501
    }
}
$script:A = @{
    Cyan = $PSStyle.Foreground.BrightCyan; Mag = $PSStyle.Foreground.BrightMagenta
    Gray = $PSStyle.Foreground.BrightBlack; Yel = $PSStyle.Foreground.BrightYellow
    Grn  = $PSStyle.Foreground.BrightGreen; R = $PSStyle.Reset
}

function Write-Tag {
    param([string]$Tag, [string]$Glyph, [string]$Color, [string]$Msg)
    Write-Host '  [ ' -NoNewline
    Write-Host "$Glyph $Tag" -ForegroundColor $Color -NoNewline
    Write-Host " ] $Msg"
}
function Write-Success { param([string]$msg) Write-Tag 'OK' $script:Icon.Ok Green $msg }
function Write-Info { param([string]$msg) Write-Tag 'INFO' $script:Icon.Info Cyan $msg }
function Write-Alert { param([string]$msg) Write-Tag 'WARN' $script:Icon.Warn Yellow $msg }
function Write-Failure { param([string]$msg) Write-Tag 'FAIL' $script:Icon.Fail Red $msg }
function Write-Action { param([string]$msg) Write-Tag 'BUSY' $script:Icon.Busy Magenta $msg }

function Confirm-Choice {
    param([string]$Prompt)
    return ((Read-Host "  $Prompt [y/N]").Trim() -match '^(y|yes)$')
}
function Format-ByteSize {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { '{0:N2} GB' -f ($Bytes / 1GB) }
    elseif ($Bytes -ge 1MB) { '{0:N2} MB' -f ($Bytes / 1MB) }
    else { '{0:N1} KB' -f ($Bytes / 1KB) }
}

# Command registry: `hh` is generated from this, so help can never drift from the code.
$script:CommandRegistry = [System.Collections.Generic.List[object]]::new()
function Register-ProfileCommand {
    param([string]$Group, [string]$Usage, [string]$Description)
    $script:CommandRegistry.Add([pscustomobject]@{ Group = $Group; Usage = $Usage; Description = $Description })
}

Add-ProfileLap 'config + UI helpers'

# =============================================================================
# >>>  3. SHELL ENGINE & MODULES                                             <<<
# =============================================================================
try {
    Import-Module PSReadLine -ErrorAction Stop
    Set-PSReadLineOption -EditMode Windows -BellStyle None -CompletionQueryItems 100 -ShowToolTips:$false `
        -PredictionSource History -PredictionViewStyle InlineView -HistoryNoDuplicates -MaximumHistoryCount 10000
    # Keep obvious secrets out of the on-disk history (they stay available for up-arrow this session).
    Set-PSReadLineOption -AddToHistoryHandler {
        param([string]$line)
        if ($line -match '(?i)(password|passwd|secret|token|api[_-]?key|bearer\s+\S+|ghp_\w+|sk-[A-Za-z0-9]{10,})') {
            return [Microsoft.PowerShell.AddToHistoryOption]::MemoryOnly
        }
        return [Microsoft.PowerShell.AddToHistoryOption]::MemoryAndFile
    }
    Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
    # Reload the profile in the *current* scope (a function cannot do this - see `rl`).
    Set-PSReadLineKeyHandler -Chord 'Ctrl+Alt+r' -BriefDescription ReloadProfile -ScriptBlock {
        [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
        [Microsoft.PowerShell.PSConsoleReadLine]::Insert('. $PROFILE')
        [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
    }
}
catch { Write-Alert "PSReadLine setup skipped: $($_.Exception.Message)" }
Add-ProfileLap 'PSReadLine'

if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    $themeFile = $null
    foreach ($name in $script:Config.ThemeName, $script:Config.FallbackName) {
        $candidate = Join-Path $env:POSH_THEMES_PATH "$name.omp.json"
        if (Test-Path -LiteralPath $candidate) {
            $themeFile = $candidate
            if ($name -ne $script:Config.ThemeName) { Write-Alert "Theme '$($script:Config.ThemeName)' missing; using '$name'." }
            break
        }
    }
    if ($themeFile) { oh-my-posh init pwsh --config $themeFile | Invoke-Expression }
    else { Write-Alert 'No theme found; using oh-my-posh default.'; oh-my-posh init pwsh | Invoke-Expression }
}
Add-ProfileLap 'oh-my-posh init'

# Terminal-Icons and PSFzf are the slowest imports in most profiles, and nothing needs them before the first
# prompt is drawn, so they load when the shell first goes idle. (Ctrl+T / Ctrl+R from fzf become active then.)
# No Get-Module -ListAvailable scan here: that call alone can cost seconds on a cold module cache.
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
    Import-Module Terminal-Icons -Global -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
    if (Get-Command fzf -ErrorAction SilentlyContinue) {
        if (Import-Module PSFzf -Global -ErrorAction SilentlyContinue -WarningAction SilentlyContinue -PassThru) {
            Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
        }
    }
}
Add-ProfileLap 'register deferred modules'

# zoxide: cache its init script (regenerated only when zoxide.exe changes) instead of spawning it every start.
function Get-CachedInitFile {
    param([string]$Name, [string]$Exe, [scriptblock]$Generate)
    $cmd = Get-Command $Exe -ErrorAction SilentlyContinue
    if (-not $cmd) { return $null }
    $stamp = (Get-Item -LiteralPath $cmd.Source).LastWriteTimeUtc.Ticks
    $file = Join-Path $script:Config.CacheDir "$Name-$stamp.ps1"
    if (-not (Test-Path -LiteralPath $file)) {
        $null = New-Item -ItemType Directory -Path $script:Config.CacheDir -Force
        Get-ChildItem -LiteralPath $script:Config.CacheDir -Filter "$Name-*.ps1" -ErrorAction SilentlyContinue | Remove-Item -Force
        (& $Generate | Out-String) | Set-Content -LiteralPath $file -Encoding utf8
    }
    return $file
}
$zoxideInit = Get-CachedInitFile -Name 'zoxide' -Exe 'zoxide' -Generate { zoxide init powershell }
if ($zoxideInit) { . $zoxideInit }   # must be dot-sourced here (top level), not inside a function
Add-ProfileLap 'zoxide'

# =============================================================================
# >>>  4. NAVIGATION & FILESYSTEM                                            <<<
# =============================================================================
function Initialize-Directory {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, Position = 0)][string]$Path)
    if ($PSCmdlet.ShouldProcess($Path, 'Create directory and change location')) {
        try {
            $item = New-Item -ItemType Directory -Path $Path -Force -ErrorAction Stop
            Set-Location -LiteralPath $item.FullName
            Write-Success "Location: $(Get-Location)"
        }
        catch { Write-Failure "Failed to initialize directory: $($_.Exception.Message)" }
    }
}
Set-Alias mdc Initialize-Directory
Set-Alias take Initialize-Directory
Register-ProfileCommand 'NAV & FILESYSTEM' 'mdc / take <path>' 'New dir + CD'

function Set-TouchFile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, Position = 0, ValueFromPipeline, ValueFromRemainingArguments)][string[]]$Path)
    process {
        foreach ($p in $Path) {
            if (-not $PSCmdlet.ShouldProcess($p, 'Touch file')) { continue }
            if (Test-Path -LiteralPath $p) { (Get-Item -LiteralPath $p).LastWriteTime = Get-Date; Write-Info "Touched: $p" }
            else { $null = New-Item -ItemType File -Path $p -Force; Write-Success "Created: $p" }
        }
    }
}
Set-Alias touch Set-TouchFile
Register-ProfileCommand 'NAV & FILESYSTEM' 'touch <f...>' 'Create/update files'

# --- text search -------------------------------------------------------------
$script:SearchSkipDirs = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]('.git', 'node_modules', '.next', 'bin', 'obj', 'dist', 'build', 'vendor', '.cache', '.venv', 'venv', 'env', '__pycache__', '.mypy_cache', 'target'),
    [StringComparer]::OrdinalIgnoreCase)
$script:SearchSkipExts = [System.Collections.Generic.HashSet[string]]::new(
    [string[]]('.exe', '.dll', '.pdb', '.bin', '.png', '.jpg', '.jpeg', '.gif', '.ico', '.zip', '.7z', '.rar', '.pdf', '.woff', '.woff2', '.ttf', '.mp3', '.mp4', '.so', '.o', '.class', '.jar'),
    [StringComparer]::OrdinalIgnoreCase)

# Walks the tree and *prunes* ignored directories (Get-ChildItem -Recurse would still descend into node_modules).
function Get-PrunedFile {
    param([string]$Path, [int]$MaxDepth, [bool]$IncludeAll, [int]$Level = 0)
    $opts = [System.IO.EnumerationOptions]@{ IgnoreInaccessible = $true; AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint }
    foreach ($fi in [System.IO.DirectoryInfo]::new($Path).EnumerateFiles('*', $opts)) {
        if ($IncludeAll -or -not $script:SearchSkipExts.Contains($fi.Extension)) {
            if ($fi.Length -lt 10MB) { $fi.FullName }
        }
    }
    if ($MaxDepth -gt 0 -and $Level -ge $MaxDepth) { return }
    foreach ($d in [System.IO.Directory]::EnumerateDirectories($Path, '*', $opts)) {
        if (-not $IncludeAll -and $script:SearchSkipDirs.Contains([System.IO.Path]::GetFileName($d))) { continue }
        Get-PrunedFile -Path $d -MaxDepth $MaxDepth -IncludeAll $IncludeAll -Level ($Level + 1)
    }
}

function Select-FileText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string]$Pattern,
        [Parameter(Position = 1)][string]$SearchPath = '.',
        [Alias('d')][int]$MaxDepth,
        [Alias('l')][switch]$Literal,
        [Alias('c')][switch]$CaseSensitive,
        [switch]$IncludeAll
    )
    $root = (Resolve-Path -LiteralPath $SearchPath).Path
    Write-Action "Searching for '$Pattern' in: $root"

    $hits = if (Get-Command rg -ErrorAction SilentlyContinue) {
        $rgArgs = @('--null', '--line-number', '--no-heading', '--color', 'never', '--hidden', '--glob', '!.git', '--max-columns', '300')
        if ($Literal) { $rgArgs += '--fixed-strings' }
        $rgArgs += if ($CaseSensitive) { '--case-sensitive' } else { '--smart-case' }
        if ($MaxDepth -gt 0) { $rgArgs += @('--max-depth', $MaxDepth) }
        if ($IncludeAll) { $rgArgs += '--no-ignore' }
        $rgArgs += @('-e', $Pattern, '--', $root)
        rg @rgArgs | ForEach-Object {
            if ($_ -match '^(?<p>[^\x00]+)\x00(?<l>\d+):(?<t>.*)$') {
                [pscustomobject]@{ Path = $Matches.p; Line = [int]$Matches.l; Text = $Matches.t }
            }
        }
    }
    else {
        $files = @(Get-PrunedFile -Path $root -MaxDepth $MaxDepth -IncludeAll $IncludeAll.IsPresent)
        if ($files.Count -gt 0) {
            Select-String -LiteralPath $files -Pattern $Pattern -SimpleMatch:$Literal -CaseSensitive:$CaseSensitive -ErrorAction SilentlyContinue |
                ForEach-Object { [pscustomobject]@{ Path = $_.Path; Line = $_.LineNumber; Text = $_.Line } }
        }
    }

    $hits = @($hits)
    if ($hits.Count -eq 0) { Write-Alert "No matches found in: $root"; return }
    Write-Host ''
    $groups = $hits | Group-Object Path
    foreach ($g in $groups) {
        Write-Host "  $($script:Icon.File) $($script:A.Cyan)$([System.IO.Path]::GetRelativePath($root, $g.Name))$($script:A.R)"
        foreach ($h in $g.Group) {
            $t = $h.Text.Trim()
            if ($t.Length -gt 100) { $t = $t.Substring(0, 97) + '...' }
            Write-Host "    $($script:A.Mag)$($h.Line)$($script:A.R) $($script:Icon.Arrow) $($script:A.Gray)$t$($script:A.R)"
        }
    }
    $mt = if ($hits.Count -eq 1) { 'match' } else { 'matches' }
    $ft = if ($groups.Count -eq 1) { 'file' } else { 'files' }
    Write-Success "Found $($hits.Count) $mt across $($groups.Count) $ft."
}
Set-Alias sf Select-FileText
Register-ProfileCommand 'NAV & FILESYSTEM' 'sf <regex> [path]' 'Search text (rg if present; -l literal, -c case, -d depth)'

function Get-DirectorySize {
    [CmdletBinding()]
    param([Parameter(Position = 0)][string]$Path = '.', [Alias('n')][int]$Top = 10)
    $root = (Resolve-Path -LiteralPath $Path).Path
    Write-Action "Calculating size: $root"
    $deep = [System.IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint }
    $flat = [System.IO.EnumerationOptions]@{ IgnoreInaccessible = $true; AttributesToSkip = [System.IO.FileAttributes]0 }
    $rows = foreach ($e in [System.IO.DirectoryInfo]::new($root).EnumerateFileSystemInfos('*', $flat)) {
        if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
        if ($e -is [System.IO.DirectoryInfo]) {
            $sum = 0L
            foreach ($fi in $e.EnumerateFiles('*', $deep)) { $sum += $fi.Length }
            [pscustomobject]@{ Name = $e.Name + '/'; Bytes = $sum }
        }
        else { [pscustomobject]@{ Name = $e.Name; Bytes = $e.Length } }
    }
    $rows = @($rows)
    $total = ($rows | Measure-Object Bytes -Sum).Sum
    if (-not $total) { $total = 0 }
    Write-Success "Total: $(Format-ByteSize $total)"
    foreach ($r in ($rows | Sort-Object Bytes -Descending | Select-Object -First $Top)) {
        $pct = if ($total) { [math]::Round(100 * $r.Bytes / $total) } else { 0 }
        $bar = ('#' * [math]::Round($pct / 5)).PadRight(20, '.')
        Write-Host ('  {0,10}  {1}{2}{3} {4,3}%  {5}' -f (Format-ByteSize $r.Bytes), $script:A.Gray, $bar, $script:A.R, $pct, $r.Name)
    }
}
Set-Alias ds Get-DirectorySize
Register-ProfileCommand 'NAV & FILESYSTEM' 'ds [path] [-n 10]' 'Size breakdown of immediate children'

function Unblock-FolderFile {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Path = '.', [Alias('d')][int]$MaxDepth, [Alias('r')][switch]$Recurse)
    $target = (Resolve-Path -LiteralPath $Path).Path
    if (-not $PSCmdlet.ShouldProcess($target, 'Unblock files')) { return }
    Write-Action "Unblocking files in '$target'..."
    $gci = @{ LiteralPath = $target; File = $true; Force = $true; ErrorAction = 'SilentlyContinue' }
    if ($MaxDepth -gt 0) { $gci.Recurse = $true; $gci.Depth = $MaxDepth } elseif ($Recurse) { $gci.Recurse = $true }
    $n = 0
    Get-ChildItem @gci | ForEach-Object { Unblock-File -LiteralPath $_.FullName; $n++ }
    Write-Success "Unblocked $n file(s)."
}
Set-Alias unblock Unblock-FolderFile
Register-ProfileCommand 'NAV & FILESYSTEM' 'unblock [path] [-r]' 'Remove web mark (Zone.Identifier)'

function .. { Set-Location .. ; Write-Info "Location: $(Get-Location)" }
function ... { Set-Location ..\.. ; Write-Info "Location: $(Get-Location)" }
Register-ProfileCommand 'NAV & FILESYSTEM' '.. / ...' 'Jump up 1 or 2 levels'

function Copy-CurrentPath { $PWD.Path | Set-Clipboard; Write-Success "Copied: $($PWD.Path)" }
Set-Alias cpath Copy-CurrentPath
Register-ProfileCommand 'NAV & FILESYSTEM' 'cpath' 'Copy current directory to clipboard'

# =============================================================================
# >>>  5. GIT WORKFLOW                                                       <<<
# =============================================================================
function gst { git status $args }
function gpl { Write-Action 'Pulling...'; git pull $args; if ($LASTEXITCODE -eq 0) { Write-Success 'Done.' } else { Write-Failure 'Pull failed.' } }
function gdf { git diff $args }
function glo { git log --oneline --graph --decorate -n 10 $args }
function gco { git checkout $args }
Register-ProfileCommand 'GIT' 'gst gpl gdf glo gco' 'status, pull, diff, log, checkout'

# Files that should almost never be committed by an auto-sync.
$script:SecretFilePattern = '(^|/)(\.env(?!\.(example|sample|template)$)(\..+)?|id_(rsa|ed25519|ecdsa)|[^/]+\.(pem|pfx|p12|key)|credentials(\.json)?|\.npmrc|secrets?\.[^/]+)$'

function Invoke-GitStep {
    param([string[]]$GitArgs)
    & git @GitArgs
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed (exit $LASTEXITCODE)" }
}

function Sync-GitBranch {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromRemainingArguments)][string[]]$Message,
        [switch]$Force
    )
    $msg = $Message -join ' '
    $branch = git branch --show-current 2>$null
    if (-not $branch) { Write-Failure 'Not a Git repo (or detached HEAD).'; return }
    if (-not $PSCmdlet.ShouldProcess($branch, 'Sync branch (add, commit, pull --rebase, push)')) { return }
    try {
        Write-Action "Syncing '$branch'..."
        if (git status --porcelain) {
            Invoke-GitStep 'add', '-A'
            $risky = @(git diff --cached --name-only | Where-Object { $_ -match $script:SecretFilePattern })
            if ($risky.Count -gt 0 -and -not $Force) {
                git reset -q
                Write-Failure "Refusing to commit possible secrets: $($risky -join ', ')  (use -Force to override)"
                return
            }
            Invoke-GitStep 'commit', '-m', $msg
        }
        else { Write-Info 'Working tree clean; syncing existing commits.' }

        $null = git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>$null
        $hasUpstream = ($LASTEXITCODE -eq 0)
        if ($hasUpstream) { Invoke-GitStep 'pull', '--rebase'; Invoke-GitStep 'push' }
        else { Write-Info "No upstream for '$branch'; pushing with -u origin."; Invoke-GitStep 'push', '-u', 'origin', $branch }
        Write-Success 'Sync complete.'
    }
    catch { Write-Failure $_.Exception.Message }
}
Set-Alias gup Sync-GitBranch
Register-ProfileCommand 'GIT' 'gup <message...>' 'add/commit/pull --rebase/push (blocks .env, keys; -Force overrides)'

function Initialize-GitRepo {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, Position = 0)][string]$RepoUrl, [switch]$Force)
    if (-not $PSCmdlet.ShouldProcess($RepoUrl, 'Initialize git repo and publish')) { return }
    if (-not (Test-Path -LiteralPath .gitignore) -and -not $Force) {
        Write-Alert 'No .gitignore: everything in this folder (node_modules, secrets...) would be committed.'
        if (-not (Confirm-Choice 'Continue anyway?')) { return }
    }
    try {
        Write-Action 'Initializing repo...'
        Invoke-GitStep 'init'; Invoke-GitStep 'add', '-A'; Invoke-GitStep 'commit', '-m', 'Initial commit'
        Invoke-GitStep 'branch', '-M', 'main'; Invoke-GitStep 'remote', 'add', 'origin', $RepoUrl
        Invoke-GitStep 'push', '-u', 'origin', 'main'
        Write-Success "Published to: $RepoUrl"
    }
    catch { Write-Failure $_.Exception.Message }
}
Set-Alias gnew Initialize-GitRepo
Register-ProfileCommand 'GIT' 'gnew <url>' 'Init + first publish'

function Copy-GitRepo {
    param([Parameter(Mandatory, Position = 0)][string]$Url, [Parameter(ValueFromRemainingArguments)][string[]]$GitArgs)
    Write-Action "Cloning: $Url"
    $log = git clone --progress $Url @GitArgs 2>&1 | Tee-Object -Variable cloneLog
    if ($LASTEXITCODE -ne 0) { Write-Failure 'Clone failed.'; return }
    # git states the real destination, so we never have to guess it from the URL/arguments.
    $dest = ($cloneLog | ForEach-Object { "$_" } | Select-String "Cloning into '(.+?)'" | Select-Object -First 1)
    if ($dest) {
        $dir = $dest.Matches[0].Groups[1].Value
        if (Test-Path -LiteralPath $dir) { Set-Location -LiteralPath $dir; Write-Success "Entered: $dir" }
    }
}
Set-Alias gcl Copy-GitRepo
Register-ProfileCommand 'GIT' 'gcl <url> [args]' 'Clone + auto-CD'

function Remove-GitRepo {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param()
    if (-not (Test-Path -LiteralPath .git)) { Write-Failure 'No .git folder found.'; return }
    if ($PSCmdlet.ShouldProcess('.git', 'Remove git tracking (history is lost)')) {
        Remove-Item -LiteralPath .git -Recurse -Force
        Write-Success 'Git tracking removed.'
    }
}
Set-Alias grem Remove-GitRepo
Register-ProfileCommand 'GIT' 'grem' 'Remove .git (asks first)'

# =============================================================================
# >>>  6. SYSTEM & PROCESS                                                   <<<
# =============================================================================
function Stop-ProcessByNameOrPort {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, Position = 0)][string]$Identifier, [switch]$Force)
    $protected = 'System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'svchost', 'dwm', 'fontdrvhost', 'explorer'
    $procs = @()
    if ($Identifier -match '^\d+$') {
        $n = [int]$Identifier
        $pids = @()
        if (Get-Command Get-NetTCPConnection -ErrorAction SilentlyContinue) { $pids = @(Get-NetTCPConnection -LocalPort $n -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique | Where-Object { $_ -gt 4 }) }
        if ($pids.Count -gt 0) { $procs = @($pids | ForEach-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue }) }
        elseif (Get-Process -Id $n -ErrorAction SilentlyContinue) { $procs = @(Get-Process -Id $n) }   # not a listening port: treat as PID
        else { Write-Alert "Nothing is listening on port $n and no process has PID $n."; return }
    }
    else { $procs = @(Get-Process -Name "*$Identifier*" -ErrorAction SilentlyContinue) }

    $procs = @($procs | Where-Object { $_ -and $_.Id -ne $PID -and $_.ProcessName -notin $protected })
    if ($procs.Count -eq 0) { Write-Alert "No killable process matches '$Identifier'."; return }

    Write-Info "Matched $($procs.Count) process(es):"
    $procs | ForEach-Object { Write-Host "    $($_.Id)`t$($_.ProcessName)" }
    if ($procs.Count -gt 1 -and -not $Force -and -not $WhatIfPreference) {
        if (-not (Confirm-Choice "Kill all $($procs.Count)?")) { return }
    }
    foreach ($p in $procs) {
        if (-not $PSCmdlet.ShouldProcess("$($p.ProcessName) [$($p.Id)]", 'Stop process')) { continue }
        try { Stop-Process -Id $p.Id -Force -ErrorAction Stop; Write-Success "Killed $($p.ProcessName) [$($p.Id)]" }
        catch { Write-Alert "Could not kill $($p.ProcessName) [$($p.Id)]: $($_.Exception.Message)" }
    }
}
Set-Alias kp Stop-ProcessByNameOrPort
Register-ProfileCommand 'SYSTEM' 'kp <port|pid|name>' 'Kill by port, PID or name (skips self/system, confirms multiples)'

function Get-ListeningPort {
    param([Parameter(Position = 0)][string]$Filter)
    if (-not (Get-Command Get-NetTCPConnection -ErrorAction SilentlyContinue)) { Write-Alert 'Windows only.'; return }
    $names = @{}
    Get-Process | ForEach-Object { $names[$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Listen | Sort-Object LocalPort | ForEach-Object {
        [pscustomobject]@{ Port = $_.LocalPort; Address = $_.LocalAddress; PID = $_.OwningProcess; Process = $names[[int]$_.OwningProcess] }
    } | Where-Object { -not $Filter -or "$($_.Port)" -eq $Filter -or $_.Process -like "*$Filter*" } | Format-Table -AutoSize
}
Set-Alias ports Get-ListeningPort
Register-ProfileCommand 'SYSTEM' 'ports [port|name]' 'List listening TCP ports with owners'

function Get-CommandSource {
    param([Parameter(Mandatory, Position = 0)][Alias('n')][string]$Name, [Alias('a')][switch]$All)
    $cmd = @(Get-Command $Name -All:$All -ErrorAction SilentlyContinue)
    if ($cmd.Count -eq 0) { Write-Failure 'Not found.'; return }
    foreach ($c in $cmd) { Write-Info "Source: $(if ($c.Source) { $c.Source } else { $c.Definition })" }
}
Set-Alias wh Get-CommandSource

function which {
    param([Parameter(Mandatory)][string]$Name)
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { $cmd | Select-Object Name, Source, CommandType | Format-Table -AutoSize }
    else { Write-Failure "'$Name' not found in PATH." }
}
Register-ProfileCommand 'SYSTEM' 'wh / which <cmd>' 'Where a command comes from'

# Inside a function, pipeline input is NOT forwarded to native commands automatically - $input must be piped.
function grep {
    $useRg = [bool](Get-Command rg -ErrorAction SilentlyContinue)
    if ($MyInvocation.ExpectingInput) {
        if ($useRg) { $input | rg @args } else { $input | Select-String @args }
    }
    else {
        if ($useRg) { rg @args } else { Select-String @args }
    }
}
Register-ProfileCommand 'SYSTEM' 'grep ...' 'ripgrep if available (works with pipes), else Select-String'

function Clear-TerminalHistory {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param()
    if (-not $PSCmdlet.ShouldProcess('PSReadLine history', 'Purge')) { return }
    [Microsoft.PowerShell.PSConsoleReadLine]::ClearHistory()
    $historyPath = (Get-PSReadLineOption).HistorySavePath
    if (Test-Path -LiteralPath $historyPath) { Remove-Item -LiteralPath $historyPath -Force }
    Clear-History
    Write-Success 'History cleared.'
}
Set-Alias clh Clear-TerminalHistory
Register-ProfileCommand 'SYSTEM' 'clh' 'Clear history (memory + file)'

function Invoke-Elevated {
    param([Parameter(ValueFromRemainingArguments)][string[]]$Command)
    $exe = (Get-Process -Id $PID).Path
    $inner = if ($Command) { ($Command -join ' ') } else { '' }
    $arg = @('-NoLogo', '-NoExit', '-Command', "Set-Location -LiteralPath '$($PWD.Path -replace "'", "''")'; $inner")
    Start-Process -FilePath $exe -ArgumentList $arg -Verb RunAs
}
Set-Alias admin Invoke-Elevated
Register-ProfileCommand 'SYSTEM' 'admin [command]' 'Open elevated pwsh here (optionally run a command)'

function Update-SystemPackage {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-Failure 'winget not found.'; return }
    if (-not (Get-Module -ListAvailable -Name Microsoft.WinGet.Client)) {
        Write-Alert 'Install the structured winget module for a numbered menu: Install-Module Microsoft.WinGet.Client -Scope CurrentUser'
        winget upgrade
        return
    }
    Write-Action 'Checking for updates...'
    Import-Module Microsoft.WinGet.Client -ErrorAction Stop
    $n = 0
    $updates = @(Get-WinGetPackage | Where-Object IsUpdateAvailable | ForEach-Object {
            [pscustomobject]@{ Num = ++$n; Name = $_.Name; Id = $_.Id; Ver = $_.InstalledVersion; Avail = ($_.AvailableVersions | Select-Object -First 1); Source = $_.Source }
        })
    if ($updates.Count -eq 0) { Write-Success 'Everything is up to date.'; return }

    Write-Host "`n  $($script:Icon.Arrow) Available updates:" -ForegroundColor Cyan
    Write-Host ("  {0}{1,-4}{2,-34}{3,-16}{4,-16}{5}{6}" -f $script:A.Gray, '#', 'Package', 'Current', 'Available', 'Source', $script:A.R)
    Write-Host "  $($script:A.Gray)$($script:Icon.Line * 80)$($script:A.R)"
    foreach ($u in $updates) {
        $nm = if ($u.Name.Length -gt 31) { $u.Name.Substring(0, 30) + '~' } else { $u.Name }
        Write-Host ('  [{0}] {1,-32}{2,-16}{3}{4,-16}{5}{6}' -f $u.Num, $nm, $u.Ver, $script:A.Grn, $u.Avail, $script:A.R, $u.Source)
    }
    Write-Host "`n  [a] All | [1 2] Select | [q] Quit" -ForegroundColor Cyan
    $choice = (Read-Host '  Selection').Trim().ToLower()
    if (-not $choice -or $choice -eq 'q') { return }

    $ids = if ($choice -eq 'a') { $updates.Id }
    else { $want = [regex]::Matches($choice, '\d+') | ForEach-Object { [int]$_.Value }; ($updates | Where-Object { $_.Num -in $want }).Id }
    foreach ($id in $ids) {
        Write-Action "Updating: $id..."
        winget upgrade --id $id -e --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -ne 0) { Write-Alert "$id exited with code $LASTEXITCODE" }
    }
    Write-Success 'Update process finished.'
}
Set-Alias update Update-SystemPackage
Register-ProfileCommand 'SYSTEM' 'update' 'Pick winget upgrades from a menu'

function Update-ProfileDependency {
    Write-Action 'Syncing profile dependencies...'
    foreach ($m in 'Terminal-Icons', 'PSFzf') {
        if (-not (Get-Module -ListAvailable -Name $m)) { continue }
        try { Update-Module -Name $m -ErrorAction Stop; Write-Success "$m synced." }
        catch { Write-Alert "Skipped ${m}: $($_.Exception.Message)" }
    }
    foreach ($t in 'sigoden.Dufs', 'JanDeDobbeleer.OhMyPosh') {
        winget upgrade --id $t -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
        # 0 = upgraded, -1978335189 = already latest
        if ($LASTEXITCODE -in 0, -1978335189) { Write-Success "$t is current." } else { Write-Alert "${t}: winget exit code $LASTEXITCODE" }
    }
}
Set-Alias sync Update-ProfileDependency
Register-ProfileCommand 'SYSTEM' 'sync' 'Update modules + Oh My Posh/Dufs'

function Test-ProfileHealth {
    Write-Host "`n  $($script:A.Mag)$($script:Icon.Info) PROFILE HEALTH$($script:A.R)"
    $checks = @(
        @{ N = 'oh-my-posh'; Need = $true; Hint = 'winget install JanDeDobbeleer.OhMyPosh' }
        @{ N = 'git'; Need = $true; Hint = 'winget install Git.Git' }
        @{ N = 'winget'; Need = $true; Hint = 'Install "App Installer" from the Microsoft Store' }
        @{ N = 'dufs'; Need = $false; Hint = 'winget install sigoden.Dufs (srv)' }
        @{ N = 'rg'; Need = $false; Hint = 'winget install BurntSushi.ripgrep.MSVC (fast sf/grep)' }
        @{ N = 'fzf'; Need = $false; Hint = 'winget install junegunn.fzf' }
        @{ N = 'zoxide'; Need = $false; Hint = 'winget install ajeetdsouza.zoxide' }
    )
    foreach ($c in $checks) {
        if (Get-Command $c.N -ErrorAction SilentlyContinue) { Write-Success $c.N }
        elseif ($c.Need) { Write-Failure "$($c.N) missing - $($c.Hint)" }
        else { Write-Alert "$($c.N) optional - $($c.Hint)" }
    }
    foreach ($m in 'Terminal-Icons', 'PSFzf', 'Microsoft.WinGet.Client') {
        if (Get-Module -ListAvailable -Name $m) { Write-Success "module $m" } else { Write-Alert "module $m not installed (optional)" }
    }
    $themeOk = Test-Path -LiteralPath (Join-Path "$env:POSH_THEMES_PATH" "$($script:Config.ThemeName).omp.json")
    if ($themeOk) { Write-Success "theme $($script:Config.ThemeName)" } else { Write-Alert "theme $($script:Config.ThemeName) not found in POSH_THEMES_PATH" }
    $ep = Get-ExecutionPolicy
    if ($ep -in 'Restricted', 'AllSigned') { Write-Failure "ExecutionPolicy is $ep" } else { Write-Success "ExecutionPolicy $ep" }
    Write-Info "PSReadLine $((Get-Module PSReadLine).Version) | PowerShell $($PSVersionTable.PSVersion)"
    Write-Info "Profile load: $($script:ProfileTimer.ElapsedMilliseconds)ms total"
    foreach ($st in $script:StepTimes) { Write-Host ('      {0,6} ms  {1}' -f $st.Ms, $st.Step) }
    Write-Info 'If icons look like boxes, install a Nerd Font: oh-my-posh font install meslo  (or set SC_ASCII=1)'
    Write-Host ''
}
Set-Alias doctor Test-ProfileHealth
Register-ProfileCommand 'PROFILE' 'doctor' 'Check tools, modules, theme, policy'

# =============================================================================
# >>>  7. NETWORK UTILITIES                                                  <<<
# =============================================================================
function Get-PrimaryNetConfig {
    if (-not (Get-Command Get-NetRoute -ErrorAction SilentlyContinue)) { return }
    # Lowest route+interface metric wins, so a VPN/virtual adapter doesn't masquerade as the primary NIC.
    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
    if ($route) { Get-NetIPConfiguration -InterfaceIndex $route.InterfaceIndex -ErrorAction SilentlyContinue }
}

function Get-PublicIP {
    Write-Action 'Fetching public IP...'
    try { $ip = Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 5 -ErrorAction Stop }
    catch { Write-Failure 'Service unreachable.'; return }
    try { $ip | Set-Clipboard; Write-Success "Public IP: $ip (copied)" } catch { Write-Success "Public IP: $ip" }
}
Set-Alias ip Get-PublicIP

function Get-NetworkInfo {
    Write-Action 'Retrieving local network details...'
    $config = Get-PrimaryNetConfig
    if (-not $config) { Write-Alert 'No active gateway.'; return }
    $gw = $config.IPv4DefaultGateway.NextHop
    $neighbor = Get-NetNeighbor -IPAddress $gw -ErrorAction SilentlyContinue | Select-Object -First 1
    $mac = (Get-NetAdapter -InterfaceIndex $config.InterfaceIndex -ErrorAction SilentlyContinue).MacAddress
    Write-Host ''
    Write-Host "  $($script:Icon.Info) INTERFACE: $($config.InterfaceAlias)" -ForegroundColor Yellow
    Write-Host "  $($script:Icon.Arrow) Local:   $(($config.IPv4Address | Select-Object -First 1).IPAddress) [$mac]"
    Write-Host "  $($script:Icon.Arrow) Gateway: $gw [$($neighbor.LinkLayerAddress)]"
    Write-Host ''
}
Set-Alias mac Get-NetworkInfo
Register-ProfileCommand 'NETWORK' 'ip / mac' 'Public IP (copied) / local network info'

function Start-FileShare {
    [CmdletBinding()]
    param(
        [int]$Port = 5000,
        [Alias('f')][switch]$Full,
        [Alias('b')][switch]$Background,
        [switch]$LocalOnly,
        [switch]$Stop,
        [switch]$Force
    )
    if ($Stop) {
        $d = @(Get-Process -Name dufs -ErrorAction SilentlyContinue)
        if ($d.Count) { $d | Stop-Process -Force; Write-Success "Stopped $($d.Count) dufs process(es)." } else { Write-Info 'No dufs running.' }
        return
    }
    $dufs = Get-Command dufs -ErrorAction SilentlyContinue
    if (-not $dufs) { Write-Failure 'Dufs not found (winget install sigoden.Dufs).'; return }
    $here = $PWD.Path
    if (-not $Force -and ($here -eq $HOME -or [System.IO.Path]::GetPathRoot($here) -eq $here)) {
        Write-Failure "Refusing to share '$here' (home or drive root). Use -Force if you really mean it."
        return
    }

    $config = Get-PrimaryNetConfig
    $ip = if ($LocalOnly) { '127.0.0.1' } elseif ($config) { ($config.IPv4Address | Select-Object -First 1).IPAddress } else { '127.0.0.1' }
    $argList = @('.', '--port', "$Port", '--bind', $ip)
    $password = $null
    if ($Full) {
        # Upload/delete over the LAN must never be anonymous.
        $bytes = [byte[]]::new(9); [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
        $password = [Convert]::ToHexString($bytes).ToLower()
        $argList += @('--auth', "admin:$password@/:rw", '--allow-all')
    }

    Write-Host "`n  $($script:Icon.Info) SERVER ACTIVE" -ForegroundColor Cyan
    Write-Host "  $($script:Icon.Arrow) URL:    http://${ip}:$Port"
    Write-Host "  $($script:Icon.Arrow) Folder: $here"
    Write-Host "  $($script:Icon.Arrow) Access: $(if ($Full) { 'FULL (login required)' } else { 'READ-ONLY (anyone on this network can browse)' })"
    if ($Full) { Write-Host "  $($script:Icon.Arrow) Login:  admin / $password" -ForegroundColor Yellow }

    if ($Background) {
        $p = Start-Process -FilePath $dufs.Source -ArgumentList $argList -WorkingDirectory $here -WindowStyle Hidden -PassThru
        Write-Host "  $($script:Icon.Arrow) PID: $($p.Id)  (stop with: srv -Stop)" -ForegroundColor Green
    }
    else {
        Write-Host "  [ Press Ctrl+C to stop ]`n" -ForegroundColor DarkGray
        & $dufs.Source @argList
    }
}
Set-Alias srv Start-FileShare
Register-ProfileCommand 'NETWORK' 'srv [port] [-f] [-b] [-LocalOnly] [-Stop]' 'File server: read-only by default; -f adds uploads behind a random password'

# =============================================================================
# >>>  8. MANAGEMENT & HELP                                                  <<<
# =============================================================================
function Edit-Profile {
    $editor = $env:EDITOR
    if (-not $editor) { $editor = $env:VISUAL }
    if (-not $editor) { $editor = (Get-Command code, codium, notepad -ErrorAction SilentlyContinue | Select-Object -First 1).Source }
    if (-not $editor) { Write-Failure 'No editor found. Set $env:EDITOR.'; return }
    & $editor $PROFILE
}
Set-Alias ep Edit-Profile
Register-ProfileCommand 'PROFILE' 'ep' 'Edit profile'

# A function cannot reload the profile: dot-sourcing inside a function scopes every definition to that call.
function Update-Profile {
    Write-Info 'Run  . $PROFILE  at the prompt, or press Ctrl+Alt+R (a function cannot reload the session scope).'
}
Set-Alias rl Update-Profile
Register-ProfileCommand 'PROFILE' 'Ctrl+Alt+R  (or ". $PROFILE")' 'Reload profile in the current session'

function Update-ProfileScript {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Ref = 'main', [switch]$Force)
    $url = "https://raw.githubusercontent.com/$($script:Config.Repo)/$Ref/Microsoft.PowerShell_profile.ps1"
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "profile-$([guid]::NewGuid().ToString('N')).ps1"
    try {
        Write-Action "Fetching $Ref..."
        Invoke-WebRequest -Uri $url -OutFile $tmp -TimeoutSec 30 -ErrorAction Stop
        $errs = $null; $tokens = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($tmp, [ref]$tokens, [ref]$errs)
        if ($errs) { Write-Failure "Downloaded profile has syntax errors; aborting. ($($errs[0].Message))"; return }
        if ((Get-FileHash $tmp).Hash -eq (Get-FileHash -LiteralPath $PROFILE).Hash) { Write-Success 'Profile already up to date.'; return }
        $diff = @(Compare-Object (Get-Content -LiteralPath $PROFILE) (Get-Content -LiteralPath $tmp))
        Write-Info "$($diff.Count) differing line(s). Review: https://github.com/$($script:Config.Repo)/commits/$Ref"
        if (-not $Force -and -not (Confirm-Choice 'Replace your profile (a backup is kept)?')) { return }
        if (-not $PSCmdlet.ShouldProcess($PROFILE, 'Replace profile')) { return }
        $bak = "$PROFILE.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
        Copy-Item -LiteralPath $PROFILE -Destination $bak -Force
        Copy-Item -LiteralPath $tmp -Destination $PROFILE -Force
        Write-Success "Updated. Backup: $(Split-Path -Leaf $bak). Press Ctrl+Alt+R to reload."
    }
    catch { Write-Failure "Update failed: $($_.Exception.Message)" }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}
Set-Alias pup Update-ProfileScript
Register-ProfileCommand 'PROFILE' 'pup [-Ref tag]' 'Self-update profile (syntax-checked, backed up)'

function Show-ProfileHelp {
    $a = $script:A
    Write-Host "`n  $($a.Mag)$($script:Icon.Info) TERMINAL COMMAND CENTER$($a.R)"
    Write-Host "  $($a.Gray)$($script:Icon.Line * 55)$($a.R)"
    foreach ($g in ($script:CommandRegistry | Group-Object Group)) {
        Write-Host "  $($a.Mag)$($g.Name) $($script:Icon.Line * [math]::Max(3, 51 - $g.Name.Length))$($a.R)"
        foreach ($c in $g.Group) { Write-Host "   $($script:Icon.Arrow) $($a.Cyan)$($c.Usage)$($a.R)$($a.Gray) - $($c.Description)$($a.R)" }
        Write-Host ''
    }
    Write-Host "  $($a.Gray)$($script:Icon.Line * 55)$($a.R)"
    Write-Host "  $($a.Yel)Tip:$($a.R) use $($a.Cyan)-WhatIf$($a.R) for dry-runs on destructive commands.`n"
}
Set-Alias hh Show-ProfileHelp
Register-ProfileCommand 'PROFILE' 'hh' 'Show this menu'

# =============================================================================
# >>>  9. PROFILE LOAD COMPLETION                                             <<<
# =============================================================================
Add-ProfileLap 'function definitions'
$script:ProfileTimer.Stop()
if ($script:Config.ShowLoadTime) {
    Write-Info "Profile loaded in $($script:ProfileTimer.ElapsedMilliseconds)ms"
    foreach ($st in $script:StepTimes) { Write-Host ('      {0,6} ms  {1}' -f $st.Ms, $st.Step) }
}
