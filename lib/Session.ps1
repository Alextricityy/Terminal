<#
    Theme state and per-session colours.

    Dot-sourced by profile/profile.ps1 on every shell start, and by
    lib/DevTerminal. It runs at startup, so keep it cheap: no module
    imports and no external processes.

    Must stay Windows PowerShell 5.1-compatible syntax (it is parsed, though
    not used, there).
#>

$script:DTRoot = Split-Path -Parent $PSScriptRoot
$script:DTDefaultTheme = 'outrun'

function Get-DTRoot { $script:DTRoot }

function Get-DTDefaultTheme { $script:DTDefaultTheme }   # for a new install, and the prompt's fallback palette

function Get-DTStatePath {
    Join-Path $env:LOCALAPPDATA 'dev-terminal\state.json'
}

function Get-DTThemeName {
    <# Theme ids, i.e. the file names in themes\ without .json. #>
    Get-ChildItem (Join-Path $script:DTRoot 'themes') -Filter '*.json' -File |
        ForEach-Object { $_.BaseName } | Sort-Object
}

function Get-DTThemePath {
    <# themes\<id>.json for a theme name in any case. Throws for an unknown theme. #>
    param([Parameter(Mandatory)][string]$Name)
    $path = Join-Path $script:DTRoot "themes\$($Name.ToLowerInvariant()).json"
    if (-not (Test-Path $path)) { throw "Unknown theme '$Name'. Available: $((Get-DTThemeName) -join ', ')" }
    $path
}

function Resolve-DTThemeId {
    <# The theme id (lower case) for a theme name in any case. Throws for an unknown theme. #>
    param([Parameter(Mandatory)][string]$Name)
    $null = Get-DTThemePath $Name
    $Name.ToLowerInvariant()
}

function Get-DTThemeData {
    param([Parameter(Mandatory)][string]$Name)
    Get-Content (Get-DTThemePath $Name) -Raw | ConvertFrom-Json
}

function Get-DTState {
    <#
        The user's current choices, persisted across shells:
          theme       theme id (file name in themes\)
          glow        neon glow pixel shader on/off
          background  animated | static | none
          opacity     background opacity, or $null for the theme's default
          dim         dim panes (and windows) that don't have focus
          startup     the layout a new Terminal window opens (layout, target,
                      path: see Set-TerminalStartup), or $null for the kit's
    #>
    $state = [ordered]@{ theme = $script:DTDefaultTheme; glow = $false; background = 'animated'; opacity = $null; dim = $true; startup = $null }
    $path = Get-DTStatePath
    if (Test-Path $path) {
        try {
            $saved = Get-Content $path -Raw | ConvertFrom-Json
            foreach ($k in @($state.PSBase.Keys)) {
                if ($saved.PSObject.Properties.Name -contains $k) { $state[$k] = $saved.$k }
            }
        }
        catch { Write-Verbose "Ignoring unreadable state file $path : $_" }
    }
    # One file probe, not a listing of themes\: this runs at every shell start.
    try { $state.theme = Resolve-DTThemeId "$($state.theme)" } catch { $state.theme = $script:DTDefaultTheme }
    [pscustomobject]$state
}

function Get-TerminalSettingsPath {
    <#
        Windows Terminal's settings.json: stable, then Preview, then unpackaged.
        If none exists yet, the first candidate whose folder exists (Terminal
        has run but not saved yet).
    #>
    $candidates = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
    )
    $hit = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($hit) { return $hit }
    $candidates | Where-Object { Test-Path (Split-Path -Parent $_) } | Select-Object -First 1
}

function Get-DTFzfOptions {
    param([Parameter(Mandatory)]$Theme)
    $colors = ($Theme.fzf.PSObject.Properties | ForEach-Object { "$($_.Name):$($_.Value)" }) -join ','
    "--height 45% --layout=reverse --border=rounded --info=inline --color=$colors"
}

function Set-DTSessionColors {
    <#
        Applies a theme to the current shell: the oh-my-posh palette (read
        from $env:DEV_TERMINAL_THEME on every render), PSReadLine syntax
        colours, fzf colours and bat's theme. Terminal colours live in
        settings.json and are not touched here.
    #>
    param([Parameter(Mandatory)][string]$Name)
    $theme = Get-DTThemeData $Name
    $env:DEV_TERMINAL_THEME = $Name.ToLowerInvariant()
    $env:FZF_DEFAULT_OPTS = Get-DTFzfOptions $theme
    $env:BAT_THEME = $theme.bat

    # Get-Command, not Get-Module: when this runs inside the DevTerminal module,
    # Get-Module only sees that module's own imports, not the global PSReadLine.
    if (Get-Command Set-PSReadLineOption -ErrorAction SilentlyContinue) {
        $colors = @{}
        foreach ($p in $theme.syntax.PSObject.Properties) { $colors[$p.Name] = $p.Value }
        try { Set-PSReadLineOption -Colors $colors } catch { Write-Verbose "PSReadLine colours not applied: $_" }
    }
}
