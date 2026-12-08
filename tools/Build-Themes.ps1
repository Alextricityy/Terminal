#Requires -Version 7.4
<#
.SYNOPSIS
    Regenerates the files that carry theme colours but can't read themes/*.json.

.DESCRIPTION
    themes/*.json is the single source of truth for every colour. Most
    consumers read it directly: the settings merge (Windows Terminal schemes)
    and the profile (PSReadLine, fzf, bat). Two can't import another file, so
    this script writes the colours into them:

      prompt/dev.omp.json             oh-my-posh: each theme's "prompt" palette
      prompt/claude.omp.json          (the shell prompt, and Claude Code's status line)
          palettes.list.<theme>       one palette per theme
          palettes.template           picks the entry named by $env:DEV_TERMINAL_THEME
          palette                     the default theme's palette, as a fallback

      terminal/<theme>-shadow.hlsl    pixel shaders: the theme's "shadow" colour
      terminal/<theme>-glow.hlsl      and opacity, then the shared neon.hlsli
      terminal/<theme>-dim.hlsl

    Run it after changing a theme. With -Check it changes nothing and fails if
    any generated file is out of date (a test does this).

.EXAMPLE
    ./tools/Build-Themes.ps1

.EXAMPLE
    ./tools/Build-Themes.ps1 -Check
#>
[CmdletBinding()]
param([switch]$Check)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\lib\DevTerminal') -Force

$root   = Get-DTRoot
$themes = Resolve-DTThemeSet

# Generated files: path -> the text they should have.
$outputs = [ordered]@{}

#region prompt/*.omp.json ------------------------------------------------------

$fallback = Get-DTDefaultTheme
if (-not $themes.Contains($fallback)) { $fallback = @($themes.Keys)[0] }

foreach ($ompPath in @('prompt\dev.omp.json', 'prompt\claude.omp.json' | ForEach-Object { Join-Path $root $_ })) {
    $omp = Read-DTJson $ompPath

    # Every theme must define the same palette keys, and they must cover every
    # p:<key> the config uses.
    $used = [regex]::Matches((Get-Content $ompPath -Raw), '"p:([a-z]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique

    $list = [ordered]@{}
    foreach ($id in $themes.Keys) {
        $palette = $themes[$id].Data.prompt
        $missing = $used | Where-Object { -not $palette.Contains($_) }
        if ($missing) { throw "themes/$id.json prompt palette is missing: $($missing -join ', ')" }
        $list[$id] = $palette
    }

    # Rebuild the document with the palette keys in a fixed place (after
    # shell_integration, or version where there is none), so the file diffs cleanly.
    $after = if ($omp.Contains('shell_integration')) { 'shell_integration' } else { 'version' }
    $new = [ordered]@{}
    foreach ($k in $omp.PSBase.Keys) {
        if ($k -in 'palette', 'palettes') { continue }
        $new[$k] = $omp[$k]
        if ($k -eq $after) {
            $new['palette'] = $list[$fallback]
            $new['palettes'] = [ordered]@{
                template = "{{ if .Env.DEV_TERMINAL_THEME }}{{ .Env.DEV_TERMINAL_THEME }}{{ else }}$fallback{{ end }}"
                list     = $list
            }
        }
    }
    $outputs[$ompPath] = ConvertTo-DTJsonText $new
}

#endregion

#region terminal/<theme>-*.hlsl -----------------------------------------------

$inv = [cultureinfo]::InvariantCulture
foreach ($id in $themes.Keys) {
    $shadow = $themes[$id].Data.shadow
    if ($shadow.color -notmatch '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') {
        throw "themes/$id.json shadow.color must be #RRGGBB, not '$($shadow.color)'."
    }
    $rgb = (1..3 | ForEach-Object { ([Convert]::ToInt32($Matches[$_], 16) / 255).ToString('0.000000', $inv) }) -join ', '
    $opacity = ([double]$shadow.opacity).ToString('0.0##', $inv)

    foreach ($kind in 'shadow', 'glow', 'dim') {
        $what = switch ($kind) {
            'glow'  { 'Text shadow plus the neon glow' }
            'dim'   { 'Text shadow, dimmed: for panes without focus' }
            default { 'Text shadow only, so text stays readable over bright background art' }
        }
        $body = switch ($kind) {
            'glow'  { 'Neon(tex, true)' }
            'dim'   { 'Dim(Neon(tex, false))' }
            default { 'Neon(tex, false)' }
        }
        $outputs[$themes[$id].Shaders[$kind]] = @"
// $what, in the $id theme's colours. See neon.hlsli.
// Generated from themes/$id.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3($rgb) // $($shadow.color)
#define SHADOW_OPACITY $opacity
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return $body;
}

"@ -replace "`r`n", "`n"
    }
}

#endregion

$stale = @($outputs.Keys | Where-Object {
    $current = if (Test-Path $_) { (Get-Content $_ -Raw) -replace "`r`n", "`n" } else { $null }
    $current -ne $outputs[$_]
})
$names = $stale | ForEach-Object { [IO.Path]::GetRelativePath($root, $_) -replace '\\', '/' }

if (-not $stale) {
    Write-Host 'Generated theme files are up to date.' -ForegroundColor Green
    return
}
if ($Check) {
    throw "Out of date with themes/*.json: $($names -join ', '). Run ./tools/Build-Themes.ps1 and commit the result."
}
foreach ($path in $stale) { Write-DTText -Path $path -Text $outputs[$path] }
Write-Host "Updated $($names -join ', ')." -ForegroundColor Green
