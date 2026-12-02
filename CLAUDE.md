# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Windows Terminal + PowerShell 7 dev-environment kit with an "Outrun" theme, aimed at Node/TypeScript and .NET/C# work. There is no build or test suite: the repo is a set of config files plus PowerShell scripts that copy them into place on the user's machine. `README.md` is the user-facing doc (keybindings, aliases, troubleshooting). Keep it in sync when behaviour changes.

## Files and where they deploy

| Source | Deployed to |
|---|---|
| `windows-terminal-settings.json` | `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json` (falls back to the Preview and unpackaged paths) |
| `outrun-background.gif` / `.png` | the sibling `RoamingState\` folder, referenced as `ms-appdata:///roaming/<file>` |
| `Microsoft.PowerShell_profile.ps1` | `$PROFILE.CurrentUserCurrentHost` (pwsh 7) |
| `dev.omp.json` | `~\.config\oh-my-posh\dev.omp.json` |

The three scripts are run in place from this folder. Each one backs up anything it overwrites as `<file>.bak-<timestamp>`:
- `Install-DevTerminal.ps1`: full bootstrap in 5 stages (winget tools → Nerd Font → PS modules → config deploy + git/delta config → summary). Flags: `-SkipTools -SkipFont -SkipModules -SkipConfig -WhatIfOnly`.
- `Apply-OutrunTheme.ps1`: deploys only the config files and background. Flags: `-Opacity <0..1> -Static -NoBackground`.
- `Fix-DevTerminalSetup.ps1`: repairs module installs (old PowerShellGet / ran under 5.1) and installs the CaskaydiaCove Nerd Font per-user. Flags: `-FontOnly -ModulesOnly -FallbackFont`.

## Validating changes

Running the scripts changes the live machine config, so don't run them just to test. Use these checks instead:

```bash
# Parse-check a script (syntax errors only, nothing executes). Check the
# installer scripts under Windows PowerShell 5.1 too (see constraints below).
# (ParseFile needs a Windows path; Resolve-Path supplies one. Bash's $PWD won't work.)
pwsh -NoProfile -Command '$e=$null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path Install-DevTerminal.ps1).Path,[ref]$null,[ref]$e); $e'
powershell -NoProfile -Command '$e=$null; [void][System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path Install-DevTerminal.ps1).Path,[ref]$null,[ref]$e); $e'

# Validate JSON
pwsh -NoProfile -Command 'Get-Content dev.omp.json -Raw | ConvertFrom-Json | Out-Null'
pwsh -NoProfile -Command 'Get-Content windows-terminal-settings.json -Raw | ConvertFrom-Json | Out-Null'

# Dry run of the installer
pwsh -NoProfile -File Install-DevTerminal.ps1 -WhatIfOnly
```

## Constraints that span files

- **Version targets differ.** The three scripts are `#Requires -Version 5.1` and must run under Windows PowerShell 5.1, so don't use pwsh-7-only syntax in them (`??`, `?:`, `&&`/`||` pipeline chains, `-Parallel`). The profile is pwsh 7 only.
- **Never hard-code `~\Documents` for the profile path.** OneDrive Known Folder Move redirects it. The scripts ask `pwsh` for `$PROFILE.CurrentUserCurrentHost`, and the installer falls back to the `User Shell Folders` registry key.
- **The Outrun palette is duplicated in four places**, and a colour change has to be made in each of them:
  1. `schemes` in `windows-terminal-settings.json` (`Outrun`, `Outrun Admin`, `Outrun Night`)
  2. `palette` in `dev.omp.json` (it keeps Catppuccin key names like `mauve` and `lavender`, but the values are Outrun hex colours)
  3. `Set-PSReadLineOption -Colors` in the profile
  4. `$env:FZF_DEFAULT_OPTS` in the profile

  The README says the colours were contrast-checked against the background blended with the sun at 20% opacity (WCAG AA, with AA-large for the accent neons). Recheck any new colour the same way.
- **Scheme-per-context is intentional.** Only the main `PowerShell` profile gets the background image. Admin uses the crimson `Outrun Admin` scheme, and the VS devshell, WSL and Node REPL use `Outrun Night`. Acrylic stays off.
- **Profile name `"PowerShell"` is a lookup key.** `Apply-OutrunTheme.ps1` finds the main profile by that name to set the background and opacity, so renaming it in settings.json breaks the script.
- **The scripts edit settings.json in different ways.** `Apply-OutrunTheme.ps1` round-trips it through `ConvertFrom-Json`/`ConvertTo-Json`, which reformats the file. `Install-DevTerminal.ps1` (background path) and `Fix-DevTerminalSetup.ps1` (`font.face`) patch the raw text with regex, so they depend on the exact text `ms-appdata:///roaming/outrun-background.gif` and on the first `"face"` key being the default font.
- **Font name.** settings.json expects `CaskaydiaCove Nerd Font`, and the prompt glyphs in `dev.omp.json` need a Nerd Font.

## Profile design (`Microsoft.PowerShell_profile.ps1`)

Startup speed is the main design goal (target under ~400 ms, check with `$env:PROFILE_TIMING='1'` or `Get-ProfileLoadTime`). Follow the existing patterns when adding to it:
- Guard every optional tool with `Get-Command ... -ErrorAction SilentlyContinue` or `Get-Module -ListAvailable`, so a missing tool never breaks startup.
- Slow completion generators go through `Import-CachedInit`, which caches output to `%LOCALAPPDATA%\pwsh-profile-cache` and regenerates when the executable is newer than the cache.
- posh-git is lazy-loaded by a `git` wrapper function that removes itself on first use.
- oh-my-posh transient prompt and tooltips are turned on by sections in `dev.omp.json`. `Enable-PoshTransientPrompt` and `Enable-PoshTooltips` are only called if an older build still has them.
