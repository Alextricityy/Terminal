#Requires -Version 5.1
<#
.SYNOPSIS
    Applies the Outrun theme to an already-working setup.

.DESCRIPTION
    Use this instead of re-running Install-DevTerminal.ps1 when the tooling is
    already installed and you only want the new colours and background.

    Deploys:
      outrun-background.gif        -> Windows Terminal RoamingState
      windows-terminal-settings.json -> Windows Terminal settings.json
      dev.omp.json                 -> ~\.config\oh-my-posh\
      Microsoft.PowerShell_profile.ps1 -> $PROFILE.CurrentUserCurrentHost

    Run it from the folder containing those files. Everything it overwrites is
    backed up with a .bak-<timestamp> suffix.

.PARAMETER Opacity
    Background image opacity, 0.0 - 1.0. Default 0.20.

.PARAMETER NoBackground
    Apply the colours but leave the background image out.

.PARAMETER Static
    Use the still PNG instead of the animated GIF (zero GPU cost).

.EXAMPLE
    .\Apply-OutrunTheme.ps1

.EXAMPLE
    .\Apply-OutrunTheme.ps1 -Opacity 0.35

.EXAMPLE
    .\Apply-OutrunTheme.ps1 -Static
#>
[CmdletBinding()]
param(
    [ValidateRange(0.0, 1.0)][double]$Opacity = 0.20,
    [switch]$NoBackground,
    [switch]$Static
)

$ErrorActionPreference = 'Stop'
$Root  = Split-Path -Parent $MyInvocation.MyCommand.Path
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Write-Step { param([string]$M) Write-Host "`n=== $M" -ForegroundColor Cyan }
function Write-Ok   { param([string]$M) Write-Host "  [ok]   $M" -ForegroundColor Green }
function Write-Warn2{ param([string]$M) Write-Host "  [warn] $M" -ForegroundColor Yellow }
function Write-Err2 { param([string]$M) Write-Host "  [fail] $M" -ForegroundColor Red }

function Backup-And-Copy {
    param([string]$Source, [string]$Destination, [string]$Label)
    if (-not (Test-Path $Source)) { Write-Err2 "$Label -- missing: $(Split-Path -Leaf $Source)"; return $false }
    $dir = Split-Path -Parent $Destination
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path $Destination) { Copy-Item $Destination "$Destination.bak-$Stamp" -Force }
    Copy-Item $Source $Destination -Force
    Write-Ok "$Label"
    return $true
}

Write-Host @'
+------------------------------------------------------------+
|   O U T R U N   --   applying theme                        |
+------------------------------------------------------------+
'@ -ForegroundColor Magenta

# ---------------------------------------------------------------- terminal ---

Write-Step '1/3  Windows Terminal'

$wtSettings = @(
    "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
    "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
    "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $wtSettings) {
    Write-Err2 'Windows Terminal settings.json not found. Launch Windows Terminal once and re-run.'
}
else {
    $assetName = if ($Static) { 'outrun-background.png' } else { 'outrun-background.gif' }
    $assetSrc  = Join-Path $Root $assetName
    $bgRef     = $null

    if (-not $NoBackground) {
        if (-not (Test-Path $assetSrc)) {
            Write-Warn2 "$assetName not found next to this script -- skipping background"
        }
        else {
            $localState = Split-Path -Parent $wtSettings
            $roaming    = Join-Path (Split-Path -Parent $localState) 'RoamingState'

            if (Test-Path (Split-Path -Parent $roaming)) {
                if (-not (Test-Path $roaming)) { New-Item -ItemType Directory -Path $roaming -Force | Out-Null }
                Copy-Item $assetSrc (Join-Path $roaming $assetName) -Force
                $bgRef = "ms-appdata:///roaming/$assetName"
                Write-Ok "background copied to RoamingState"
            }
            else {
                $dest = Join-Path $localState $assetName
                Copy-Item $assetSrc $dest -Force
                $bgRef = $dest
                Write-Warn2 'unpackaged Terminal -- using an absolute background path'
            }
        }
    }

    if (Backup-And-Copy -Source (Join-Path $Root 'windows-terminal-settings.json') `
                        -Destination $wtSettings -Label 'settings.json') {

        # Adjust the background reference / opacity to match the switches used.
        $json = Get-Content $wtSettings -Raw | ConvertFrom-Json

        $main = $json.profiles.list | Where-Object { $_.name -eq 'PowerShell' } | Select-Object -First 1
        if ($main) {
            if ($bgRef) {
                $main.backgroundImage        = $bgRef
                $main.backgroundImageOpacity = $Opacity
                Write-Ok ("background: {0} at {1:P0}" -f (Split-Path -Leaf $assetName), $Opacity)
            }
            else {
                foreach ($k in 'backgroundImage','backgroundImageOpacity','backgroundImageStretchMode','backgroundImageAlignment') {
                    if ($main.PSObject.Properties.Name -contains $k) { $main.PSObject.Properties.Remove($k) }
                }
                Write-Ok 'background disabled'
            }

            $json | ConvertTo-Json -Depth 32 |
                Set-Content -Path $wtSettings -Encoding utf8
        }
        else { Write-Warn2 'PowerShell profile not found in settings.json' }
    }
}

# -------------------------------------------------------------------- posh ---

Write-Step '2/3  Prompt theme'

Backup-And-Copy -Source (Join-Path $Root 'dev.omp.json') `
                -Destination (Join-Path $env:USERPROFILE '.config\oh-my-posh\dev.omp.json') `
                -Label 'dev.omp.json' | Out-Null

# ----------------------------------------------------------------- profile ---

Write-Step '3/3  PowerShell profile'

# Ask the shell where its profile lives -- do not assume ~\Documents, which is
# wrong when OneDrive Known Folder Move is in play.
if ($PSVersionTable.PSVersion.Major -ge 7) {
    $profilePath = $PROFILE.CurrentUserCurrentHost
}
else {
    $profilePath = & pwsh -NoLogo -NoProfile -Command '$PROFILE.CurrentUserCurrentHost' 2>$null
}

if ($profilePath) {
    Write-Host "  target: $profilePath" -ForegroundColor DarkGray
    Backup-And-Copy -Source (Join-Path $Root 'Microsoft.PowerShell_profile.ps1') `
                    -Destination $profilePath -Label 'profile' | Out-Null
}
else { Write-Err2 'could not resolve the pwsh profile path' }

Write-Host @'

Done. Quit Windows Terminal completely (every window) and reopen.

Tweaks:
  .\Apply-OutrunTheme.ps1 -Opacity 0.35     brighter background
  .\Apply-OutrunTheme.ps1 -Static           still image, no animation
  .\Apply-OutrunTheme.ps1 -NoBackground     colours only

'@ -ForegroundColor Gray
