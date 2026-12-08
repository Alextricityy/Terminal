# Developing dev-terminal

How the repo is laid out, the checks CI runs, and how to change a theme, the art or the screenshots.
For any theme, art or shader change, also follow the
[theme-edit skill](../.claude/skills/theme-edit/SKILL.md).

```
Install-DevTerminal.ps1   installer (stages 1-4); install.ps1 is its one-line bootstrap
Uninstall-DevTerminal.ps1 uninstaller; uninstall.ps1 is its one-line bootstrap
Set-TerminalTheme.ps1     theme switcher for any shell
lib/                      DevTerminal/ (module: install and uninstall, settings merge, theme switching)
                          Session.ps1 (theme state + per-shell colours, loaded at startup)
                          Relaunch.ps1 (re-running the root scripts in pwsh 7.4+)
profile/profile.ps1       the PowerShell profile
prompt/dev.omp.json       oh-my-posh config; palettes generated from themes/
prompt/claude.omp.json    Claude Code's status line, same palettes
terminal/settings.json    what gets merged into Terminal's settings.json
terminal/layouts.json     pane layouts (`layout`, the palette and the new-tab menu)
terminal/*.hlsl[i]        the pixel shaders: neon.hlsli, plus generated <theme>-shadow/-glow/-dim
themes/*.json             every colour, per theme: the single source of truth
themes/backgrounds/       artwork
tools/                    Build-Themes, Test-Contrast, Test-Shader, backgrounds/
tests/                    Pester tests
```

**Every colour lives in `themes/<name>.json`**: the Terminal schemes (main, and the admin,
night, remote and agent overrides), the tab colour per role, the window theme (`chrome`), the
prompt palette, PSReadLine syntax colours, fzf colours, bat's theme, the text shadow and the
background. The settings merge and the profile read them directly. oh-my-posh and the
shaders can't import a file, so after changing a theme run `.\tools\Build-Themes.ps1` to
regenerate the palettes in `prompt/*.omp.json` and the theme's `terminal/<theme>-*.hlsl`.

**Adding a theme**: copy `themes/vaporwave.json`, change the colours, add artwork to
`themes/backgrounds/`, run `.\tools\Build-Themes.ps1`, then `.\tools\Test-Contrast.ps1 <name>`
until it passes. `theme <name>` picks it up automatically.

**Checks** (CI runs all of them on Windows):

```powershell
Install-PSResource Pester, PSScriptAnalyzer -Scope CurrentUser   # once
Invoke-Pester ./tests                     # everything below, plus merge/install tests
.\tools\Test-Contrast.ps1 -All            # contrast table
.\tools\Test-Shader.ps1 terminal\outrun-glow.hlsl  # compiles a shader with Windows' D3DCompile
.\tools\Build-Themes.ps1 -Check           # generated palettes and shaders in sync
```

The tests never touch your real settings: the end-to-end ones run against a fake
`%LOCALAPPDATA%`.

**Regenerating the backgrounds**:

```powershell
python -m pip install -r tools/backgrounds/requirements.txt
python tools/backgrounds/outrun.py
python tools/backgrounds/vaporwave.py
python tools/backgrounds/cyberpunk.py
```

**Regenerating the screenshots**: switch theme, then run
`.\tools\screenshots\Capture-Screenshot.ps1 -Out docs\<name>.png`. It opens a Terminal
window running `tools/screenshots/Demo.ps1`, captures only that window (background and
glow included), and closes it.

## Things deliberately left off

- **Acrylic/transparency.** Acrylic *plus* a background image makes text genuinely hard to read. The image is the effect. The tab row is solid too, so it shows the theme's colour.
- **A background on every profile.** See above: admin and night shells should look different.
- **Starship.** A good prompt, but oh-my-posh's .NET and Azure segments are better on Windows and its transient prompt is more mature.
- **A greeting banner / fastfetch.** Pure startup cost.

## Credits

- Vaporwave's syntax colours follow the [Vaporwave '95](https://github.com/Alextricityy/vaporwave-vscode) VS Code theme.
- [Oh My Posh](https://ohmyposh.dev), [Nerd Fonts](https://www.nerdfonts.com) and the [Windows Terminal](https://github.com/microsoft/terminal) docs:
  [custom prompt setup](https://learn.microsoft.com/en-us/windows/terminal/tutorials/custom-prompt-setup),
  [settings schema](https://github.com/microsoft/terminal/blob/main/doc/cascadia/profiles.schema.json),
  [pixel shaders](https://github.com/microsoft/terminal/tree/main/samples/PixelShaders).
