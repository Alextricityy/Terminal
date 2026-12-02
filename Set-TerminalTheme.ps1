#Requires -Version 5.1
<#
.SYNOPSIS
    Switches the terminal theme, glow and background.

.DESCRIPTION
    The same as the profile's `theme` command, for use from any shell or
    before the profile is installed. Updates Windows Terminal's settings.json
    (open windows change immediately) and saves the choice for new shells.

    Runs under PowerShell 7.4+. Started from Windows PowerShell 5.1, it
    re-runs itself in pwsh.

.PARAMETER Name
    Theme to switch to: a file name in themes\ (outrun, vaporwave).

.PARAMETER Glow
    On or Off: the neon glow pixel shader.

.PARAMETER Background
    Animated, Static or None.

.PARAMETER Opacity
    Background image opacity, 0.0 - 1.0. Omit to use the theme's default.

.EXAMPLE
    .\Set-TerminalTheme.ps1 Vaporwave -Glow On

.EXAMPLE
    .\Set-TerminalTheme.ps1 Outrun -Background Static -Opacity 0.3
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Name,
    [ValidateSet('On', 'Off')][string]$Glow,
    [ValidateSet('Animated', 'Static', 'None')][string]$Background,
    [ValidateRange(0.0, 1.0)][double]$Opacity = -1
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion -lt [version]'7.4') {
    if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) {
        throw 'Needs PowerShell 7.4+. Run Install-DevTerminal.ps1 first, or: winget install Microsoft.PowerShell'
    }
    $fwd = @()
    foreach ($k in $PSBoundParameters.Keys) { $fwd += "-$k"; $fwd += "$($PSBoundParameters[$k])" }
    & pwsh -NoLogo -NoProfile -File $PSCommandPath @fwd
    exit $LASTEXITCODE
}

Import-Module (Join-Path $PSScriptRoot 'lib\DevTerminal.psm1') -Force

$p = @{}
foreach ($k in 'Name', 'Glow', 'Background') { if ($PSBoundParameters.ContainsKey($k)) { $p[$k] = $PSBoundParameters[$k] } }
if ($Opacity -ge 0) { $p.Opacity = $Opacity }
Set-TerminalTheme @p
