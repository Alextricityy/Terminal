# One-line install. In any PowerShell window (Windows PowerShell 5.1 is fine):
#
#   irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/install.ps1 | iex
#
# With installer options (see Install-DevTerminal.ps1):
#
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Alextricityy/Terminal/main/install.ps1))) -Theme Vaporwave -Glow On
#
# It installs Git with winget if it's missing, clones this repo to
# ~\source\Terminal (or pulls it if it's already there), then runs
# Install-DevTerminal.ps1 from the clone. The kit runs from that folder, so
# keep it: `git pull` there updates everything.
#
# Must parse and run under Windows PowerShell 5.1. Piped into iex it runs in
# the caller's scope, so the work happens in a script block and sets no
# preference variables.
param([string]$Path = (Join-Path $HOME 'source\Terminal'))

& {
    param([string]$Path, [object[]]$Forward)

    $repo = 'https://github.com/Alextricityy/Terminal.git'

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            Write-Host 'winget not found. Install "App Installer" from the Microsoft Store, then run this again.' -ForegroundColor Red
            return
        }
        Write-Host 'Installing Git ...' -ForegroundColor Cyan
        winget install --id Git.Git --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
        $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
        if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
            Write-Host 'Git did not install. Install it (winget install Git.Git), then run this again.' -ForegroundColor Red
            return
        }
    }

    if (Test-Path (Join-Path $Path '.git')) {
        Write-Host "Updating $Path ..." -ForegroundColor Cyan
        git -C $Path pull --ff-only
    }
    elseif (Test-Path $Path) {
        Write-Host "$Path already exists and isn't a clone of this repo. Move it, or pass -Path <folder>." -ForegroundColor Red
        return
    }
    else {
        Write-Host "Cloning into $Path ..." -ForegroundColor Cyan
        git clone $repo $Path
    }
    if ($LASTEXITCODE -ne 0) { Write-Host 'git failed; see above.' -ForegroundColor Red; return }

    # A fresh Windows install refuses to run script files (execution policy
    # Restricted), so the installer runs in a child process that bypasses it.
    $shell = (Get-Process -Id $PID).Path
    & $shell -NoLogo -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Path 'Install-DevTerminal.ps1') @Forward
} $Path $args
