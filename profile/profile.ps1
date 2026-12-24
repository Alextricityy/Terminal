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

# The repo this file lives in, and the active theme (Outrun, Vaporwave, Cyberpunk).
$Global:DevTerminalRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $DevTerminalRoot 'lib\Session.ps1')
$DevTerminalState = Get-DTState
# Set-DTSessionColors sets this too, but later: `oh-my-posh init` needs it first,
# because it bakes the active palette's colour into the secondary prompt.
$env:DEV_TERMINAL_THEME = $DevTerminalState.theme

# lib\DevTerminal (theme switching, the settings merge) loads itself the first
# time one of its commands runs, so it costs nothing at startup.
$DevTerminalLib = Join-Path $DevTerminalRoot 'lib'
if (($env:PSModulePath -split [IO.Path]::PathSeparator) -notcontains $DevTerminalLib) {
    $env:PSModulePath = $DevTerminalLib + [IO.Path]::PathSeparator + $env:PSModulePath
}
Remove-Variable DevTerminalLib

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

function Update-CachedInit {
    <#
        Runs a completion/init generator once and caches its output to disk.
        Regenerates when the command's executable, or any file in DependsOn,
        is newer than the cache. Returns the cache's path, or nothing if the
        command isn't installed or the generator failed. Run
        Reset-ProfileCache  to force.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][scriptblock]$Generator,
        [string[]]$DependsOn = @()
    )

    $cmd = Get-Command $Command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { return }

    $cache = Join-Path $Script:CacheDir "$Name.ps1"
    $stale = -not (Test-Path $cache)
    if (-not $stale) {
        $cachedAt = (Get-Item $cache).LastWriteTime
        $stale = @(@($cmd.Source) + $DependsOn | Where-Object { (Test-Path $_) -and (Get-Item $_).LastWriteTime -gt $cachedAt }).Count -gt 0
    }

    if ($stale) {
        try { & $Generator | Out-File -FilePath $cache -Encoding utf8 -Force }
        catch { Write-Verbose "Could not generate init for $Name : $_"; return }
    }
    $cache
}

function Import-CachedInit {
    <# Update-CachedInit, then dot-sources the cached script. #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][scriptblock]$Generator
    )
    $cache = Update-CachedInit -Name $Name -Command $Command -Generator $Generator
    if ($cache) { . $cache }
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
    #
    # `oh-my-posh init` is a process start (~60 ms) that prints one line. It
    # only changes with oh-my-posh, the config and the theme, apart from a
    # session id that must be unique per shell. So the line is cached (per
    # theme), and each shell swaps in a fresh id. If the line doesn't look as
    # expected, or the script it runs has gone from oh-my-posh's own cache,
    # init runs live instead.
    $ompConfig = Join-Path $DevTerminalRoot 'prompt\dev.omp.json'
    $ompLive   = { oh-my-posh init pwsh --config $ompConfig }
    $ompCache  = Update-CachedInit -Name "oh-my-posh-$env:DEV_TERMINAL_THEME" -Command 'oh-my-posh' -DependsOn $ompConfig -Generator $ompLive
    $ompInit   = if ($ompCache) { Get-Content $ompCache -Raw }
    $ompId     = 'POSH_SESSION_ID = "[0-9a-fA-F-]+"'
    if ($ompInit -match $ompId -and $ompInit -match "& '([^']+\.ps1)'" -and (Test-Path -LiteralPath $Matches[1])) {
        $ompInit = $ompInit -replace $ompId, "POSH_SESSION_ID = `"$([guid]::NewGuid())`""
    }
    else {
        $ompInit = & $ompLive
        if ($ompCache) { Remove-Item $ompCache -ErrorAction SilentlyContinue }   # rebuilt next start
    }
    $ompInit | Invoke-Expression
    Remove-Variable ompConfig, ompLive, ompCache, ompInit, ompId

    # Transient prompt (collapses finished prompts to a bare "> ") and tooltips
    # (contextual right-hand info when you type "git", "dotnet", "npm", ...) are
    # both auto-enabled by modern oh-my-posh whenever the theme contains a
    # "transient_prompt" / "tooltips" section -- dev.omp.json has both.
    #
    # Older builds need Enable-PoshTransientPrompt / Enable-PoshTooltips called.
    # Newer ones dropped the first and call the second from init themselves, so
    # the first one's presence marks an older build. Test-Path, not Get-Command,
    # because a missing command makes Get-Command search the whole module path.
    if (Test-Path Function:\Enable-PoshTransientPrompt) {
        Enable-PoshTransientPrompt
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
        # Step over a closing quote; otherwise insert a pair. Either way the
        # cursor ends just after the first quote.
        if ($cursor -ge $line.Length -or $line[$cursor] -ne '"') {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert('""')
        }
        [Microsoft.PowerShell.PSConsoleReadLine]::SetCursorPosition($cursor + 1)
    }

    # Alt+s -- prefix the current line with sudo-equivalent elevation note
    Set-PSReadLineKeyHandler -Key 'Alt+s' -BriefDescription RunAsAdmin -ScriptBlock {
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        # Escape for a single-quoted string. This also doubles the typographic quotes
        # (U+2018-U+201B), which PowerShell treats as single quotes too.
        $quoted = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($line)
        [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $line.Length,
            "Start-Process pwsh -Verb RunAs -ArgumentList '-NoExit','-Command','$quoted'")
    }
}

#endregion

#region Modules -------------------------------------------------------------

# PSFzf (Ctrl+t file picker, Ctrl+r history picker, fzf tab completion for
# git) takes ~250 ms to import and isn't needed to draw the first prompt, so
# it loads the first time the shell is idle, usually while you type your
# first command. The action runs in its own scope: hence -Global, and
# Get-Command rather than Get-Module to see what loaded. File icons come from
# eza (ls, ll, la, lt); plain Get-ChildItem keeps PowerShell's own colours.
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
    Import-Module PSFzf -Global -ErrorAction SilentlyContinue
    if (Get-Command Set-PsFzfOption -ErrorAction SilentlyContinue) {
        Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' `
                        -PSReadlineChordReverseHistory 'Ctrl+r' `
                        -TabExpansion
        if (Get-Command fd -ErrorAction SilentlyContinue) {
            $env:FZF_DEFAULT_COMMAND = 'fd --type f --hidden --follow --exclude .git --exclude node_modules --exclude bin --exclude obj'
            $env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
        }
    }
}

# zoxide: `z partial-name` jumps to the directory you meant. Its init script
# only changes when zoxide does, so it is cached like the completions below.
Import-CachedInit -Name 'zoxide' -Command 'zoxide' -Generator { zoxide init powershell --cmd z }

# fnm: Node versions. `fnm env` is a process start (~45 ms) whose output names
# a folder unique to this shell, so it can't be cached. Most shells never need
# it: they start with fnm's default Node (its aliases\default folder, which
# holds node.exe) put on PATH directly, and `fnm env` runs only the first time
# a folder asks for a version. fnm's own --use-on-cd only wraps `cd`, so z, ..
# and up would miss it: instead the location-changed event switches Node
# wherever a folder has an .nvmrc or .node-version, and so does the folder the
# shell starts in. fnm's folder only exists once it has installed a Node.
$fnmDir = if ($env:FNM_DIR) { $env:FNM_DIR } else { Join-Path $env:APPDATA 'fnm' }
if (Test-Path $fnmDir) {
    $fnmDefault = Join-Path $fnmDir 'aliases\default'
    if (Test-Path $fnmDefault) { $env:PATH = $fnmDefault + [IO.Path]::PathSeparator + $env:PATH }
    $fnmUse = {
        if (((Test-Path .nvmrc) -or (Test-Path .node-version)) -and (Get-Command fnm -ErrorAction SilentlyContinue)) {
            # The first switch in this shell: fnm env puts the shell's own
            # folder on PATH ahead of the default, so `fnm use` can repoint it.
            if (-not $env:FNM_MULTISHELL_PATH) { fnm env --shell powershell | Out-String | Invoke-Expression }
            fnm use --silent-if-unchanged
        }
    }
    $ExecutionContext.SessionState.InvokeCommand.LocationChangedAction = [Delegate]::Combine(
        $ExecutionContext.SessionState.InvokeCommand.LocationChangedAction,
        [EventHandler[System.Management.Automation.LocationChangedEventArgs]] $fnmUse)
    & $fnmUse
    Remove-Variable fnmUse, fnmDefault
}
Remove-Variable fnmDir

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
# It costs ~80ms; loaded lazily the first time you run git (if installed:
# probing for it here would cost startup time instead).
function git {
    # Remove this wrapper first: posh-git runs `git --version` while it
    # loads, and that must reach git.exe, not come back here.
    Remove-Item Function:\git -ErrorAction SilentlyContinue
    Import-Module posh-git -ErrorAction SilentlyContinue
    if ($GitPromptSettings) { $GitPromptSettings.EnableFileStatus = $false }   # oh-my-posh shows status
    # Git for Windows puts more than one git.exe on PATH; run the first.
    & (Get-Command git -CommandType Application | Select-Object -First 1) @args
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
    # bat's colour theme ($env:BAT_THEME) comes from the active theme's "bat".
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

# y -- yazi, the file manager; the shell moves to the folder you quit it in (q; Q stays put).
# yazi tells file types apart with file.exe, which comes with Git but isn't on PATH.
if (Get-Command yazi -CommandType Application -ErrorAction SilentlyContinue) {
    $gitFile = Join-Path $env:ProgramFiles 'Git\usr\bin\file.exe'
    if (-not $env:YAZI_FILE_ONE -and (Test-Path $gitFile)) { $env:YAZI_FILE_ONE = $gitFile }
    Remove-Variable gitFile
    function y {
        $cwdFile = (New-TemporaryFile).FullName
        try {
            yazi @args --cwd-file $cwdFile
            $dir = Get-Content -LiteralPath $cwdFile -Raw -Encoding utf8
            if ($dir -and $dir -ne $PWD.ProviderPath -and (Test-Path -LiteralPath $dir -PathType Container)) { Set-Location -LiteralPath $dir }
        }
        finally { Remove-Item -LiteralPath $cwdFile -ErrorAction SilentlyContinue }
    }
}

# Ctrl+f -- fuzzy jump into any recent/child directory
if ((Get-Module PSReadLine) -and (Get-Command fzf -ErrorAction SilentlyContinue) -and (Get-Command zoxide -ErrorAction SilentlyContinue)) {
    Set-PSReadLineKeyHandler -Key 'Ctrl+f' -BriefDescription FuzzyCd -ScriptBlock {
        $dir = zoxide query --list | fzf --prompt 'cd > '
        if ($dir) {
            [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
            # Escape the path: a directory name with a quote in it must not end the
            # string and run the rest as code.
            $literal = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($dir)
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert("Set-Location -LiteralPath '$literal'")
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

# `theme vaporwave`, `theme -Glow On`, `theme outrun -Background Static`; no
# arguments shows the current settings. Autoloads lib\DevTerminal (see above).
Set-Alias theme Set-TerminalTheme
# `palette` shows the active theme's colours, `palette cyberpunk` another theme's.
Set-Alias palette Show-TerminalTheme

# Pane layouts, SSH and agent worktrees, also from lib\DevTerminal:
#   layout agents        a layout from terminal/layouts.json, in a new tab here
#   s [host]             SSH to a host from ~/.ssh/config in a new tab (fzf with no host)
#   ld [host]            lazydocker, here or on a host's Docker over SSH
#   cw <branch>          a worktree for the branch, with Claude Code in a new tab
#   cwl / cwrm <branch>  list worktrees / remove one (and its branch, if merged)
Set-Alias layout Start-TerminalLayout
Set-Alias s      Open-SshHost
Set-Alias ld     Start-Lazydocker
Set-Alias cw     New-AgentWorktree
Set-Alias cwl    Get-AgentWorktree
Set-Alias cwrm   Remove-AgentWorktree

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
