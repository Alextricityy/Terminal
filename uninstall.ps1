# One-line uninstall. In any PowerShell window:
#
#   irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/uninstall.ps1 | iex
#
# With options (see Uninstall-DevTerminal.ps1):
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/uninstall.ps1))) -Tools
#
# It finds the kit's folder from the line your PowerShell 7 profile loads it
# with (or -Path, or ~\source\Terminal), and runs Uninstall-DevTerminal.ps1
# from there; a folder too old to have one gets it from a fresh copy of the
# repo. Then it deletes ~\source\Terminal, the clone install.ps1 made, if it
# has nothing of yours in it: no changes, no commits that aren't pushed. A
# folder anywhere else is yours, and stays. -KeepRepo keeps it either way.
#
# Must parse and run under Windows PowerShell 5.1. Piped into iex it runs in
# the caller's scope, so the work happens in a script block and sets no
# preference variables.
param([string]$Path, [switch]$KeepRepo)

& {
    param([string]$Path, [bool]$KeepRepo, [object[]]$Forward)

    $repo  = 'https://github.com/Alextricityy/Terminal.git'
    $clone = Join-Path $HOME 'source\Terminal'

    if (-not $Path) {
        # The loader line Install-DevTerminal.ps1 put in the PowerShell 7 profile.
        $userProfile = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell\Microsoft.PowerShell_profile.ps1'
        if (Test-Path $userProfile) {
            $loader = Select-String -LiteralPath $userProfile -Pattern "^\. '(.+)[\\/]profile[\\/]profile\.ps1'" | Select-Object -First 1
            if ($loader) { $Path = $loader.Matches[0].Groups[1].Value.Replace("''", "'") }
        }
    }
    if (-not $Path) { $Path = $clone }

    $script = Join-Path $Path 'Uninstall-DevTerminal.ps1'
    $temp = $null
    if (-not (Test-Path $script)) {
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            Write-Host "No uninstaller in $Path, and git isn't installed to fetch one. See ""Remove it"" in the README to undo the changes by hand." -ForegroundColor Red
            return
        }
        $temp = Join-Path ([IO.Path]::GetTempPath()) "dev-terminal-uninstall-$(Get-Random)"
        Write-Host 'Fetching the uninstaller ...' -ForegroundColor Cyan
        git clone --quiet --depth 1 $repo $temp
        if ($LASTEXITCODE -ne 0) { Write-Host 'git failed; see above.' -ForegroundColor Red; return }
        $script = Join-Path $temp 'Uninstall-DevTerminal.ps1'
    }

    # As in install.ps1: a child process, so the execution policy can't block it.
    $shell = (Get-Process -Id $PID).Path
    & $shell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $script @Forward
    $ok = $LASTEXITCODE -eq 0
    if ($temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }

    # The clone install.ps1 made goes too, unless there's work in it.
    $dryRun = @($Forward | Where-Object { "$_" -eq '-WhatIfOnly' }).Count -gt 0
    if ($KeepRepo -or $dryRun -or -not $ok -or -not (Test-Path (Join-Path $Path '.git'))) { return }
    $full = (Resolve-Path -LiteralPath $Path).Path.TrimEnd('\')
    if ($full -ne $clone) {
        Write-Host "Kept $full (it isn't the folder install.ps1 clones into). Delete it yourself if you're done with it." -ForegroundColor Gray
        return
    }
    $changes  = git -C $full status --porcelain
    $unpushed = git -C $full log --oneline '@{u}..' 2>$null
    if ($LASTEXITCODE -ne 0 -or $changes -or $unpushed) {
        Write-Host "Kept $full`: it has changes or commits that aren't pushed." -ForegroundColor Yellow
        return
    }
    Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $full) { Write-Host "Couldn't delete all of $full (in use?). Delete it yourself." -ForegroundColor Yellow }
    else { Write-Host "Deleted $full." -ForegroundColor Green }
} $Path $KeepRepo.IsPresent $args
