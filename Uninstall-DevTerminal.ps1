#Requires -Version 5.1
<#
.SYNOPSIS
    Takes the dev-terminal kit off this machine: the reverse of
    Install-DevTerminal.ps1.

.DESCRIPTION
    1. Terminal   the kit's profiles, colour schemes, window themes, keys and
                  new-tab menu come out of Windows Terminal's settings.json,
                  and the window options it set go back to Terminal's
                  defaults. Your own profiles, schemes, keys and settings stay.
    2. Profile    $PROFILE stops loading this repo's profile. Your own lines
                  in it stay; the file goes if nothing else was in it.
    3. git        delta as the pager, zdiff3 conflicts, and core.sshCommand,
                  each only while it still has the kit's value
    4. Claude     the kit's status line and terminal bell in Claude Code
    5. State      the saved theme (%LOCALAPPDATA%\dev-terminal) and the
                  profile's caches (%LOCALAPPDATA%\pwsh-profile-cache)
    6. Tools      only with -Tools: the winget tools and PowerShell modules the
                  installer added

    Every file it changes is backed up first as <file>.bak-<timestamp>.
    It leaves PowerShell 7, Windows Terminal, Git, the .NET SDK, the Azure CLI,
    the CaskaydiaCove Nerd Font and fnm's Node versions, and this folder:
    uninstall.ps1 deletes the clone it made, otherwise delete it yourself.

    Started from Windows PowerShell 5.1, it re-runs itself in PowerShell 7.

.PARAMETER Tools
    Also uninstall the tools the installer added with winget (oh-my-posh, fzf,
    zoxide, ripgrep, fd, bat, eza, jq, GitHub CLI, lazygit, delta, lazydocker,
    fnm, pnpm) and its modules (PSFzf, CompletionPredictor, posh-git). Leave it
    out if you used any of them before the kit.

.PARAMETER WhatIfOnly
    Show what would happen without changing anything.

.EXAMPLE
    .\Uninstall-DevTerminal.ps1 -WhatIfOnly

.EXAMPLE
    .\Uninstall-DevTerminal.ps1 -Tools
#>
[CmdletBinding()]
param(
    [switch]$Tools,
    [switch]$WhatIfOnly
)

$ErrorActionPreference = 'Stop'

# Keep this region Windows PowerShell 5.1-compatible.
if ($PSVersionTable.PSVersion -lt [version]'7.4') {
    . (Join-Path $PSScriptRoot 'lib\Relaunch.ps1')
    $pwsh = Find-DTPwsh
    if (-not $pwsh) {
        Write-Host 'PowerShell 7.4+ is not installed, and the uninstaller needs it. Install it (winget install Microsoft.PowerShell)' -ForegroundColor Red
        Write-Host 'and run this again, or undo the changes by hand: see "Remove it" in the README.' -ForegroundColor Red
        exit 1
    }
    $forward = ConvertTo-DTArgumentList $PSBoundParameters
    & $pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @forward
    exit $LASTEXITCODE
}

Import-Module (Join-Path $PSScriptRoot 'lib\DevTerminal') -Force
$dry = [bool]$WhatIfOnly
$steps = if ($Tools) { 6 } else { 5 }

Write-Host "`ndev-terminal: uninstall" -ForegroundColor Magenta
if ($dry) { Write-DTWarn 'DRY RUN: nothing will be changed.' }

Write-DTStep "1/$steps  Windows Terminal settings"
Uninstall-TerminalSettings -DryRun:$dry

Write-DTStep "2/$steps  PowerShell profile"
Uninstall-DTProfile -DryRun:$dry

Write-DTStep "3/$steps  git"
Remove-DTGitSettings -DryRun:$dry

Write-DTStep "4/$steps  Claude Code"
Remove-DTClaudeCode -DryRun:$dry

Write-DTStep "5/$steps  Saved theme and caches"
Remove-DTState -DryRun:$dry

if ($Tools) {
    Write-DTStep '6/6  Tools and modules'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-DTFail 'winget not found; the tools stay' }
    else {
        foreach ($p in Get-DTPackage | Where-Object { -not $_.Keep }) {
            Uninstall-WingetPackage -Id $p.Id -Label $p.Label -DryRun:$dry
        }
    }
    foreach ($m in Get-DTModuleName) { Uninstall-DTModule $m -DryRun:$dry }
}

$failures = Get-DTFailures
if ($failures.Count) {
    Write-Host "`nFinished with $($failures.Count) problem(s):" -ForegroundColor Yellow
    $failures | ForEach-Object { Write-Host "  - $_" -ForegroundColor Yellow }
}
else { Write-Host "`nDone." -ForegroundColor Green }

$kept = 'PowerShell 7, Windows Terminal, Git, the CaskaydiaCove Nerd Font'
if (-not $Tools) { $kept += ' and the tools (run again with -Tools to remove them)' }
else { $kept += ", fnm's Node versions ($env:APPDATA\fnm) and the .NET SDK and Azure CLI if you had them" }
Write-Host @"

Close every Windows Terminal window and open a new one.
Left in place: $kept.
Each file changed was backed up next to itself as <file>.bak-<timestamp>.

"@ -ForegroundColor Gray

exit ([int][bool]$failures.Count)
