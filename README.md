# dev-terminal: neon themes for Windows Terminal

One command sets up Windows Terminal and PowerShell 7 with neon themes (Outrun, Vaporwave and
Cyberpunk, with animated backgrounds, plus the flat Vaporwave '95), an optional glow, a themed
prompt, and the command-line tools for Node/TypeScript and .NET work.

![Vaporwave with the glow on](docs/vaporwave.png)

| Outrun | Cyberpunk | Vaporwave '95 |
|---|---|---|
| ![Outrun with the glow on](docs/outrun.png) | ![Cyberpunk with the glow on](docs/cyberpunk.png) | ![Vaporwave '95: flat, no art, glow off, in the VS Code theme's colours](docs/vaporwave95.png) |

## Install

In PowerShell (the Windows PowerShell that comes with Windows is fine):

```powershell
irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/install.ps1 | iex
```

Then close every Windows Terminal window and open it again: the font and the art only load at start.

It needs Windows 10 or 11 with winget (part of "App Installer" from the Microsoft Store). It installs
Git if you don't have it, clones this repo to `~\source\Terminal`, and runs the installer from there.
Keep that folder: the kit runs from it. Windows may ask for permission for some of the app
installers.

To pick a theme or add the .NET SDK, or to see what would change first:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/install.ps1))) -Theme Vaporwave -Glow On -DotNet
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/install.ps1))) -WhatIfOnly
```

| Option | Effect |
|---|---|
| `-Theme Vaporwave` / `Cyberpunk` / `Vaporwave95` | the theme to start with (default Outrun) |
| `-Glow On` | the neon glow on coloured text |
| `-Background Static` / `None` | a still image, or no image (default animated) |
| `-DotNet` | also install the .NET 10 SDK |
| `-Azure` | also install the Azure CLI |
| `-SkipTools` `-SkipFont` `-SkipModules` `-SkipConfig` | skip a step |
| `-SkipClaude` | leave Claude Code's settings alone |
| `-FallbackFont` | use Windows' Cascadia Mono if the Nerd Font can't be installed (no icons) |
| `-WhatIfOnly` | print what would change, change nothing else (Git and the clone still happen) |
| `-Path D:\dev\Terminal` | clone somewhere else |

## What it installs, and why

Anything already installed is skipped.

**Apps** (with winget):

| App | Why |
|---|---|
| PowerShell 7 | the shell everything runs in (only if you don't have it) |
| Windows Terminal | the terminal (Windows 11 already has it) |
| Git | the clone, and the prompt's git status |
| [oh-my-posh](https://ohmyposh.dev) | draws the prompt: path, git, .NET and Node versions, exit code |
| [fzf](https://github.com/junegunn/fzf) | fuzzy pickers: `Ctrl+R` history, `Ctrl+T` files, `Ctrl+F` folders, branches, SSH hosts |
| [zoxide](https://github.com/ajeetdsouza/zoxide) | `z api` jumps to a folder you've been to |
| [ripgrep](https://github.com/BurntSushi/ripgrep) | `grep`: fast, and skips what `.gitignore` lists |
| [fd](https://github.com/sharkdp/fd) | finds the files behind `Ctrl+T` |
| [bat](https://github.com/sharkdp/bat) | `cat` with syntax highlighting |
| [eza](https://github.com/eza-community/eza) | `ls` with icons and each file's git status |
| [delta](https://github.com/dandavison/delta) | git diffs side by side, highlighted |
| [lazygit](https://github.com/jesseduffield/lazygit) | git in a full-screen UI (`lg`) |
| [lazydocker](https://github.com/jesseduffield/lazydocker) | Docker in a full-screen UI (`ld`), here or on a server over SSH |
| [yazi](https://github.com/sxyazi/yazi) | a file manager in the terminal, with previews (`y`) |
| [glow](https://github.com/charmbracelet/glow) | reads Markdown nicely: `glow README.md` |
| GitHub CLI | pull requests, issues and CI from the shell |
| jq | JSON on the command line |
| [fnm](https://github.com/Schniz/fnm) and the latest LTS Node | Node versions, switched by a folder's `.nvmrc` as you move around |
| pnpm | Node packages, fast |
| .NET 10 SDK (with `-DotNet`) | C# and .NET (the current LTS) |
| Azure CLI (with `-Azure`) | `az`, and the prompt's Azure subscription |

**Font:** CaskaydiaCove Nerd Font, for you only (no admin). It's Cascadia Code with the icons that the
prompt and `ls` draw.

**PowerShell modules**, for you only: CompletionPredictor (adds tab completions to PSReadLine's
dropdown of predictions), PSFzf (wires fzf to `Ctrl+R` and `Ctrl+T`) and posh-git (git tab
completion). PSReadLine itself comes with PowerShell 7; the profile turns on its prediction dropdown
and colours it in the theme.

**Settings it changes.** Your profile, Terminal's settings and Claude Code's settings are backed up
first, as `<file>.bak-<date>-<time>`:

- **Your PowerShell profile** (`$PROFILE`) gets one line on top that loads `profile/profile.ps1` from
  the clone. Your own lines stay below it.
- **Windows Terminal's `settings.json`** is merged, not replaced. The kit adds its colour schemes, a
  window theme, its profiles (PowerShell, Admin, Claude Code, a Node REPL, the Visual Studio
  developer shell, and one per host in `~/.ssh/config`) and its keys. Your own profiles, schemes and keys
  stay, but where one of your keys clashes with one of the kit's, the kit's wins. The global options
  and profile defaults in [`terminal/settings.json`](terminal/settings.json) replace yours:
  PowerShell 7 becomes the default profile, Terminal opens maximised with two panes, and every
  profile gets the kit's font, cursor and padding. The merge also drops the comments in the file
  (the backup keeps them).
- **git's global config** (not backed up; the values are listed here): delta becomes the pager (`core.pager`, `interactive.diffFilter`, the
  `delta.*` options) and `merge.conflictStyle` becomes `zdiff3`. If `core.sshCommand` isn't set, it
  points git at Windows' OpenSSH, so git and `ssh` share ssh-agent's keys.
- **Claude Code** (only if it's installed): a status line in the theme's colours and the terminal
  bell for alerts, in `~/.claude/settings.json`, each only if you haven't set your own.

The theme and startup layout you choose are saved in `%LOCALAPPDATA%\dev-terminal\state.json`.

## Use it

```powershell
theme vaporwave        # switch theme: outrun, vaporwave, cyberpunk, vaporwave95 (open windows change straight away)
theme -Glow On         # the neon glow
palette cyberpunk      # show a theme's colours without switching to it
layout agents          # two Claude Code panes and lazygit in a new tab (layout: list them)
Set-TerminalStartup hub   # open every window as Claude Code, its background sessions, PowerShell and SSH
cw fix-login           # a git worktree for the branch, with Claude Code in a new tab
s                      # pick an SSH host from ~/.ssh/config, open it in a new tab
```

The [guide](docs/guide.md) has the rest: the themes and the glow, layouts, every key and command,
and troubleshooting.

## Update or remove

**Update:** run the install line again. It pulls the repo and skips everything that's already
installed.

**Remove:** one line, in any PowerShell window:

```powershell
irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/uninstall.ps1 | iex
```

It takes out what the installer changed, and only while it still has the kit's value:

- **Windows Terminal:** the kit's profiles, colour schemes, window themes, keys and new-tab menu.
  The window options it set (startup layout, size, font and so on) go back to Terminal's defaults.
  Your own profiles, schemes, keys and settings stay.
- **Your PowerShell profile:** the line that loads the kit. Your own lines stay.
- **git:** delta as the pager, zdiff3 conflicts, and `core.sshCommand` if the kit set it.
- **Claude Code:** the status line and the terminal bell.
- **The saved theme and startup layout, and the profile's caches** in `%LOCALAPPDATA%`.
- **`~\source\Terminal`**, the folder the installer cloned, unless you've changed or committed
  anything in it.

Every file it changes is backed up first, as `<file>.bak-<timestamp>`. It leaves PowerShell 7,
Windows Terminal, Git, the font and the tools. Options go on the end of the scriptblock form:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/uninstall.ps1))) -WhatIfOnly
```

| Option        | What it does                                                                     |
| ------------- | -------------------------------------------------------------------------------- |
| `-WhatIfOnly` | Show what it would change, and change nothing.                                   |
| `-Tools`      | Also uninstall the tools and modules it added (not Git, Terminal, .NET or Azure). Leave it out if you used any of them before. |
| `-KeepRepo`   | Keep `~\source\Terminal`.                                                        |
| `-Path <dir>` | The kit's folder, if your profile no longer loads it.                            |

From a clone, `.\Uninstall-DevTerminal.ps1` does the same but leaves the folder. To put Terminal's
settings back exactly as they were before the install, copy the oldest `settings.json.bak-...`
over `settings.json` in `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\`.

## Contributing

[Developing dev-terminal](docs/development.md) covers how the repo works, the checks CI runs, and how
to add a theme.

## Credits

- Vaporwave's syntax colours follow the [Vaporwave '95](https://github.com/Alextricityy/vaporwave-vscode) VS Code theme.
- Built on [Windows Terminal](https://github.com/microsoft/terminal), [Oh My Posh](https://ohmyposh.dev),
  [Nerd Fonts](https://www.nerdfonts.com) and the tools in the table above.

## License

[MIT](LICENSE)
