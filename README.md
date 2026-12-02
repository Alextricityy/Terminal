# Windows Terminal dev setup — Outrun · PowerShell 7 · Node/TypeScript · .NET/C#

## Already set up? Just want the theme

```powershell
.\Apply-OutrunTheme.ps1
```

Deploys the colours, prompt palette and animated background without touching your
tooling. Options:

| Flag | Effect |
|---|---|
| `-Opacity 0.35` | stronger background (default `0.20`) |
| `-Static` | use the still PNG instead of the animated GIF |
| `-NoBackground` | colours only |

Quit Windows Terminal completely afterwards — every window. Settings are read at launch.

---

## The Outrun theme

Three schemes, so you always know which shell you're in:

| Scheme | Used by | Background |
|---|---|---|
| **Outrun** | main pwsh | `#1A0B2E` + animated sunset grid at 20% |
| **Outrun Admin** | elevated pwsh | `#33061F` crimson — hard to mistake for a normal tab |
| **Outrun Night** | VS devshell, WSL, Node REPL | `#120726`, no background image |

Shared neon ramp: hot pink `#FF2D95`, cyan `#2EF0FF`, mint `#3EE8B5`, amber `#FFC857`,
violet `#B57BFF`.

**The background** (`outrun-background.gif`) is generated, not downloaded — 960×540,
40 frames, seamlessly looping. The grid's depth offset advances by exactly one line
spacing per loop, so frame 40 is pixel-identical to frame 0 and there's no visible jump.
A still `outrun-background.png` is included for zero animation cost.

Every scheme colour was contrast-checked against the *blended* backdrop — scheme
background composited with the brightest part of the artwork (the sun) at 20% opacity —
rather than against the flat background, which would have been optimistic. All foreground
colours clear WCAG AA at normal text size except the three neons used only for accents,
which clear AA-large. `brightBlack` was lightened from `#7B66A0` to `#9484BC` because it
scored 2.34:1 over the sun.

**If the animation bothers you or costs GPU:** `.\Apply-OutrunTheme.ps1 -Static`, or set
`backgroundImageOpacity` to `0` in settings.json. Animated backgrounds have historically
caused crashes on some GPU/driver combinations — if Windows Terminal becomes unstable,
that's the first thing to rule out.

---

## Full install from scratch

Run the installer, restart the terminal, done.

```powershell
# from the folder containing all four files
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\Install-DevTerminal.ps1
```

Add `-WhatIfOnly` to see what it would do first. Existing configs are backed up as
`<file>.bak-<timestamp>` — nothing is destroyed.

| File | Goes to |
|---|---|
| `Install-DevTerminal.ps1` | run in place |
| `Apply-OutrunTheme.ps1` | run in place — theme only |
| `Fix-DevTerminalSetup.ps1` | run in place — repairs module/font failures |
| `windows-terminal-settings.json` | `…\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json` |
| `outrun-background.gif` / `.png` | `…\Microsoft.WindowsTerminal_8wekyb3d8bbwe\RoamingState\` |
| `Microsoft.PowerShell_profile.ps1` | wherever `$PROFILE.CurrentUserCurrentHost` points |
| `dev.omp.json` | `~\.config\oh-my-posh\` |

The background is referenced as `ms-appdata:///roaming/outrun-background.gif`, which
Windows Terminal resolves to its own RoamingState folder — no environment-variable
expansion, no absolute paths to break.

Note the profile destination: on a machine with OneDrive Known Folder Move, Documents is
redirected (e.g. `C:\Users\you\OneDrive - Org\Documents`), so the scripts ask PowerShell
where its profile actually lives rather than assuming `%USERPROFILE%\Documents`.

---

## What gets installed and why

**The prompt.** oh-my-posh with a custom Catppuccin Mocha theme. Left side: OS badge,
path, git status with ahead/behind colouring. Right side: .NET SDK version, Node
version + package manager, Azure subscription, command duration (only past 1s), exit
code, clock. Everything on the right is *contextual* — the .NET segment only appears
in a folder with a `.csproj`/`.sln`, Node only where there's a `package.json`. Since
you switch between both stacks, the prompt tells you which one you're standing in.

**Transient prompt** is on. Once a command finishes, its prompt collapses to a bare
`❯`, so scrolling back through a session isn't a wall of repeated path banners.

**Tooltips** are on. Type `git` and press space — the branch appears on the right. Same
for `dotnet`, `npm`, `az`.

### Tools (winget)

| Tool | What it replaces |
|---|---|
| `fzf` | fuzzy picker behind Ctrl+R / Ctrl+T / Ctrl+F |
| `zoxide` | `cd` — `z api` jumps to the API project from anywhere |
| `ripgrep` | `findstr` / `Select-String`, ~10× faster, respects .gitignore |
| `fd` | `Get-ChildItem -Recurse` |
| `bat` | `cat` with syntax highlighting |
| `eza` | `ls` with icons and git status per file |
| `delta` | git's default diff pager — side-by-side, syntax highlighted |
| `lazygit` | staging hunks without leaving the terminal |
| `gh` | PRs, issues, CI status from the shell |
| `jq` | JSON on the command line |
| `nvm` / `pnpm` | Node version switching, fast installs |
| .NET 9 SDK, Azure CLI, PowerToys | — |

### PowerShell modules

- **PSReadLine** with `PredictionSource HistoryAndPlugin` + ListView. This is the single
  biggest change to how the shell feels — start typing and you get a ranked dropdown of
  matching past commands. Press `F2` to toggle between list and inline view.
- **CompletionPredictor** — feeds tab-completion results into that same dropdown.
- **Terminal-Icons**, **PSFzf**, **posh-git** (lazy-loaded on first `git` call).

---

## Layout

Terminal opens maximised with a wide main pane and a 35% side pane. The intended shape
for a working session:

```
┌─────────────────────────────┬──────────────┐
│                             │              │
│   editor / dotnet watch     │  git, tests  │
│                             │              │
├─────────────────────────────┤              │
│   npm run dev               │              │
└─────────────────────────────┴──────────────┘
```

Change the startup shape by editing `startupActions` at the top of settings.json.

Tabs: `ctrl+shift+1/2/3` open the first three profiles (pwsh, admin, VS dev shell),
`ctrl+shift+7` opens WSL.

---

## Keys

### Panes and tabs

| Key | Action |
|---|---|
| `alt+shift+d` | split pane, auto direction |
| `alt+shift++` / `alt+shift+-` | split right / down |
| `ctrl+alt+shift+v` | split into a VS Developer shell |
| `ctrl+alt+shift+u` | split into WSL |
| `alt+←↑↓→` | move focus between panes |
| `ctrl+alt+shift+←↑↓→` | resize the focused pane |
| `alt+shift+z` | zoom the focused pane full-tab |
| `alt+shift+s` | flip split orientation |
| `ctrl+shift+w` | close pane |
| `ctrl+alt+shift+b` | broadcast input to all panes |
| `ctrl+shift+p` | command palette |
| `win+\`` | quake-mode drop-down terminal |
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

---

## Commands the profile adds

**Git** — `gs` `gd` `gds` `ga` `gaa` `gc <msg>` `gca` `gco` `gcb` `gp` `gpf` `gpl`
`gf` `gl` `gsw` `gst` `gstp` `gwip` `gundo`
- `gb` — fuzzy branch switcher with a commit-log preview
- `gclean` — deletes local branches whose remote is gone
- `lg` — lazygit

**.NET** — `db` `dr` `dw` (watch run) `dwt` (watch test) `dt` `dcl` `dfmt` `drs`
`dap` `dnew` `dsln` `def` (ef) `dout` (publish Release)
- `dnuke` — removes every `bin/` and `obj/` under the tree (supports `-WhatIf`)

**Node** — `n` `ni` `nid` `nr` `nrb` `nrd` `nrt` `nrl` `nx` · pnpm: `p` `pi` `pr` `pd`
· `tsc` `tscw`
- `ns` — fuzzy-pick a script from package.json and run it
- `nnuke` — removes `node_modules`, `.next`, `dist`, `.turbo`, `.vite`

**Navigation** — `..` `...` `....` `dev` `repos` `mkcd <dir>` `up [n]` `z <partial>`
`lt` (tree)

**Utilities** — `which` `touch` `grep` (ripgrep) `prof` (edit profile) `reload`
`theme` `wtconf`
- `Get-Port 3000` / `killport 3000` — the "port already in use" fixer
- `Reset-ProfileCache` — clears cached completion scripts
- `Get-ProfileLoadTime` — measures cold start in ms

---

## Startup performance

The profile caches expensive completion generators (`gh`, `pnpm`) to
`%LOCALAPPDATA%\pwsh-profile-cache` and regenerates only when the executable changes.
posh-git is lazy-loaded behind a `git` function wrapper, so it costs nothing until you
actually run git.

Check the cost:

```powershell
$env:PROFILE_TIMING = '1'   # prints load time on every start
Get-ProfileLoadTime         # or measure a cold start
```

Under ~400ms is healthy. If it's slower, comment out the `Import-CachedInit` lines and
re-measure.

---

## If something looks wrong

Most install-time failures are fixed by:

```powershell
.\Fix-DevTerminalSetup.ps1        # both fixes
.\Fix-DevTerminalSetup.ps1 -FontOnly
.\Fix-DevTerminalSetup.ps1 -ModulesOnly
```

**"A parameter cannot be found that matches parameter name 'AcceptLicense'"** — you ran
the installer under Windows PowerShell 5.1, which ships PowerShellGet 1.0.0.1.
`-AcceptLicense` arrived in PowerShellGet 2.0. It's not a typo in the script; the cmdlet
genuinely lacks the parameter on that version. Worse, modules installed from 5.1 go to
`~\Documents\WindowsPowerShell\Modules`, which pwsh 7 never reads — so even a successful
install wouldn't have helped. `Fix-DevTerminalSetup.ps1` re-execs itself into pwsh 7,
upgrades PowerShellGet, and passes only the parameters the installed client supports.

**"Unable to find the following fonts: CaskaydiaCove Nerd Font"** — that's Windows
Terminal reporting that settings.json references a font that isn't installed; the font
step didn't complete. `Fix-DevTerminalSetup.ps1 -FontOnly` downloads the Nerd Fonts
CascadiaCode release and registers it per-user under
`%LOCALAPPDATA%\Microsoft\Windows\Fonts` + HKCU — no admin required. Add `-FallbackFont`
to fall back to stock `Cascadia Mono` if the download is blocked.

Either way, **quit Windows Terminal completely** afterwards — every window, not just the
tab. Fonts and settings are only read at process start.

**Boxes or question marks instead of icons** — the font is installed but not selected.
Settings → Defaults → Appearance → Font face → `CaskaydiaCove Nerd Font`.

**"Developer PowerShell for VS" profile fails** — the path in that profile assumes
VS 2022 Community. For Professional or Enterprise, edit the `commandline` in
settings.json and swap `Community` for your edition.

**Ubuntu profile is missing** — the WSL GUID differs per machine. Delete that profile
entry; Windows Terminal will regenerate a correct one automatically.

**`~\source` doesn't exist** — profiles start there. Either create it, or change
`startingDirectory` in settings.json and `$Global:Dev` at the top of the profile.

**Modules won't install** — run the installer from pwsh 7, not Windows PowerShell 5.1.

---

## Things deliberately left off

- **Acrylic/transparency** — off, and now doubly so: acrylic *plus* a background image
  makes text genuinely hard to read. The background image is the effect; pick one.
- **Background on every profile** — only the main pwsh profile has it. The whole point of
  the three schemes is that an elevated shell or a WSL pane looks different at a glance.
- **Starship** — a good prompt, but oh-my-posh's .NET and Azure segments are better on
  Windows and its transient-prompt support is more mature.
- **A greeting banner / fastfetch** — pure startup cost.

---

## Sources

- [Oh My Posh — Windows installation](https://ohmyposh.dev/docs/installation/windows)
- [Windows Terminal custom prompt setup — Microsoft Learn](https://learn.microsoft.com/en-us/windows/terminal/tutorials/custom-prompt-setup)
- [Windows Terminal settings schema](https://github.com/microsoft/terminal/blob/main/doc/cascadia/profiles.schema.json)
- [Windows Terminal documentation](https://aka.ms/terminal-documentation)
