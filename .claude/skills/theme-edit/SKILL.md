---
name: theme-edit
description: Change a terminal theme's colours, art, glow or text shadow in this repo, or add a theme, and ship it with its checks, generated files and screenshots. Use for "make Outrun warmer", "brightBlack is hard to read", "regenerate the Cyberpunk art", "add a theme", or any edit to themes/*.json, terminal/neon.hlsli or tools/backgrounds/.
---

# Theme edit

Every colour lives in `themes/<name>.json` (read CLAUDE.md's Architecture section first). This checkout is live:
`$PROFILE` dot-sources it and Windows Terminal points at its shaders and art. So work on a branch in a worktree
(`git worktree add <dir> -b <branch>`), not in the main checkout itself, and never run the installer or
`Set-TerminalTheme` without `-WhatIfOnly` to test.

## The bar every theme meets

- Every foreground and ANSI colour, `brightBlack` included, reaches **4.5:1** in `Test-Contrast.ps1`. No theme lists
  `accents`, which would let a colour pass at 3:1. Keep it that way unless Alex asks.
- The art is a scrim: `background.opacity` keeps it dim (Outrun 0.25, Vaporwave 0.32, Cyberpunk 0.40) over a
  near-black `background`. Even with no text shadow, every colour should stay above about 3:1 over the brightest
  art: work out `bg * (1 - opacity) + brightest * opacity` and check against that.
- Bright variants (8–15) are lighter than their normal colours but stay saturated, not pastel.

## Steps

1. Edit `themes/<name>.json`: `terminal.main` (and the `admin`/`night`/`remote`/`agent` overrides), plus `prompt`,
   `syntax` and `fzf`, which reuse the same hexes. `tabs` (admin, remote, agent) must stay dark enough for white tab
   titles (4.5:1, tested); `chrome` is the window theme (tab row in the night background, inactive tabs a shade
   lighter, `frame` the theme's pink). Update `description` if the character changes (`palette` prints it).
2. For art changes, edit the generator and run it (`python -m pip install -r tools/backgrounds/requirements.txt` once):
   `python tools/backgrounds/<name>.py`. Loops must stay seamless: everything animated completes whole cycles over
   `FRAMES`. Each generator grades its art to `MAX_LUMINANCE`.
3. Regenerate and check, from the worktree root, in pwsh:
   ```powershell
   ./tools/Build-Themes.ps1                     # prompt/*.omp.json palettes + terminal/<theme>-shadow/-glow/-dim.hlsl
   ./tools/Build-Themes.ps1 -Check
   Get-ChildItem terminal/*-*.hlsl | ForEach-Object { ./tools/Test-Shader.ps1 $_.FullName }
   ./tools/Test-Contrast.ps1 -All -Strict
   Invoke-Pester ./tests
   ```
   Tests pin a few hexes (`tests/Install.Tests.ps1` checks Vaporwave's fzf `bg`, `tests/Merge.Tests.ps1` checks
   Outrun's main background). Update them with the theme.
4. Look at it in a real window before calling it done. A theme switch on the live setup changes Alex's Terminal, so
   preview through a throwaway Terminal fragment profile that points at the worktree. The gotchas are in the
   `terminal-preview-harness` memory: content-only reloads, `profiles.defaults` beating fragment values, the
   oh-my-posh init cache in `%LOCALAPPDATA%\pwsh-profile-cache` (delete it afterwards), and Terminal caching art by
   path (point at a renamed copy). Back up Terminal's `settings.json` first and confirm it's byte-identical afterwards.
5. Docs: `docs/guide.md`'s Themes table (backgrounds, lead colours, art opacity), the theme paragraphs, the Contrast
   section, and the README screenshots `docs/<name>.png` (glow on, 1500×860, `tools/screenshots/Capture-Screenshot.ps1` runs
   `Demo.ps1`). Take screenshots with the shell in the main checkout (on `main`), so
   the prompt and `git log` don't show a temp path or stray branches.
6. Vaporwave only: `sites/vaporwave` in VPS-Monorepo mirrors `themes/vaporwave.json` in
   `src/content/terminal.ts` (scheme, swatches, wording) and `src/styles/site.css` (`.term` colours), and shows
   `docs/vaporwave.png` as `src/assets/shots/terminal-vaporwave.png`. Change it there on a branch.
7. Commit, push the branch, open a PR. CI runs the same checks on Windows. After Alex merges, the change reaches this PC
   with `git pull` in the main checkout, `.\Install-DevTerminal.ps1 -SkipTools -SkipFont -SkipModules` if
   `terminal/settings.json` changed, then `theme <name>`. New art only shows after closing every Terminal window.
