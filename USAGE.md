# Supercharged Terminal — usage and reference

Detailed documentation for the profile and installer. Start with the [README](README.md) for the overview, quick start, requirements and first run; this file covers every option and command, plus updating, troubleshooting and limitations.

## Table of contents

- [Supercharged Terminal — usage and reference](#supercharged-terminal--usage-and-reference)
  - [Table of contents](#table-of-contents)
  - [Installation in detail](#installation-in-detail)
    - [Parameters](#parameters)
    - [Dry run](#dry-run)
    - [What the installer protects](#what-the-installer-protects)
  - [Command reference](#command-reference)
    - [Navigation and filesystem](#navigation-and-filesystem)
    - [Git](#git)
    - [System](#system)
    - [Network](#network)
    - [Profile management](#profile-management)
  - [Keyboard shortcuts](#keyboard-shortcuts)
  - [Configuration](#configuration)
    - [Environment variables](#environment-variables)
    - [Changing the theme](#changing-the-theme)
    - [Your own customizations](#your-own-customizations)
    - [Behavior worth knowing](#behavior-worth-knowing)
    - [File locations](#file-locations)
  - [Updating and uninstalling](#updating-and-uninstalling)
    - [Update the profile](#update-the-profile)
    - [Uninstall](#uninstall)
  - [Troubleshooting](#troubleshooting)
  - [Security notes](#security-notes)
  - [Known limitations](#known-limitations)

## Installation in detail

The presets and the download command are in the [README](README.md#installation). Exit code: `0` on success, `1` if any step failed. When the installer runs from a file the process exits with that code; when it runs through the scriptblock one-liner it sets `$LASTEXITCODE` instead, so your terminal stays open.

### Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Ref` | string | `main` | Branch, tag or commit SHA to download the profile from. |
| `-ProfileSha256` | string | none | Abort unless the downloaded profile has this SHA-256. |
| `-Extras` | string[] | none | Any of `git`, `ripgrep`, `fzf`, `zoxide`, or `all`. |
| `-InstallFont` | switch | off | Install the Meslo Nerd Font through Oh My Posh. |
| `-AllThemes` | switch | off | Download the whole Oh My Posh theme pack instead of just the two themes the profile uses. |
| `-ThemesDir` | string | `%LOCALAPPDATA%\Programs\oh-my-posh\themes` | Theme folder. If you change it, `POSH_THEMES_PATH` is set for your user so the profile finds it. |
| `-KeepBackups` | int (0-50) | `5` | Profile backups to keep after an install. |
| `-Uninstall` | switch | off | Restore the newest profile backup, or remove the profile if there is none. |
| `-WhatIf` | switch | off | Dry run. See below. |

### Dry run

`-WhatIf` reports what would happen without changing your machine.

| Skipped (reported as "would ...") | Still performed (read-only or needed to report accurately) |
|---|---|
| winget installs | GitHub connectivity check |
| Theme download and `POSH_THEMES_PATH` change | `winget list` lookups for already-installed packages |
| PowerShell module installs | Downloading the profile to a temp folder, syntax-checking it and printing its SHA-256 |
| Font install | Creating a temp folder and the log file |
| Profile backup, replace and backup pruning | |
| `-Uninstall` restore/removal | |

If PowerShell 7 is not installed yet, a dry run cannot continue past the package step (the module, syntax-check and profile-path steps need it). It says so and stops.

### What the installer protects

- Every download goes to a temp file and is validated (JSON for themes, a PowerShell parse check for the profile, your optional hash) **before** anything is replaced.
- An unchanged profile is not rewritten and no backup is made.
- A changed profile is backed up first as `Microsoft.PowerShell_profile.ps1.<yyyyMMdd-HHmmss>.bak` in the same folder, and old backups beyond `-KeepBackups` are pruned.
- Failures are collected and listed at the end; the full log is at `%TEMP%\pwsh_setup.log`.

## Command reference

All commands are listed by `hh`. Commands that change things support `-WhatIf`: `gup`, `gnew`, `grem`, `clh`, `kp`, `mdc`/`take`, `touch`, `unblock` and `pup`.

### Navigation and filesystem

| Command | Syntax | Description |
|---|---|---|
| `mdc`, `take` | `mdc <path>` | Create a directory and change into it. |
| `touch` | `touch <file>...` | Create files or update their timestamps. Accepts several paths. |
| `sf` | `sf <pattern> [path] [-l] [-c] [-d N] [-IncludeAll]` | Search file contents. `-l` literal text, `-c` case-sensitive, `-d` max depth, `-IncludeAll` search everything. |
| `ds` | `ds [path] [-n N]` | Size of the biggest immediate children (default top 10) with a percentage bar. |
| `unblock` | `unblock [path] [-r] [-d N]` | Remove the "downloaded from the internet" mark. `-r` recurse, `-d` limit depth. |
| `..`, `...` | `..` | Go up one or two levels. |
| `cpath` | `cpath` | Copy the current directory path to the clipboard. |

**How `sf` searches.** With ripgrep installed it uses `rg`: respects `.gitignore`, includes hidden files (except `.git`) and uses smart-case unless you pass `-c`. Without ripgrep it uses a built-in walker that is case-insensitive by default and skips:

- directories: `.git`, `node_modules`, `.next`, `bin`, `obj`, `dist`, `build`, `vendor`, `.cache`, `.venv`, `venv`, `env`, `__pycache__`, `.mypy_cache`, `target`
- binary-style extensions (executables, images, archives, fonts, media, `.pdf`, `.class`, `.jar`, and similar)
- files larger than 10 MB

`-IncludeAll` turns these skips off (with ripgrep it also ignores `.gitignore`).

### Git

| Command | Syntax | Description |
|---|---|---|
| `gst` | `gst` | `git status`. |
| `gpl` | `gpl` | `git pull`. |
| `gdf` | `gdf` | `git diff`. |
| `glo` | `glo [args]` | Last 10 commits as a decorated graph. |
| `gco` | `gco <branch>` | `git checkout`. |
| `gup` | `gup <message...> [-Force]` | Stage everything, commit, pull with rebase, push. |
| `gnew` | `gnew <url> [-Force]` | `git init`, first commit on `main`, add `origin`, push. |
| `gcl` | `gcl <url> [git args]` | Clone and change into the new folder. |
| `grem` | `grem` | Delete the `.git` folder (history is lost; asks for confirmation). |

**`gup` in detail.** The message can be several words without quotes (`gup fix the build`). It runs `git add -A`, commits if there is anything to commit, then `git pull --rebase` and `git push`. If the branch has no upstream it pushes with `-u origin <branch>`. A rebase conflict stops the sync and leaves the repo mid-rebase for you to resolve.

Before committing, `gup` blocks files that look like secrets and unstages everything (`-Force` overrides):

- `.env` and `.env.*` variants (but not `.env.example`, `.env.sample`, `.env.template`)
- `id_rsa`, `id_ed25519`, `id_ecdsa`
- `*.pem`, `*.pfx`, `*.p12`, `*.key`
- `credentials` and `credentials.json`, `.npmrc`, and `secret.*` / `secrets.*`

This is a filename check only. It does not scan file contents.

`gnew` warns when the folder has no `.gitignore` and asks before continuing (unless `-Force`).

### System

| Command | Syntax | Description |
|---|---|---|
| `kp` | `kp <port\|pid\|name> [-Force]` | Kill by port, PID or name. |
| `ports` | `ports [port\|name]` | List listening TCP ports with the owning process. |
| `wh` | `wh <cmd> [-a]` | Show where a command comes from; `-a` lists every match. |
| `which` | `which <cmd>` | Show a command's name, source and type. |
| `grep` | `grep <args>` | Uses ripgrep if installed, otherwise `Select-String`. Works with piped input. |
| `clh` | `clh` | Clear history (in memory and the saved file). Asks for confirmation. |
| `admin` | `admin [command]` | Open an elevated PowerShell 7 in the current folder, optionally running a command. |
| `update` | `update` | Pick winget upgrades from a numbered menu. |
| `sync` | `sync` | Update `Terminal-Icons` and `PSFzf` (if installed), Dufs and Oh My Posh. |
| `doctor` | `doctor` | Check tools, modules, theme, execution policy and versions. |

**`kp` in detail.** A number is treated as a port first; if nothing listens on it, as a PID. A name matches any process containing that text. It never touches your own shell or core Windows processes (`System`, `svchost`, `explorer`, `lsass`, `csrss`, and similar), and it asks before killing more than one match unless `-Force`.

**`update` in detail.** The numbered menu uses the `Microsoft.WinGet.Client` module, which the installer sets up. If it is missing (for example after a manual install), `update` falls back to showing `winget upgrade` and prints the command to install it: `Install-Module Microsoft.WinGet.Client -Scope CurrentUser`.

**`doctor` in detail.** Missing required tools (Oh My Posh, git, winget) are reported as failures. Optional tools (Dufs, ripgrep, fzf, zoxide) and modules (`Terminal-Icons`, `PSFzf`, `Microsoft.WinGet.Client`) are reported as warnings. It also checks the theme file and execution policy and prints a Nerd Font hint; it cannot detect whether your terminal font is set.

### Network

| Command | Syntax | Description |
|---|---|---|
| `ip` | `ip` | Fetch your public IP and copy it to the clipboard. |
| `mac` | `mac` | Show the primary interface, local IP, gateway and MAC addresses. |
| `srv` | `srv [port] [-f] [-b] [-LocalOnly] [-Stop] [-Force]` | Share the current folder with Dufs. |

**`srv` in detail.**

- **Read-only by default** (port 5000). Anyone who can reach your machine on that address can browse the folder, so use it on trusted networks.
- **`-f`** enables uploads and deletes behind a login (`admin` with a random password printed once).
- It binds to your primary LAN address only. `-LocalOnly` binds to `127.0.0.1` instead.
- **`-b`** runs it hidden in the background; `srv -Stop` stops every running `dufs`.
- It refuses to share your home folder or a drive root unless you pass `-Force`.
- Windows Firewall may ask to allow `dufs` the first time.

### Profile management

| Command | Syntax | Description |
|---|---|---|
| `hh` | `hh` | Show the command menu. |
| `ep` | `ep` | Edit the profile in `$env:EDITOR`, `$env:VISUAL`, VS Code, VSCodium or Notepad (first one found). |
| `rl` | `rl` | Prints how to reload. A function cannot reload the session, so use Ctrl+Alt+R or `. $PROFILE`. |
| `pup` | `pup [-Ref <ref>] [-Force]` | Self-update the profile (see [Updating](#updating-and-uninstalling)). |

## Keyboard shortcuts

| Keys | Action |
|---|---|
| `Ctrl+Alt+R` | Reload the profile in the current session. |
| `Tab` | Menu-style completion. |
| `Up` / `Down` | Search history for the text already typed. |
| `Ctrl+T` / `Ctrl+R` | fzf file picker / fzf history search (when `fzf` and `PSFzf` are installed; active just after the first prompt). |

## Configuration

### Environment variables

| Variable | Value | Effect |
|---|---|---|
| `PROFILE_TIMING` | `1` | Print the profile load time at startup, broken down by step. |
| `SC_ASCII` | `1` | ASCII icons instead of Nerd Font glyphs. |
| `NO_COLOR` | any | Disable colors. |
| `PROFILE_FORCE_LOAD` | any | Load the profile even in a non-interactive session (useful for testing). |
| `POSH_THEMES_PATH` | folder | Where the profile looks for Oh My Posh themes. |
| `EDITOR`, `VISUAL` | command | Editor used by `ep`. |

Set one for the current session with `$env:SC_ASCII = '1'`, or persistently with `[Environment]::SetEnvironmentVariable('SC_ASCII', '1', 'User')`.

### Changing the theme

The theme names live in the `$script:Config` block near the top of the profile. Run `ep`, change `ThemeName` (and optionally `FallbackName`) to any `*.omp.json` in your themes folder, then press `Ctrl+Alt+R`. Use `-AllThemes` at install time to get the full theme pack.

### Your own customizations

`pup` replaces the profile file (after making a backup), so edits made directly in it are lost on update. Put personal additions in `$PROFILE.CurrentUserAllHosts` instead, which PowerShell loads before this profile and `pup` never touches.

### Behavior worth knowing

- **Non-interactive sessions skip the profile.** For `pwsh -c ...`, redirected output, `-NonInteractive` and similar, it returns immediately. This keeps scripts fast and their output clean.
- **Startup is kept light.** `Terminal-Icons` and `PSFzf` load when the shell first goes idle (right after the first prompt), so the fzf shortcuts become active a moment later. The zoxide init script is cached and refreshed only when `zoxide.exe` changes.
- **History hygiene.** Lines containing things like `password`, `token`, `api_key`, `secret`, `bearer ...`, `ghp_...` or `sk-...` are not saved to the history file. They remain available with Up-arrow for the current session. This is a best-effort pattern match, not a guarantee.

### File locations

| What | Where |
|---|---|
| Profile | `$PROFILE` (PowerShell 7, current user, current host) |
| Profile backups | Same folder, `Microsoft.PowerShell_profile.ps1.<yyyyMMdd-HHmmss>.bak` |
| Themes | `%LOCALAPPDATA%\Programs\oh-my-posh\themes` (or `-ThemesDir`) |
| Cached init scripts | `%LOCALAPPDATA%\pwsh-profile-cache` |
| Installer log | `%TEMP%\pwsh_setup.log` |

## Updating and uninstalling

### Update the profile

```powershell
pup              # latest from main
pup -Ref v2.0.0  # a specific tag or commit (use one that exists in the repo)
```

`pup` downloads the file, refuses it if it does not parse, tells you how many lines differ, asks before replacing (skip with `-Force`), and keeps a timestamped backup. Press `Ctrl+Alt+R` afterwards. Note that `pup` backups are not pruned automatically; delete old `.bak` files yourself. Update the tools and modules with `sync` and `update`.

### Uninstall

```powershell
.\install.ps1 -Uninstall
```

This restores the newest profile backup, or removes the profile if no backup exists. It is **profile-only** and leaves everything else in place. It still checks GitHub connectivity first. To remove the rest yourself:

```powershell
winget uninstall JanDeDobbeleer.OhMyPosh
winget uninstall sigoden.Dufs
Uninstall-Module Terminal-Icons        # and PSFzf, if installed
Remove-Item "$env:LOCALAPPDATA\pwsh-profile-cache" -Recurse
[Environment]::SetEnvironmentVariable('POSH_THEMES_PATH', $null, 'User')   # only if you used -ThemesDir
```

Git, ripgrep, fzf, zoxide, PowerShell 7 and the font can be removed through *Settings > Apps* or `winget uninstall` if you no longer want them.

## Troubleshooting

**Nothing changed after installing.** You are probably in Windows PowerShell 5.1. Open PowerShell 7 and make it your terminal's default profile (see [After installing](README.md#after-installing)).

**Icons show as boxes.** Install a Nerd Font (`oh-my-posh font install meslo`) and select it in your terminal, or set `SC_ASCII=1`.

**The profile does not load (execution policy).**

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser
```

**`pwsh` was not found after installation.** The current window has a stale `PATH`. Open a new terminal and re-run the installer; it skips what is already installed.

**Hash mismatch.** The installer refused the download because it did not match `-ProfileSha256`. Check that `-Ref` is the tag or commit you took the hash from.

**Installation fails.** Read the log, then check winget and connectivity:

```powershell
notepad $env:TEMP\pwsh_setup.log
winget --version
Test-NetConnection raw.githubusercontent.com -Port 443
```

Behind a proxy, module installs (PowerShell Gallery) and winget need proxy access too.

**Startup feels slow.** Set `PROFILE_TIMING=1` (or run `doctor`) to see how long each step took. Compare with `pwsh -NoProfile`: if that is fast but a normal start is not, the cost is in a profile file. PowerShell also loads other profiles (`$PROFILE | Select-Object *` lists them), and antivirus scanning, OneDrive-redirected Documents or a slow entry in `PATH` can add seconds on their own.

**`srv` is not reachable from another device.** Allow `dufs` in Windows Firewall, and check you are not using `-LocalOnly`.

## Security notes

- The profile runs in **every** interactive PowerShell session. Pin `-Ref` to a tag or commit and use `-ProfileSha256` if you want to control exactly what gets installed, and read the script before running it.
- `gup` blocks secret-looking **filenames**; it does not inspect contents. Review what you commit.
- `srv` exposes a folder to your network. Prefer `-LocalOnly` on untrusted networks, and never use `-Force` on your home folder or a drive root.
- No installer step runs elevated by default; only the packages that need it (such as PowerShell 7) trigger UAC.

## Known limitations

- Windows only. Several commands depend on Windows networking and process cmdlets.
- `-Uninstall` removes only the profile.
- `pup` overwrites local edits to the profile (a backup is kept) and does not prune its backups.
- Without ripgrep, `sf` uses the skip lists described above.
- `-WhatIf` cannot go beyond the package step if PowerShell 7 is not installed yet.
- `rl` cannot reload the session on its own; use `Ctrl+Alt+R`.
