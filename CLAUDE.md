# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Windows Terminal + PowerShell 7 dev environment with two switchable themes (Outrun, Vaporwave), animated backgrounds and an optional glow pixel shader. There's no build. The installer *links* the repo into the machine: `$PROFILE` dot-sources `profile/profile.ps1`, Terminal points at files in the repo, and `terminal/settings.json` is **merged** into Terminal's own `settings.json`, never copied over it. `README.md` is the user-facing doc (keys, commands, troubleshooting). Keep it in sync with behaviour.

## Commands

```powershell
Invoke-Pester ./tests                                  # all tests (needs Pester 5+)
Invoke-Pester ./tests/Merge.Tests.ps1                  # one file
Invoke-Pester ./tests -FullNameFilter '*ThemeOnly*'    # one test by name
Invoke-ScriptAnalyzer -Path <file> -Settings ./PSScriptAnalyzerSettings.psd1
./tools/Build-Themes.ps1          # regenerate prompt palettes after editing themes/*.json (-Check to verify)
./tools/Test-Contrast.ps1 -All    # WCAG table for every theme
./tools/Test-Shader.ps1 terminal/glow.hlsl   # compile the shader with D3DCompile (ps_4_0)
./Install-DevTerminal.ps1 -WhatIfOnly        # dry run against the real machine
```

Don't run the installer or `Set-TerminalTheme` without `-WhatIfOnly` just to test: they change the live Terminal settings, `$PROFILE` and git config. The Pester tests are safe. The end-to-end ones redirect `$env:LOCALAPPDATA` to a temp dir.

## Architecture

- **`themes/<name>.json` is the single source of every colour**: Terminal schemes (`main`, plus `admin`/`night` overrides), the oh-my-posh `prompt` palette, PSReadLine `syntax`, `fzf`, `background` and `accents`. Consumers:
  - `Merge-TerminalSettings` reads it to write the schemes `<Name>`, `<Name> Admin` and `<Name> Night`.
  - `lib/Session.ps1` (`Set-DTSessionColors`) reads it at shell start for PSReadLine and fzf.
  - `prompt/dev.omp.json` can't import files, so `tools/Build-Themes.ps1` generates its `palettes.list`. oh-my-posh picks the palette per render from `$env:DEV_TERMINAL_THEME`, so switching needs no re-init. A test fails if the generated palettes drift.
- **`lib/DevTerminal.psm1`** holds all shared logic. `Merge-TerminalSettings` is a pure function (settings, base, state, context → new settings), and all machine probing (VS via vswhere, `~/source`, the installed font name) happens in `New-DTMergeContext` / `Update-TerminalSettings`. Keep it that way so the merge stays unit-testable.
- **Placeholders in `terminal/settings.json`** (`@main`/`@admin`/`@night`, `@background`, `@devdir`, `@vsdevshell`, `@vs`/`@wsl`) are resolved by the merge. A profile's *role* comes from its `@`-scheme in the base file, not from the user's file.
- **Merge rules:** kit profiles are upserted by GUID, schemes by name, and actions by id (with `User.DevTerminal.*` ids). A user keybinding is dropped only when its *key chord* collides with a kit binding (`ConvertTo-DTKeyChord` normalises `ctrl+=`→`ctrl+plus`, `,`→`comma`, …). Leftover actions whose command equals a kit action are folded into it. Generated WSL profiles (`source` `Windows.Terminal.Wsl`/`Microsoft.WSL`) get the night scheme unless the user chose another. `-ThemeOnly` (used by theme switching) only touches schemes and colorScheme/background/shader fields, so a switch never reverts changes the user made in Terminal's UI. The merge must stay idempotent (tested).
- **State**: `%LOCALAPPDATA%\dev-terminal\state.json` (`theme`, `glow`, `background`, `opacity`). `Get-DTState` supplies defaults.
- **`terminal/glow.hlsl`** must compile as `ps_4_0`: constant loop bounds only, and no `Time`, which would force continuous redraw. Glow is weighted by saturation, so foreground text stays crisp.

## Gotchas

- **PowerShell versions**: `Install-DevTerminal.ps1` and `Set-TerminalTheme.ps1` must *parse* under Windows PowerShell 5.1 (CI checks this). They relaunch themselves in pwsh 7.4+, forwarding all arguments. Everything else needs 7.4+ (`ConvertFrom-Json -AsHashtable` with comments and ordered keys).
- **Dictionary `.Keys`**: on a parsed-JSON hashtable, `.Keys` returns the value of an entry named `keys` (keybindings have one). Always enumerate with `.PSBase.Keys`.
- **`Get-Module` inside the module** doesn't see globally imported modules. Probe with `Get-Command` (see `Set-DTSessionColors`).
- **Built-in aliases beat functions**: a profile shortcut named like a built-in alias (`gc`, `gp`, `gl`, `ni`) must have the alias removed in the profile's alias-removal loop. `tests/Repo.Tests.ps1` enforces this.
- **Contrast**: `tools/Test-Contrast.ps1` checks the main scheme against the scheme background blended with the artwork's brightest 9×9 area at the theme opacity. Colours need 4.5:1, or 3:1 if listed in `accents`. Re-run it after any colour or artwork change.
- **Nerd Font name**: Nerd Fonts 3.x registers `CaskaydiaCove NF`, older releases `CaskaydiaCove Nerd Font`. `Get-DTNerdFontFace` detects which one is installed, and the merge writes that name.
- Writing JSON goes through `ConvertTo-DTJsonText` (LF line endings, no BOM). Merging drops comments from the user's `settings.json`, which is why it's backed up first.
- `tools/backgrounds/vaporwave.py` (Pillow) generates the Vaporwave art. The loop must stay seamless: anything animated completes whole cycles over `FRAMES`. The Outrun art's generator isn't in the repo.
