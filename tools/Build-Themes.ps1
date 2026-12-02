#Requires -Version 7.4
<#
.SYNOPSIS
    Regenerates the colours in prompt/dev.omp.json from themes/*.json.

.DESCRIPTION
    themes/*.json is the single source of truth for every colour. Most
    consumers read it directly: the settings merge (Windows Terminal schemes)
    and the profile (PSReadLine and fzf). oh-my-posh can't import another
    file, so this script writes each theme's "prompt" palette into
    dev.omp.json:

      palettes.list.<theme>   one palette per theme
      palettes.template       picks the list entry named by $env:DEV_TERMINAL_THEME
      palette                 the Outrun palette, as a fallback

    Run it after changing a theme's prompt colours. With -Check it changes
    nothing and fails if dev.omp.json is out of date (CI uses this).

.EXAMPLE
    ./tools/Build-Themes.ps1

.EXAMPLE
    ./tools/Build-Themes.ps1 -Check
#>
[CmdletBinding()]
param([switch]$Check)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '..\lib\DevTerminal.psm1') -Force

$ompPath = Join-Path (Get-DTRoot) 'prompt\dev.omp.json'
$omp = Read-DTJson $ompPath

# Every theme must define the same palette keys, and they must cover every
# p:<key> the prompt uses.
$used = [regex]::Matches((Get-Content $ompPath -Raw), '"p:([a-z]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique

$list = [ordered]@{}
foreach ($name in Get-DTThemeName) {
    $palette = (Read-DTJson (Join-Path (Get-DTRoot) "themes\$name.json")).prompt
    $missing = $used | Where-Object { -not $palette.Contains($_) }
    if ($missing) { throw "themes/$name.json prompt palette is missing: $($missing -join ', ')" }
    $list[$name] = $palette
}

$fallback = if ($list.Contains('outrun')) { 'outrun' } else { @($list.Keys)[0] }

# Rebuild the document with the palette keys in a fixed place (after
# shell_integration), so the file diffs cleanly.
$new = [ordered]@{}
foreach ($k in $omp.PSBase.Keys) {
    if ($k -in 'palette', 'palettes') { continue }
    $new[$k] = $omp[$k]
    if ($k -eq 'shell_integration') {
        $new['palette'] = $list[$fallback]
        $new['palettes'] = [ordered]@{
            template = "{{ if .Env.DEV_TERMINAL_THEME }}{{ .Env.DEV_TERMINAL_THEME }}{{ else }}$fallback{{ end }}"
            list     = $list
        }
    }
}

$text = ConvertTo-DTJsonText $new
$current = (Get-Content $ompPath -Raw) -replace "`r`n", "`n"

if ($text -eq $current) {
    Write-Host 'prompt/dev.omp.json is up to date.' -ForegroundColor Green
    return
}
if ($Check) {
    throw 'prompt/dev.omp.json is out of date with themes/*.json. Run ./tools/Build-Themes.ps1 and commit the result.'
}
[IO.File]::WriteAllText($ompPath, $text, [Text.UTF8Encoding]::new($false))
Write-Host "Updated prompt/dev.omp.json ($($list.Count) palettes)." -ForegroundColor Green
