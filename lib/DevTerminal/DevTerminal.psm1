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

function Resolve-DTTheme {
    <#
        Loads themes\<name>.json and expands it into three complete Windows
        Terminal schemes: main, admin and night. admin and night only list
        what differs from main. Also gives the paths of the theme's pixel
        shaders, which tools/Build-Themes.ps1 generates from its "shadow".
    #>
    param([Parameter(Mandatory)][string]$Name)
    $id   = Resolve-DTThemeId $Name
    $data = Read-DTJson (Get-DTThemePath $id)

    $names   = [ordered]@{ main = $data.name; admin = "$($data.name) Admin"; night = "$($data.name) Night" }
    $schemes = [ordered]@{}
    foreach ($role in $names.PSBase.Keys) {
        $scheme = [ordered]@{ name = $names[$role] }
        Merge-DTDictionary -Target $scheme -Source $data.terminal.main
        if ($role -ne 'main') { Merge-DTDictionary -Target $scheme -Source $data.terminal[$role] }
        $schemes[$role] = $scheme
    }

    [pscustomobject]@{
        Name        = $data.name
        SchemeNames = $names
        Schemes     = $schemes
        Shaders     = [ordered]@{
            shadow = Join-Path (Get-DTRoot) "terminal\$id-shadow.hlsl"
            glow   = Join-Path (Get-DTRoot) "terminal\$id-glow.hlsl"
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
        [Nullable[double]]$Opacity
    )
    if ($Name)       { $State.theme = Resolve-DTThemeId $Name }
    if ($Glow)       { $State.glow = $Glow -eq 'On' }
    if ($Background) { $State.background = $Background.ToLowerInvariant() }
    if ($PSBoundParameters.ContainsKey('Opacity')) { $State.opacity = $Opacity }
}

function Format-DTState {
    <# One line describing the state: "Outrun, glow off, background animated". #>
    param([Parameter(Mandatory)]$State, [string]$ThemeName = $State.theme)
    '{0}, glow {1}, background {2}' -f $ThemeName, $(if ($State.glow) { 'on' } else { 'off' }), $State.background
}

#endregion

#region Windows Terminal settings merge -------------------------------------

# Top-level keys in terminal/settings.json that are not copied as globals.
$script:ReservedKeys = @('$help', '$schema', '$comment', 'profiles', 'schemes', 'actions', 'keybindings')

# Profile fields the background placeholder controls.
$script:BackgroundKeys = @('backgroundImage', 'backgroundImageOpacity', 'backgroundImageStretchMode', 'backgroundImageAlignment')

$script:ShaderKey = 'experimental.pixelShaderPath'

# WSL profiles are generated by Terminal (or WSL itself), with per-distro GUIDs.
$script:WslSources = @('Windows.Terminal.Wsl', 'Microsoft.WSL')

# Every placeholder terminal/settings.json may use, by the field it may appear
# in. The merge resolves each one where that field is handled.
$script:Placeholders = @{
    colorScheme       = @('@main', '@admin', '@night')  # the active theme's schemes (the profile's role)
    backgroundImage   = @('@background')                # the active theme's art, per the background setting
    startingDirectory = @('@devdir')                    # ~/source if it exists
    commandline       = @('@vsdevshell')                # the newest Visual Studio's DevShell
    profile           = @('@vs', '@wsl')                # in action commands: those profiles' names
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
    }
}

function Resolve-DTVsCommandline {
    param($VsInstall)
    $dll = $VsInstall.DevShellDll.Replace("'", "''")
    "pwsh.exe -NoLogo -NoExit -Command `"& { Import-Module '$dll'; Enter-VsDevShell $($VsInstall.InstanceId) -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64' }`""
}

function Set-DTThemeFields {
    <#
        Writes the theme-dependent fields (scheme, background, shader) onto one profile.

        Shader: the theme's glow shader when glow is on. Otherwise its shadow shader when the
        profile shows a background image, because the art is bright and only
        the shader's text shadow keeps text readable over it. Otherwise none.
    #>
    param(
        [System.Collections.IDictionary]$Entry,
        [string]$Role,
        [bool]$HasBackground,
        $Theme,
        $State,
        [hashtable]$Context
    )
    $Entry['colorScheme'] = $Theme.SchemeNames[$Role]

    $bg = $Theme.Data.background
    $file = $null
    if ($HasBackground) {
        $file = switch ($State.background) { 'static' { $bg.static } 'none' { $null } default { $bg.animated } }
    }

    if ($State.glow) { $Entry[$script:ShaderKey] = $Theme.Shaders.glow }
    elseif ($file)   { $Entry[$script:ShaderKey] = $Theme.Shaders.shadow }
    else             { $Entry.Remove($script:ShaderKey) }

    if (-not $HasBackground) { return }
    if ($file) {
        $Entry['backgroundImage'] = Join-Path $Context.Root "themes\$($file -replace '/', '\')"
        $Entry['backgroundImageOpacity'] = if ($null -ne $State.opacity) { [double]$State.opacity } else { [double]$bg.opacity }
        if (-not $Entry.Contains('backgroundImageStretchMode')) { $Entry['backgroundImageStretchMode'] = 'uniformToFill' }
        if (-not $Entry.Contains('backgroundImageAlignment'))   { $Entry['backgroundImageAlignment'] = 'center' }
    }
    else {
        foreach ($k in $script:BackgroundKeys) { $Entry.Remove($k) }
    }
}

function Merge-TerminalSettings {
    <#
    .SYNOPSIS
        Merges terminal/settings.json and the active theme into a user's
        Windows Terminal settings, and returns the result.

    .DESCRIPTION
        Nothing outside what this kit manages is removed: the user's own
        profiles, schemes, actions and unrelated globals pass through.

          globals     copied from the base file
          defaults    deep-merged (so e.g. font.size can be overridden by the base,
                      but keys the base doesn't mention survive)
          profiles    the base's profiles are upserted by GUID; placeholders resolved
          WSL         generated WSL profiles get the night scheme, unless the user
                      has given them a scheme of their own
          schemes     every theme's three schemes are replaced/added by name
          actions     upserted by id; any user keybinding on the same keys is dropped

        -ThemeOnly touches only the theme-dependent parts (schemes, and
        colorScheme / background / glow on the kit's profiles). Theme switching
        uses it so a switch never undoes settings changed in Terminal's UI.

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

    # --- globals
    if (-not $ThemeOnly) {
        foreach ($k in $Base.PSBase.Keys) {
            if ($k -notin $script:ReservedKeys) { $out[$k] = Copy-DTValue $Base[$k] }
        }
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
    foreach ($b in $Base.profiles.list) {
        $existing = $list | Where-Object { $_ -is [System.Collections.IDictionary] -and "$($_['guid'])" -eq $b.guid } | Select-Object -First 1
        if ($ThemeOnly -and -not $existing) { continue }
        if (-not $existing) {
            $existing = [ordered]@{}
            $list.Add($existing)
        }

        $role = if ("$($b['colorScheme'])".StartsWith('@')) { $b['colorScheme'].Substring(1) } else { $null }
        $hasBackground = $b['backgroundImage'] -eq '@background'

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
        }

        if ($role) {
            Set-DTThemeFields -Entry $existing -Role $role -HasBackground $hasBackground -Theme $theme -State $State -Context $Context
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
            Set-DTThemeFields -Entry $p -Role 'night' -HasBackground $false -Theme $theme -State $State -Context $Context
        }
    }

    # --- schemes
    $schemes = [System.Collections.Generic.List[object]]::new()
    foreach ($s in @($out['schemes'])) {
        if ($s -is [System.Collections.IDictionary] -and $s['name'] -notin $ours) { $schemes.Add($s) }
    }
    foreach ($t in $themes) { foreach ($s in $t.Schemes.Values) { $schemes.Add((Copy-DTValue $s)) } }
    $out['schemes'] = $schemes

    if ($ThemeOnly) { return $out }

    # --- actions and keybindings
    $placeholders = @{ '@vs' = $(if ($Context.VsInstall) { $vsName }); '@wsl' = $wslName }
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
        # Legacy entries carry their own keys; one that collides with ours goes.
        if ($a['keys'] -and (@($a['keys']) | Where-Object { (ConvertTo-DTKeyChord $_) -in $ourKeys })) { continue }
        $same = $ourByCommand[(ConvertTo-DTCanonicalJson $a['command'])]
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
    param([Parameter(Mandatory)][string]$Name, [switch]$Prerelease, [switch]$DryRun)

    if (Get-Module -ListAvailable -Name $Name) { Write-DTSkip "$Name already installed"; return }
    if ($DryRun) { Write-DTWould "install module $Name"; return }

    if (Get-Command Install-PSResource -ErrorAction SilentlyContinue) {
        try {
            $p = @{ Name = $Name; Scope = 'CurrentUser'; TrustRepository = $true; ErrorAction = 'Stop' }
            if ($Prerelease) { $p.Prerelease = $true }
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
        if ($Prerelease -and $supported -contains 'AllowPrerelease') { $p.AllowPrerelease = $true }
        Install-Module @p
        Write-DTOk "module $Name"
    }
    catch { Write-DTFail "module $Name -- $($_.Exception.Message)" }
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

#endregion

#region Theme switching ------------------------------------------------------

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

        [ValidateRange(0.0, 1.0)][Nullable[double]]$Opacity
    )

    $state = Get-DTState

    if (-not ($Name -or $Glow -or $Background -or $PSBoundParameters.ContainsKey('Opacity'))) {
        $theme = Get-DTThemeData $state.theme
        [pscustomobject]@{
            Theme      = $theme.name
            Glow       = if ($state.glow) { 'On' } else { 'Off' }
            Background = (Get-Culture).TextInfo.ToTitleCase($state.background)
            Opacity    = if ($null -ne $state.opacity) { $state.opacity } else { "$($theme.background.opacity) (theme default)" }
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

    # A command line, coloured as PSReadLine colours it.
    $s = $t.syntax
    $code = "$(Rgb $s.Keyword)foreach $(Rgb $s.Operator)($(Rgb $s.Variable)`$f $(Rgb $s.Keyword)in $(Rgb $s.Command)Get-ChildItem " +
            "$(Rgb $s.Parameter)-Filter $(Rgb $s.String)'*.json'$(Rgb $s.Operator)) { $(Rgb $s.Type)[int]$(Rgb $s.Variable)`$f" +
            "$(Rgb $s.Operator).$(Rgb $s.Member)Length $(Rgb $s.Operator)-gt $(Rgb $s.Number)4096 $(Rgb $s.Operator)}  $(Rgb $s.Comment)# syntax"
    & $line "  $code"
    & $line ''
}

#endregion
