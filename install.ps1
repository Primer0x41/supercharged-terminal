<#
.SYNOPSIS
    Supercharged-Terminal installer (v2) - works from Windows PowerShell 5.1 or PowerShell 7.

.DESCRIPTION
    Installs PowerShell 7, Oh My Posh, Dufs (+ optional extras), the Terminal-Icons and Microsoft.WinGet.Client modules,
    the Oh My Posh themes the profile needs, and the profile itself.

    Design notes
      * No forced elevation. winget raises UAC only for packages that need it, so the profile and
        modules always land in the *current* user's profile (not an admin account's).
      * Parses on Windows PowerShell 5.1 (no `??`, `?:`, `#requires 7.2`) so it can bootstrap pwsh.
      * Every download goes to a temp file, is validated (size / JSON / PowerShell AST / optional SHA-256)
        and only then replaces the real file. A failed download can never wipe a working profile.
      * Idempotent: unchanged profile => no backup, no rewrite. Old backups are pruned.

.PARAMETER Ref
    Git ref (branch, tag or commit SHA) to install from. Pin a commit/tag for reproducible installs.
.PARAMETER ProfileSha256
    Optional expected SHA-256 of the profile; the install aborts if it does not match.
.PARAMETER Extras
    Optional tools: git, ripgrep, fzf, zoxide, or 'all'. (The profile uses them when present.)
.PARAMETER InstallFont
    Install a Nerd Font (Meslo) through Oh My Posh. The profile's icons need one.
.PARAMETER AllThemes
    Download the full Oh My Posh theme pack instead of only the two themes the profile uses.
.PARAMETER ThemesDir
    Where themes live. If you change it, POSH_THEMES_PATH is set (User scope) so the profile finds it.
.PARAMETER Uninstall
    Restore the newest profile backup (or remove the profile if there is none).

.EXAMPLE
    # One-liner (supports parameters, unlike `irm | iex`):
    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Primer0x41/supercharged-terminal/main/install.ps1))) -Extras all -InstallFont

.EXAMPLE
    .\install.ps1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Ref = 'main',
    [string]$ProfileSha256,
    [ValidateSet('git', 'ripgrep', 'fzf', 'zoxide', 'all')][string[]]$Extras = @(),
    [switch]$InstallFont,
    [switch]$AllThemes,
    [string]$ThemesDir = (Join-Path $env:LOCALAPPDATA 'Programs\oh-my-posh\themes'),
    [switch]$Uninstall,
    [ValidateRange(0, 50)][int]$KeepBackups = 5
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is dramatically faster without the progress UI
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

# -----------------------------------------------------------------------------
# Config
# -----------------------------------------------------------------------------
$Repo = 'Primer0x41/supercharged-terminal'
$RawBase = "https://raw.githubusercontent.com/$Repo/$Ref"
$OmpThemesRaw = 'https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes'
$RequiredThemes = @('montys.omp.json', 'jandedobbeleer.omp.json')   # primary + fallback used by the profile
$LogFile = Join-Path ([IO.Path]::GetTempPath()) 'pwsh_setup.log'

# winget exit codes that mean "nothing to do" (0x8A15002B no applicable update, 0x8A150061 already installed).
# Worth re-verifying against the winget docs if Microsoft changes them.
$WingetOkCodes = @(0, -1978335189, -1978335135)

$Core = @(
    @{ Id = 'Microsoft.PowerShell'; Name = 'PowerShell 7' }
    @{ Id = 'JanDeDobbeleer.OhMyPosh'; Name = 'Oh My Posh' }
    @{ Id = 'sigoden.Dufs'; Name = 'Dufs file server' }
)
$ExtraMap = @{
    git     = @{ Id = 'Git.Git'; Name = 'Git' }
    ripgrep = @{ Id = 'BurntSushi.ripgrep.MSVC'; Name = 'ripgrep' }
    fzf     = @{ Id = 'junegunn.fzf'; Name = 'fzf' }
    zoxide  = @{ Id = 'ajeetdsouza.zoxide'; Name = 'zoxide' }
}

$script:Failures = New-Object System.Collections.Generic.List[string]

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------
function Write-Log {
    param([string]$Msg, [ValidateSet('INFO', 'OK', 'WARN', 'FAIL', 'DIM', 'STEP')][string]$Level = 'INFO')
    $style = @{
        INFO = @('i', 'White'); OK = @('+', 'Green'); WARN = @('!', 'Yellow')
        FAIL = @('-', 'Red'); DIM = @('.', 'DarkGray'); STEP = @('>', 'Cyan')
    }[$Level]
    Write-Host "[$($style[0])] $Msg" -ForegroundColor $style[1]
    Add-Content -Path $LogFile -Value ('[{0}] [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Msg)
}

function Add-Failure { param([string]$What) $script:Failures.Add($What); Write-Log "$What failed." 'FAIL' }

function Get-RemoteFile {
    param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$OutFile)
    Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
    if (-not (Test-Path -LiteralPath $OutFile) -or (Get-Item -LiteralPath $OutFile).Length -eq 0) {
        throw "Downloaded file is empty: $Url"
    }
}

# Run a native command without 5.1's "stderr becomes a terminating error" behaviour, return its stdout.
function Invoke-Native {
    param([Parameter(Mandatory)][string]$Exe, [string[]]$Arguments = @())
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & $Exe @Arguments 2>&1 } finally { $ErrorActionPreference = $prev }
    return , @($out)
}

function Test-WingetInstalled {
    param([string]$Id)
    $null = Invoke-Native winget @('list', '--id', $Id, '-e', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
    return ($LASTEXITCODE -eq 0)
}

function Install-WingetPackage {
    param([Parameter(Mandatory)][string]$Id, [Parameter(Mandatory)][string]$Name)
    if (Test-WingetInstalled $Id) { Write-Log "$Name already installed." 'DIM'; return }
    if ($WhatIfPreference) { Write-Log "[WhatIf] would install $Name ($Id)" 'INFO'; return }
    Write-Log "Installing $Name..." 'STEP'
    $null = Invoke-Native winget @('install', '--id', $Id, '-e', '--source', 'winget',
        '--accept-package-agreements', '--accept-source-agreements', '--silent', '--disable-interactivity')
    if ($WingetOkCodes -contains $LASTEXITCODE) { Write-Log "$Name installed." 'OK' }
    else { Add-Failure "$Name install (winget exit code $LASTEXITCODE)" }
}

function Resolve-Pwsh {
    $cmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    # PATH of this session is stale right after winget installs PowerShell, so probe the usual spots.
    foreach ($p in @("$env:ProgramFiles\PowerShell\7\pwsh.exe", "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Invoke-Pwsh {
    param([string]$Pwsh, [string]$Command)
    $out = Invoke-Native $Pwsh @('-NoProfile', '-NonInteractive', '-Command', $Command)
    return $out
}

function Test-PowerShellSyntax {
    # Parses a file with PowerShell 7's own parser (the profile targets 7.2+, not 5.1).
    param([string]$Pwsh, [string]$File)
    $env:SC_CHECK_FILE = $File
    try {
        $out = Invoke-Pwsh $Pwsh '$e=$null;$t=$null;[void][System.Management.Automation.Language.Parser]::ParseFile($env:SC_CHECK_FILE,[ref]$t,[ref]$e); if($e){$e|ForEach-Object{$_.Message}; exit 1}'
        return @{ Ok = ($LASTEXITCODE -eq 0); Detail = ($out -join '; ') }
    }
    finally { Remove-Item Env:\SC_CHECK_FILE -ErrorAction SilentlyContinue }
}

function Install-PwshModule {
    param([string]$Pwsh, [string]$Name)
    if ($WhatIfPreference) { Write-Log "[WhatIf] would ensure module $Name" 'INFO'; return }
    $env:SC_MODULE = $Name
    try {
        $out = Invoke-Pwsh $Pwsh 'if (Get-Module -ListAvailable -Name $env:SC_MODULE) { "present" } else { Install-Module -Name $env:SC_MODULE -Scope CurrentUser -Repository PSGallery -Force -AllowClobber -ErrorAction Stop; "installed" }'
        if ($LASTEXITCODE -ne 0) { Add-Failure "Module $Name ($($out -join ' '))"; return }
        if ($out -contains 'installed') { Write-Log "Module $Name installed." 'OK' } else { Write-Log "Module $Name already present." 'DIM' }
    }
    finally { Remove-Item Env:\SC_MODULE -ErrorAction SilentlyContinue }
}

function Get-StableHash { param([string]$Path) (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
Set-Content -Path $LogFile -Value ''
Write-Host ''
Write-Host '=====================================================' -ForegroundColor Magenta
Write-Host '   Supercharged Terminal - Installer                 ' -ForegroundColor Magenta
Write-Host '=====================================================' -ForegroundColor Magenta
Write-Host ''

$tempDir = Join-Path ([IO.Path]::GetTempPath()) ('sc-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $tempDir -Force

try {
    if ($env:OS -ne 'Windows_NT') { throw 'This installer targets Windows.' }

    if ($Ref -eq 'main') {
        Write-Log "Installing from moving branch 'main'. Use -Ref <tag|commit> (and -ProfileSha256) to pin what runs in every shell." 'WARN'
    }

    # --- Preflight -----------------------------------------------------------
    Write-Log 'Checking connectivity to GitHub...' 'STEP'
    try { $null = Invoke-WebRequest -Uri 'https://raw.githubusercontent.com' -Method Head -UseBasicParsing -TimeoutSec 10 }
    catch { throw "Cannot reach raw.githubusercontent.com: $($_.Exception.Message)" }

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget not found. Install 'App Installer' from the Microsoft Store: ms-windows-store://pdp/?productid=9NBLGGH4NNS1"
    }

    # --- Uninstall path ------------------------------------------------------
    # (needs pwsh only to learn the profile path, so resolve it first)
    $Pwsh = Resolve-Pwsh

    # --- 1. Packages ---------------------------------------------------------
    if (-not $Uninstall) {
        $wanted = @($Core)
        $extraKeys = if ($Extras -contains 'all') { $ExtraMap.Keys } else { $Extras }
        foreach ($k in $extraKeys) { $wanted += $ExtraMap[$k] }
        foreach ($pkg in $wanted) { Install-WingetPackage -Id $pkg.Id -Name $pkg.Name }

        $Pwsh = Resolve-Pwsh
    }
    if (-not $Pwsh) {
        if ($WhatIfPreference) { Write-Log '[WhatIf] PowerShell 7 not installed yet; skipping steps that need it.' 'WARN'; return }
        throw 'PowerShell 7 (pwsh) was not found after installation. Open a new terminal and re-run.'
    }
    Write-Log "Using $Pwsh" 'DIM'

    $profileLine = Invoke-Pwsh $Pwsh '$PROFILE.CurrentUserCurrentHost' | Select-Object -Last 1
    $ProfilePath = "$profileLine".Trim()
    if (-not $ProfilePath) { throw 'Could not determine the PowerShell 7 profile path.' }
    $ProfileDir = Split-Path -Parent $ProfilePath

    if ($Uninstall) {
        $bak = Get-ChildItem -LiteralPath $ProfileDir -Filter ((Split-Path -Leaf $ProfilePath) + '.*.bak') -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($bak) {
            if ($PSCmdlet.ShouldProcess($ProfilePath, "Restore $($bak.Name)")) {
                Copy-Item -LiteralPath $bak.FullName -Destination $ProfilePath -Force
                Write-Log "Restored $($bak.Name)." 'OK'
            }
        }
        elseif (Test-Path -LiteralPath $ProfilePath) {
            if ($PSCmdlet.ShouldProcess($ProfilePath, 'Remove profile')) {
                Remove-Item -LiteralPath $ProfilePath -Force
                Write-Log 'No backup found; profile removed.' 'OK'
            }
        }
        else { Write-Log 'Nothing to uninstall.' 'DIM' }
        return
    }

    # --- 2. Themes -----------------------------------------------------------
    Write-Log 'Syncing Oh My Posh themes...' 'STEP'
    try {
        if ($WhatIfPreference) { Write-Log "[WhatIf] would sync themes into $ThemesDir" 'INFO' }
        else {
            $null = New-Item -ItemType Directory -Path $ThemesDir -Force
            if ($AllThemes) {
                $zip = Join-Path $tempDir 'themes.zip'
                Get-RemoteFile 'https://github.com/JanDeDobbeleer/oh-my-posh/releases/latest/download/themes.zip' $zip
                Expand-Archive -LiteralPath $zip -DestinationPath $ThemesDir -Force
            }
            else {
                foreach ($t in $RequiredThemes) {
                    $tmp = Join-Path $tempDir $t
                    Get-RemoteFile "$OmpThemesRaw/$t" $tmp
                    $null = Get-Content -LiteralPath $tmp -Raw | ConvertFrom-Json   # throws on bad JSON
                    Copy-Item -LiteralPath $tmp -Destination (Join-Path $ThemesDir $t) -Force
                }
            }
            Write-Log 'Themes synchronized.' 'OK'
            $default = Join-Path $env:LOCALAPPDATA 'Programs\oh-my-posh\themes'
            if ($ThemesDir -ne $default) {
                [Environment]::SetEnvironmentVariable('POSH_THEMES_PATH', $ThemesDir, 'User')
                Write-Log "POSH_THEMES_PATH set to $ThemesDir (User scope)." 'DIM'
            }
        }
    }
    catch { Write-Log "Theme sync failed ($($_.Exception.Message)); the profile will fall back to Oh My Posh defaults." 'WARN' }

    # --- 3. Modules (installed through pwsh so they land in pwsh's module path) -
    Write-Log 'Ensuring PowerShell modules...' 'STEP'
    $modules = @('Terminal-Icons', 'Microsoft.WinGet.Client')   # the second powers the numbered `update` menu
    if (($Extras -contains 'fzf') -or ($Extras -contains 'all')) { $modules += 'PSFzf' }
    foreach ($m in $modules) { Install-PwshModule -Pwsh $Pwsh -Name $m }

    # --- 4. Nerd Font --------------------------------------------------------
    if ($InstallFont) {
        $omp = Get-Command oh-my-posh -ErrorAction SilentlyContinue
        $ompExe = if ($omp) { $omp.Source } else { Join-Path $env:LOCALAPPDATA 'Programs\oh-my-posh\bin\oh-my-posh.exe' }
        if ($WhatIfPreference) { Write-Log '[WhatIf] would install Meslo Nerd Font' 'INFO' }
        elseif (Test-Path -LiteralPath $ompExe) {
            Write-Log 'Installing Meslo Nerd Font...' 'STEP'
            $null = Invoke-Native $ompExe @('font', 'install', 'meslo')
            if ($LASTEXITCODE -eq 0) { Write-Log 'Font installed - select "MesloLGM Nerd Font" in your terminal profile.' 'OK' }
            else { Add-Failure 'Nerd Font install' }
        }
        else { Write-Log 'oh-my-posh not found yet; open a new terminal and run: oh-my-posh font install meslo' 'WARN' }
    }

    # --- 5. Profile ----------------------------------------------------------
    Write-Log "Installing profile -> $ProfilePath" 'STEP'
    $tmpProfile = Join-Path $tempDir 'profile.ps1'
    Get-RemoteFile "$RawBase/Microsoft.PowerShell_profile.ps1" $tmpProfile

    $syntax = Test-PowerShellSyntax -Pwsh $Pwsh -File $tmpProfile
    if (-not $syntax.Ok) { throw "Downloaded profile failed to parse: $($syntax.Detail)" }

    $newHash = Get-StableHash $tmpProfile
    Write-Log "Profile SHA-256: $newHash" 'DIM'
    if ($ProfileSha256 -and ($newHash -ne $ProfileSha256.Trim())) {
        throw "Profile hash mismatch (expected $ProfileSha256). Refusing to install."
    }

    $null = New-Item -ItemType Directory -Path $ProfileDir -Force
    $unchanged = (Test-Path -LiteralPath $ProfilePath) -and ((Get-StableHash $ProfilePath) -eq $newHash)
    if ($unchanged) { Write-Log 'Profile already up to date.' 'DIM' }
    elseif ($PSCmdlet.ShouldProcess($ProfilePath, 'Install profile')) {
        if (Test-Path -LiteralPath $ProfilePath) {
            $bak = "$ProfilePath.$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
            Copy-Item -LiteralPath $ProfilePath -Destination $bak -Force
            Write-Log "Backup created: $(Split-Path -Leaf $bak)" 'DIM'
        }
        Copy-Item -LiteralPath $tmpProfile -Destination $ProfilePath -Force
        Write-Log 'Profile installed.' 'OK'

        Get-ChildItem -LiteralPath $ProfileDir -Filter ((Split-Path -Leaf $ProfilePath) + '.*.bak') -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -Skip $KeepBackups |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    # --- 6. Post-checks ------------------------------------------------------
    $policy = ((Invoke-Pwsh $Pwsh 'Get-ExecutionPolicy') | Select-Object -Last 1)
    if ("$policy" -match 'Restricted|AllSigned') {
        Write-Log "Execution policy is '$policy' - the profile will not load. Fix: Set-ExecutionPolicy RemoteSigned -Scope CurrentUser" 'WARN'
    }
    if (-not $InstallFont) {
        Write-Log 'Icons need a Nerd Font. Re-run with -InstallFont, or: oh-my-posh font install meslo' 'INFO'
    }
}
catch {
    Add-Failure $_.Exception.Message
}
finally {
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
if ($script:Failures.Count -eq 0) {
    Write-Host '=====================================================' -ForegroundColor Green
    Write-Host '   Done. Open a new terminal to load the profile.    ' -ForegroundColor Green
    Write-Host '=====================================================' -ForegroundColor Green
}
else {
    Write-Host '=====================================================' -ForegroundColor Red
    Write-Host "   Finished with $($script:Failures.Count) problem(s):" -ForegroundColor Red
    $script:Failures | ForEach-Object { Write-Host "    - $_" -ForegroundColor Red }
    Write-Host '=====================================================' -ForegroundColor Red
}
Write-Host "   Log: $LogFile" -ForegroundColor DarkGray

# `exit` would close the user's terminal when this runs via a scriptblock/iex, so only exit when run as a file.
$code = if ($script:Failures.Count -eq 0) { 0 } else { 1 }
if ($PSCommandPath) { exit $code } else { $global:LASTEXITCODE = $code }
