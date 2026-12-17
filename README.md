<p align="center">
  <img src="assets/banner.svg" alt="Supercharged Terminal for PowerShell" width="100%">
</p>

<p align="center">
  <a href="https://opensource.org/licenses/MIT"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue?style=flat-square"></a>
  <a href="https://learn.microsoft.com/powershell"><img alt="PowerShell 7.2+" src="https://img.shields.io/badge/PowerShell-7.2%2B-5A9FD4?logo=powershell&logoColor=white&style=flat-square"></a>
  <a href="https://ohmyposh.dev"><img alt="Oh My Posh" src="https://img.shields.io/badge/Oh_My_Posh-prompt-ff7f00?style=flat-square"></a>
  <img alt="Platform: Windows" src="https://img.shields.io/badge/Platform-Windows_10%2B-0078D4?style=flat-square">
</p>

A PowerShell 7 profile and installer that give you a themed prompt, fast git/file/network helpers, and safer versions of the commands you reach for every day. Everything is documented in a built-in help menu (`hh`) generated from the same registry the profile uses.

This page covers the overview and the first run. Every option, command and fix lives in **[USAGE.md](USAGE.md)**.

## Quick start

Run this in any PowerShell window (Windows PowerShell 5.1 or PowerShell 7):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Primer0x41/supercharged-terminal/main/install.ps1))) -Extras all -InstallFont
```

Then **open a new terminal and make sure it starts PowerShell 7** (see [After installing](#after-installing)).

Want to see what it would do first? Add `-WhatIf` to the end of the command (see [Dry run](USAGE.md#dry-run)).

> **Why the scriptblock form?** A plain `irm ... | iex` cannot pass parameters such as `-Extras`. The scriptblock form can, and it is not affected by the execution policy because no script file is involved.

## What gets installed

| Always installed (core) | Installed with `-Extras` | Installed with `-InstallFont` |
|---|---|---|
| PowerShell 7 | Git (`git`) | Meslo Nerd Font (via Oh My Posh) |
| Oh My Posh | ripgrep (`ripgrep`) | |
| Dufs file server (used by `srv`) | fzf (`fzf`, plus the `PSFzf` module) | |
| `Terminal-Icons` and `Microsoft.WinGet.Client` PowerShell modules | zoxide (`zoxide`) | |
| Two Oh My Posh themes (`montys`, `jandedobbeleer`) | `all` = all of the above | |
| The profile itself | | |

Everything already present is detected and skipped. The profile uses optional tools only when they exist, so you can add them later.

## Requirements

| Requirement | Notes |
|---|---|
| Windows 10 or later | The profile uses Windows-only cmdlets for `ports`, `mac`, `kp` (by port), `admin` and `update`. |
| Windows PowerShell 5.1 **or** PowerShell 7 to *run the installer* | The installer is written to parse on 5.1 so it can bootstrap PowerShell 7. |
| PowerShell **7.2+** to *use the profile* | The profile has `#requires -Version 7.2`. The installer installs the current release. |
| [winget](https://apps.microsoft.com/detail/9nblggh4nns1) (App Installer) | The installer stops with a clear message if it is missing. |
| Internet access | `raw.githubusercontent.com` and `github.com` for the installer; the PowerShell Gallery for modules. |

The PowerShell 7 package triggers a normal Windows UAC prompt when it needs one. The installer itself is **not** run elevated, so the profile and modules always go to your own account.

## Installation

Run these from a downloaded copy so you can read the script first:

```powershell
irm https://raw.githubusercontent.com/Primer0x41/supercharged-terminal/main/install.ps1 -OutFile install.ps1
```

| Preset | Command |
|---|---|
| Core only | `.\install.ps1` |
| Developer | `.\install.ps1 -Extras git,ripgrep,fzf,zoxide -InstallFont` |
| Everything | `.\install.ps1 -Extras all -InstallFont` |
| Server (no font) | `.\install.ps1 -Extras fzf,zoxide` |
| Preview only | `.\install.ps1 -Extras all -InstallFont -WhatIf` |

> **Execution policy:** Windows PowerShell 5.1 defaults to `Restricted`, which blocks `.\install.ps1`. Either use the one-liner above (no file involved), or run `powershell -ExecutionPolicy Bypass -File .\install.ps1 -Extras all`.

For every parameter, exit codes, the dry run, version pinning and what the installer protects, see [Installation in detail](USAGE.md#installation-in-detail).

## After installing

1. **Start PowerShell 7, not Windows PowerShell.** The profile only loads in PowerShell 7.
   - **Windows Terminal:** *Settings > Startup > Default profile > PowerShell* (not "Windows PowerShell").
   - **VS Code:** select the PowerShell 7 terminal profile (or set it in `settings.json`, below).

2. **Pick a Nerd Font** so icons render. No font yet? Set `SC_ASCII=1` for plain ASCII icons.

   ```powershell
   oh-my-posh font list            # fonts you can install
   oh-my-posh font install meslo   # what -InstallFont runs
   ```

   The font name must match the installed family exactly (for example `MesloLGM Nerd Font`; it can differ slightly, such as `MesloLGM NF`). To look it up:

   ```powershell
   (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts').PSObject.Properties.Name -match 'Meslo'
   ```

   - **Windows Terminal:** *Settings > Profiles > Defaults > Appearance > Font face*, then choose the Meslo Nerd Font entry.
   - **VS Code:** set `terminal.integrated.fontFamily`. Either edit your settings by hand (*Preferences: Open User Settings (JSON)*):

     ```json
     {
       "terminal.integrated.fontFamily": "MesloLGM Nerd Font",
       "terminal.integrated.defaultProfile.windows": "PowerShell"
     }
     ```

     or run this in PowerShell 7 to set both values for you:

     ```powershell
     $f = "$env:APPDATA\Code\User\settings.json"      # VS Code Insiders: "Code - Insiders"
     if (Test-Path $f) { Copy-Item $f "$f.bak" -Force }
     $j = if (Test-Path $f) { Get-Content $f -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
     $j['terminal.integrated.fontFamily']             = 'MesloLGM Nerd Font'
     $j['terminal.integrated.defaultProfile.windows'] = 'PowerShell'
     $j | ConvertTo-Json -Depth 20 | Set-Content $f -Encoding utf8
     ```

3. Run **`doctor`** to confirm tools, modules and the theme are in place, and **`hh`** to see every command.

## Learn more

- [Command reference](USAGE.md#command-reference) — every command, grouped by area, with the details behind the risky ones.
- [Keyboard shortcuts](USAGE.md#keyboard-shortcuts)
- [Configuration](USAGE.md#configuration) — environment variables, changing the theme, customizations, file locations.
- [Updating and uninstalling](USAGE.md#updating-and-uninstalling)
- [Troubleshooting](USAGE.md#troubleshooting)
- [Security notes](USAGE.md#security-notes) and [Known limitations](USAGE.md#known-limitations)
