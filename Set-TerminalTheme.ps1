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
    Theme to switch to: a file name in themes\ (outrun, vaporwave, cyberpunk).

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
    [ValidateRange(0.0, 1.0)][Nullable[double]]$Opacity
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion -lt [version]'7.4') {
    . (Join-Path $PSScriptRoot 'lib\Relaunch.ps1')
    $pwsh = Find-DTPwsh
    if (-not $pwsh) {
        throw 'Needs PowerShell 7.4+. Run Install-DevTerminal.ps1 first, or: winget install Microsoft.PowerShell'
    }
    $forward = ConvertTo-DTArgumentList $PSBoundParameters
    & $pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

Import-Module (Join-Path $PSScriptRoot 'lib\DevTerminal') -Force
Set-TerminalTheme @PSBoundParameters
