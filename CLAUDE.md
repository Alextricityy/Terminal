# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Windows Terminal + PowerShell 7 dev environment with three switchable themes (Outrun, Vaporwave, Cyberpunk), animated backgrounds, a text-shadow pixel shader and an optional glow, themed tabs and window, pane layouts, SSH profiles, and Claude Code in git worktrees. There's no build. The installer *links* the repo into the machine: `$PROFILE` dot-sources `profile/profile.ps1`, Terminal points at files in the repo, and `terminal/settings.json` is **merged** into Terminal's own `settings.json`, never copied over it. `README.md` is the user-facing doc (keys, commands, troubleshooting). Keep it in sync with behaviour.

## Commands

```powershell
Invoke-Pester ./tests                                  # all tests (needs Pester 5+)
Invoke-Pester ./tests/Merge.Tests.ps1                  # one file
Invoke-Pester ./tests -FullNameFilter '*ThemeOnly*'    # one test by name
Invoke-ScriptAnalyzer -Path <file> -Settings ./PSScriptAnalyzerSettings.psd1
./tools/Build-Themes.ps1          # regenerate prompt palettes and theme shaders after editing themes/*.json (-Check to verify)
./tools/Test-Contrast.ps1 -All    # WCAG table for every theme
./tools/Test-Shader.ps1 terminal/outrun-glow.hlsl   # compile a shader with D3DCompile (ps_4_0)
./Install-DevTerminal.ps1 -WhatIfOnly        # dry run against the real machine
```

For any theme, art or shader change, follow the `theme-edit` skill (`.claude/skills/theme-edit/SKILL.md`).

Don't run the installer, `Set-TerminalTheme` or `Sync-TerminalSettings` without `-WhatIfOnly` just to test: they change the live Terminal settings, `$PROFILE`, git config and `~/.claude/settings.json`. To see what a merge would write, run `Update-TerminalSettings -State (Get-DTState) -Path <copy of settings.json>` on a copy. The Pester tests are safe. The end-to-end ones redirect `$env:LOCALAPPDATA` to a temp dir.

## Architecture

- **`themes/<name>.json` is the single source of every colour**: Terminal schemes (`main`, plus an override per other *role*: `admin`, `night`, `remote` (SSH), `agent` (Claude Code); `$script:Roles` lists them), `tabs` (the tab colour for admin/remote/agent), `chrome` (Terminal's window theme: `window`, `tabRow`, `tab`), the oh-my-posh `prompt` palette, PSReadLine `syntax`, `fzf`, the `bat` theme name, the text `shadow` (colour, opacity), `background` and `accents`. Consumers:
  - `Merge-TerminalSettings` reads it to write the schemes `<Name>`, `<Name> Admin`, `<Name> Night`, `<Name> Remote`, `<Name> Agent`, and a window theme per theme (Terminal's `themes`, selected by the global `theme`).
  - `lib/Session.ps1` (`Set-DTSessionColors`) reads it at shell start for PSReadLine, fzf and bat.
  - `prompt/dev.omp.json` (and `prompt/claude.omp.json`, Claude Code's status line, rendered by `oh-my-posh claude`) can't import files, so `tools/Build-Themes.ps1` generates their `palettes.list`. oh-my-posh picks the palette per render from `$env:DEV_TERMINAL_THEME`, so switching needs no re-init. The segments use palette roles, not hues, the same in every theme: `pink` the OS badge (primary), `sky` the path (secondary), `violet` git (with `yellow` dirty, `blue` ahead, `orange` behind, `red` diverged), `green`/`red` the status. `Show-TerminalTheme` (alias `palette`) prints these roles, so keep it in step with `dev.omp.json`.
  - Shaders can't either, so `Build-Themes.ps1` also generates `terminal/<theme>-shadow.hlsl`, `-glow.hlsl` and `-dim.hlsl` (unfocused panes) from `shadow`. A test fails if any generated file drifts.
- **`lib/DevTerminal/`** (module + manifest) holds all shared logic. The manifest's `FunctionsToExport` is the only export list. The profile puts `lib\` on `$env:PSModulePath`, so the module autoloads (`theme` is an alias of `Set-TerminalTheme`); scripts and tests import the folder. `Merge-TerminalSettings` is a pure function (settings, base, state, context → new settings), and all I/O (loading `themes/*.json` into `Context.Themes`, VS via vswhere, `~/source`, the installed font name) happens in `New-DTMergeContext` / `Update-TerminalSettings`. Keep it that way so the merge stays unit-testable.
- **Placeholders in `terminal/settings.json`** (`@main`/`@admin`/`@night`/`@remote`/`@agent`, `@tab`, `@chrome`, `@background`, `@devdir`, `@vsdevshell`, `@claude`, `@vs`/`@wsl`/`@agent`, and `@ssh`/`@layouts` in `newTabMenu` folders) are resolved by the merge. `$script:Placeholders` lists each with the field it may appear in, and the merge throws on any other `@` value, so add new ones there. A profile's *role* comes from its `@`-scheme in the base file, not from the user's file.
- **Merge rules:** kit profiles are upserted by GUID, schemes by name, and actions by id (with `User.DevTerminal.*` ids). A user keybinding is dropped only when its *key chord* collides with a kit binding (`ConvertTo-DTKeyChord` normalises `ctrl+=`→`ctrl+plus`, `,`→`comma`, …). Leftover actions whose command equals a kit action are folded into it. Generated WSL profiles (`source` `Windows.Terminal.Wsl`/`Microsoft.WSL`) get the night scheme unless the user chose another. `-ThemeOnly` (used by theme switching) only touches schemes and colorScheme/background/shader fields, so a switch never reverts changes the user made in Terminal's UI. The merge must stay idempotent (tested).
- **Generated profiles and actions**: the merge adds a profile per host in `~/.ssh/config` (`Get-SshHost`; patterns skipped, `Include`s followed), with a GUID derived from the host (`New-DTSshProfileGuid`, UUIDv5), so it can find, restyle and remove them later (`Get-DTSshProfileHost`). It adds an action per parameterless layout in `terminal/layouts.json` (`User.DevTerminal.Layout.<name>`, a `multipleActions` command); `layout <name>` turns the same file into `wt.exe` arguments (`ConvertTo-DTLayoutArgument`). The Claude Code profile and its actions follow the VS pattern: hidden/dropped when `claude` isn't installed. The context's machine facts (`Claude`, `SshHosts`, `Layouts`) come from `New-DTMergeContext`; read them by index (`$Context['SshHosts']`), because strict mode throws on a missing hashtable property and test contexts may omit them.
- **Unfocused panes**: `Set-DTThemeFields` writes `unfocusedAppearance` (the dim shader, the art at half opacity) when `dim` is on, touching only those two keys.
- **Shell commands** in the module, aliased in the profile: `layout` (`Start-TerminalLayout`), `s` (`Open-SshHost`), `ld` (`Start-Lazydocker`), `cw`/`cwl`/`cwrm` (`New-`/`Get-`/`Remove-AgentWorktree`: worktrees in `<repo>.worktrees\<branch>`, Claude Code in a new tab). They open tabs with `wt.exe -w 0`, using the kit's profiles by name (`Claude Code`, the hidden `SSH`).
- **State**: `%LOCALAPPDATA%\dev-terminal\state.json` (`theme`, `glow`, `background`, `opacity`, `dim`). `Get-DTState` supplies defaults.
- **Shaders**: `terminal/neon.hlsli` holds the code. The generated `<theme>-shadow.hlsl` (text shadow) and `<theme>-glow.hlsl` (shadow + glow) define the theme's `SHADOW_COLOR`/`SHADOW_OPACITY` and `#include` it, which Terminal and `Test-Shader.ps1` both resolve next to the file. `glow.hlsl`/`shadow.hlsl` only forward to Outrun's, for settings written before shaders were per theme. The merge sets the theme's glow shader when glow is on, else its shadow shader on profiles that show a background image, else nothing (paths come from `Resolve-DTTheme`'s `Shaders`). The shadow is what keeps text readable over bright art, so `Test-Contrast.ps1` reads the theme's `shadow`. Must compile as `ps_4_0`: constant loop bounds only, `SampleLevel` (not `Sample`) inside a `[branch]`, and no `Time`, which would force continuous redraw. With a background image the shader's input is transparent outside text and the `Background` cbuffer is all zeros.

## Gotchas

- **PowerShell versions**: `Install-DevTerminal.ps1`, `Set-TerminalTheme.ps1` and `lib/Relaunch.ps1` must *parse* under Windows PowerShell 5.1 (CI checks this). The two scripts relaunch themselves in pwsh 7.4+ through `Relaunch.ps1`, forwarding all arguments. Windows PowerShell strips double quotes from a native command's arguments, so don't put any in a `-Command` string it passes to pwsh. Everything else needs 7.4+ (`ConvertFrom-Json -AsHashtable` with comments and ordered keys).
- **Dictionary `.Keys`**: on a parsed-JSON hashtable, `.Keys` returns the value of an entry named `keys` (keybindings have one). Always enumerate with `.PSBase.Keys`.
- **`Get-Module` inside the module** (or inside an event action, like the profile's `OnIdle` loader) doesn't see globally imported modules. Probe with `Get-Command` (see `Set-DTSessionColors`), and import with `-Global` from an event action.
- **Profile startup**: Terminal-Icons and PSFzf load on the first `PowerShell.OnIdle`. `oh-my-posh init` output is cached per theme, with a fresh `POSH_SESSION_ID` swapped in per shell, so `$env:DEV_TERMINAL_THEME` must be set before it runs. oh-my-posh only persists segment caches (`cache` on the dotnet/node segments) when called with `--save-cache`, as its init script does: pass it when timing prompts by hand.
- **Built-in aliases beat functions**: a profile shortcut named like a built-in alias (`gc`, `gp`, `gl`, `ni`) must have the alias removed in the profile's alias-removal loop. `tests/Repo.Tests.ps1` enforces this.
- **Contrast**: `tools/Test-Contrast.ps1` checks the main scheme against the artwork's brightest 9×9 area, blended over the scheme background at the theme opacity, then under the text shadow. Colours need 4.5:1, or 3:1 if listed in `accents`. Re-run it after any colour, artwork or shadow change.
- **Terminal caches background images by file path** (forward slashes don't get around it), so a regenerated image only shows after a full Terminal restart. To check new art live without restarting, point the profile at a renamed copy, then restore with `Set-TerminalTheme`.
- **Nerd Font name**: Nerd Fonts 3.x registers `CaskaydiaCove NF`, older releases `CaskaydiaCove Nerd Font`. `Get-DTNerdFontFace` detects which one is installed, and the merge writes that name.
- **Testing oh-my-posh by hand from a shell that already runs it**: the inherited `POSH_CONFIG`/`POSH_SESSION_ID` make `oh-my-posh print` ignore `--config`. Clear them first (`env -u POSH_CONFIG -u POSH_SESSION_ID ...` in Bash).
- **`wt -d` and a trailing backslash**: Windows quotes an argument with spaces, and `C:\dir\"` escapes the closing quote. Pass directories through `Format-DTWtPath`.
- Writing JSON goes through `ConvertTo-DTJsonText` (LF line endings, no BOM). Merging drops comments from the user's `settings.json`, which is why it's backed up first.
- `tools/backgrounds/outrun.py`, `vaporwave.py` and `cyberpunk.py` (Pillow) generate each theme's art. The loop must stay seamless: anything animated completes whole cycles over `FRAMES`.
