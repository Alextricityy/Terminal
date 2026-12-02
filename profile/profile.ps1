<#
    dev-terminal PowerShell 7 profile: Node/TypeScript + .NET/C# development.

    Not copied anywhere. Install-DevTerminal.ps1 adds one line to
    $PROFILE.CurrentUserCurrentHost that dot-sources this file from the repo,
    so edits here apply to the next shell.

    Design goals:
      * fast startup: everything optional is guarded and slow things are cached
      * predictive history that actually gets used
      * short, muscle-memory aliases for the git / dotnet / node loops

    Run  Get-ProfileLoadTime  to check the cost.
#>

$ProfileStopwatch = [System.Diagnostics.Stopwatch]::StartNew()

# The repo this file lives in, and the active theme (Outrun, Vaporwave, ...).
$Global:DevTerminalRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $DevTerminalRoot 'lib\Session.ps1')
$DevTerminalState = Get-DTState
$env:DEV_TERMINAL_THEME = $DevTerminalState.theme   # read by the prompt's palette

#region Environment ---------------------------------------------------------

$env:DOTNET_CLI_TELEMETRY_OPTOUT   = '1'
$env:DOTNET_NOLOGO                 = '1'
$env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'
$env:POWERSHELL_TELEMETRY_OPTOUT   = '1'
$env:POWERSHELL_UPDATECHECK        = 'Off'   # saves a network call at startup
$env:NEXT_TELEMETRY_DISABLED       = '1'
$env:DO_NOT_TRACK                  = '1'
$env:PYTHONIOENCODING              = 'utf-8'

# UTF-8 everywhere -- stops mojibake in dotnet/npm output
[Console]::OutputEncoding = [Text.UTF8Encoding]::new()
$OutputEncoding = [Text.UTF8Encoding]::new()

$env:EDITOR = if (Get-Command code -ErrorAction SilentlyContinue) { 'code --wait' } else { 'notepad' }

# Where your repos live -- adjust if yours are elsewhere
$Global:Dev = Join-Path $HOME 'source'
if (-not (Test-Path $Dev)) { $Global:Dev = $HOME }

#endregion

#region Helper: cache expensive shell-init output ---------------------------

$Script:CacheDir = Join-Path $env:LOCALAPPDATA 'pwsh-profile-cache'
if (-not (Test-Path $Script:CacheDir)) {
    New-Item -ItemType Directory -Path $Script:CacheDir -Force | Out-Null
}

function Import-CachedInit {
    <#
        Runs a completion/init generator once, caches the script to disk, and
        dot-sources the cache on every later start. Regenerates if the source
        executable is newer than the cache. Run  Reset-ProfileCache  to force.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][scriptblock]$Generator
    )

    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return }

    $cache = Join-Path $Script:CacheDir "$Name.ps1"
    $exe   = (Get-Command $Command).Source

    $stale = $true
    if (Test-Path $cache) {
        $stale = $false
        if ($exe -and (Test-Path $exe)) {
            $stale = (Get-Item $exe).LastWriteTime -gt (Get-Item $cache).LastWriteTime
        }
    }

    if ($stale) {
        try { & $Generator | Out-File -FilePath $cache -Encoding utf8 -Force }
        catch { Write-Verbose "Could not generate init for $Name : $_"; return }
    }

    if (Test-Path $cache) { . $cache }
}

function Reset-ProfileCache {
    Remove-Item (Join-Path $Script:CacheDir '*.ps1') -Force -ErrorAction SilentlyContinue
    Write-Host 'Profile cache cleared. Restart the shell.' -ForegroundColor Yellow
}

#endregion

#region Prompt: oh-my-posh --------------------------------------------------

if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    # The palette is chosen per render from $env:DEV_TERMINAL_THEME, so
    # switching theme recolours the prompt without re-initialising it.
    oh-my-posh init pwsh --config (Join-Path $DevTerminalRoot 'prompt\dev.omp.json') | Invoke-Expression

    # Transient prompt (collapses finished prompts to a bare "> ") and tooltips
    # (contextual right-hand info when you type "git", "dotnet", "npm", ...) are
    # both auto-enabled by modern oh-my-posh whenever the theme contains a
    # "transient_prompt" / "tooltips" section -- dev.omp.json has both.
    #
    # Enable-PoshTransientPrompt / Enable-PoshTooltips were removed once that
    # landed, so only call them if this is an older build that still needs them.
    if (Get-Command Enable-PoshTransientPrompt -ErrorAction SilentlyContinue) {
        Enable-PoshTransientPrompt
    }
    if (Get-Command Enable-PoshTooltips -ErrorAction SilentlyContinue) {
        Enable-PoshTooltips
    }
}

#endregion

#region PSReadLine ----------------------------------------------------------

Import-Module PSReadLine -ErrorAction SilentlyContinue

if (Get-Module PSReadLine) {

    Set-PSReadLineOption -EditMode Windows
    Set-PSReadLineOption -BellStyle None
    Set-PSReadLineOption -HistoryNoDuplicates
    Set-PSReadLineOption -HistorySearchCursorMovesToEnd
    Set-PSReadLineOption -MaximumHistoryCount 20000
    Set-PSReadLineOption -ShowToolTips

    # The single biggest productivity win: inline + list predictions
    Set-PSReadLineOption -PredictionSource HistoryAndPlugin
    Set-PSReadLineOption -PredictionViewStyle ListView

    # CompletionPredictor turns tab-completion results into predictions too
    Import-Module CompletionPredictor -ErrorAction SilentlyContinue

    # Syntax colours come from the active theme (themes\<name>.json "syntax"),
    # applied with the fzf colours by Set-DTSessionColors below.

    # --- key handlers
    Set-PSReadLineKeyHandler -Key 'Tab'             -Function MenuComplete
    Set-PSReadLineKeyHandler -Key 'UpArrow'         -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key 'DownArrow'       -Function HistorySearchForward
    Set-PSReadLineKeyHandler -Key 'RightArrow'      -Function ForwardWord
    Set-PSReadLineKeyHandler -Key 'Ctrl+RightArrow' -Function NextWord
    Set-PSReadLineKeyHandler -Key 'Ctrl+LeftArrow'  -Function BackwardWord
    Set-PSReadLineKeyHandler -Key 'Alt+Enter'       -Function AddLine
    Set-PSReadLineKeyHandler -Key 'Ctrl+d'          -Function DeleteCharOrExit
    Set-PSReadLineKeyHandler -Key 'Ctrl+w'          -Function BackwardKillWord
    Set-PSReadLineKeyHandler -Key 'Ctrl+u'          -Function BackwardDeleteLine
    Set-PSReadLineKeyHandler -Key 'Ctrl+k'          -Function ForwardDeleteLine
    Set-PSReadLineKeyHandler -Key 'F2'              -Function SwitchPredictionView
    Set-PSReadLineKeyHandler -Key 'Alt+a'           -Function SelectCommandArgument

    # Auto-close brackets/quotes
    Set-PSReadLineKeyHandler -Chord '"' -BriefDescription SmartQuote -ScriptBlock {
        param($key, $arg)
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        if ($cursor -lt $line.Length -and $line[$cursor] -eq '"') {
            [Microsoft.PowerShell.PSConsoleReadLine]::SetCursorPosition($cursor + 1)
        }
        else {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert('""')
            [Microsoft.PowerShell.PSConsoleReadLine]::SetCursorPosition($cursor + 1)
        }
    }

    # Alt+s -- prefix the current line with sudo-equivalent elevation note
    Set-PSReadLineKeyHandler -Key 'Alt+s' -BriefDescription RunAsAdmin -ScriptBlock {
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        # Single quotes inside a single-quoted string are escaped by doubling.
        $quoted = $line.Replace("'", "''")
        [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $line.Length,
            "Start-Process pwsh -Verb RunAs -ArgumentList '-NoExit','-Command','$quoted'")
    }
}

#endregion

#region Modules -------------------------------------------------------------

# Terminal-Icons rewrites its preference XML files every time it loads, so two
# shells starting together (split panes, a restored window) can read a
# half-written file: "Import-Clixml: Root element is missing" and index
# errors. A named mutex makes shells load it one at a time.
$iconsLock = [System.Threading.Mutex]::new($false, 'Local\DevTerminal.TerminalIcons')
try {
    # Abandoned: a shell died holding it. The mutex is ours now, so carry on.
    try { [void]$iconsLock.WaitOne(5000) } catch [System.Threading.AbandonedMutexException] { $null = $_ }
    Import-Module Terminal-Icons -ErrorAction SilentlyContinue
}
finally {
    # Not held, because the wait timed out: nothing to release.
    try { $iconsLock.ReleaseMutex() } catch [System.ApplicationException] { $null = $_ }
    $iconsLock.Dispose()
    Remove-Variable iconsLock
}

# PSFzf: ctrl+t = file picker, ctrl+r = history picker
if (Get-Module -ListAvailable PSFzf) {
    Import-Module PSFzf -ErrorAction SilentlyContinue
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' `
                    -PSReadlineChordReverseHistory 'Ctrl+r' `
                    -TabExpansion
    if (Get-Command fd -ErrorAction SilentlyContinue) {
        $env:FZF_DEFAULT_COMMAND = 'fd --type f --hidden --follow --exclude .git --exclude node_modules --exclude bin --exclude obj'
        $env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
    }
}

# zoxide: `z partial-name` jumps to the directory you meant. Its init script
# only changes when zoxide does, so it is cached like the completions below.
Import-CachedInit -Name 'zoxide' -Command 'zoxide' -Generator { zoxide init powershell --cmd z }

# Theme colours for PSReadLine and fzf (the prompt reads $env:DEV_TERMINAL_THEME).
Set-DTSessionColors $DevTerminalState.theme

#endregion

#region Completions ---------------------------------------------------------

# --- dotnet (cheap, register inline)
Register-ArgumentCompleter -Native -CommandName dotnet -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    dotnet complete --position $cursorPosition "$commandAst" | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}

# --- winget
Register-ArgumentCompleter -Native -CommandName winget -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    [Console]::InputEncoding = [Console]::OutputEncoding = $OutputEncoding = [Text.Utf8Encoding]::new()
    $local:word = $wordToComplete.Replace('"', '""')
    $local:ast  = $commandAst.ToString().Replace('"', '""')
    winget complete --word "$local:word" --commandline "$local:ast" --position $cursorPosition |
        ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
}

# --- expensive ones, cached to disk (see Import-CachedInit above)
Import-CachedInit -Name 'gh'    -Command 'gh'    -Generator { gh completion -s powershell }
Import-CachedInit -Name 'pnpm'  -Command 'pnpm'  -Generator { pnpm completion pwsh }

# posh-git gives `git ` tab completion for branches/remotes.
# It costs ~80ms; loaded lazily the first time you run git.
if (Get-Module -ListAvailable posh-git) {
    function git {
        # Remove this wrapper first: posh-git runs `git --version` while it
        # loads, and that must reach git.exe, not come back here.
        Remove-Item Function:\git -ErrorAction SilentlyContinue
        Import-Module posh-git -ErrorAction SilentlyContinue
        if ($GitPromptSettings) { $GitPromptSettings.EnableFileStatus = $false }   # oh-my-posh shows status
        # Git for Windows puts more than one git.exe on PATH; run the first.
        & (Get-Command git -CommandType Application | Select-Object -First 1) @args
    }
}

#endregion

#region Aliases and functions -----------------------------------------------

# Built-in aliases take precedence over functions, so any shortcut below that
# reuses a built-in alias name (gc = Get-Content, gp = Get-ItemProperty,
# gl = Get-Location, ni = New-Item) would never run unless the alias goes.
foreach ($a in 'ls', 'cat', 'gc', 'gp', 'gl', 'ni') {
    Remove-Item "Alias:\$a" -Force -ErrorAction SilentlyContinue
}

# --- listing
if (Get-Command eza -ErrorAction SilentlyContinue) {
    function ls  { eza --icons --group-directories-first @args }
    function ll  { eza --icons --group-directories-first --long --git --header @args }
    function la  { eza --icons --group-directories-first --long --git --header --all @args }
    function lt  { eza --icons --tree --level=2 --git-ignore @args }
}
else {
    function ls  { Get-ChildItem @args }
    function ll  { Get-ChildItem -Force @args | Format-Table -AutoSize }
    function la  { Get-ChildItem -Force @args }
    function lt  { Get-ChildItem -Recurse -Depth 1 @args }
}

# --- viewing
if (Get-Command bat -ErrorAction SilentlyContinue) {
    # Closest stock bat theme to both palettes; bat ships this one, so
    # there is nothing extra to install.
    $env:BAT_THEME = 'Dracula'
    function cat  { bat --style=plain --paging=never @args }
    function catn { bat --style=numbers @args }
}
else {
    function cat { Get-Content @args }
}

# --- navigation
function ..    { Set-Location .. }
function ...   { Set-Location ../.. }
function ....  { Set-Location ../../.. }
function dev   { Set-Location $Global:Dev }
function repos { Set-Location (Join-Path $Global:Dev 'repos') }

function mkcd {
    param([Parameter(Mandatory)][string]$Path)
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
    Set-Location $Path
}

function up {
    param([int]$Levels = 1)
    Set-Location (('..\' * $Levels).TrimEnd('\'))
}

# Ctrl+f -- fuzzy jump into any recent/child directory
if ((Get-Module PSReadLine) -and (Get-Command fzf -ErrorAction SilentlyContinue) -and (Get-Command zoxide -ErrorAction SilentlyContinue)) {
    Set-PSReadLineKeyHandler -Key 'Ctrl+f' -BriefDescription FuzzyCd -ScriptBlock {
        $dir = zoxide query --list | fzf --prompt 'cd > '
        if ($dir) {
            [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert("Set-Location '$dir'")
            [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
        }
    }
}

# --- git
Set-Alias g   git
Set-Alias lg  lazygit
function gs   { git status --short --branch }
function gd   { git diff @args }
function gds  { git diff --staged @args }
function ga   { git add @args }
function gaa  { git add --all }
function gc   { git commit -m ($args -join ' ') }
function gca  { git commit --amend --no-edit }
function gco  { git checkout @args }
function gcb  { git checkout -b @args }
function gp   { git push @args }
function gpf  { git push --force-with-lease @args }
function gpl  { git pull --rebase --autostash @args }
function gf   { git fetch --all --prune }
function gl   { git log --oneline --graph --decorate --all -20 }
function glr  { git log --oneline --graph --decorate -20 }
function gsw  { git switch @args }
function gst  { git stash push -u @args }
function gstp { git stash pop }
function gwip { git add --all; git commit --no-verify -m 'wip' }
function gundo{ git reset --soft HEAD~1 }
function gclean {
    git fetch --prune
    git branch -vv | Select-String ': gone]' | ForEach-Object {
        ($_ -split '\s+')[1]
    } | Where-Object { $_ } | ForEach-Object {
        Write-Host "deleting $_" -ForegroundColor DarkGray
        git branch -D $_
    }
}

# fuzzy branch switch
function gb {
    if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) { git branch @args; return }
    $branch = git branch --all --sort=-committerdate --format='%(refname:short)' |
        Where-Object { $_ -notmatch '^origin/HEAD' } |
        fzf --prompt 'branch > ' --preview 'git log --oneline --color=always -20 {}'
    if ($branch) { git switch ($branch -replace '^origin/', '') }
}

# --- .NET
function db   { dotnet build @args }
function dr   { dotnet run @args }
function dw   { dotnet watch run @args }
function dwt  { dotnet watch test @args }
function dt   { dotnet test @args }
function dcl  { dotnet clean @args }
function dfmt { dotnet format @args }
function drs  { dotnet restore @args }
function dap  { dotnet add package @args }
function dnew { dotnet new @args }
function dsln { dotnet sln @args }
function def  { dotnet ef @args }
function dout { dotnet publish -c Release -o ./publish @args }

function Reset-DotnetArtifacts {
    <# Nukes every bin/ and obj/ under the current tree. #>
    [CmdletBinding(SupportsShouldProcess)]
    param()
    Get-ChildItem -Directory -Recurse -Include bin, obj -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\node_modules\\' } |
        ForEach-Object {
            if ($PSCmdlet.ShouldProcess($_.FullName, 'Remove')) {
                Remove-Item $_.FullName -Recurse -Force
                Write-Host "removed $($_.FullName)" -ForegroundColor DarkGray
            }
        }
}
Set-Alias dnuke Reset-DotnetArtifacts

# --- Node / TypeScript
function n    { npm @args }
function ni   { npm install @args }
function nid  { npm install --save-dev @args }
function nr   { npm run @args }
function nrb  { npm run build }
function nrd  { npm run dev }
function nrt  { npm run test }
function nrl  { npm run lint }
function nx   { npx @args }
function p    { pnpm @args }
function pi   { pnpm install @args }
function pr   { pnpm run @args }
function pd   { pnpm run dev }
function tsc  { npx tsc @args }
function tscw { npx tsc --watch --noEmit }

# Pick an npm script interactively
function ns {
    if (-not (Test-Path package.json)) { Write-Warning 'No package.json here.'; return }
    $scripts = (Get-Content package.json -Raw | ConvertFrom-Json).scripts
    if (-not $scripts) { Write-Warning 'No scripts in package.json.'; return }
    $names = $scripts.PSObject.Properties | ForEach-Object { "{0}`t{1}" -f $_.Name, $_.Value }
    $pick = if (Get-Command fzf -ErrorAction SilentlyContinue) {
        ($names | fzf --prompt 'script > ' --with-nth 1) -split "`t" | Select-Object -First 1
    }
    else {
        $scripts.PSObject.Properties.Name | Out-GridView -Title 'npm script' -OutputMode Single
    }
    if ($pick) { npm run $pick }
}

function Reset-NodeModules {
    [CmdletBinding(SupportsShouldProcess)]
    param()
    foreach ($p in 'node_modules', '.next', 'dist', '.turbo', '.vite') {
        if ((Test-Path $p) -and $PSCmdlet.ShouldProcess($p, 'Remove')) {
            Remove-Item $p -Recurse -Force
            Write-Host "removed $p" -ForegroundColor DarkGray
        }
    }
}
Set-Alias nnuke Reset-NodeModules

# --- search
if (Get-Command rg -ErrorAction SilentlyContinue) {
    function grep { rg --smart-case @args }
    function rgf  { rg --files | rg @args }
}

# --- misc utilities
function which  { param([string]$Name) (Get-Command $Name -ErrorAction SilentlyContinue).Source }
function touch  { param([string]$Path) if (Test-Path $Path) { (Get-Item $Path).LastWriteTime = Get-Date } else { New-Item -ItemType File -Path $Path | Out-Null } }
function prof     { & $env:EDITOR.Split(' ')[0] (Join-Path $DevTerminalRoot 'profile\profile.ps1') }
function reload   { . $PROFILE.CurrentUserCurrentHost; Write-Host 'profile reloaded' -ForegroundColor Green }
function poshconf { & $env:EDITOR.Split(' ')[0] (Join-Path $DevTerminalRoot 'prompt\dev.omp.json') }
function wtconf   { & $env:EDITOR.Split(' ')[0] (Get-TerminalSettingsPath) }

function theme {
    <#
    .SYNOPSIS
        Switch theme, glow and background: `theme vaporwave`, `theme -Glow On`,
        `theme outrun -Background Static`. With no arguments, shows the current
        settings. Loads lib\DevTerminal.psm1 on first use, so it costs nothing
        at startup.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({ param($c, $p, $word) Get-DTThemeName | Where-Object { $_ -like "$word*" } })]
        [string]$Name,
        [ValidateSet('On', 'Off')][string]$Glow,
        [ValidateSet('Animated', 'Static', 'None')][string]$Background,
        [ValidateRange(0.0, 1.0)][Nullable[double]]$Opacity
    )
    Import-Module (Join-Path $DevTerminalRoot 'lib\DevTerminal.psm1') -Global
    Set-TerminalTheme @PSBoundParameters
}

function Get-Port {
    <# Show what is listening on a port -- the "port 3000 is in use" fixer. #>
    param([Parameter(Mandatory)][int]$Port)
    Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue |
        ForEach-Object {
            $p = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
            [pscustomobject]@{ Port = $_.LocalPort; PID = $_.OwningProcess; Process = $p.ProcessName; Path = $p.Path }
        }
}

function Stop-Port {
    param([Parameter(Mandatory)][int]$Port)
    Get-Port $Port | ForEach-Object {
        Write-Host "killing $($_.Process) (PID $($_.PID)) on port $Port" -ForegroundColor Yellow
        Stop-Process -Id $_.PID -Force
    }
}
Set-Alias killport Stop-Port

function Get-ProfileLoadTime {
    Measure-Command { pwsh -NoLogo -Command exit } | Select-Object -ExpandProperty TotalMilliseconds
}

#endregion

#region Startup timing ------------------------------------------------------

$ProfileStopwatch.Stop()
if ($env:PROFILE_TIMING -eq '1') {
    Write-Host ("profile loaded in {0:N0} ms" -f $ProfileStopwatch.Elapsed.TotalMilliseconds) -ForegroundColor DarkGray
}
Remove-Variable ProfileStopwatch -ErrorAction SilentlyContinue

#endregion
