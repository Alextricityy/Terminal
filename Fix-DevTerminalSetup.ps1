#Requires -Version 5.1
<#
.SYNOPSIS
    Repairs the two things that commonly fail during Install-DevTerminal.ps1:
    the PowerShell module install and the Nerd Font install.

.DESCRIPTION
    1. MODULES -- "A parameter cannot be found that matches parameter name
       'AcceptLicense'" means you are on PowerShellGet 1.0.0.1, the version
       bundled with Windows PowerShell 5.1. -AcceptLicense arrived in
       PowerShellGet 2.x. This script detects which parameters the installed
       client actually supports and only passes those, and offers to upgrade
       PowerShellGet.

    2. FONT -- "Unable to find the following fonts: CaskaydiaCove Nerd Font"
       is Windows Terminal telling you settings.json references a font that
       is not installed. This script installs it per-user (no admin needed)
       by downloading the Nerd Fonts release and registering it under HKCU.

    Safe to re-run.

.PARAMETER FontOnly
    Only fix the font.

.PARAMETER ModulesOnly
    Only fix the modules.

.PARAMETER FallbackFont
    If the Nerd Font cannot be installed, rewrite settings.json to use
    "Cascadia Mono", which ships with Windows.

.EXAMPLE
    .\Fix-DevTerminalSetup.ps1

.EXAMPLE
    .\Fix-DevTerminalSetup.ps1 -FontOnly
#>
[CmdletBinding()]
param(
    [switch]$FontOnly,
    [switch]$ModulesOnly,
    [switch]$FallbackFont
)

$ErrorActionPreference = 'Stop'

function Write-Step { param([string]$M) Write-Host "`n=== $M" -ForegroundColor Cyan }
function Write-Ok   { param([string]$M) Write-Host "  [ok]   $M" -ForegroundColor Green }
function Write-Skip { param([string]$M) Write-Host "  [skip] $M" -ForegroundColor DarkGray }
function Write-Warn2{ param([string]$M) Write-Host "  [warn] $M" -ForegroundColor Yellow }
function Write-Err2 { param([string]$M) Write-Host "  [fail] $M" -ForegroundColor Red }

Write-Host "`nRunning under PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))" -ForegroundColor DarkGray

#region ---------------------------------------------------------- MODULES ---

function Repair-Modules {

    Write-Step '1/2  PowerShell modules'

    # --- diagnose the client
    $pg = Get-Module PowerShellGet -ListAvailable |
            Sort-Object Version -Descending | Select-Object -First 1
    $psr = Get-Module Microsoft.PowerShell.PSResourceGet -ListAvailable |
            Sort-Object Version -Descending | Select-Object -First 1

    Write-Host "  PowerShellGet: $(if ($pg) { $pg.Version } else { 'not found' })" -ForegroundColor DarkGray
    Write-Host "  PSResourceGet: $(if ($psr) { $psr.Version } else { 'not found' })" -ForegroundColor DarkGray

    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        Write-Warn2 'You are in Windows PowerShell 5.1. The profile targets pwsh 7.'
        Write-Warn2 'Modules installed here land in a different path than pwsh 7 uses.'
        if (Get-Command pwsh -ErrorAction SilentlyContinue) {
            Write-Warn2 'pwsh 7 is installed -- re-running this section there instead.'
            $self = $MyInvocation.MyCommand.Path
            if (-not $self) { $self = $PSCommandPath }
            & pwsh -NoLogo -NoProfile -File $self -ModulesOnly
            return
        }
        else {
            Write-Err2 'pwsh 7 not on PATH. Install it first: winget install Microsoft.PowerShell'
            return
        }
    }

    # --- TLS 1.2 for PSGallery on older stacks
    try {
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }

    # --- NuGet provider is required by PowerShellGet and is often missing
    try {
        $nuget = Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue
        if (-not $nuget -or $nuget.Version -lt [version]'2.8.5.201') {
            Write-Host '  installing NuGet package provider ...' -ForegroundColor DarkCyan
            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
            Write-Ok 'NuGet provider'
        }
    } catch { Write-Warn2 "NuGet provider: $($_.Exception.Message)" }

    # --- trust the gallery so nothing prompts
    try {
        if ((Get-PSRepository -Name PSGallery -ErrorAction Stop).InstallationPolicy -ne 'Trusted') {
            Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
            Write-Ok 'PSGallery marked trusted'
        }
    } catch { Write-Warn2 'could not mark PSGallery trusted' }

    # --- offer to modernise PowerShellGet (this is the actual root cause)
    if ($pg -and $pg.Version -lt [version]'2.0.0') {
        Write-Warn2 "PowerShellGet $($pg.Version) is too old for -AcceptLicense."
        Write-Host '  upgrading PowerShellGet ...' -ForegroundColor DarkCyan
        try {
            Install-Module PowerShellGet -MinimumVersion 2.2.5 -Scope CurrentUser -Force -AllowClobber
            Write-Ok 'PowerShellGet upgraded -- restart the shell for it to take effect'
        } catch { Write-Warn2 "upgrade failed: $($_.Exception.Message)" }
    }

    # --- capability-aware installer: only pass parameters that exist
    $installCmd    = Get-Command Install-Module
    $supported     = $installCmd.Parameters.Keys
    $useResourceGet = [bool](Get-Command Install-PSResource -ErrorAction SilentlyContinue)

    Write-Host "  Install-Module supports: AcceptLicense=$($supported -contains 'AcceptLicense'), AllowPrerelease=$($supported -contains 'AllowPrerelease')" -ForegroundColor DarkGray
    if ($useResourceGet) { Write-Host '  Install-PSResource available -- preferring it' -ForegroundColor DarkGray }

    function Install-ModuleSafely {
        param(
            [Parameter(Mandatory)][string]$Name,
            [switch]$Prerelease
        )

        if (Get-Module -ListAvailable -Name $Name) {
            Write-Skip "$Name already installed"
            return
        }

        Write-Host "  installing $Name ..." -ForegroundColor DarkCyan

        # Preferred path: PSResourceGet (ships with pwsh 7.4+)
        if ($useResourceGet) {
            try {
                $p = @{ Name = $Name; Scope = 'CurrentUser'; TrustRepository = $true; ErrorAction = 'Stop' }
                if ($Prerelease) { $p.Prerelease = $true }
                Install-PSResource @p
                Write-Ok $Name
                return
            }
            catch { Write-Warn2 "Install-PSResource failed for $Name -- falling back" }
        }

        # Fallback: Install-Module, passing only supported parameters
        try {
            $p = @{ Name = $Name; Scope = 'CurrentUser'; Force = $true; ErrorAction = 'Stop' }
            if ($supported -contains 'AcceptLicense')  { $p.AcceptLicense  = $true }
            if ($Prerelease -and $supported -contains 'AllowPrerelease') { $p.AllowPrerelease = $true }
            if ($supported -contains 'AllowClobber')   { $p.AllowClobber   = $true }
            if ($supported -contains 'SkipPublisherCheck') { $p.SkipPublisherCheck = $true }
            Install-Module @p
            Write-Ok $Name
        }
        catch { Write-Err2 "$Name -- $($_.Exception.Message)" }
    }

    Install-ModuleSafely 'PSFzf'
    Install-ModuleSafely 'CompletionPredictor'
    Install-ModuleSafely 'Terminal-Icons'
    Install-ModuleSafely 'posh-git'
    Install-ModuleSafely 'PSReadLine' -Prerelease

    Write-Host "`n  Verifying:" -ForegroundColor DarkGray
    foreach ($m in 'PSReadLine','Terminal-Icons','PSFzf','CompletionPredictor','posh-git') {
        $found = Get-Module -ListAvailable -Name $m | Sort-Object Version -Descending | Select-Object -First 1
        if ($found) { Write-Ok "$m $($found.Version)" } else { Write-Err2 "$m still missing" }
    }
}

#endregion

#region ------------------------------------------------------------- FONT ---

function Test-FontInstalled {
    param([Parameter(Mandatory)][string]$Pattern)
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $families = (New-Object System.Drawing.Text.InstalledFontCollection).Families.Name
        return [bool]($families | Where-Object { $_ -like $Pattern })
    }
    catch { return $false }
}

function Get-FontFamilyName {
    param([Parameter(Mandatory)][string]$Path)
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $pfc = New-Object System.Drawing.Text.PrivateFontCollection
        $pfc.AddFontFile($Path)
        $name = $pfc.Families[0].Name
        $pfc.Dispose()
        return $name
    }
    catch { return [IO.Path]::GetFileNameWithoutExtension($Path) }
}

function Install-UserFont {
    <#
        Installs a font file for the current user only -- no elevation.
        Copies to %LOCALAPPDATA%\Microsoft\Windows\Fonts and registers it
        under HKCU. This is the same thing the Windows font viewer's
        "Install for me only" does.
    #>
    param([Parameter(Mandatory)][string]$Path)

    $userFontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    if (-not (Test-Path $userFontDir)) { New-Item -ItemType Directory -Path $userFontDir -Force | Out-Null }

    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }

    $file   = Split-Path -Leaf $Path
    $dest   = Join-Path $userFontDir $file
    $family = Get-FontFamilyName -Path $Path

    $suffix = if ([IO.Path]::GetExtension($Path) -eq '.otf') { '(OpenType)' } else { '(TrueType)' }
    $style  = if ($file -match 'BoldItalic') { ' Bold Italic' }
              elseif ($file -match 'Italic')  { ' Italic' }
              elseif ($file -match 'Bold')    { ' Bold' }
              else { '' }
    $regName = "$family$style $suffix"

    Copy-Item $Path $dest -Force
    New-ItemProperty -Path $regPath -Name $regName -Value $dest -PropertyType String -Force | Out-Null

    return $family
}

function Repair-Font {

    Write-Step '2/2  Nerd Font'

    if (Test-FontInstalled 'CaskaydiaCove Nerd Font*') {
        Write-Skip 'CaskaydiaCove Nerd Font already installed'
        Write-Warn2 'If Windows Terminal still complains, fully quit it (all windows) and reopen.'
        return $true
    }

    # --- attempt 1: oh-my-posh's own font installer
    if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
        Write-Host '  trying: oh-my-posh font install CascadiaCode --user' -ForegroundColor DarkCyan
        try {
            & oh-my-posh font install CascadiaCode --user 2>&1 | Out-Null
            if (Test-FontInstalled 'CaskaydiaCove Nerd Font*') {
                Write-Ok 'installed via oh-my-posh'
                return $true
            }
        }
        catch { Write-Warn2 'oh-my-posh font install did not succeed' }
    }

    # --- attempt 2: download the Nerd Fonts release and install per-user
    Write-Host '  trying: direct download from the Nerd Fonts release' -ForegroundColor DarkCyan

    $tmp = Join-Path $env:TEMP "nf-cascadia-$(Get-Random)"
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $zip = Join-Path $tmp 'CascadiaCode.zip'

    try {
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

        $url = 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download/CascadiaCode.zip'
        $ProgressPreference = 'SilentlyContinue'   # ~10x faster Invoke-WebRequest
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -ErrorAction Stop

        Expand-Archive -Path $zip -DestinationPath $tmp -Force

        # Prefer the proportional "CaskaydiaCove" faces over the Mono variants
        $ttfs = Get-ChildItem $tmp -Recurse -Include *.ttf, *.otf |
                    Where-Object { $_.Name -notmatch 'Mono|Propo' -and $_.Name -match 'Caskaydia' }
        if (-not $ttfs) {
            $ttfs = Get-ChildItem $tmp -Recurse -Include *.ttf, *.otf
        }

        if (-not $ttfs) { throw 'archive contained no font files' }

        $installed = @()
        foreach ($f in $ttfs) {
            $fam = Install-UserFont -Path $f.FullName
            $installed += $fam
        }

        $families = $installed | Sort-Object -Unique
        Write-Ok "installed $($ttfs.Count) font file(s)"
        Write-Host "  families registered: $($families -join ', ')" -ForegroundColor DarkGray

        if (Test-FontInstalled 'CaskaydiaCove Nerd Font*') {
            Write-Ok 'CaskaydiaCove Nerd Font is now available'
            return $true
        }

        # Font is registered but the family name differs from what settings.json expects
        $best = $families | Where-Object { $_ -match 'Caskaydia|Cascadia' } | Select-Object -First 1
        if ($best) {
            Write-Warn2 "Registered as '$best', but settings.json asks for 'CaskaydiaCove Nerd Font'."
            Write-Warn2 "Updating settings.json to match."
            Set-TerminalFont -FontFace $best
            return $true
        }

        return $false
    }
    catch {
        Write-Err2 "download/install failed: $($_.Exception.Message)"
        Write-Host @'
  Install it by hand instead:
    1. https://www.nerdfonts.com/font-downloads
    2. Download "CascadiaCode" (or "JetBrainsMono")
    3. Unzip, select the .ttf files, right-click -> Install
'@ -ForegroundColor Gray
        return $false
    }
    finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-TerminalSettingsPath {
    $candidates = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
    )
    return $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}

function Set-TerminalFont {
    <# Rewrites profiles.defaults.font.face without disturbing the rest of the file. #>
    param([Parameter(Mandatory)][string]$FontFace)

    $path = Get-TerminalSettingsPath
    if (-not $path) { Write-Warn2 'Windows Terminal settings.json not found'; return }

    Copy-Item $path "$path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')" -Force

    $raw = Get-Content $path -Raw
    $new = [regex]::Replace(
        $raw,
        '("face"\s*:\s*")[^"]*(")',
        { param($m) $m.Groups[1].Value + $FontFace + $m.Groups[2].Value },
        1
    )

    if ($new -eq $raw) {
        Write-Warn2 "could not locate a font face entry to update in settings.json"
        return
    }

    Set-Content -Path $path -Value $new -Encoding utf8 -NoNewline
    Write-Ok "settings.json font face -> $FontFace"
}

#endregion

#region ----------------------------------------------------------- DRIVER ---

if (-not $FontOnly)    { Repair-Modules }
if (-not $ModulesOnly) {
    $fontOk = Repair-Font
    if (-not $fontOk -and $FallbackFont) {
        Write-Warn2 'Falling back to "Cascadia Mono" (ships with Windows).'
        Write-Warn2 'You will lose the prompt glyphs until a Nerd Font is installed.'
        Set-TerminalFont -FontFace 'Cascadia Mono'
    }
    elseif (-not $fontOk) {
        Write-Host "`n  Re-run with -FallbackFont to silence the warning using a stock font." -ForegroundColor Gray
    }
}

Write-Host @'

Done. Two things to do now:
  1. Quit Windows Terminal completely -- every window, not just the tab.
     Font and settings changes are only read at process start.
  2. Reopen it and run:  Get-Module -ListAvailable PSFzf, CompletionPredictor

'@ -ForegroundColor Gray

#endregion
