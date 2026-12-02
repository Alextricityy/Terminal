#Requires -Version 5.1
<#
.SYNOPSIS
    Bootstraps a Windows Terminal + PowerShell 7 development environment
    tuned for Node/TypeScript and .NET/C# work.

.DESCRIPTION
    Installs CLI tooling via winget, a Nerd Font, PowerShell modules, and
    deploys the sibling config files (windows-terminal-settings.json,
    Microsoft.PowerShell_profile.ps1, dev.omp.json).

    Existing configs are backed up with a .bak-<timestamp> suffix.

.PARAMETER SkipTools
    Skip winget package installation.

.PARAMETER SkipFont
    Skip Nerd Font installation.

.PARAMETER SkipModules
    Skip PowerShell module installation.

.PARAMETER SkipConfig
    Skip deploying settings.json / profile / theme.

.PARAMETER WhatIfOnly
    Print what would happen without changing anything.

.EXAMPLE
    .\Install-DevTerminal.ps1

.EXAMPLE
    .\Install-DevTerminal.ps1 -SkipTools -SkipFont
#>
[CmdletBinding()]
param(
    [switch]$SkipTools,
    [switch]$SkipFont,
    [switch]$SkipModules,
    [switch]$SkipConfig,
    [switch]$WhatIfOnly
)

$ErrorActionPreference = 'Stop'
$script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:Failures = @()

#region helpers -------------------------------------------------------------

function Write-Step  { param([string]$M) Write-Host "`n=== $M" -ForegroundColor Cyan }
function Write-Ok    { param([string]$M) Write-Host "  [ok]   $M" -ForegroundColor Green }
function Write-Skip  { param([string]$M) Write-Host "  [skip] $M" -ForegroundColor DarkGray }
function Write-Warn2 { param([string]$M) Write-Host "  [warn] $M" -ForegroundColor Yellow }
function Write-Err2  { param([string]$M) Write-Host "  [fail] $M" -ForegroundColor Red; $script:Failures += $M }

function Test-Command {
    param([string]$Name)
    [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Install-WingetPackage {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$Label = $Id,
        [string]$ProbeCommand
    )

    if ($ProbeCommand -and (Test-Command $ProbeCommand)) {
        Write-Skip "$Label already present ($ProbeCommand found on PATH)"
        return
    }

    $installed = winget list --id $Id --exact --accept-source-agreements 2>$null | Out-String
    if ($installed -match [regex]::Escape($Id)) {
        Write-Skip "$Label already installed"
        return
    }

    if ($WhatIfOnly) { Write-Host "  would install $Label ($Id)" -ForegroundColor DarkYellow; return }

    Write-Host "  installing $Label ..." -ForegroundColor DarkCyan
    $out = winget install --id $Id --exact --source winget `
        --accept-package-agreements --accept-source-agreements `
        --disable-interactivity 2>&1 | Out-String

    if ($LASTEXITCODE -eq 0) {
        Write-Ok $Label
    }
    elseif ($out -match 'already installed|No newer package') {
        Write-Skip "$Label already installed"
    }
    else {
        Write-Err2 "$Label (winget exit $LASTEXITCODE)"
        Write-Verbose $out
    }
}

function Install-PSModule {
    <#
        Capability-aware module install.

        -AcceptLicense and -AllowPrerelease only exist on PowerShellGet 2.x+.
        Windows PowerShell 5.1 ships 1.0.0.1, which does not have them, so we
        inspect the installed cmdlet and pass only the parameters it supports.
        Install-PSResource (PSResourceGet, bundled with pwsh 7.4+) is preferred
        when present.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [switch]$AllowPrerelease
    )

    if (Get-Module -ListAvailable -Name $Name) {
        Write-Skip "$Name already installed"
        return
    }
    if ($WhatIfOnly) { Write-Host "  would install module $Name" -ForegroundColor DarkYellow; return }

    # Preferred: PSResourceGet
    if (Get-Command Install-PSResource -ErrorAction SilentlyContinue) {
        try {
            $p = @{ Name = $Name; Scope = 'CurrentUser'; TrustRepository = $true; ErrorAction = 'Stop' }
            if ($AllowPrerelease) { $p.Prerelease = $true }
            Install-PSResource @p
            Write-Ok "module $Name"
            return
        }
        catch { Write-Warn2 "Install-PSResource failed for $Name -- falling back to Install-Module" }
    }

    # Fallback: Install-Module with only the parameters this client understands
    try {
        $supported = (Get-Command Install-Module).Parameters.Keys
        $p = @{ Name = $Name; Scope = 'CurrentUser'; Force = $true; ErrorAction = 'Stop' }
        if ($supported -contains 'AcceptLicense')  { $p.AcceptLicense = $true }
        if ($supported -contains 'AllowClobber')   { $p.AllowClobber  = $true }
        if ($AllowPrerelease -and $supported -contains 'AllowPrerelease') { $p.AllowPrerelease = $true }
        Install-Module @p
        Write-Ok "module $Name"
    }
    catch { Write-Err2 "module $Name -- $($_.Exception.Message)" }
}

function Test-FontInstalled {
    param([Parameter(Mandatory)][string]$Pattern)
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $families = (New-Object System.Drawing.Text.InstalledFontCollection).Families.Name
        return [bool]($families | Where-Object { $_ -like $Pattern })
    }
    catch { return $false }
}

function Backup-File {
    param([string]$Path)
    if (Test-Path $Path) {
        $bak = "$Path.bak-$script:Stamp"
        Copy-Item $Path $bak -Force
        Write-Warn2 "backed up existing file -> $(Split-Path -Leaf $bak)"
    }
}

function Copy-Config {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$Label
    )
    if (-not (Test-Path $Source)) { Write-Err2 "$Label -- source missing: $Source"; return }
    if ($WhatIfOnly) { Write-Host "  would write $Label -> $Destination" -ForegroundColor DarkYellow; return }

    $dir = Split-Path -Parent $Destination
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Backup-File $Destination
    Copy-Item $Source $Destination -Force
    Write-Ok "$Label -> $Destination"
}

#endregion

Write-Host @'
+------------------------------------------------------------+
|  Windows Terminal dev setup  --  pwsh 7 / Node+TS / .NET    |
+------------------------------------------------------------+
'@ -ForegroundColor Magenta

if ($WhatIfOnly) { Write-Warn2 'DRY RUN -- nothing will be changed.' }

#region 1. winget ------------------------------------------------------------

if (-not $SkipTools) {
    Write-Step '1/5  Command-line tooling (winget)'

    if (-not (Test-Command winget)) {
        Write-Err2 'winget not found. Install "App Installer" from the Microsoft Store, then re-run.'
    }
    else {
        # Core shell + terminal
        Install-WingetPackage -Id 'Microsoft.PowerShell'           -Label 'PowerShell 7'      -ProbeCommand 'pwsh'
        Install-WingetPackage -Id 'Microsoft.WindowsTerminal'      -Label 'Windows Terminal'
        Install-WingetPackage -Id 'JanDeDobbeleer.OhMyPosh'        -Label 'oh-my-posh'        -ProbeCommand 'oh-my-posh'

        # Navigation / search -- these are what actually save keystrokes
        Install-WingetPackage -Id 'junegunn.fzf'                   -Label 'fzf'               -ProbeCommand 'fzf'
        Install-WingetPackage -Id 'ajeetdsouza.zoxide'             -Label 'zoxide'            -ProbeCommand 'zoxide'
        Install-WingetPackage -Id 'BurntSushi.ripgrep.MSVC'        -Label 'ripgrep'           -ProbeCommand 'rg'
        Install-WingetPackage -Id 'sharkdp.fd'                     -Label 'fd'                -ProbeCommand 'fd'
        Install-WingetPackage -Id 'sharkdp.bat'                    -Label 'bat'               -ProbeCommand 'bat'
        Install-WingetPackage -Id 'eza-community.eza'              -Label 'eza'               -ProbeCommand 'eza'
        Install-WingetPackage -Id 'jqlang.jq'                      -Label 'jq'                -ProbeCommand 'jq'

        # Git workflow
        Install-WingetPackage -Id 'Git.Git'                        -Label 'Git'               -ProbeCommand 'git'
        Install-WingetPackage -Id 'GitHub.cli'                     -Label 'GitHub CLI'        -ProbeCommand 'gh'
        Install-WingetPackage -Id 'JesseDuffield.lazygit'          -Label 'lazygit'           -ProbeCommand 'lazygit'
        Install-WingetPackage -Id 'dandavison.delta'               -Label 'delta (git pager)' -ProbeCommand 'delta'

        # Node / TypeScript
        Install-WingetPackage -Id 'CoreyButler.NVMforWindows'      -Label 'nvm for Windows'   -ProbeCommand 'nvm'
        Install-WingetPackage -Id 'pnpm.pnpm'                      -Label 'pnpm'              -ProbeCommand 'pnpm'

        # .NET / C#
        Install-WingetPackage -Id 'Microsoft.DotNet.SDK.9'         -Label '.NET 9 SDK'
        Install-WingetPackage -Id 'Microsoft.AzureCLI'             -Label 'Azure CLI'         -ProbeCommand 'az'

        # Quality of life
        Install-WingetPackage -Id 'Microsoft.PowerToys'            -Label 'PowerToys'
    }
}
else { Write-Step '1/5  Tooling -- skipped' }

#endregion

#region 2. font --------------------------------------------------------------

if (-not $SkipFont) {
    Write-Step '2/5  Nerd Font (CaskaydiaCove)'

    if (Test-FontInstalled 'CaskaydiaCove*') {
        Write-Skip 'CaskaydiaCove Nerd Font already installed'
    }
    elseif ($WhatIfOnly) {
        Write-Host '  would install CaskaydiaCove Nerd Font' -ForegroundColor DarkYellow
    }
    else {
        $done = $false

        # oh-my-posh ships a font installer; --user avoids needing elevation
        if (Test-Command 'oh-my-posh') {
            try {
                & oh-my-posh font install CascadiaCode --user 2>&1 | Out-Null
                $done = Test-FontInstalled 'CaskaydiaCove*'
                if ($done) { Write-Ok 'CaskaydiaCove Nerd Font (via oh-my-posh)' }
            }
            catch { }
        }

        if (-not $done) {
            Write-Warn2 'Automatic font install did not complete.'
            Write-Warn2 'Run Fix-DevTerminalSetup.ps1 -FontOnly, which downloads and'
            Write-Warn2 'registers the font per-user without needing admin rights.'
        }
    }
}
else { Write-Step '2/5  Font -- skipped' }

#endregion

#region 3. modules -----------------------------------------------------------

if (-not $SkipModules) {
    Write-Step '3/5  PowerShell modules'

    if ($PSVersionTable.PSVersion.Major -lt 7) {
        Write-Warn2 'Running under Windows PowerShell 5.1.'
        Write-Warn2 'Modules installed here go to a different path than pwsh 7 reads, and'
        Write-Warn2 'PowerShellGet 1.0.0.1 here lacks -AcceptLicense / -AllowPrerelease.'

        if (Test-Command pwsh) {
            Write-Warn2 'pwsh 7 found -- re-running the module step there.'
            $self = $PSCommandPath
            $fwd = @('-SkipTools', '-SkipFont', '-SkipConfig')
            if ($WhatIfOnly) { $fwd += '-WhatIfOnly' }   # keep a dry run dry
            & pwsh -NoLogo -NoProfile -File $self @fwd
            Write-Ok 'module step delegated to pwsh 7'
            $SkipModules = $true
        }
        else {
            Write-Warn2 'pwsh 7 not on PATH yet. Reopen your terminal and re-run this script.'
        }
    }

    if (-not $SkipModules) {

        # TLS 1.2 + NuGet provider: both are prerequisites the gallery needs
        # and both are commonly missing on a fresh machine.
        if (-not $WhatIfOnly) {
            try {
                [Net.ServicePointManager]::SecurityProtocol =
                    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            }
            catch { }

            try {
                $nuget = Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue
                if (-not $nuget -or $nuget.Version -lt [version]'2.8.5.201') {
                    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
                    Write-Ok 'NuGet package provider'
                }
            }
            catch { Write-Warn2 "NuGet provider: $($_.Exception.Message)" }

            try {
                if ((Get-PSRepository -Name PSGallery).InstallationPolicy -ne 'Trusted') {
                    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
                }
            }
            catch { Write-Warn2 'could not mark PSGallery trusted; you may get prompts' }
        }

        Install-PSModule 'PSReadLine' -AllowPrerelease   # inline + list predictions
        Install-PSModule 'Terminal-Icons'                # file-type glyphs in ls output
        Install-PSModule 'PSFzf'                         # ctrl+t / ctrl+r fuzzy pickers
        Install-PSModule 'CompletionPredictor'           # predictions from tab-completion
        Install-PSModule 'posh-git'                      # git tab completion
    }
}
else { Write-Step '3/5  Modules -- skipped' }

#endregion

#region 4. config ------------------------------------------------------------

if (-not $SkipConfig) {
    Write-Step '4/5  Deploying configuration'

    # --- oh-my-posh theme
    $themeDir = Join-Path $env:USERPROFILE '.config\oh-my-posh'
    Copy-Config -Source (Join-Path $Root 'dev.omp.json') `
                -Destination (Join-Path $themeDir 'dev.omp.json') `
                -Label 'oh-my-posh theme'

    # --- PowerShell 7 profile
    #
    # Do NOT assume "$env:USERPROFILE\Documents". On machines with OneDrive
    # Known Folder Move (common on managed/corporate builds) Documents is
    # redirected to e.g. "C:\Users\<you>\OneDrive - <Org>\Documents", and
    # writing to the unredirected path silently produces a profile that
    # PowerShell never loads. Ask the shell where its own profile lives.
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        $pwshProfile = $PROFILE.CurrentUserCurrentHost
    }
    else {
        $pwshProfile = & pwsh -NoLogo -NoProfile -Command '$PROFILE.CurrentUserCurrentHost' 2>$null
        if (-not $pwshProfile) {
            # Last resort: resolve the real Documents folder from the registry
            $docs = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name 'Personal' -ErrorAction SilentlyContinue).Personal
            if ($docs) { $docs = [Environment]::ExpandEnvironmentVariables($docs) }
            else       { $docs = Join-Path $env:USERPROFILE 'Documents' }
            $pwshProfile = Join-Path $docs 'PowerShell\Microsoft.PowerShell_profile.ps1'
        }
    }
    Write-Host "  profile target: $pwshProfile" -ForegroundColor DarkGray
    Copy-Config -Source (Join-Path $Root 'Microsoft.PowerShell_profile.ps1') `
                -Destination $pwshProfile `
                -Label 'PowerShell profile'

    # --- Windows Terminal settings
    $wtCandidates = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
    )
    $wtTarget = $wtCandidates | Where-Object { Test-Path (Split-Path -Parent $_) } | Select-Object -First 1

    if ($wtTarget) {
        # --- animated outrun background
        #
        # settings.json references it as "ms-appdata:///roaming/outrun-background.gif",
        # which Windows Terminal resolves to its RoamingState folder. Put the file
        # there. On an unpackaged install there is no RoamingState, so fall back to
        # the settings folder and rewrite the reference to an absolute path.
        $localState = Split-Path -Parent $wtTarget
        $roaming    = Join-Path (Split-Path -Parent $localState) 'RoamingState'
        $gifSource  = Join-Path $Root 'outrun-background.gif'

        if (Test-Path $gifSource) {
            if (Test-Path (Split-Path -Parent $roaming)) {
                if (-not (Test-Path $roaming)) { New-Item -ItemType Directory -Path $roaming -Force | Out-Null }
                Copy-Item $gifSource (Join-Path $roaming 'outrun-background.gif') -Force
                Write-Ok "background -> $roaming"
                $script:BgAbsolute = $null
            }
            else {
                $fallback = Join-Path $localState 'outrun-background.gif'
                Copy-Item $gifSource $fallback -Force
                Write-Warn2 'Unpackaged Windows Terminal -- using an absolute background path.'
                $script:BgAbsolute = $fallback
            }
        }
        else {
            Write-Warn2 'outrun-background.gif not found next to this script; background will be skipped.'
            $script:BgAbsolute = 'NONE'
        }

        Copy-Config -Source (Join-Path $Root 'windows-terminal-settings.json') `
                    -Destination $wtTarget `
                    -Label 'Windows Terminal settings'

        # Patch the background reference if we could not use ms-appdata
        if ($script:BgAbsolute -and -not $WhatIfOnly) {
            $raw = Get-Content $wtTarget -Raw
            if ($script:BgAbsolute -eq 'NONE') {
                $raw = $raw -replace '(?m)^\s*"backgroundImage.*?,\r?\n', ''
                Write-Warn2 'background settings removed from settings.json'
            }
            else {
                $esc = $script:BgAbsolute -replace '\\', '\\\\'
                $raw = $raw -replace 'ms-appdata:///roaming/outrun-background\.gif', $esc
                Write-Ok 'background path rewritten to absolute'
            }
            Set-Content -Path $wtTarget -Value $raw -Encoding utf8 -NoNewline
        }
    }
    else {
        Write-Warn2 'Windows Terminal settings folder not found. Launch Windows Terminal once, then re-run with -SkipTools -SkipFont -SkipModules.'
    }

    # --- git: use delta as the pager if it is available
    if ((Test-Command git) -and (Test-Command delta) -and -not $WhatIfOnly) {
        git config --global core.pager delta
        git config --global interactive.diffFilter 'delta --color-only'
        git config --global delta.navigate true
        git config --global delta.line-numbers true
        git config --global delta.side-by-side true
        git config --global merge.conflictStyle zdiff3
        Write-Ok 'git configured to use delta'
    }
}
else { Write-Step '4/5  Config -- skipped' }

#endregion

#region 5. summary -----------------------------------------------------------

Write-Step '5/5  Done'

if ($script:Failures.Count) {
    Write-Host "`n  $($script:Failures.Count) step(s) had problems:" -ForegroundColor Red
    $script:Failures | ForEach-Object { Write-Host "    - $_" -ForegroundColor Red }
}
else {
    Write-Host "`n  Everything applied cleanly." -ForegroundColor Green
}

Write-Host @'

Next steps
----------
  1. Close and reopen Windows Terminal (settings are read at launch).
  2. If glyphs look like boxes, set the font manually:
     Settings -> Defaults -> Appearance -> Font face -> "CaskaydiaCove Nerd Font"
  3. Run  Measure-Command { pwsh -NoLogo -Command exit }  to check startup cost.
     Under ~400ms is healthy; if it is slower, comment out the gh/az
     completion block in the profile.

Key bindings worth memorising
-----------------------------
  alt+shift+d       split pane (auto direction)
  alt+shift++ / -   split right / down explicitly
  alt+<arrow>       move focus between panes
  ctrl+alt+<arrow>  resize the focused pane
  alt+shift+z       zoom the focused pane to full tab
  ctrl+shift+w      close pane
  ctrl+shift+p      command palette
  ctrl+shift+space  profile picker
  ctrl+r            fuzzy history search (fzf)
  ctrl+t            fuzzy file picker (fzf)
  ctrl+f            fuzzy-cd (zoxide + fzf)
  win+`             quake-mode drop-down terminal

'@ -ForegroundColor Gray

#endregion
