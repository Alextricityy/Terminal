# dev-terminal: neon themes for Windows Terminal

A Windows Terminal and PowerShell 7 setup for Node/TypeScript and .NET/C# work,
with three switchable neon themes (Outrun, Vaporwave and Cyberpunk), animated
backgrounds and an optional glow.

![Vaporwave with the glow on](docs/vaporwave.png)
*Vaporwave, glow on.*

![Outrun with the glow on](docs/outrun.png)
*Outrun, glow on.*

![Cyberpunk with the glow on](docs/cyberpunk.png)
*Cyberpunk, glow on.*

```powershell
theme vaporwave        # switch theme: open windows change immediately
theme -Glow On         # neon glow on coloured text
theme outrun -Background Static
palette cyberpunk      # show a theme's colours without switching to it
layout agents          # two Claude Code panes and lazygit, in a new tab
cw fix-login           # a worktree for the branch, with Claude Code in a new tab
s devbox             # SSH in a new tab, in the remote colours
```

## Install

```powershell
git clone https://github.com/Alextricityy/Terminal.git $HOME\source\Terminal
cd $HOME\source\Terminal
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\Install-DevTerminal.ps1                    # add -WhatIfOnly to preview first
```

Then open a new Windows Terminal tab. If the font was installed, quit Terminal
completely first (every window), because fonts are only picked up at start.

It works from Windows PowerShell 5.1 too: the installer installs PowerShell 7
if needed and continues there. Options:

| Flag | Effect |
|---|---|
| `-Theme Vaporwave` | start with Vaporwave or Cyberpunk (default Outrun) |
| `-Glow On` | start with the glow on |
| `-Background Static` / `None` | still image, or no image |
| `-SkipTools` `-SkipFont` `-SkipModules` `-SkipConfig` | skip a stage |
| `-SkipClaude` | leave Claude Code's settings alone |
| `-FallbackFont` | use the stock Cascadia Mono if the Nerd Font can't be installed |
| `-WhatIfOnly` | print what would change, change nothing |

### What the installer changes, and what it doesn't

- **Nothing is copied out of the repo.** Your `$PROFILE` gets one line that loads
  `profile/profile.ps1` from here, and Terminal points at the prompt, shader and
  backgrounds here. So `git pull` updates everything. If you move the repo, re-run
  `.\Install-DevTerminal.ps1 -SkipTools -SkipFont -SkipModules`.
- **Your existing profile is kept.** The loader line goes on top and your own lines stay below it.
- **Windows Terminal's `settings.json` is merged, not replaced.** Your own profiles,
  colour schemes, actions and settings stay. The kit adds its schemes, profiles and
  keybindings, and where one of its keys collides with yours, its binding wins.
- **Claude Code** (if it's installed) gets the themed status line and the terminal bell in
  `~/.claude/settings.json`, each only if you haven't set your own. `-SkipClaude` leaves it alone.
- **git** gets delta as its pager, and Windows' OpenSSH as its ssh (`core.sshCommand`, only if
  unset), so git and `ssh` share ssh-agent's keys. The installer also checks that ssh-agent runs
  and holds keys; starting the service needs an admin shell, so it prints the command instead.
- **Everything it changes is backed up first** as `<file>.bak-<timestamp>`.
- Merging re-saves `settings.json`, so comments in it are lost (the backup keeps them).

## Themes

Each theme has a colour scheme per kind of shell (its *role*), so you can tell at a glance which
one you're in. Admin, remote and agent tabs also take the role's colour, so they stand out in the
tab row too:

| | Outrun | Vaporwave | Cyberpunk |
|---|---|---|---|
| **Main** (pwsh, with the background) | `#0E0A1F` twilight indigo | `#120C26` violet-navy | `#080C12` obsidian |
| **Admin** (elevated pwsh), tab | `#260720` crimson, tab `#8A1538` | `#2C0A2C` plum, tab `#7A1F5C` | `#1C0610` blood red, tab `#7A0F2E` |
| **Night** (VS devshell, WSL, Node REPL, Windows PowerShell) | `#080614` | `#0B0718` | `#05080C` |
| **Remote** (SSH), tab | `#1F120A` ember, tab `#8A4A0E` | `#22130F` dusk, tab `#8A4A2E` | `#1A1204` rust, tab `#7A5508` |
| **Agent** (Claude Code), tab | `#06161D` deep cyan, tab `#0E6474` | `#071A22` deep teal, tab `#16707A` | `#04161A` deep sea, tab `#0E6E3A` |
| Lead colours | sunset amber `#FFB224`, hot magenta `#FF4FD0`, electric cyan `#1AF0FF` | neon orchid `#D45CFF`, magenta `#FF5CD6`, electric teal `#24F2F2` | emerald `#1FFF7A`, lime `#B5FF3D`, ice cyan `#00E5FF` |
| Art (opacity) | a sunset over a grid (25%) | a palm-tree sunset (32%) | wireframe mountains, a striped sun and a green grid (40%) |

**Outrun** (the default) is Outrun 1986: a twilight-indigo night with blazing sunset amber
and gold, hot magenta and coral, electric cyan highlights and warm off-white text.

**Vaporwave** is the playful one: neon orchid, magenta and electric teal with lavender-white
text over a night palm-tree sunset, with mint, lemon and peach accents. Shell syntax
highlighting follows the [Vaporwave '95](https://github.com/Alextricityy/vaporwave-vscode) VS
Code theme's token roles (keywords orchid, strings mint, commands teal, numbers pink, types
lemon, parameters peach).

**Cyberpunk** is the dark, hard-edged one: matrix emerald, lime and ice cyan on obsidian,
with magenta and amber for alerts and branches, cool white text, lime strings and green
commands.

All three share one colour hierarchy, so the prompt reads the same in each: the OS badge is
the theme's pink (primary), the path its cyan (secondary), git its purple, turning yellow
when the tree is dirty, blue when ahead, orange when behind and red when diverged; the
status is green, or red after a failure. `palette` prints a theme's 16 colours, those prompt
roles and a highlighted command line, all in 24-bit colour, so `palette cyberpunk` shows a
theme before you switch to it.

**The window matches the theme too.** Each theme has a Terminal window theme (its `chrome` in
`themes/<name>.json`): the tab row in the night background, the active tab in the pane's own
background so it flows into the terminal, inactive tabs a shade lighter, close buttons only on
hover, and on Windows 11 a window border in the theme's pink (dim when the window isn't focused).
`theme` switches it with the colours, unless you've picked a window theme of your own.

A theme switch updates `settings.json` (Terminal applies it to open windows straight away),
saves the choice for new shells, and recolours the current shell's prompt, syntax
highlighting and fzf. Shells that are already open keep their prompt and syntax colours
until restarted. Run `theme` on its own to see the current settings. From a shell without
the profile, use `.\Set-TerminalTheme.ps1`, which takes the same arguments.

### The glow and the text shadow

Windows Terminal has no CSS, so both effects are a pixel shader that Terminal runs over each
frame it draws. The shared code is [`terminal/neon.hlsli`](terminal/neon.hlsli).

**The text shadow** keeps text crisp over the background art. Behind each line of text, the
shader lays a soft dark band, so every colour stays readable even over the sun, while the art
shows at the theme's opacity everywhere else. The band follows whole lines and bridges the gaps
between words rather than outlining each letter. It's on whenever a background image is:
`terminal/<theme>-shadow.hlsl` with the glow off, `terminal/<theme>-glow.hlsl` with it on.
The band's colour and darkness are the theme's `shadow` in `themes/<name>.json`;
`.\tools\Build-Themes.ps1` writes them into those two files, because a shader can't read
JSON.

**Dimmed unfocused panes** (on by default, `theme -Dim Off` to stop): a pane without focus
uses `terminal/<theme>-dim.hlsl`, which draws the text shadow and then darkens every colour to
60%, and shows the art at half its opacity. With three or four panes open, the one you're typing
in is the bright one. Terminal treats every pane as unfocused when the window loses focus, so the
whole window dims then too.

**The glow** (`theme -Glow On`) adds neon light around coloured text:

- Only saturated colours glow. Plain text in the foreground colour stays crisp, because a
  halo around every character smears it. Magenta, cyan, amber and mint glow; near-whites and
  greys barely do.
- Two layers: a tight halo that hugs the strokes, and a wide, faint bloom around it. The
  glow's colour is pushed towards the pure hue, so it reads as coloured light, not a pale
  wash.
- It stays off the glyphs and out of a thin gap around them, so it never fills the holes
  inside letters (a, e, o) or the space between strokes. Letters, icons and the dark text
  inside prompt segments stay as sharp as they are with the glow off.

Neither animates, so Terminal only redraws when the text changes and there's no idle GPU
cost. Both skip their sampling wherever it can't change the pixel (the shadow under text,
the halo on glyphs). Tune them with the constants at the top of `neon.hlsli` (shadow reach,
the glow's core and bloom strength and radius, its gap, saturation cut-off) and the theme's `shadow`. Terminal compiles the shader when a window
opens, so open a new window to see an edit.

### Backgrounds

Outrun's and Vaporwave's art is 960×540 and Cyberpunk's 1280×720 (thin wireframe lines
need the extra pixels). All three loop seamlessly over 40 frames: the grid moves by exactly one line
spacing per loop, so the last frame flows into the first with no jump. Only the main pwsh
profile has a background. The whole point of the separate admin and night schemes is that
those shells look different at a glance.

After regenerating an image, restart Terminal (close every window). It caches images by
path, so until then it keeps showing the old one, even in new windows.

If the animation bothers you or costs GPU, use `theme -Background Static` (zero animation
cost) or `None`. Animated backgrounds have historically crashed Terminal on some
GPU/driver combinations: if Terminal becomes unstable, rule that out first.

### Contrast

Every terminal colour is checked against what is really behind it: the brightest area of the
artwork (the sun), composited over the scheme background at the theme's opacity, then
darkened by the text shadow (the theme's `shadow`). Checking against the
flat background would be optimistic, because text that crosses the sun still has to be
readable. Every foreground and ANSI colour in all three themes reaches WCAG AA for normal
text (4.5:1), `brightBlack` included, so comments, hints and history predictions stay
readable in a bright room. No theme lists any `accents` (colours allowed 3:1).
`tools/Test-Contrast.ps1` prints the full table, and CI runs it.

The art is a scrim, not a layer: each theme shows it at a low opacity (Outrun 25%, Vaporwave
32%, Cyberpunk 40%) over a near-black scheme background, so the sun, grid and palms are
atmosphere behind `git log` and `ls`. Blending towards near-black darkens colours without
greying them. Even with no text shadow at all, every colour stays above 3:1 over the
brightest part of the art. For more art, raise it with `theme -Opacity 0.6`.

## What gets installed

**The prompt** is oh-my-posh. The left side shows the OS badge, path, and git status with
ahead/behind colouring. The right side shows the .NET SDK version, Node version and package
manager, Azure subscription, command duration (only past 1s), exit code and clock. Everything
on the right is *contextual*: .NET only appears in a folder with a `.csproj`/`.sln`, and Node
only where there's a `package.json`, so the prompt tells you which stack you're standing in.

**Transient prompt.** Once a command finishes, its prompt collapses to a bare `❯`, so
scrolling back isn't a wall of repeated path banners. **Tooltips:** type `git` and a space,
and the branch appears on the right. The same works for `dotnet`, `npm` and `az`.

### Tools (winget)

| Tool | What it replaces |
|---|---|
| `fzf` | fuzzy picker behind Ctrl+R / Ctrl+T / Ctrl+F |
| `zoxide` | `cd`: `z api` jumps to the API project from anywhere |
| `ripgrep` | `findstr` / `Select-String`, ~10× faster, respects .gitignore |
| `fd` | `Get-ChildItem -Recurse` |
| `bat` | `cat` with syntax highlighting |
| `eza` | `ls` with icons and git status per file |
| `delta` | git's default diff pager: side-by-side, syntax highlighted |
| `lazydocker` | Docker containers, logs and stats, here or on a server over SSH (`ld`) |
| `lazygit` | staging hunks without leaving the terminal |
| `gh` | PRs, issues and CI status from the shell |
| `jq` | JSON on the command line |
| `nvm` / `pnpm` | Node version switching, fast installs |
| .NET 10 SDK, Azure CLI, PowerToys | |

### PowerShell modules

- **PSReadLine** with `PredictionSource HistoryAndPlugin` and ListView. Start typing and you
  get a ranked dropdown of matching past commands. Press `F2` to switch between list and inline view.
- **CompletionPredictor** feeds tab-completion results into that same dropdown.
- **Terminal-Icons** and **PSFzf**, plus **posh-git**, which loads lazily on the first `git` call.

## Tabs, layouts and the new-tab menu

Terminal opens maximised with a wide main pane and a 35% side pane. Change the startup shape
with `startupActions` in [`terminal/settings.json`](terminal/settings.json), then run
`Sync-TerminalSettings`.

**Layouts** live in [`terminal/layouts.json`](terminal/layouts.json). `layout` lists them, and
`layout <name>` opens one in a new tab, every pane starting in the current directory:

| Layout | Panes |
|---|---|
| `dev` | a wide main pane, a 35% side pane, and a strip under the main one |
| `agents` | two Claude Code sessions side by side, lazygit under the right one |
| `ssh <host>` | an SSH session, with lazydocker and `top` on the same host beside it |

```
┌──────────────────┬──────────────────┐      ┌────────────────────┬─────────────────┐
│                  │                  │      │                    │ lazydocker      │
│  Claude Code     │  Claude Code     │      │  ssh host          │ (host's Docker) │
│                  ├──────────────────┤      │                    ├─────────────────┤
│                  │  lazygit         │      │                    │ top             │
└──────────────────┴──────────────────┘      └────────────────────┴─────────────────┘
            layout agents                               layout ssh devbox
```

The layouts without parameters are also Terminal actions: in the command palette (type
"Layout") and in the new-tab menu's Layouts folder. Started from there, they open in the
profile's own directory rather than the current one.

**The new-tab menu** (the ⌄ next to the tabs) lists PowerShell, Claude Code and Admin first, then
a **Remote** folder with a profile per host in `~/.ssh/config`, the **Layouts** folder, and every
other profile.

## Keys

### Panes and tabs

| Key | Action |
|---|---|
| `alt+shift+d` | split pane, auto direction |
| `alt+shift++` / `alt+shift+-` | split right / down |
| `ctrl+alt+shift+v` | split into a VS Developer shell (if Visual Studio is installed) |
| `ctrl+alt+shift+u` | split into WSL (if a distro is installed) |
| `alt+←↑↓→` | move focus between panes |
| `ctrl+alt+shift+←↑↓→` | resize the focused pane |
| `alt+shift+z` | zoom the focused pane full-tab |
| `alt+shift+s` | flip split orientation |
| `ctrl+shift+w` | close pane |
| `ctrl+alt+shift+b` | broadcast input to all panes |
| `ctrl+shift+1` / `2` / `3` / `4` / `7` | new tab: pwsh / admin / VS devshell / Claude Code / WSL |
| `ctrl+alt+shift+a` | split into Claude Code (if it's installed) |
| `ctrl+shift+p` | command palette |
| ``win+` `` | quake-mode drop-down terminal |
| `shift+f11` | focus mode (hide chrome) |
| `ctrl+shift+k` | clear scrollback |

### Shell

| Key | Action |
|---|---|
| `ctrl+r` | fuzzy history search |
| `ctrl+t` | fuzzy file picker, inserts the path |
| `ctrl+f` | fuzzy directory jump (zoxide history) |
| `→` | accept the whole inline prediction |
| `ctrl+→` | accept one word of it |
| `F2` | switch prediction view |
| `alt+a` | cycle through the arguments of the current command |
| `alt+enter` | newline without running |
| `ctrl+w` / `ctrl+u` | delete word back / line back |
| `alt+s` | rewrap the current line to run elevated |

### Sent to the shell

`ctrl+alt+g` → lazygit · `ctrl+alt+r` → `dotnet watch run` · `ctrl+alt+s` → `git status`

## Commands the profile adds

**Theme**: `theme [outrun|vaporwave|cyberpunk] [-Glow On|Off] [-Background Animated|Static|None] [-Opacity 0.2] [-Dim On|Off]`;
`palette [name]` shows a theme's colours (the current one by default), including each role's
background and tab colour

**Layouts**: `layout` lists them, `layout <name> [host]` opens one (see [Tabs, layouts and the
new-tab menu](#tabs-layouts-and-the-new-tab-menu)). `Sync-TerminalSettings` merges the kit into
Terminal's settings again, as the installer does: run it after adding a host to
`~/.ssh/config` or installing Claude Code, to get their profiles.

**Agents** (Claude Code in git worktrees):
- `cw <branch>`: makes a worktree for the branch in `<repo>.worktrees\<branch>` next to the
  repository (branching from this checkout's HEAD, or `-Base origin/main`; an existing branch or
  worktree is reused) and opens Claude Code there in a new tab titled `<repo>:<branch>`, in the
  agent colours. `cw` alone picks an existing worktree with fzf. `-Here` uses this pane,
  `-NoAgent` opens a shell instead.
- `cwl`: the repository's worktrees. `cwrm [branch]`: removes one (git refuses if it has
  uncommitted changes; `-Force` overrides), then deletes its branch if it's merged.
- In a linked worktree the prompt's git segment starts with 󰙅, so you know you're in an
  agent's checkout rather than the main one.

**SSH**:
- `s [host]`: SSH to a host from `~/.ssh/config` in a new tab, in the remote colours, titled
  with the host. With no host, pick one with fzf (the preview shows what `ssh -G` resolves it
  to). `-Here` uses this pane, `-Layout` opens the `ssh` layout.
- `ld [host]`: lazydocker, here or on a host's Docker over SSH (`ld root@server`). The SSH user
  must be allowed to run `docker` on that host.

**Git**: `gs` `gd` `gds` `ga` `gaa` `gc <msg>` `gca` `gco` `gcb` `gp` `gpf` `gpl`
`gf` `gl` `gsw` `gst` `gstp` `gwip` `gundo`
- `gb`: fuzzy branch switcher with a commit-log preview
- `gclean`: deletes local branches whose remote is gone
- `lg`: lazygit

**.NET**: `db` `dr` `dw` (watch run) `dwt` (watch test) `dt` `dcl` `dfmt` `drs`
`dap` `dnew` `dsln` `def` (ef) `dout` (publish Release)
- `dnuke`: removes every `bin/` and `obj/` under the tree (supports `-WhatIf`)

**Node**: `n` `ni` `nid` `nr` `nrb` `nrd` `nrt` `nrl` `nx` · pnpm: `p` `pi` `pr` `pd` · `tsc` `tscw`
- `ns`: fuzzy-pick a script from package.json and run it
- `nnuke`: removes `node_modules`, `.next`, `dist`, `.turbo`, `.vite`

`gc`, `gp`, `gl` and `ni` are also built-in PowerShell aliases (`Get-Content`,
`Get-ItemProperty`, `Get-Location`, `New-Item`). The profile removes those aliases so
the shortcuts work. Use the full cmdlet names if you need them.

**Navigation**: `..` `...` `....` `dev` `repos` `mkcd <dir>` `up [n]` `z <partial>` `lt` (tree)

**Utilities**: `which` `touch` `grep` (ripgrep) `reload`
- `prof` / `poshconf` / `wtconf`: edit the profile / prompt / Terminal settings
- `Get-Port 3000` / `killport 3000`: the "port already in use" fixer
- `Reset-ProfileCache`: clears the cached init and completion scripts (do this if the
  prompt misbehaves after an oh-my-posh upgrade)
- `Get-ProfileLoadTime`: measures cold start in ms

## Claude Code

If Claude Code is installed, the kit adds:

- **A Claude Code profile** (`ctrl+shift+4`, or the new-tab menu): Claude Code in the agent
  colours. When it exits, the pane stays as a shell.
- **A status line in the theme** (`prompt/claude.omp.json`, rendered by `oh-my-posh claude`): the
  model, the branch (with 󰙅 in a worktree), the context window used, and the session's cost and
  time, in the same palette roles as the prompt. It follows `theme` like the prompt does, because
  Claude Code passes on the shell's `DEV_TERMINAL_THEME`.
- **Tab alerts.** Claude Code rings the terminal bell when it finishes or needs you
  (`preferredNotifChannel: terminal_bell`; in Windows Terminal it otherwise sends nothing).
  Terminal then puts a bell on the tab, flashes the pane, and flashes the taskbar if the window
  is in the background (`bellStyle: window, taskbar`). While it works, Claude Code shows
  Terminal's progress ring on the tab.

## Startup performance

The profile caches expensive init scripts (`oh-my-posh init`, `gh` and `pnpm` completions,
`zoxide`) in `%LOCALAPPDATA%\pwsh-profile-cache` and regenerates them only when the
executable (or, for oh-my-posh, `dev.omp.json`) changes. Terminal-Icons and PSFzf load the
first time the shell is idle, usually while you type your first command, so they don't
hold up the first prompt. posh-git loads lazily behind a `git` function wrapper, and
`theme`'s module (`lib\DevTerminal`) loads itself on first use.

The prompt caches the .NET SDK and Node versions per folder (an hour for .NET, two minutes
for Node), so it doesn't run `dotnet --version` on every Enter. After `nvm use`, the
version shown catches up within two minutes.

```powershell
$env:PROFILE_TIMING = '1'   # prints load time on every start
Get-ProfileLoadTime         # or measure a cold start
```

Under ~400ms is healthy.

## Troubleshooting

**"Unable to find the following fonts: CaskaydiaCove NF"**: the font isn't installed. Run
`.\Install-DevTerminal.ps1 -SkipTools -SkipModules`. It tries oh-my-posh's font installer,
then downloads the Nerd Fonts release and installs it per-user (no admin). Then quit Terminal
completely. Nerd Fonts 3.x registers the family as `CaskaydiaCove NF`, and older releases as
`CaskaydiaCove Nerd Font`. The installer writes whichever one is installed into `settings.json`.

**Boxes or question marks instead of icons**: the font is installed but not selected.
Settings → Defaults → Appearance → Font face → `CaskaydiaCove NF`.

**The profile won't load ("running scripts is disabled", or "not digitally signed")**:
files from a downloaded ZIP are marked as coming from the internet. The installer unblocks
the repo's scripts. To do it by hand: `Get-ChildItem -Recurse *.ps1, *.psm1 | Unblock-File`.

**No Claude Code profile, or no SSH hosts in the new-tab menu**: both are added when
settings.json is merged. Run `Sync-TerminalSettings` after installing Claude Code or editing
`~/.ssh/config`.

**`ld <host>` can't connect to Docker**: lazydocker reaches the host's Docker over SSH, so the
SSH user needs Docker access there (in the `docker` group, or root). Try `ssh <host> docker ps`.

**No "Developer PowerShell for VS" profile**: the installer finds Visual Studio with
`vswhere`, any edition. Without VS, the profile is hidden and its keys are left unbound.

**WSL**: Terminal generates WSL profiles itself. The kit gives them the night scheme unless
you've picked a scheme for them, and points `ctrl+shift+7` / `ctrl+alt+shift+u` at the first one.

**`~\source` doesn't exist**: profiles start there if it exists, and in your home folder if not.

**The glow looks wrong or Terminal shows a shader error**: `theme -Glow Off`, or
`theme -Background None` to drop the shader entirely (the text shadow is only used with a
background image). The shader needs Terminal's default (Direct3D) renderer.

## Development

```
Install-DevTerminal.ps1   installer (stages 1-4)
Set-TerminalTheme.ps1     theme switcher for any shell
lib/                      DevTerminal/ (module: install, settings merge, theme switching)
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

## License

[MIT](LICENSE)
