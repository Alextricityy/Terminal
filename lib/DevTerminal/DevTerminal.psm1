#Requires -Version 7.4
<#
    Shared code for Install-DevTerminal.ps1, Set-TerminalTheme.ps1 and the
    profile's `theme` command.

    Needs pwsh 7.4+: ConvertFrom-Json there accepts the // comments Windows
    Terminal writes into settings.json, and -AsHashtable keeps key order, so
    a merged settings.json stays readable.
#>

Set-StrictMode -Version 3.0

. (Join-Path $PSScriptRoot '..\Session.ps1')

#region Output ---------------------------------------------------------------

$script:Failures = [System.Collections.Generic.List[string]]::new()

function Write-DTStep { param([string]$Message) Write-Host "`n=== $Message" -ForegroundColor Cyan }
function Write-DTOk   { param([string]$Message) Write-Host "  [ok]   $Message" -ForegroundColor Green }
function Write-DTSkip { param([string]$Message) Write-Host "  [skip] $Message" -ForegroundColor DarkGray }
function Write-DTInfo { param([string]$Message) Write-Host "  $Message" -ForegroundColor DarkGray }
function Write-DTWarn { param([string]$Message) Write-Host "  [warn] $Message" -ForegroundColor Yellow }
function Write-DTWould { param([string]$Message) Write-Host "  would $Message" -ForegroundColor DarkYellow }   # dry runs
function Write-DTFail {
    param([string]$Message)
    Write-Host "  [fail] $Message" -ForegroundColor Red
    $script:Failures.Add($Message)
}
function Get-DTFailures { , $script:Failures.ToArray() }

#endregion

#region JSON -----------------------------------------------------------------

function Read-DTJson {
    param([Parameter(Mandatory)][string]$Path)
    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable -Depth 100
}

function ConvertTo-DTJsonText {
    param([Parameter(Mandatory)]$Data)
    # ConvertTo-Json uses CRLF on Windows; always write LF so output is stable.
    (($Data | ConvertTo-Json -Depth 100) -replace "`r`n", "`n") + "`n"
}

function Write-DTText {
    <# Writes text as UTF-8 without a BOM, with LF line endings. #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Text)
    [IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), [Text.UTF8Encoding]::new($false))
}

function Write-DTJson {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Data)
    Write-DTText -Path $Path -Text (ConvertTo-DTJsonText $Data)
}

function Copy-DTValue {
    <# Deep copy of parsed JSON (dictionaries, arrays, scalars). #>
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($k in $Value.PSBase.Keys) { $copy[$k] = Copy-DTValue $Value[$k] }
        return $copy
    }
    if ($Value -is [System.Collections.IList]) {
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) { $list.Add((Copy-DTValue $item)) }
        return , $list
    }
    return $Value
}

function Merge-DTDictionary {
    <# Copies Source into Target, recursing into nested objects. Arrays are replaced, not merged. #>
    param([System.Collections.IDictionary]$Target, [System.Collections.IDictionary]$Source)
    foreach ($k in $Source.PSBase.Keys) {
        if ($Source[$k] -is [System.Collections.IDictionary] -and $Target[$k] -is [System.Collections.IDictionary]) {
            Merge-DTDictionary -Target $Target[$k] -Source $Source[$k]
        }
        else { $Target[$k] = Copy-DTValue $Source[$k] }
    }
}

#endregion

#region Themes ---------------------------------------------------------------

# A profile's role decides its colour scheme (and tab colour): main is the
# everyday pwsh with the art, admin elevated, night the secondary shells (VS
# devshell, WSL, Node), remote an SSH session, agent a Claude Code session.
# Every theme's "terminal" has a full main scheme and an override per role.
$script:Roles = @('main', 'admin', 'night', 'remote', 'agent')

function Get-DTRoles { $script:Roles }

function Resolve-DTTheme {
    <#
        Loads themes\<name>.json and expands it into one complete Windows
        Terminal scheme per role (see $script:Roles). The roles other than main
        only list what differs from main. Also gives the theme's Terminal
        window theme (its "chrome": tab row, tabs, window frame), its tab
        colour per role, and the paths of its pixel shaders, which
        tools/Build-Themes.ps1 generates from its "shadow".
    #>
    param([Parameter(Mandatory)][string]$Name)
    $id   = Resolve-DTThemeId $Name
    $data = Read-DTJson (Get-DTThemePath $id)

    $names   = [ordered]@{}
    $schemes = [ordered]@{}
    foreach ($role in $script:Roles) {
        $names[$role] = if ($role -eq 'main') { $data.name } else { "$($data.name) $((Get-Culture).TextInfo.ToTitleCase($role))" }
        $scheme = [ordered]@{ name = $names[$role] }
        Merge-DTDictionary -Target $scheme -Source $data.terminal.main
        if ($role -ne 'main') { Merge-DTDictionary -Target $scheme -Source $data.terminal[$role] }
        $schemes[$role] = $scheme
    }

    $chrome = [ordered]@{ name = $data.name }
    Merge-DTDictionary -Target $chrome -Source $data.chrome

    [pscustomobject]@{
        Name        = $data.name
        SchemeNames = $names
        Schemes     = $schemes
        Chrome      = $chrome
        Tabs        = $data.tabs
        Shaders     = [ordered]@{
            shadow = Join-Path (Get-DTRoot) "terminal\$id-shadow.hlsl"
            glow   = Join-Path (Get-DTRoot) "terminal\$id-glow.hlsl"
            dim    = Join-Path (Get-DTRoot) "terminal\$id-dim.hlsl"
        }
        Data        = $data
    }
}

function Resolve-DTThemeSet {
    <# Every theme in themes\, resolved: an ordered map of theme id -> Resolve-DTTheme result. #>
    $set = [ordered]@{}
    foreach ($id in Get-DTThemeName) { $set[$id] = Resolve-DTTheme $id }
    $set
}

#endregion

#region State ----------------------------------------------------------------

function Save-DTState {
    param([Parameter(Mandatory)]$State)
    $path = Get-DTStatePath
    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Write-DTJson -Path $path -Data $State
}

function Set-DTStateChoice {
    <#
        Applies the user's choices (theme name, glow On/Off, background mode,
        opacity) to a state object. Only the parameters passed change anything.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$State,
        [string]$Name,
        [string]$Glow,
        [string]$Background,
        [Nullable[double]]$Opacity,
        [string]$Dim
    )
    if ($Name)       { $State.theme = Resolve-DTThemeId $Name }
    if ($Glow)       { $State.glow = $Glow -eq 'On' }
    if ($Background) { $State.background = $Background.ToLowerInvariant() }
    if ($PSBoundParameters.ContainsKey('Opacity')) { $State.opacity = $Opacity }
    if ($Dim)        { $State.dim = $Dim -eq 'On' }
}

function Format-DTState {
    <# One line describing the state: "Outrun, glow off, background animated, dim on". #>
    param([Parameter(Mandatory)]$State, [string]$ThemeName = $State.theme)
    $onOff = { param($v) if ($v) { 'on' } else { 'off' } }
    '{0}, glow {1}, background {2}, dim {3}' -f $ThemeName, (& $onOff $State.glow), $State.background, (& $onOff $State.dim)
}

#endregion

#region Windows Terminal settings merge -------------------------------------

# Top-level keys in terminal/settings.json that are not copied as globals.
$script:ReservedKeys = @('$help', '$schema', '$comment', 'profiles', 'schemes', 'actions', 'keybindings')

# Profile fields the background placeholder controls.
$script:BackgroundKeys = @('backgroundImage', 'backgroundImageOpacity', 'backgroundImageStretchMode', 'backgroundImageAlignment')

$script:ShaderKey = 'experimental.pixelShaderPath'

# An unfocused pane shows its background art at this share of the focused opacity.
$script:DimArtShare = 0.5

# WSL profiles are generated by Terminal (or WSL itself), with per-distro GUIDs.
$script:WslSources = @('Windows.Terminal.Wsl', 'Microsoft.WSL')

# Every placeholder terminal/settings.json may use, by the field it may appear
# in. The merge resolves each one where that field is handled.
$script:Placeholders = @{
    colorScheme       = @('@main', '@admin', '@night', '@remote', '@agent')  # the active theme's schemes (the profile's role)
    tabColor          = @('@tab')                       # the active theme's tab colour for the profile's role
    backgroundImage   = @('@background')                # the active theme's art, per the background setting
    startingDirectory = @('@devdir')                    # ~/source if it exists
    commandline       = @('@vsdevshell', '@claude')     # the newest Visual Studio's DevShell; Claude Code
    profile           = @('@vs', '@wsl', '@agent')      # in action commands: those profiles' names
    theme             = @('@chrome')                    # the active theme's window theme (tab row, tabs, frame)
    entries           = @('@ssh', '@layouts')           # in newTabMenu folders: a profile per SSH host, an entry per layout
}

function Assert-DTPlaceholder {
    <# Throws if the base settings use a placeholder that isn't in $script:Placeholders, or in the wrong field. #>
    param($Value, [string]$Key)
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($k in $Value.PSBase.Keys) { Assert-DTPlaceholder $Value[$k] $k }
    }
    elseif ($Value -is [System.Collections.IList]) {
        foreach ($item in $Value) { Assert-DTPlaceholder $item $Key }
    }
    elseif ($Value -is [string] -and $Value.StartsWith('@') -and $Value -notin $script:Placeholders[$Key]) {
        throw "terminal/settings.json: unknown placeholder '$Value' in '$Key'."
    }
}

function ConvertTo-DTKeyChord {
    <#
        Normalises a key chord so "Ctrl+Shift+=" and "shift+ctrl+plus" compare
        equal: lower case, modifiers in a fixed order, punctuation spelled the
        way Terminal spells it when it rewrites settings.json.
    #>
    param([string]$Keys)
    if (-not $Keys) { return $null }
    $parts = $Keys.ToLowerInvariant() -split '\+(?!$)'
    $mods  = @('ctrl', 'alt', 'shift', 'win') | Where-Object { $parts -contains $_ }
    $key   = $parts | Where-Object { $_ -notin @('ctrl', 'alt', 'shift', 'win') } | Select-Object -Last 1
    $names = @{ '=' = 'plus'; '-' = 'minus'; ',' = 'comma'; '.' = 'period' }
    if ($names.ContainsKey($key)) { $key = $names[$key] }
    (@($mods) + $key) -join '+'
}

function ConvertTo-DTCanonicalJson {
    <# Compact JSON with object keys sorted, so equal values compare equal whatever order Terminal saved them in. #>
    param($Value)
    $sort = {
        param($v)
        if ($v -is [System.Collections.IDictionary]) {
            $o = [ordered]@{}
            foreach ($k in ($v.PSBase.Keys | Sort-Object)) { $o[$k] = & $sort $v[$k] }
            return $o
        }
        return $v
    }
    ConvertTo-Json (& $sort $Value) -Depth 10 -Compress
}

function Get-DTVsInstall {
    <# The newest Visual Studio with the DevShell module, via vswhere. $null when none. #>
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { return $null }
    $found = & $vswhere -latest -products * -format json 2>$null | ConvertFrom-Json
    $vs = @($found) | Select-Object -First 1
    if (-not $vs) { return $null }
    $dll = Join-Path $vs.installationPath 'Common7\Tools\Microsoft.VisualStudio.DevShell.dll'
    if (-not (Test-Path $dll)) { return $null }
    [pscustomobject]@{ InstanceId = $vs.instanceId; DevShellDll = $dll }
}

function New-DTMergeContext {
    <#
        Everything the merge needs to know about this machine and the repo
        (including the themes), gathered in one place so Merge-TerminalSettings
        itself stays a pure function (and can be tested with a fake context).
    #>
    param([string]$FontFace)
    $root   = Get-DTRoot
    $devDir = Join-Path $HOME 'source'
    @{
        Root       = $root
        Themes     = Resolve-DTThemeSet
        DevDir     = if (Test-Path $devDir) { '%USERPROFILE%\source' } else { '%USERPROFILE%' }
        VsInstall  = Get-DTVsInstall
        FontFace   = $FontFace
        Claude     = [bool](Get-Command claude -CommandType Application -ErrorAction SilentlyContinue)
        SshHosts   = @(Get-SshHost)
        Layouts    = Get-DTLayout
    }
}

function Resolve-DTVsCommandline {
    param($VsInstall)
    $dll = $VsInstall.DevShellDll.Replace("'", "''")
    "pwsh.exe -NoLogo -NoExit -Command `"& { Import-Module '$dll'; Enter-VsDevShell $($VsInstall.InstanceId) -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64' }`""
}

function Set-DTThemeFields {
    <#
        Writes the theme-dependent fields (scheme, tab colour, background,
        shaders) onto one profile.

        Shader: the theme's glow shader when glow is on. Otherwise its shadow shader when the
        profile shows a background image, because the art is bright and only
        the shader's text shadow keeps text readable over it. Otherwise none.

        Tab colour: the theme's colour for the role, on profiles that take one
        (-HasTab). Others keep whatever tab colour they have.

        Unfocused: with dim on, the theme's dim shader and fainter art while the
        pane doesn't have focus. Other unfocusedAppearance keys are left alone.
    #>
    param(
        [System.Collections.IDictionary]$Entry,
        [string]$Role,
        [bool]$HasBackground,
        [bool]$HasTab,
        $Theme,
        $State,
        [hashtable]$Context
    )
    $Entry['colorScheme'] = $Theme.SchemeNames[$Role]
    if ($HasTab -and $Theme.Tabs -and $Theme.Tabs[$Role]) { $Entry['tabColor'] = $Theme.Tabs[$Role] }

    $bg = $Theme.Data.background
    $file = $null
    if ($HasBackground) {
        $file = switch ($State.background) { 'static' { $bg.static } 'none' { $null } default { $bg.animated } }
    }
    $opacity = if ($null -ne $State.opacity) { [double]$State.opacity } else { [double]$bg.opacity }

    if ($State.glow) { $Entry[$script:ShaderKey] = $Theme.Shaders.glow }
    elseif ($file)   { $Entry[$script:ShaderKey] = $Theme.Shaders.shadow }
    else             { $Entry.Remove($script:ShaderKey) }

    $unfocused = if ($Entry['unfocusedAppearance'] -is [System.Collections.IDictionary]) { $Entry['unfocusedAppearance'] } else { [ordered]@{} }
    $unfocused.Remove($script:ShaderKey)
    $unfocused.Remove('backgroundImageOpacity')
    $dim = if ($State.PSObject.Properties['dim']) { [bool]$State.dim } else { $true }   # on unless turned off
    if ($dim) {
        $unfocused[$script:ShaderKey] = $Theme.Shaders.dim
        if ($file) { $unfocused['backgroundImageOpacity'] = [Math]::Round($opacity * $script:DimArtShare, 3) }
    }
    if ($unfocused.Count) { $Entry['unfocusedAppearance'] = $unfocused } else { $Entry.Remove('unfocusedAppearance') }

    if (-not $HasBackground) { return }
    if ($file) {
        $Entry['backgroundImage'] = Join-Path $Context.Root "themes\$($file -replace '/', '\')"
        $Entry['backgroundImageOpacity'] = $opacity
        if (-not $Entry.Contains('backgroundImageStretchMode')) { $Entry['backgroundImageStretchMode'] = 'uniformToFill' }
        if (-not $Entry.Contains('backgroundImageAlignment'))   { $Entry['backgroundImageAlignment'] = 'center' }
    }
    else {
        foreach ($k in $script:BackgroundKeys) { $Entry.Remove($k) }
    }
}

function Resolve-DTNewTabMenu {
    <#
        Expands the base file's newTabMenu: "@ssh" becomes a profile entry per
        generated SSH profile, "@layouts" an action entry per layout action,
        and entries for profiles that ended up hidden (the VS or Claude Code
        profile on a machine without them) are dropped.
    #>
    param($Entries, $SshGuids, $LayoutIds, $Profiles)
    $out = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $Entries) {
        if ($e -eq '@ssh')     { foreach ($g in $SshGuids)  { $out.Add([ordered]@{ type = 'profile'; profile = $g }) }; continue }
        if ($e -eq '@layouts') { foreach ($i in $LayoutIds) { $out.Add([ordered]@{ type = 'action'; id = $i }) }; continue }
        $e = Copy-DTValue $e
        if ($e['type'] -eq 'folder') {
            $e['entries'] = Resolve-DTNewTabMenu $e['entries'] $SshGuids $LayoutIds $Profiles
        }
        elseif ($e['type'] -eq 'profile') {
            $p = $Profiles | Where-Object { $_ -is [System.Collections.IDictionary] -and ($_['guid'] -eq $e['profile'] -or $_['name'] -eq $e['profile']) } |
                Select-Object -First 1
            if ($p -and $p['hidden']) { continue }
        }
        $out.Add($e)
    }
    , $out
}

function Merge-TerminalSettings {
    <#
    .SYNOPSIS
        Merges terminal/settings.json and the active theme into a user's
        Windows Terminal settings, and returns the result.

    .DESCRIPTION
        Nothing outside what this kit manages is removed: the user's own
        profiles, schemes, actions and unrelated globals pass through.

          globals     copied from the base file; "theme" becomes the active
                      theme's window theme, newTabMenu is expanded
          defaults    deep-merged (so e.g. font.size can be overridden by the base,
                      but keys the base doesn't mention survive)
          profiles    the base's profiles are upserted by GUID; placeholders resolved
          SSH         a profile per host in ~/.ssh/config (Context.SshHosts), with
                      a GUID derived from the host name; ones whose host has gone
                      are removed
          WSL         generated WSL profiles get the night scheme, unless the user
                      has given them a scheme of their own
          schemes     every theme's schemes are replaced/added by name
          themes      every theme's window theme is replaced/added by name
          actions     upserted by id, plus one per layout (Context.Layouts); any
                      user keybinding on the same keys is dropped

        -ThemeOnly touches only the theme-dependent parts (schemes, window
        themes, the selected window theme if it is one of the kit's, and
        colorScheme / tab colour / background / shaders on the kit's profiles).
        Theme switching uses it so a switch never undoes settings changed in
        Terminal's UI.

        Pure: reads only its parameters (the themes come in
        $Context.Themes), so it can be unit-tested.
    #>
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Base,
        [Parameter(Mandatory)]$State,
        [Parameter(Mandatory)][hashtable]$Context,
        [switch]$ThemeOnly
    )

    Assert-DTPlaceholder $Base

    $out    = Copy-DTValue $Settings
    $themes = @($Context.Themes.Values)
    $theme  = $Context.Themes["$($State.theme)".ToLowerInvariant()]
    if (-not $theme) { throw "Unknown theme '$($State.theme)'. Available: $(@($Context.Themes.Keys) -join ', ')" }
    $ours   = @($themes | ForEach-Object { $_.SchemeNames.Values })
    $chromeNames = @($themes | ForEach-Object { $_.Chrome.name })
    $sshHosts = @($Context['SshHosts'] | Where-Object { $_ })

    # --- globals
    if (-not $ThemeOnly) {
        foreach ($k in $Base.PSBase.Keys) {
            if ($k -notin $script:ReservedKeys) { $out[$k] = Copy-DTValue $Base[$k] }
        }
    }
    # The window theme: always on a full merge (the base asks for it), and on a
    # theme switch only if the user hasn't picked a window theme of their own.
    if ($Base['theme'] -eq '@chrome' -and (-not $ThemeOnly -or -not $out['theme'] -or $out['theme'] -in $chromeNames)) {
        $out['theme'] = $theme.Chrome.name
    }

    # --- profiles container (very old files use a bare array)
    if ($out['profiles'] -is [System.Collections.IList]) {
        $out['profiles'] = [ordered]@{ defaults = [ordered]@{}; list = $out['profiles'] }
    }
    if ($out['profiles'] -isnot [System.Collections.IDictionary]) { $out['profiles'] = [ordered]@{} }
    $profiles = $out['profiles']
    if ($profiles['defaults'] -isnot [System.Collections.IDictionary]) { $profiles['defaults'] = [ordered]@{} }
    if ($profiles['list'] -isnot [System.Collections.IList]) { $profiles['list'] = [System.Collections.Generic.List[object]]::new() }
    $list = $profiles['list']

    # --- defaults
    $baseDefaults = $Base.profiles.defaults
    if (-not $ThemeOnly) {
        $d = Copy-DTValue $baseDefaults
        $d.Remove('colorScheme')
        Merge-DTDictionary -Target $profiles['defaults'] -Source $d
        if ($Context.FontFace) {
            if ($profiles['defaults']['font'] -isnot [System.Collections.IDictionary]) { $profiles['defaults']['font'] = [ordered]@{} }
            $profiles['defaults']['font']['face'] = $Context.FontFace
        }
    }
    if ("$($baseDefaults['colorScheme'])".StartsWith('@')) {
        $profiles['defaults']['colorScheme'] = $theme.SchemeNames[$baseDefaults['colorScheme'].Substring(1)]
    }

    # --- the kit's own profiles
    $vsName = $null
    $agentName = $null
    foreach ($b in $Base.profiles.list) {
        $existing = $list | Where-Object { $_ -is [System.Collections.IDictionary] -and "$($_['guid'])" -eq $b.guid } | Select-Object -First 1
        if ($ThemeOnly -and -not $existing) { continue }
        if (-not $existing) {
            $existing = [ordered]@{}
            $list.Add($existing)
        }

        $role = if ("$($b['colorScheme'])".StartsWith('@')) { $b['colorScheme'].Substring(1) } else { $null }
        $hasBackground = $b['backgroundImage'] -eq '@background'
        $hasTab = $b['tabColor'] -eq '@tab'

        if (-not $ThemeOnly) {
            $p = Copy-DTValue $b
            foreach ($k in @($p.PSBase.Keys)) { if ("$($p[$k])".StartsWith('@')) { $p.Remove($k) } }
            Merge-DTDictionary -Target $existing -Source $p

            if ($b['startingDirectory'] -eq '@devdir') { $existing['startingDirectory'] = $Context.DevDir }
            if ($b['commandline'] -eq '@vsdevshell') {
                $vsName = $existing['name']
                if ($Context.VsInstall) {
                    $existing['commandline'] = Resolve-DTVsCommandline $Context.VsInstall
                    $existing['hidden'] = $false
                }
                else {
                    $existing['commandline'] = 'pwsh.exe -NoLogo'
                    $existing['hidden'] = $true
                }
            }
            if ($b['commandline'] -eq '@claude') {
                $agentName = $existing['name']
                # -NoExit: when Claude Code exits, the pane stays as a shell in the agent's colours.
                $existing['commandline'] = if ($Context['Claude']) { 'pwsh.exe -NoLogo -NoExit -Command claude' } else { 'pwsh.exe -NoLogo' }
                $existing['hidden'] = -not $Context['Claude']
            }
        }

        if ($role) {
            Set-DTThemeFields -Entry $existing -Role $role -HasBackground $hasBackground -HasTab $hasTab -Theme $theme -State $State -Context $Context
        }
    }

    # --- a profile per SSH host, and the removal of ones whose host has gone
    $sshGuids = @($sshHosts | ForEach-Object { New-DTSshProfileGuid $_ })
    foreach ($p in @($list)) {
        if ($p -isnot [System.Collections.IDictionary]) { continue }
        $h = Get-DTSshProfileHost $p
        if (-not $h) { continue }
        if (-not $ThemeOnly -and $h -notin $sshHosts) { [void]$list.Remove($p); continue }
        Set-DTThemeFields -Entry $p -Role 'remote' -HasBackground $false -HasTab $true -Theme $theme -State $State -Context $Context
    }
    if (-not $ThemeOnly) {
        foreach ($h in $sshHosts) {
            $guid = New-DTSshProfileGuid $h
            $existing = $list | Where-Object { $_ -is [System.Collections.IDictionary] -and "$($_['guid'])" -eq $guid } | Select-Object -First 1
            if (-not $existing) { $existing = [ordered]@{}; $list.Add($existing) }
            Merge-DTDictionary -Target $existing -Source ([ordered]@{
                guid              = $guid
                name              = $h
                commandline       = "ssh.exe $h"
                tabTitle          = $h
                startingDirectory = '%USERPROFILE%'
                icon              = "$([char]::ConvertFromUtf32(0x1F310))"   # globe
                hidden            = $false
            })
            Set-DTThemeFields -Entry $existing -Role 'remote' -HasBackground $false -HasTab $true -Theme $theme -State $State -Context $Context
        }
    }

    # --- generated WSL profiles: night scheme unless the user picked their own
    $wslName = $null
    foreach ($p in $list) {
        if ($p -isnot [System.Collections.IDictionary]) { continue }
        if ("$($p['source'])" -notin $script:WslSources) { continue }
        if (-not $wslName -and -not $p['hidden']) { $wslName = $p['name'] }
        $current = $p['colorScheme']
        if (-not $current -or $current -in $ours) {
            Set-DTThemeFields -Entry $p -Role 'night' -HasBackground $false -HasTab $false -Theme $theme -State $State -Context $Context
        }
    }

    # --- schemes
    $schemes = [System.Collections.Generic.List[object]]::new()
    foreach ($s in @($out['schemes'])) {
        if ($s -is [System.Collections.IDictionary] -and $s['name'] -notin $ours) { $schemes.Add($s) }
    }
    foreach ($t in $themes) { foreach ($s in $t.Schemes.Values) { $schemes.Add((Copy-DTValue $s)) } }
    $out['schemes'] = $schemes

    # --- window themes (Terminal's "themes": tab row, tabs, window frame)
    $windowThemes = [System.Collections.Generic.List[object]]::new()
    foreach ($w in @($out['themes'])) {
        if ($w -is [System.Collections.IDictionary] -and $w['name'] -notin $chromeNames) { $windowThemes.Add($w) }
    }
    foreach ($t in $themes) { $windowThemes.Add((Copy-DTValue $t.Chrome)) }
    $out['themes'] = $windowThemes

    if ($ThemeOnly) { return $out }

    # --- actions and keybindings
    $placeholders = @{
        '@vs'    = $(if ($Context.VsInstall) { $vsName })
        '@wsl'   = $wslName
        '@agent' = $(if ($Context['Claude']) { $agentName })
    }
    $actions = [System.Collections.Generic.List[object]]::new()
    $dropped = @()
    foreach ($a in $Base.actions) {
        $a = Copy-DTValue $a
        $cmd = $a['command']
        if ($cmd -is [System.Collections.IDictionary] -and "$($cmd['profile'])".StartsWith('@')) {
            $resolved = $placeholders[$cmd['profile']]
            if (-not $resolved) { $dropped += $a['id']; continue }
            $cmd['profile'] = $resolved
        }
        $actions.Add($a)
    }
    # One action per layout that needs no arguments (`layout ssh <host>` does).
    $layoutIds = @()
    $layouts = if ($Context['Layouts']) { $Context['Layouts'] } else { @{} }
    foreach ($name in $layouts.PSBase.Keys) {
        $layout = $layouts[$name]
        if ($layout['parameters']) { continue }
        $id = "User.DevTerminal.Layout.$name"
        $layoutIds += $id
        $actions.Add([ordered]@{ id = $id; name = "Layout: $name"; command = ConvertTo-DTLayoutAction $layout })
    }
    $bindings = @($Base.keybindings | Where-Object { $_['id'] -notin $dropped } | ForEach-Object { Copy-DTValue $_ })
    $ourIds   = @($actions | ForEach-Object { $_['id'] })
    $ourKeys  = @($bindings | ForEach-Object { ConvertTo-DTKeyChord $_['keys'] })

    # Same command as one of ours (e.g. left over from an older install, which
    # Terminal migrated to a generated "User.<action>.<hash>" id): drop it, and
    # point any keybinding that used it at our action instead.
    $ourByCommand = @{}
    foreach ($a in $actions) { $ourByCommand[(ConvertTo-DTCanonicalJson $a['command'])] = $a['id'] }
    $redirect = @{}

    $keptActions = [System.Collections.Generic.List[object]]::new()
    foreach ($a in @($out['actions'])) {
        if ($a -isnot [System.Collections.IDictionary]) { continue }
        if ($a['id'] -and $a['id'] -in $ourIds) { continue }
        # A layout this kit no longer has.
        if ("$($a['id'])".StartsWith('User.DevTerminal.Layout.')) { continue }
        # Legacy entries carry their own keys; one that collides with ours goes.
        if ($a['keys'] -and (@($a['keys']) | Where-Object { (ConvertTo-DTKeyChord $_) -in $ourKeys })) { continue }
        $same = if ($a.Contains('command')) { $ourByCommand[(ConvertTo-DTCanonicalJson $a['command'])] }
        if ($same -and $a['id'] -and -not $a['keys']) { $redirect[$a['id']] = $same; continue }
        $keptActions.Add($a)
    }
    foreach ($a in $actions) { $keptActions.Add($a) }
    $out['actions'] = $keptActions

    $keptBindings = [System.Collections.Generic.List[object]]::new()
    foreach ($k in @($out['keybindings'])) {
        if ($k -isnot [System.Collections.IDictionary]) { continue }
        # Only a collision on the key removes a binding. One that uses our
        # action id on a different key is the user's extra shortcut for it.
        if ((ConvertTo-DTKeyChord $k['keys']) -in $ourKeys) { continue }
        if ($k['id'] -and $redirect.ContainsKey($k['id'])) { $k['id'] = $redirect[$k['id']] }
        $keptBindings.Add($k)
    }
    foreach ($k in $bindings) { $keptBindings.Add($k) }
    $out['keybindings'] = $keptBindings

    # --- the new-tab menu, now that the profiles and actions are known
    if ($Base['newTabMenu']) {
        $out['newTabMenu'] = Resolve-DTNewTabMenu $Base['newTabMenu'] $sshGuids $layoutIds $list
    }

    return $out
}

function Update-TerminalSettings {
    <#
        Reads Windows Terminal's settings.json, merges, and writes it back if
        anything changed. Full merges back up to settings.json.bak-<timestamp>;
        theme-only merges keep a single rolling settings.json.bak-dev-terminal.
        Terminal reloads settings.json as soon as it changes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$State,
        [switch]$ThemeOnly,
        [switch]$DryRun,
        [string]$FontFace,
        [string]$Path = (Get-TerminalSettingsPath)
    )

    if (-not $Path) {
        Write-DTFail 'Windows Terminal settings.json not found. Launch Windows Terminal once, then re-run.'
        return
    }

    $settings = if (Test-Path $Path) { Read-DTJson $Path } else { [ordered]@{} }
    if ($null -eq $settings) { $settings = [ordered]@{} }
    $base   = Read-DTJson (Join-Path (Get-DTRoot) 'terminal\settings.json')
    # Use the Nerd Font family name that's actually installed (see Get-DTNerdFontFace).
    if (-not $FontFace -and -not $ThemeOnly) { $FontFace = Get-DTNerdFontFace }
    $merged = Merge-TerminalSettings -Settings $settings -Base $base -State $State `
                -Context (New-DTMergeContext -FontFace $FontFace) -ThemeOnly:$ThemeOnly

    # The merge deep-copies its input, so $settings is still what's on disk.
    $before = if (Test-Path $Path) { ConvertTo-DTJsonText $settings } else { '' }
    $after  = ConvertTo-DTJsonText $merged
    if ($before -eq $after) { Write-DTSkip 'settings.json already up to date'; return }
    if ($DryRun) { Write-DTWould "update $Path"; return }

    if (Test-Path $Path) {
        $bak = if ($ThemeOnly) { "$Path.bak-dev-terminal" } else { "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')" }
        Copy-Item -LiteralPath $Path -Destination $bak -Force
        if (-not $ThemeOnly) { Write-DTInfo "backed up -> $(Split-Path -Leaf $bak)" }
    }
    Write-DTJson -Path $Path -Data $merged
    Write-DTOk "settings.json updated ($Path)"
}

#endregion

#region Install helpers ------------------------------------------------------

function Install-WingetPackage {
    param(
        [Parameter(Mandatory)][string]$Id,
        [string]$Label = $Id,
        [string]$ProbeCommand,
        [switch]$DryRun
    )
    if ($ProbeCommand -and (Get-Command $ProbeCommand -ErrorAction SilentlyContinue)) {
        Write-DTSkip "$Label already present"
        return
    }
    $installed = winget list --id $Id --exact --accept-source-agreements 2>$null | Out-String
    if ($installed -match [regex]::Escape($Id)) { Write-DTSkip "$Label already installed"; return }
    if ($DryRun) { Write-DTWould "install $Label ($Id)"; return }

    Write-DTInfo "installing $Label ..."
    $out = winget install --id $Id --exact --source winget --accept-package-agreements `
            --accept-source-agreements --disable-interactivity 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0) { Write-DTOk $Label }
    elseif ($out -match 'already installed|No newer package') { Write-DTSkip "$Label already installed" }
    else { Write-DTFail "$Label (winget exit $LASTEXITCODE)"; Write-Verbose $out }
}

function Install-DTModule {
    <#
        Installs a module for the current user. Prefers PSResourceGet (in
        pwsh 7.4+); falls back to Install-Module, passing only the parameters
        the installed PowerShellGet actually has.
    #>
    param([Parameter(Mandatory)][string]$Name, [switch]$DryRun)

    if (Get-Module -ListAvailable -Name $Name) { Write-DTSkip "$Name already installed"; return }
    if ($DryRun) { Write-DTWould "install module $Name"; return }

    if (Get-Command Install-PSResource -ErrorAction SilentlyContinue) {
        try {
            $p = @{ Name = $Name; Scope = 'CurrentUser'; TrustRepository = $true; ErrorAction = 'Stop' }
            Install-PSResource @p
            Write-DTOk "module $Name"
            return
        }
        catch { Write-DTWarn "Install-PSResource failed for $Name, trying Install-Module" }
    }
    try {
        $supported = (Get-Command Install-Module).Parameters.Keys
        $p = @{ Name = $Name; Scope = 'CurrentUser'; Force = $true; ErrorAction = 'Stop' }
        if ($supported -contains 'AcceptLicense') { $p.AcceptLicense = $true }
        if ($supported -contains 'AllowClobber')  { $p.AllowClobber = $true }
        Install-Module @p
        Write-DTOk "module $Name"
    }
    catch { Write-DTFail "module $Name -- $($_.Exception.Message)" }
}

function Install-DTNode {
    <#
        The latest LTS Node through fnm, unless fnm already has a version.
        fnm makes the first version it installs the default, which the
        profile's `fnm env` puts on PATH in every shell.
    #>
    param([switch]$DryRun)
    if (-not (Get-Command fnm -ErrorAction SilentlyContinue)) { Write-DTSkip 'fnm not installed; no Node'; return }
    $versions = @(fnm list 2>$null | Where-Object { $_ -match 'v\d+\.\d+' })
    if ($versions.Count) { Write-DTSkip "Node already installed with fnm ($($versions.Count) version(s))"; return }
    if ($DryRun) { Write-DTWould 'install the latest LTS Node with fnm'; return }
    Write-DTInfo 'installing the latest LTS Node with fnm ...'
    $out = fnm install --lts 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0) { Write-DTOk 'Node (latest LTS, fnm default)' }
    else { Write-DTFail "fnm install --lts (exit $LASTEXITCODE)"; Write-Verbose $out }
}


function Get-DTNerdFontFace {
    <#
        The installed CaskaydiaCove family name, or $null. Nerd Fonts 3.x
        registers it as "CaskaydiaCove NF" (Windows limits family-name
        length); older releases as "CaskaydiaCove Nerd Font". settings.json
        must use whichever is installed, or Terminal falls back with a warning.
    #>
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $families = [System.Drawing.Text.InstalledFontCollection]::new().Families.Name
    }
    catch { return $null }
    foreach ($name in 'CaskaydiaCove NF', 'CaskaydiaCove Nerd Font') {
        if ($families -contains $name) { return $name }
    }
    $null
}

function Install-DTUserFont {
    <#
        Installs one font file for the current user only, without elevation:
        copies it to %LOCALAPPDATA%\Microsoft\Windows\Fonts and registers it
        under HKCU, as the font viewer's "Install for me only" does.
    #>
    param([Parameter(Mandatory)][string]$Path)
    $dir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $reg = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    if (-not (Test-Path $reg)) { New-Item -Path $reg -Force | Out-Null }

    Add-Type -AssemblyName System.Drawing
    $pfc = [System.Drawing.Text.PrivateFontCollection]::new()
    try { $pfc.AddFontFile($Path); $family = $pfc.Families[0].Name } finally { $pfc.Dispose() }

    $file  = Split-Path -Leaf $Path
    $dest  = Join-Path $dir $file
    $kind  = if ([IO.Path]::GetExtension($Path) -eq '.otf') { '(OpenType)' } else { '(TrueType)' }
    $style = if ($file -match 'BoldItalic') { ' Bold Italic' } elseif ($file -match 'Italic') { ' Italic' } elseif ($file -match 'Bold') { ' Bold' } else { '' }
    Copy-Item $Path $dest -Force
    New-ItemProperty -Path $reg -Name "$family$style $kind" -Value $dest -PropertyType String -Force | Out-Null
    $family
}

function Install-NerdFont {
    <#
        Makes sure CaskaydiaCove Nerd Font is installed. Tries oh-my-posh's
        font installer, then downloads the Nerd Fonts release and installs it
        per-user. Returns $true when the font is available afterwards.
    #>
    param([switch]$DryRun)

    if ($face = Get-DTNerdFontFace) { Write-DTSkip "$face already installed"; return $true }
    if ($DryRun) { Write-DTWould 'install CaskaydiaCove Nerd Font'; return $true }

    if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
        Write-DTInfo 'trying: oh-my-posh font install CascadiaCode --user'
        & oh-my-posh font install CascadiaCode --user 2>&1 | Out-Null
        if (Get-DTNerdFontFace) { Write-DTOk 'CaskaydiaCove Nerd Font (via oh-my-posh)'; return $true }
    }

    Write-DTInfo 'trying: direct download from the Nerd Fonts release'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "nf-cascadia-$(Get-Random)"
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $zip = Join-Path $tmp 'CascadiaCode.zip'
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri 'https://github.com/ryanoasis/nerd-fonts/releases/latest/download/CascadiaCode.zip' -OutFile $zip -ErrorAction Stop
        Expand-Archive -Path $zip -DestinationPath $tmp -Force

        # The proportional CaskaydiaCove faces, not the Mono/Propo variants.
        $fonts = @(Get-ChildItem $tmp -Recurse -Include *.ttf, *.otf | Where-Object { $_.Name -match 'Caskaydia' -and $_.Name -notmatch 'Mono|Propo' })
        if (-not $fonts) { $fonts = @(Get-ChildItem $tmp -Recurse -Include *.ttf, *.otf) }
        if (-not $fonts) { throw 'the archive contained no font files' }

        $families = $fonts | ForEach-Object { Install-DTUserFont $_.FullName } | Sort-Object -Unique
        Write-DTOk "installed $($fonts.Count) font files ($($families -join ', '))"
        return [bool](Get-DTNerdFontFace)
    }
    catch {
        Write-DTFail "Nerd Font download/install failed: $($_.Exception.Message)"
        Write-DTInfo 'Install it by hand: https://www.nerdfonts.com/font-downloads -> CascadiaCode,'
        Write-DTInfo 'unzip, select the .ttf files, right-click -> Install.'
        return $false
    }
    finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Install-DTProfile {
    <#
        Points $PROFILE at profile/profile.ps1 in this repo instead of copying
        it, so edits here (and git pull) take effect in the next shell.

        An existing profile is kept: the loader line goes on top and the
        user's own lines stay below it. A profile that is an old *copy* of
        this kit's profile is replaced, since loading both would run
        everything twice.
    #>
    param([switch]$DryRun, [string]$Path = $PROFILE.CurrentUserCurrentHost)

    $target = Join-Path (Get-DTRoot) 'profile\profile.ps1'
    $loader = ". '$($target.Replace("'", "''"))'"
    $stub   = "# dev-terminal: the shared profile lives in the repo. Your own additions go below.`n$loader`n"

    Write-DTInfo "profile: $path"
    $current = if (Test-Path $path) { Get-Content $path -Raw } else { $null }

    if ($current -and $current.Contains($loader)) { Write-DTSkip 'profile already loads the repo profile'; return }
    if ($DryRun) { Write-DTWould "point $path at $target"; return }

    $dir = Split-Path -Parent $path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    if ($current) {
        $bak = "$path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item $path $bak -Force
        Write-DTInfo "backed up -> $(Split-Path -Leaf $bak)"
        $isOldCopy = $current -match 'PowerShell 7 profile\s+--\s+Node/TypeScript \+ \.NET/C# development'
        $content = if ($isOldCopy) { $stub } else { $stub + "`n" + $current }
    }
    else { $content = $stub }

    Set-Content -Path $path -Value $content -Encoding utf8 -NoNewline
    Write-DTOk 'profile now loads the repo profile'
}

function Set-DTGitDelta {
    param([switch]$DryRun)
    if (-not (Get-Command git -ErrorAction SilentlyContinue) -or -not (Get-Command delta -ErrorAction SilentlyContinue)) {
        Write-DTSkip 'git or delta not installed; leaving the git pager alone'
        return
    }
    if ($DryRun) { Write-DTWould 'set delta as the git pager'; return }
    git config --global core.pager delta
    git config --global interactive.diffFilter 'delta --color-only'
    git config --global delta.navigate true
    git config --global delta.line-numbers true
    git config --global delta.side-by-side true
    git config --global merge.conflictStyle zdiff3
    Write-DTOk 'git uses delta as its pager'
}

function Set-DTSshAgent {
    <#
        Checks that Windows' ssh-agent runs and holds keys, and points git at
        Windows' OpenSSH so git and ssh use the same agent (Git for Windows
        otherwise uses its own ssh, which doesn't talk to it). Starting the
        agent service needs an admin shell, so that is only reported, with the
        command to run. git's core.sshCommand is set only when it isn't set.
    #>
    param([switch]$DryRun)
    $ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
    if (-not (Test-Path $ssh)) { Write-DTSkip 'Windows OpenSSH client not installed; leaving ssh alone'; return }

    $svc = Get-Service ssh-agent -ErrorAction SilentlyContinue
    if (-not $svc) { Write-DTWarn 'the ssh-agent service is missing (Settings > Optional features > OpenSSH Client)' }
    elseif ($svc.Status -ne 'Running') {
        Write-DTWarn "ssh-agent is $("$($svc.Status)".ToLowerInvariant()) (startup: $($svc.StartType)). In an admin shell:"
        Write-DTInfo '  Set-Service ssh-agent -StartupType Automatic; Start-Service ssh-agent'
    }
    else {
        # Count keys only: the listing carries key comments (often e-mail addresses).
        $keys = @(& (Join-Path (Split-Path $ssh) 'ssh-add.exe') -l 2>$null)
        if ($LASTEXITCODE -eq 0) { Write-DTOk "ssh-agent running with $($keys.Count) key(s)" }
        else { Write-DTInfo 'ssh-agent is running but holds no keys: run ssh-add to add yours' }
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return }
    $want = $ssh -replace '\\', '/'
    $current = git config --global core.sshCommand
    if ($current -eq $want) { Write-DTSkip 'git already uses Windows OpenSSH'; return }
    if ($current) { Write-DTSkip "git's core.sshCommand is already '$current'; leaving it"; return }
    if ($DryRun) { Write-DTWould "set git's core.sshCommand to $want"; return }
    git config --global core.sshCommand $want
    Write-DTOk 'git uses Windows OpenSSH, so it shares ssh-agent''s keys'
}

function Set-DTClaudeCode {
    <#
        Claude Code settings (~/.claude/settings.json) for the kit:
          statusLine             prompt/claude.omp.json through oh-my-posh, in
                                 the active theme's palette
          preferredNotifChannel  terminal_bell: Windows Terminal then marks the
                                 tab and flashes the taskbar when Claude needs you
        Each is set only if the user hasn't set it (a status line the kit set
        before is updated). The file is backed up first.
    #>
    param([switch]$DryRun, [string]$Path = (Join-Path $HOME '.claude\settings.json'))

    $settings = if (Test-Path $Path) { Read-DTJson $Path } else { $null }
    if ($null -eq $settings) { $settings = [ordered]@{} }
    $before = ConvertTo-DTJsonText $settings

    $config  = (Join-Path (Get-DTRoot) 'prompt\claude.omp.json') -replace '\\', '/'
    $command = "oh-my-posh claude --config `"$config`""
    $line = $settings['statusLine']
    if (-not $line -or "$($line['command'])" -match 'claude\.omp\.json') {
        $settings['statusLine'] = [ordered]@{ type = 'command'; command = $command; padding = 0 }
    }
    else { Write-DTSkip 'Claude Code already has a status line of its own; leaving it' }

    if (-not $settings.Contains('preferredNotifChannel')) { $settings['preferredNotifChannel'] = 'terminal_bell' }
    elseif ($settings['preferredNotifChannel'] -ne 'terminal_bell') {
        Write-DTSkip "Claude Code notifications already go to '$($settings['preferredNotifChannel'])'; leaving them"
    }

    if ((ConvertTo-DTJsonText $settings) -eq $before) { Write-DTSkip 'Claude Code settings already up to date'; return }
    if ($DryRun) { Write-DTWould "update $Path (status line, terminal bell)"; return }
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path $Path) { Copy-Item -LiteralPath $Path -Destination "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')" -Force }
    Write-DTJson -Path $Path -Data $settings
    Write-DTOk 'Claude Code: themed status line, terminal bell when it needs you'
}

#endregion

#region SSH ------------------------------------------------------------------

# Namespace for the GUIDs of the SSH profiles the merge generates. A profile's
# GUID is derived from its host alias, so re-merging finds the same profile.
$script:SshNamespace = [guid]'2c9d7c0b-6f2e-4b8a-9d55-3e1a7f04c6b1'

function Get-SshHost {
    <#
    .SYNOPSIS
        The host aliases in ~/.ssh/config, and in the files it Includes.

    .DESCRIPTION
        Patterns (Host *, Host *.example.com, !negations) are left out: they
        aren't hosts you can connect to by name. Each alias appears once, in
        the order the config lists them.
    #>
    [CmdletBinding()]
    param([string]$Path = (Join-Path $HOME '.ssh\config'))
    $seen = [System.Collections.Generic.List[string]]::new()
    foreach ($h in Read-DTSshConfigHost -Path $Path -SshDir (Split-Path -Parent $Path) -Depth 0) {
        if (-not $seen.Contains($h)) { $seen.Add($h) }
    }
    $seen.ToArray()
}

function Read-DTSshConfigHost {
    # Relative includes are relative to ~/.ssh: the folder of the top-level config.
    param([string]$Path, [string]$SshDir, [int]$Depth)
    if ($Depth -gt 8 -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    foreach ($line in Get-Content -LiteralPath $Path) {
        $l = $line.Trim()
        if (-not $l -or $l.StartsWith('#')) { continue }
        if ($l -match '^(?i)include(?:\s*=\s*|\s+)(.+)$') {
            foreach ($pattern in ($Matches[1] -split '\s+')) {
                $pattern = $pattern.Trim('"') -replace '^~', $HOME
                if (-not [IO.Path]::IsPathRooted($pattern)) { $pattern = Join-Path $SshDir $pattern }
                foreach ($f in Get-ChildItem -Path $pattern -File -ErrorAction SilentlyContinue) {
                    Read-DTSshConfigHost -Path $f.FullName -SshDir $SshDir -Depth ($Depth + 1)
                }
            }
        }
        elseif ($l -match '^(?i)host(?:\s*=\s*|\s+)(.+)$') {   # not HostName
            foreach ($name in ($Matches[1] -split '\s+')) {
                $name = $name.Trim('"')
                if ($name -and $name -notmatch '[*?!]') { $name }
            }
        }
    }
}

function New-DTSshProfileGuid {
    <# The GUID of the generated Terminal profile for an SSH host: a name-based (RFC 4122 version 5) UUID. #>
    param([Parameter(Mandatory)][string]$HostName)
    $ns = $script:SshNamespace.ToByteArray()
    # .NET stores the first three fields little-endian; RFC 4122 hashes them big-endian.
    [Array]::Reverse($ns, 0, 4); [Array]::Reverse($ns, 4, 2); [Array]::Reverse($ns, 6, 2)
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { $hash = $sha.ComputeHash([byte[]]($ns + [Text.Encoding]::UTF8.GetBytes($HostName.ToLowerInvariant()))) }
    finally { $sha.Dispose() }
    $b = [byte[]]$hash[0..15]
    $b[6] = ($b[6] -band 0x0F) -bor 0x50
    $b[8] = ($b[8] -band 0x3F) -bor 0x80
    [Array]::Reverse($b, 0, 4); [Array]::Reverse($b, 4, 2); [Array]::Reverse($b, 6, 2)
    '{' + [guid]::new($b).ToString() + '}'
}

function Get-DTSshProfileHost {
    <# The host of a Terminal profile the merge generated for SSH, or $null for any other profile. #>
    param([System.Collections.IDictionary]$Entry)
    if ("$($Entry['commandline'])" -notmatch '^ssh\.exe (\S+)$') { return $null }
    $h = $Matches[1]
    if ("$($Entry['guid'])" -eq (New-DTSshProfileGuid $h)) { $h } else { $null }
}

function Format-DTWtPath {
    <# A directory for wt's -d: a path ending in \ would escape the closing quote Windows adds around it. #>
    param([Parameter(Mandatory)][string]$Path)
    if ($Path.EndsWith('\')) { "$Path." } else { $Path }
}

function Open-SshHost {
    <#
    .SYNOPSIS
        Opens an SSH session to a host from ~/.ssh/config in a new tab, in the remote colours.

    .DESCRIPTION
        With no name, pick the host with fzf (the preview shows what ssh -G
        resolves it to). The tab uses the kit's "SSH" profile (remote scheme and
        tab colour) and keeps the host as its title. -Here runs ssh in this
        pane instead; -Layout opens the "ssh" layout (shell, lazydocker, top).
        The profile aliases it as `s`.

    .EXAMPLE
        s devbox

    .EXAMPLE
        s -Layout
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            Get-SshHost | Where-Object { $_ -like "$word*" }
        })]
        [string]$Name,
        [switch]$Here,
        [switch]$Layout
    )
    if (-not $Name) {
        $hosts = @(Get-SshHost)
        if (-not $hosts) { Write-Warning 'No hosts in ~/.ssh/config.'; return }
        if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) {
            Write-Host "Hosts: $($hosts -join ', ')"
            return
        }
        $Name = $hosts | fzf --prompt 'ssh > ' --preview 'ssh -G {}' --preview-window 'right,60%'
        if (-not $Name) { return }
    }
    if ($Layout) { Start-TerminalLayout ssh $Name; return }
    if ($Here -or -not $env:WT_SESSION) {
        $e = [char]27
        Write-Host -NoNewline "$e]0;ssh $Name$([char]7)"   # tab title; the next prompt sets it back
        ssh.exe $Name
        return
    }
    wt.exe -w 0 new-tab -p SSH --title $Name --suppressApplicationTitle ssh.exe $Name
}

function Start-Lazydocker {
    <#
    .SYNOPSIS
        lazydocker, on this machine or on a host's Docker over SSH.

    .DESCRIPTION
        With a host (an alias from ~/.ssh/config, user@host, or a full
        DOCKER_HOST URL), points DOCKER_HOST at it for this run only. The SSH
        user must be allowed to run docker on that host. The profile aliases
        it as `ld`.

    .EXAMPLE
        ld root@server
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            Get-SshHost | Where-Object { $_ -like "$word*" }
        })]
        [string]$Target
    )
    if (-not (Get-Command lazydocker -ErrorAction SilentlyContinue)) { Write-Warning 'lazydocker is not installed (winget install JesseDuffield.Lazydocker).'; return }
    if (-not $Target) { lazydocker; return }
    $previous = $env:DOCKER_HOST
    $env:DOCKER_HOST = if ($Target -match '://') { $Target } else { "ssh://$Target" }
    try { lazydocker }
    finally { $env:DOCKER_HOST = $previous }
}

#endregion

#region Layouts --------------------------------------------------------------

function Get-DTLayout {
    <# terminal/layouts.json: layout name -> { description, parameters, steps }. #>
    $data = Read-DTJson (Join-Path (Get-DTRoot) 'terminal\layouts.json')
    $layouts = [ordered]@{}
    foreach ($k in $data.PSBase.Keys) { if (-not $k.StartsWith('$')) { $layouts[$k] = $data[$k] } }
    $layouts
}

function Expand-DTLayoutValue {
    <# Fills {name} tokens in a layout value from the arguments. Throws for a missing one. #>
    param([string]$Text, [hashtable]$Arguments)
    [regex]::Replace($Text, '\{([a-z]+)\}', {
        param($m)
        $v = $Arguments[$m.Groups[1].Value]
        if (-not $v) { throw "Layout needs a value for {$($m.Groups[1].Value)}." }
        $v
    })
}

function Get-DTLayoutCommandline {
    <# A pane's command line: "run" runs a command in pwsh (the pane stays open after it), "commandline" is used as it is. #>
    param($Step, [hashtable]$Arguments)
    if ($Step['run']) { return "pwsh.exe -NoLogo -NoExit -Command $(Expand-DTLayoutValue $Step['run'] $Arguments)" }
    if ($Step['commandline']) { return Expand-DTLayoutValue $Step['commandline'] $Arguments }
    $null
}

function ConvertTo-DTLayoutArgument {
    <#
        A layout as arguments for wt.exe, run from a shell: a new tab in this
        window (-w 0), its panes split in order, every pane starting in
        -Directory.
    #>
    param([Parameter(Mandatory)]$Layout, [string]$Directory, [hashtable]$Arguments = @{})
    $wtArgs = [System.Collections.Generic.List[string]]::new()
    $wtArgs.AddRange([string[]]@('-w', '0'))
    $first = $true
    foreach ($step in $Layout['steps']) {
        if (-not $first) { $wtArgs.Add(';') }
        if ($step['focus']) {
            $wtArgs.AddRange([string[]]@('move-focus', $step['focus']))
            continue
        }
        if ($first) { $wtArgs.Add('new-tab') }
        else {
            $wtArgs.Add('split-pane')
            $wtArgs.Add($(if ($step['split'] -eq 'down') { '-H' } else { '-V' }))
            if ($step['size']) { $wtArgs.AddRange([string[]]@('--size', ([double]$step['size']).ToString([cultureinfo]::InvariantCulture))) }
        }
        if ($step['profile']) { $wtArgs.AddRange([string[]]@('-p', $step['profile'])) }
        if ($step['title']) { $wtArgs.AddRange([string[]]@('--title', (Expand-DTLayoutValue $step['title'] $Arguments), '--suppressApplicationTitle')) }
        if ($Directory) { $wtArgs.AddRange([string[]]@('-d', (Format-DTWtPath $Directory))) }
        $cmd = Get-DTLayoutCommandline $step $Arguments
        if ($cmd) { $wtArgs.AddRange([string[]]($cmd -split '\s+')) }
        $first = $false
    }
    $wtArgs.ToArray()
}

function ConvertTo-DTLayoutAction {
    <# A layout (one without parameters) as a Terminal "multipleActions" command, for the command palette and the new-tab menu. #>
    param([Parameter(Mandatory)]$Layout)
    $steps = [System.Collections.Generic.List[object]]::new()
    $first = $true
    foreach ($step in $Layout['steps']) {
        if ($step['focus']) {
            $steps.Add([ordered]@{ action = 'moveFocus'; direction = $step['focus'] })
            continue
        }
        $a = if ($first) { [ordered]@{ action = 'newTab' } }
             else { [ordered]@{ action = 'splitPane'; split = $(if ($step['split'] -eq 'down') { 'down' } else { 'right' }) } }
        if (-not $first -and $step['size']) { $a['size'] = [double]$step['size'] }
        if ($step['profile']) { $a['profile'] = $step['profile'] }
        if ($step['title']) { $a['tabTitle'] = $step['title']; $a['suppressApplicationTitle'] = $true }
        $cmd = Get-DTLayoutCommandline $step @{}
        if ($cmd) { $a['commandline'] = $cmd }
        $steps.Add($a)
        $first = $false
    }
    [ordered]@{ action = 'multipleActions'; actions = $steps }
}

function Start-TerminalLayout {
    <#
    .SYNOPSIS
        Opens a pane layout from terminal/layouts.json in a new tab, starting in this directory.

    .DESCRIPTION
        With no name, lists the layouts. Layouts with a parameter (ssh takes a
        host) take it as the second argument. The same layouts, apart from the
        ones with parameters, are in Terminal's command palette ("Layout: ...")
        and new-tab menu; those start in the profile's own directory. The
        profile aliases it as `layout`.

    .EXAMPLE
        layout agents

    .EXAMPLE
        layout ssh devbox
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            (Get-DTLayout).Keys | Where-Object { $_ -like "$word*" }
        })]
        [string]$Name,
        [Parameter(Position = 1)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            Get-SshHost | Where-Object { $_ -like "$word*" }
        })]
        [string]$Target,
        [string]$Path = (Get-Location -PSProvider FileSystem).ProviderPath
    )
    $layouts = Get-DTLayout
    if (-not $Name) {
        $layouts.PSBase.Keys | ForEach-Object {
            $p = @($layouts[$_]['parameters'])
            [pscustomobject]@{ Layout = $_ + $(if ($p) { ' ' + (($p | ForEach-Object { "<$_>" }) -join ' ') }); Description = $layouts[$_]['description'] }
        }
        return
    }
    $layout = $layouts[$Name]
    if (-not $layout) { throw "Unknown layout '$Name'. Available: $(@($layouts.PSBase.Keys) -join ', ')" }
    $arguments = @{}
    foreach ($p in @($layout['parameters'] | Where-Object { $_ })) {
        if (-not $Target) { throw "Layout '$Name' needs a $p, e.g. layout $Name <$p>." }
        $arguments[$p] = $Target
    }
    $wtArgs = ConvertTo-DTLayoutArgument -Layout $layout -Directory $Path -Arguments $arguments
    & wt.exe @wtArgs
}

#endregion

#region Agent worktrees -----------------------------------------------------

function Get-AgentWorktree {
    <#
    .SYNOPSIS
        The current repository's worktrees: path, branch, and whether it's the main checkout.

    .DESCRIPTION
        Parses `git worktree list --porcelain`. The profile aliases it as `cwl`.
    #>
    [CmdletBinding()]
    param()
    $lines = git worktree list --porcelain 2>$null
    if ($LASTEXITCODE) { throw 'Not in a git repository.' }
    ConvertFrom-DTWorktreeList $lines
}

function ConvertFrom-DTWorktreeList {
    <# `git worktree list --porcelain` output as objects. The first worktree is the main checkout. #>
    param([string[]]$Lines)
    $current = $null
    $index = 0
    foreach ($line in @($Lines) + '') {
        if ($line -like 'worktree *') {
            $current = [ordered]@{ Path = $line.Substring(9) -replace '/', '\'; Branch = $null; Head = $null; Main = ($index -eq 0) }
            $index++
        }
        elseif ($current -and $line -like 'HEAD *')   { $current.Head = $line.Substring(5) }
        elseif ($current -and $line -like 'branch *') { $current.Branch = $line.Substring(7) -replace '^refs/heads/', '' }
        elseif (-not $line -and $current) { [pscustomobject]$current; $current = $null }
    }
}

function Select-DTWorktree {
    <# A linked (non-main) worktree by branch, or picked with fzf when no branch is given. #>
    param([string]$Branch)
    $linked = @(Get-AgentWorktree | Where-Object { -not $_.Main })
    if ($Branch) { return $linked | Where-Object Branch -eq $Branch | Select-Object -First 1 }
    if (-not $linked) { Write-Warning 'This repository has no linked worktrees.'; return }
    if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) { $linked | Format-Table Branch, Path | Out-Host; return }
    $pick = $linked | ForEach-Object { "$($_.Branch)`t$($_.Path)" } | fzf --prompt 'worktree > ' --with-nth 1 --delimiter "`t"
    if ($pick) { $linked | Where-Object Path -eq ($pick -split "`t")[1] | Select-Object -First 1 }
}

function New-AgentWorktree {
    <#
    .SYNOPSIS
        A git worktree for a branch, with Claude Code running in it in a new tab.

    .DESCRIPTION
        Worktrees go next to the repository, in <repo>.worktrees\<branch>, so
        they stay out of its tree. The branch is created from -Base (default:
        this checkout's HEAD) unless it exists; a worktree that already exists
        for the branch is reused. The tab uses the kit's "Claude Code" profile
        (agent scheme and tab colour) and keeps "<repo>:<branch>" as its title.
        With no branch, pick one of the repository's worktrees with fzf.
        -Here opens it in this pane; -NoAgent opens a shell instead of Claude Code.
        The profile aliases it as `cw`.

    .EXAMPLE
        cw fix-login

    .EXAMPLE
        cw spike/cache -Base origin/main
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][string]$Branch,
        [string]$Base,
        [switch]$Here,
        [switch]$NoAgent
    )
    $common = git rev-parse --path-format=absolute --git-common-dir 2>$null
    if ($LASTEXITCODE -or -not $common) { throw 'Not in a git repository.' }
    $main = Split-Path -Parent ($common -replace '/', '\')
    $repo = Split-Path -Leaf $main

    $wt = if ($Branch) { Select-DTWorktree $Branch } else { Select-DTWorktree }
    if (-not $Branch -and -not $wt) { return }
    if ($wt) { $dir = $wt.Path; $Branch = $wt.Branch }
    else {
        $dir = Join-Path (Split-Path -Parent $main) "$repo.worktrees\$($Branch -replace '[\\/:*?"<>|]', '-')"
        git show-ref --verify --quiet "refs/heads/$Branch"
        if ($LASTEXITCODE -eq 0) { git worktree add $dir $Branch }
        else { git worktree add -b $Branch $dir $(if ($Base) { $Base } else { 'HEAD' }) }
        if ($LASTEXITCODE) { throw "git worktree add failed for '$Branch'." }
    }

    if ($Here -or -not $env:WT_SESSION) {
        Set-Location $dir
        if (-not $NoAgent) { claude }
        return
    }
    $profileName = if ($NoAgent) { 'PowerShell' } else { 'Claude Code' }
    wt.exe -w 0 new-tab -p $profileName -d (Format-DTWtPath $dir) --title "${repo}:$Branch" --suppressApplicationTitle
}

function Remove-AgentWorktree {
    <#
    .SYNOPSIS
        Removes a linked worktree, then its branch if that is merged.

    .DESCRIPTION
        git refuses to remove a worktree with uncommitted changes unless
        -Force is given. The branch is deleted with `git branch -d`, which
        keeps it if it isn't merged; -KeepBranch keeps it anyway. With no
        branch, pick the worktree with fzf. The profile aliases it as `cwrm`.

    .EXAMPLE
        cwrm fix-login
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Position = 0)][string]$Branch,
        [switch]$KeepBranch,
        [switch]$Force
    )
    $wt = if ($Branch) { Select-DTWorktree $Branch } else { Select-DTWorktree }
    if (-not $wt) { if ($Branch) { Write-Warning "No linked worktree for '$Branch'." }; return }
    if (-not $PSCmdlet.ShouldProcess($wt.Path, 'Remove worktree')) { return }

    # Not from inside the worktree being removed.
    $here = (Get-Location -PSProvider FileSystem).ProviderPath
    if ($here.StartsWith($wt.Path, [StringComparison]::OrdinalIgnoreCase)) {
        Set-Location (Get-AgentWorktree | Where-Object Main | Select-Object -First 1).Path
    }

    if ($Force) { git worktree remove --force $wt.Path } else { git worktree remove $wt.Path }
    if ($LASTEXITCODE) { throw "git worktree remove failed (uncommitted changes? use -Force)." }
    Write-Host "removed $($wt.Path)" -ForegroundColor DarkGray

    $parent = Split-Path -Parent $wt.Path
    if ((Split-Path -Leaf $parent) -like '*.worktrees' -and -not (Get-ChildItem -LiteralPath $parent -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $parent
    }
    if ($wt.Branch -and -not $KeepBranch) {
        git branch -d $wt.Branch 2>$null | Out-Null
        if ($LASTEXITCODE) { Write-Host "kept branch $($wt.Branch): not merged (git branch -D to drop it)" -ForegroundColor Yellow }
        else { Write-Host "deleted branch $($wt.Branch)" -ForegroundColor DarkGray }
    }
}

#endregion

#region Theme switching ------------------------------------------------------

function Sync-TerminalSettings {
    <#
    .SYNOPSIS
        Merges the kit into Windows Terminal's settings.json again, as the installer's config stage does.

    .DESCRIPTION
        Picks up hosts added to or removed from ~/.ssh/config (a profile each),
        a newly installed Claude Code or Visual Studio, and changes to
        terminal/settings.json or terminal/layouts.json. Like the installer, it
        resets the kit's own settings and backs settings.json up first; your
        own profiles, schemes and keys stay.
    #>
    [CmdletBinding()]
    param([switch]$WhatIfOnly)
    Update-TerminalSettings -State (Get-DTState) -DryRun:$WhatIfOnly
}

function Set-TerminalTheme {
    <#
    .SYNOPSIS
        Switches between the kit's themes, and turns the glow and background on or off.

    .DESCRIPTION
        Updates Windows Terminal's settings.json (Terminal applies it to open
        windows immediately), saves the choice for future shells, and
        recolours the current shell's prompt, syntax highlighting and fzf.
        Other shells that are already open pick up the new prompt and syntax
        colours when restarted.

        With no arguments, shows the current settings.

    .EXAMPLE
        Set-TerminalTheme Vaporwave

    .EXAMPLE
        Set-TerminalTheme -Glow On

    .EXAMPLE
        Set-TerminalTheme Outrun -Background Static -Opacity 0.3

    .EXAMPLE
        Set-TerminalTheme -Dim Off      # unfocused panes look the same as focused ones
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            Get-DTThemeName | Where-Object { $_ -like "$word*" }
        })]
        [string]$Name,

        [ValidateSet('On', 'Off')][string]$Glow,

        [ValidateSet('Animated', 'Static', 'None')][string]$Background,

        [ValidateRange(0.0, 1.0)][Nullable[double]]$Opacity,

        [ValidateSet('On', 'Off')][string]$Dim
    )

    $state = Get-DTState

    if (-not ($Name -or $Glow -or $Background -or $Dim -or $PSBoundParameters.ContainsKey('Opacity'))) {
        $theme = Get-DTThemeData $state.theme
        [pscustomobject]@{
            Theme      = $theme.name
            Glow       = if ($state.glow) { 'On' } else { 'Off' }
            Background = (Get-Culture).TextInfo.ToTitleCase($state.background)
            Opacity    = if ($null -ne $state.opacity) { $state.opacity } else { "$($theme.background.opacity) (theme default)" }
            Dim        = if ($state.dim) { 'On' } else { 'Off' }
            Available  = (Get-DTThemeName) -join ', '
        }
        return
    }

    Set-DTStateChoice -State $state @PSBoundParameters
    Save-DTState $state
    Update-TerminalSettings -State $state -ThemeOnly
    Set-DTSessionColors $state.theme

    Write-Host "  $(Format-DTState $state -ThemeName (Get-DTThemeData $state.theme).name)" -ForegroundColor Magenta
}

function Show-TerminalTheme {
    <#
    .SYNOPSIS
        Prints a theme's colours: the 16 terminal colours, the prompt's colour roles and a highlighted command line.

    .DESCRIPTION
        Every swatch is drawn in 24-bit colour straight from themes\<name>.json,
        so any theme can be previewed without switching to it. With no name,
        shows the current shell's theme. The profile aliases it as `palette`.

    .EXAMPLE
        Show-TerminalTheme

    .EXAMPLE
        palette cyberpunk
    #>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)]
        [ArgumentCompleter({
            param($cmd, $param, $word)
            Get-DTThemeName | Where-Object { $_ -like "$word*" }
        })]
        [string]$Name
    )

    # This shell's theme (the one its prompt uses), else the saved choice.
    if (-not $Name) { $Name = if ($env:DEV_TERMINAL_THEME) { $env:DEV_TERMINAL_THEME } else { (Get-DTState).theme } }
    $t = Get-DTThemeData $Name
    $m = $t.terminal.main
    $e = [char]27
    function Rgb([string]$Hex, [int]$Layer = 38) {
        $n = [Convert]::ToInt32($Hex.TrimStart('#'), 16)
        "$e[$Layer;2;$(($n -shr 16) -band 255);$(($n -shr 8) -band 255);$($n -band 255)m"
    }
    $bg = Rgb $m.background 48
    $reset = "$e[0m"
    $line = { param($text) Write-Host "$bg$text$e[K$reset" }

    & $line ''
    & $line "  $(Rgb $m.foreground)$e[1m$($t.name)$e[22m  $(Rgb $m.brightBlack)$($t.description)"
    & $line ''

    # The 16 terminal colours, normal over bright.
    foreach ($row in @(
            @('black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white'),
            @('brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan', 'brightWhite'))) {
        $swatches = ($row | ForEach-Object {
            $label = if ($_ -eq 'black') { $m.brightBlack } else { $m.$_ }   # black text would vanish into the background
            "$(Rgb $m.$_ 48)    $bg $(Rgb $label){0,-8}" -f $m.$_
        }) -join ' '
        & $line "  $swatches"
    }
    & $line ''

    # The prompt's roles, as the segments that use them (prompt\dev.omp.json).
    $p = $t.prompt
    $roles = [ordered]@{ 'os' = 'pink'; 'path' = 'sky'; 'git' = 'violet'; 'git ahead' = 'blue'; 'git dirty' = 'yellow'
                         'git behind' = 'orange'; 'ok' = 'green'; 'error' = 'red' }
    $segments = ($roles.Keys | ForEach-Object { "$(Rgb $p.($roles[$_]) 48)$(Rgb $p.base) $_ $bg" }) -join ' '
    & $line "  $segments  $(Rgb $p.sky)$([char]0x276F)"
    & $line ''

    # The shells' roles: each one's background, with its tab colour where it has one.
    $chips = foreach ($role in $script:Roles) {
        $back = if ($role -eq 'main') { $m.background } else { $t.terminal.$role.background }
        $tabColor = $t.tabs.PSObject.Properties[$role]   # strict mode: not every role has one
        $tab = if ($tabColor) { "$(Rgb $tabColor.Value 48)$(Rgb '#FFFFFF') tab $bg" } else { '' }
        "$(Rgb $back 48)$(Rgb $m.foreground) $role $tab"
    }
    & $line "  $($chips -join ' ')"
    & $line ''

    # A command line, coloured as PSReadLine colours it.
    $s = $t.syntax
    $code = "$(Rgb $s.Keyword)foreach $(Rgb $s.Operator)($(Rgb $s.Variable)`$f $(Rgb $s.Keyword)in $(Rgb $s.Command)Get-ChildItem " +
            "$(Rgb $s.Parameter)-Filter $(Rgb $s.String)'*.json'$(Rgb $s.Operator)) { $(Rgb $s.Type)[int]$(Rgb $s.Variable)`$f" +
            "$(Rgb $s.Operator).$(Rgb $s.Member)Length $(Rgb $s.Operator)-gt $(Rgb $s.Number)4096 $(Rgb $s.Operator)}  $(Rgb $s.Comment)# syntax"
    & $line "  $code"
    & $line ''
}

#endregion
