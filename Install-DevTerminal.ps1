#Requires -Version 5.1
<#
.SYNOPSIS
    Sets up Windows Terminal + PowerShell 7 for Node/TypeScript and .NET/C#
    work, with the Outrun, Vaporwave and Cyberpunk themes.

.DESCRIPTION
    1. Tools      CLI tools via winget (fzf, zoxide, ripgrep, bat, eza, delta,
                  fnm and the latest LTS Node, ...); the .NET 10 SDK with
                  -DotNet, the Azure CLI with -Azure
    2. Font       CaskaydiaCove Nerd Font, per-user (no admin needed)
    3. Modules    PSFzf, CompletionPredictor, posh-git (PSReadLine ships
                  with PowerShell 7)
    4. Config     points $PROFILE at this repo's profile, merges the kit into
                  Windows Terminal's settings.json, sets delta as git's pager,
                  checks ssh-agent and points git at Windows' OpenSSH, and gives
                  Claude Code the themed status line and the terminal bell

    Nothing is copied out of the repo: the profile, prompt, shader and
    backgrounds are used in place, so `git pull` updates them. If you move
    the repo, re-run with -SkipTools -SkipFont -SkipModules.

    Your own Windows Terminal profiles, schemes and keybindings are kept, and
    every file it changes is backed up first as <file>.bak-<timestamp>.

    Started from Windows PowerShell 5.1, it installs PowerShell 7 if needed
    and re-runs itself there, passing on all arguments.

.PARAMETER Theme
    Theme to start with: outrun (default), vaporwave or cyberpunk. Switch later with `theme`;
    preview one first with `palette <name>`.

.PARAMETER Glow
    On or Off: the neon glow. Default Off. Switch later with `theme -Glow On`.

.PARAMETER Background
    Animated (default), Static or None.

.PARAMETER DotNet
    Also install the .NET 10 SDK (LTS). The prompt shows the SDK version in a
    folder with a .csproj or .sln, and the profile's dotnet shortcuts use it.

.PARAMETER Azure
    Also install the Azure CLI. The prompt then shows the active subscription.

.PARAMETER FallbackFont
    If the Nerd Font can't be installed, use "Cascadia Mono" (ships with
    Windows) so Terminal doesn't complain. Prompt icons won't render until a
    Nerd Font is installed.

.PARAMETER SkipClaude
    Leave Claude Code's settings (~/.claude/settings.json) alone.
.PARAMETER WhatIfOnly
    Show what would happen without changing anything.

.EXAMPLE
    .\Install-DevTerminal.ps1

.EXAMPLE
    .\Install-DevTerminal.ps1 -Theme Vaporwave -Glow On

.EXAMPLE
    .\Install-DevTerminal.ps1 -DotNet -Azure    # with the .NET 10 SDK and the Azure CLI

.EXAMPLE
    .\Install-DevTerminal.ps1 -SkipTools -SkipFont -SkipModules    # config only
#>
[CmdletBinding()]
param(
    [switch]$SkipTools,
    [switch]$SkipFont,
    [switch]$SkipModules,
    [switch]$SkipConfig,
    [switch]$SkipClaude,
    [switch]$WhatIfOnly,
    [string]$Theme,
    [ValidateSet('On', 'Off')][string]$Glow,
    [ValidateSet('Animated', 'Static', 'None')][string]$Background,
    [switch]$DotNet,
    [switch]$Azure,
    [switch]$FallbackFont
)

$ErrorActionPreference = 'Stop'

#region 0. PowerShell 7 -------------------------------------------------------

# Everything after this needs pwsh 7.4+. Keep this region Windows
# PowerShell 5.1-compatible.
if ($PSVersionTable.PSVersion -lt [version]'7.4') {
    Write-Host "Running under PowerShell $($PSVersionTable.PSVersion); the rest of the setup needs PowerShell 7.4+." -ForegroundColor Yellow

    . (Join-Path $PSScriptRoot 'lib\Relaunch.ps1')
    $pwsh = Find-DTPwsh

    if (-not $pwsh) {
        if ($WhatIfOnly) {
            Write-Host '  would install PowerShell 7 (winget: Microsoft.PowerShell), then continue there' -ForegroundColor DarkYellow
            return
        }
        Write-Host '  installing PowerShell 7 ...' -ForegroundColor Cyan
        winget install --id Microsoft.PowerShell --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
        $pwsh = "$env:ProgramFiles\PowerShell\7\pwsh.exe"
        if (-not (Test-Path $pwsh)) { throw 'PowerShell 7 did not install. Install it (winget install Microsoft.PowerShell) and re-run this script from pwsh.' }
    }

    $forward = ConvertTo-DTArgumentList $PSBoundParameters
    Write-Host "  continuing in $pwsh" -ForegroundColor Cyan
    & $pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

#endregion

Import-Module (Join-Path $PSScriptRoot 'lib\DevTerminal') -Force
$dry = [bool]$WhatIfOnly

Write-Host @'
+-------------------------------------------------------------+
|  dev-terminal  --  pwsh 7 / Node+TS / .NET / 3 neon themes  |
+-------------------------------------------------------------+
'@ -ForegroundColor Magenta
if ($dry) { Write-DTWarn 'DRY RUN: nothing will be changed.' }

#region 1. tools --------------------------------------------------------------

if (-not $SkipTools) {
    Write-DTStep '1/4  CLI tools (winget)'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-DTFail 'winget not found. Install "App Installer" from the Microsoft Store, then re-run.'
    }
    else {
        $packages = @(
            @{ Id = 'Microsoft.WindowsTerminal';  Label = 'Windows Terminal' }
            @{ Id = 'JanDeDobbeleer.OhMyPosh';    Label = 'oh-my-posh';        Probe = 'oh-my-posh' }
            @{ Id = 'junegunn.fzf';               Label = 'fzf';               Probe = 'fzf' }
            @{ Id = 'ajeetdsouza.zoxide';         Label = 'zoxide';            Probe = 'zoxide' }
            @{ Id = 'BurntSushi.ripgrep.MSVC';    Label = 'ripgrep';           Probe = 'rg' }
            @{ Id = 'sharkdp.fd';                 Label = 'fd';                Probe = 'fd' }
            @{ Id = 'sharkdp.bat';                Label = 'bat';               Probe = 'bat' }
            @{ Id = 'eza-community.eza';          Label = 'eza';               Probe = 'eza' }
            @{ Id = 'jqlang.jq';                  Label = 'jq';                Probe = 'jq' }
            @{ Id = 'Git.Git';                    Label = 'Git';               Probe = 'git' }
            @{ Id = 'GitHub.cli';                 Label = 'GitHub CLI';        Probe = 'gh' }
            @{ Id = 'JesseDuffield.lazygit';      Label = 'lazygit';           Probe = 'lazygit' }
            @{ Id = 'dandavison.delta';           Label = 'delta (git pager)'; Probe = 'delta' }
            @{ Id = 'JesseDuffield.Lazydocker';   Label = 'lazydocker';        Probe = 'lazydocker' }
            @{ Id = 'Schniz.fnm';                 Label = 'fnm';               Probe = 'fnm' }
            @{ Id = 'pnpm.pnpm';                  Label = 'pnpm';              Probe = 'pnpm' }
        )
        # Opt-in: big installs that only some stacks need.
        if ($DotNet) { $packages += @{ Id = 'Microsoft.DotNet.SDK.10'; Label = '.NET 10 SDK' } }
        else { Write-DTSkip '.NET 10 SDK (add -DotNet to install it)' }
        if ($Azure) { $packages += @{ Id = 'Microsoft.AzureCLI'; Label = 'Azure CLI'; Probe = 'az' } }
        else { Write-DTSkip 'Azure CLI (add -Azure to install it)' }

        foreach ($p in $packages) {
            Install-WingetPackage -Id $p.Id -Label $p.Label -ProbeCommand $p.Probe -DryRun:$dry
        }
        # Tools installed just now aren't on this session's PATH yet.
        $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
        Install-DTNode -DryRun:$dry
    }
}
else { Write-DTStep '1/4  Tools: skipped' }

#endregion

#region 2. font ---------------------------------------------------------------

$fontFace = $null
if (-not $SkipFont) {
    Write-DTStep '2/4  Nerd Font (CaskaydiaCove)'
    $fontOk = Install-NerdFont -DryRun:$dry
    if (-not $fontOk -and $FallbackFont) {
        Write-DTWarn 'Using "Cascadia Mono" until a Nerd Font is installed; prompt icons will show as boxes.'
        $fontFace = 'Cascadia Mono'
    }
    elseif (-not $fontOk) {
        Write-DTInfo 'Re-run with -FallbackFont to use a stock font in the meantime.'
    }
}
else { Write-DTStep '2/4  Font: skipped' }

#endregion

#region 3. modules ------------------------------------------------------------

if (-not $SkipModules) {
    Write-DTStep '3/4  PowerShell modules'
    if (-not $dry -and -not (Get-Command Install-PSResource -ErrorAction SilentlyContinue)) {
        try {
            if ((Get-PSRepository -Name PSGallery).InstallationPolicy -ne 'Trusted') {
                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
            }
        }
        catch { Write-DTWarn 'Could not mark PSGallery trusted; you may get prompts.' }
    }
    # PSReadLine isn't here: PowerShell 7 ships it. File icons come from eza (ls).
    Install-DTModule PSFzf -DryRun:$dry                    # Ctrl+T / Ctrl+R fuzzy pickers
    Install-DTModule CompletionPredictor -DryRun:$dry      # predictions from tab completion
    Install-DTModule posh-git -DryRun:$dry                 # git tab completion
}
else { Write-DTStep '3/4  Modules: skipped' }

#endregion

#region 4. config -------------------------------------------------------------

if (-not $SkipConfig) {
    Write-DTStep '4/4  Configuration'

    # Files from a downloaded ZIP carry "downloaded from the internet" marks,
    # and the RemoteSigned execution policy then refuses to load the profile.
    if (-not $dry) {
        Get-ChildItem (Get-DTRoot) -Recurse -File -Include *.ps1, *.psm1 | Unblock-File
    }

    $state = Get-DTState
    Set-DTStateChoice -State $state -Name $Theme -Glow $Glow -Background $Background
    if (-not $dry) { Save-DTState $state }
    Write-DTInfo "theme: $(Format-DTState $state)"

    Install-DTProfile -DryRun:$dry
    Update-TerminalSettings -State $state -DryRun:$dry -FontFace $fontFace
    Set-DTGitDelta -DryRun:$dry
    Set-DTSshAgent -DryRun:$dry
    if ($SkipClaude) { Write-DTSkip 'Claude Code settings (-SkipClaude)' }
    elseif (-not (Get-Command claude -ErrorAction SilentlyContinue)) { Write-DTSkip 'Claude Code not installed; leaving its settings alone' }
    else { Set-DTClaudeCode -DryRun:$dry }
}
else { Write-DTStep '4/4  Config: skipped' }

#endregion

#region summary ---------------------------------------------------------------

$failures = Get-DTFailures
if ($failures.Count) {
    Write-Host "`nFinished with $($failures.Count) problem(s):" -ForegroundColor Yellow
    $failures | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
}
else {
    Write-Host "`nDone." -ForegroundColor Green
}

Write-Host @'

Open a new Windows Terminal tab. If you installed the font, quit Terminal
completely first (every window): fonts are only picked up at start.

  theme vaporwave        switch theme: outrun, vaporwave, cyberpunk (Terminal updates live)
  palette cyberpunk      show a theme's colours without switching
  theme -Glow On         neon glow
  theme -Background Static | None
  layout agents          two Claude Code panes and lazygit, in a new tab (layout: list them)
  cw <branch>            a worktree for the branch, with Claude Code in a new tab
  s                      pick an SSH host from ~/.ssh/config, open it in a new tab

'@ -ForegroundColor Gray

#endregion
