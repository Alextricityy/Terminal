---
name: theme-edit
description: Change a terminal theme's colours, art, glow or text shadow in this repo, or add a theme, and ship it with its checks, generated files and screenshots. Use for "make Outrun warmer", "brightBlack is hard to read", "regenerate the Cyberpunk art", "add a theme", or any edit to themes/*.json, terminal/neon.hlsli or tools/backgrounds/.
---

# Theme edit

Every colour lives in `themes/<name>.json` (read CLAUDE.md's Architecture section first). On a machine that runs the
kit, its checkout is live: `$PROFILE` dot-sources it and Windows Terminal points at its shaders and art. So work on a
branch in a worktree (`git worktree add <dir> -b <branch>`), not in that checkout itself, and never run the installer
or `Set-TerminalTheme` without `-WhatIfOnly` to test.

## The bar every theme meets

- Every foreground and ANSI colour, `brightBlack` included, reaches **4.5:1** in `Test-Contrast.ps1`. No theme lists
  `accents`, which would let a colour pass at 3:1. Keep it that way unless the maintainer agrees to an exception.
- The art is a scrim: `background.opacity` keeps it dim (Outrun 0.25, Vaporwave 0.32, Cyberpunk 0.40) over a
  near-black `background`. A flat theme (Vaporwave '95) leaves `background` out of its file and is checked against
  its flat scheme backgrounds. Even with no text shadow, every colour should stay above about 3:1 over the brightest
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
4. Look at it in a real window before calling it done. A theme switch changes the live Terminal settings, so preview
   through a throwaway Terminal fragment profile that points at the worktree. Back up Terminal's `settings.json`
   first and confirm it's byte-identical afterwards. What to expect:
   - Fragments live in `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\<app>\*.json`. Terminal reloads only when
     `settings.json`'s *content* changes; rewriting the same bytes or touching it does nothing.
   - On first load Terminal writes a stub for the fragment profile into `settings.json`. Launch it by GUID
     (`wt -p {guid}`), and delete the stub when done.
   - `profiles.defaults` in `settings.json` (colour scheme, font) beats the fragment's own values, and fragment
     schemes may not apply. Put the scheme and font into `settings.json` in a marked, reversible splice instead, and
     restore the exact bytes afterwards.
   - Terminal caches background images by path: point the preview at a freshly named copy of regenerated art.
   - The preview shell's oh-my-posh init overwrites `%LOCALAPPDATA%\pwsh-profile-cache\oh-my-posh-<theme>.ps1` with a
     line naming the worktree's prompt config. Delete it afterwards, or every shell keeps using the worktree's
     prompt. The same goes for any test or script that loads the profile without redirecting `%LOCALAPPDATA%`.
   - `tools/screenshots/Capture-Screenshot.ps1 -TerminalProfile <guid> -NoDemo` captures the preview window.
5. Docs: `docs/guide.md`'s Themes table (backgrounds, lead colours, art opacity), the theme paragraphs, the Contrast
   section, and the README screenshots `docs/<name>.png` (glow on, 1500×860, `tools/screenshots/Capture-Screenshot.ps1`
   runs `Demo.ps1`). Take screenshots with the shell in the main checkout (on `main`), so the prompt and `git log`
   don't show a temp path or stray branches.
6. Vaporwave only: the [Vaporwave '95](https://github.com/Alextricityy/vaporwave-vscode) launch site shows this
   theme's colours and screenshot. Say in the PR that it changed, so the maintainer updates the site.
7. Commit, push the branch, open a PR. CI runs the same checks on Windows. Once it's merged, a machine running the kit
   picks it up with `git pull` in its checkout, then `Sync-TerminalSettings` if `terminal/settings.json` changed, then
   `theme <name>`. New art only shows after closing every Terminal window.
