#Requires -Version 7.4
<#
.SYNOPSIS
    Checks every terminal colour of a theme against WCAG contrast thresholds.

.DESCRIPTION
    For the main scheme, which has the background image, colours are checked
    against what is actually behind text: the brightest area of the artwork,
    composited over the scheme background at the theme's opacity, then
    darkened by the text shadow that terminal/shadow.hlsl and glow.hlsl draw
    behind text (SHADOW_OPACITY and SHADOW_COLOR, read from
    terminal/neon.hlsli). Checking against the flat background would be
    optimistic, because text that crosses the sun has to stay readable too.
    "Brightest area" is the brightest 9x9-pixel average, roughly one glyph,
    so a single-pixel star doesn't count but the sun does. The admin and
    night schemes have no image, so they are checked against their flat
    background.

    Every colour must reach WCAG AA for normal text (4.5:1), except the ones the
    theme lists under "accents", which only need AA for large text (3:1). Accents
    are colours used for decoration rather than reading. black is the
    background-ish ANSI colour and is not checked.

.EXAMPLE
    ./tools/Test-Contrast.ps1 vaporwave

.EXAMPLE
    ./tools/Test-Contrast.ps1 -All -Strict    # CI: throw on any failure
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Theme,
    [switch]$All,
    [switch]$Strict,
    [ValidateRange(0.0, 1.0)][Nullable[double]]$Opacity
)

Import-Module (Join-Path $PSScriptRoot '..\lib\DevTerminal.psm1') -Force

if (-not ('DevTerminal.ImageStats' -as [type])) {
    # Pure C# over raw bytes: System.Drawing types can't be referenced from
    # Add-Type on current .NET, so the image is decoded in PowerShell below.
    Add-Type -TypeDefinition @'
namespace DevTerminal {
    public static class ImageStats {
        static double Lin(int c) { double s = c / 255.0; return s <= 0.04045 ? s / 12.92 : System.Math.Pow((s + 0.055) / 1.055, 2.4); }

        // The brightest area of 32bpp BGRA rows, as "#RRGGBB": the
        // highest-luminance average over a window x window box. Averaging
        // ignores single-pixel stars, which are smaller than a glyph and
        // can't make text unreadable, but keeps large bright areas like a sun.
        public static string Brightest(byte[] bytes, int width, int height, int stride, int window) {
            double best = -1; int br = 0, bg = 0, bb = 0;
            int n = window * window;
            for (int y0 = 0; y0 + window <= height; y0 += 2) {
                for (int x0 = 0; x0 + window <= width; x0 += 2) {
                    long sr = 0, sg = 0, sb = 0;
                    for (int y = y0; y < y0 + window; y++) {
                        int row = y * stride;
                        for (int x = x0; x < x0 + window; x++) {
                            int i = row + x * 4;
                            sb += bytes[i]; sg += bytes[i + 1]; sr += bytes[i + 2];
                        }
                    }
                    int r = (int)(sr / n), g = (int)(sg / n), b = (int)(sb / n);
                    double l = 0.2126 * Lin(r) + 0.7152 * Lin(g) + 0.0722 * Lin(b);
                    if (l > best) { best = l; br = r; bg = g; bb = b; }
                }
            }
            return string.Format("#{0:X2}{1:X2}{2:X2}", br, bg, bb);
        }
    }
}
'@
}

function Get-BrightestPixel([string]$Path) {
    Add-Type -AssemblyName System.Drawing
    $bmp = [System.Drawing.Bitmap]::new($Path)
    try {
        $rect = [System.Drawing.Rectangle]::new(0, 0, $bmp.Width, $bmp.Height)
        $data = $bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        try {
            $bytes = [byte[]]::new($data.Stride * $data.Height)
            [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
            [DevTerminal.ImageStats]::Brightest($bytes, $data.Width, $data.Height, $data.Stride, 9)
        }
        finally { $bmp.UnlockBits($data) }
    }
    finally { $bmp.Dispose() }
}

function ConvertFrom-Hex([string]$Hex) {
    $h = $Hex.TrimStart('#')
    [double[]]@([Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16))
}

function Get-Luminance([double[]]$Rgb) {
    $lin = $Rgb | ForEach-Object { $s = $_ / 255; if ($s -le 0.04045) { $s / 12.92 } else { [Math]::Pow(($s + 0.055) / 1.055, 2.4) } }
    0.2126 * $lin[0] + 0.7152 * $lin[1] + 0.0722 * $lin[2]
}

function Get-DTShadow {
    # The text shadow's strength and colour, from the shader source.
    $src = Get-Content (Join-Path (Get-DTRoot) 'terminal\neon.hlsli') -Raw
    if ($src -notmatch '#define\s+SHADOW_OPACITY\s+([\d.]+)') { throw 'SHADOW_OPACITY not found in terminal/neon.hlsli.' }
    $opacity = [double]$Matches[1]
    if ($src -notmatch '#define\s+SHADOW_COLOR\s+float3\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*\)') { throw 'SHADOW_COLOR not found in terminal/neon.hlsli.' }
    @{ Opacity = $opacity; Color = [double[]]@(1..3 | ForEach-Object { [double]$Matches[$_] * 255 }) }
}

function Get-Contrast([double[]]$A, [double[]]$B) {
    $la = Get-Luminance $A; $lb = Get-Luminance $B
    ([Math]::Max($la, $lb) + 0.05) / ([Math]::Min($la, $lb) + 0.05)
}

$colorKeys = @('foreground', 'white', 'brightWhite', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan',
               'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan')

$shadow = Get-DTShadow
$names = if ($All -or -not $Theme) { Get-DTThemeName } else { @($Theme) }
$rows = foreach ($name in $names) {
    $t = Resolve-DTTheme $name
    $accents = @($t.Data.accents)
    $bg = $t.Data.background
    $image = Join-Path (Get-DTRoot) "themes\$($bg.static -replace '/', '\')"
    $alpha = if ($null -ne $Opacity) { $Opacity } else { [double]$bg.opacity }

    foreach ($role in 'main', 'admin', 'night') {
        $scheme = $t.Schemes[$role]
        $backdrop = ConvertFrom-Hex $scheme.background
        $against = 'flat background'
        if ($role -eq 'main' -and (Test-Path $image)) {
            $sun = ConvertFrom-Hex (Get-BrightestPixel $image)
            $s = $shadow.Opacity
            $backdrop = [double[]](0..2 | ForEach-Object {
                $art = $backdrop[$_] * (1 - $alpha) + $sun[$_] * $alpha
                [Math]::Round($art * (1 - $s) + $shadow.Color[$_] * $s)
            })
            $against = "brightest artwork at $([Math]::Round($alpha * 100))%, under the text shadow ($([Math]::Round($s * 100))%)"
        }
        elseif ($role -eq 'main') {
            Write-Warning "$($t.Name): $image not found; checking main against the flat background."
        }

        foreach ($key in $colorKeys) {
            $ratio = Get-Contrast (ConvertFrom-Hex $scheme[$key]) $backdrop
            $need = if ($key -in $accents) { 3.0 } else { 4.5 }
            [pscustomobject]@{
                Theme    = $t.Name
                Scheme   = $scheme.name
                Color    = $key
                Hex      = $scheme[$key]
                Ratio    = [Math]::Round($ratio, 2)
                Required = $need
                Pass     = $ratio -ge $need
                Against  = $against
            }
        }
    }
}

$failed = @($rows | Where-Object { -not $_.Pass })
if ($Strict -and $failed) {
    $list = ($failed | ForEach-Object { "  $($_.Scheme) $($_.Color) $($_.Hex): $($_.Ratio):1 (needs $($_.Required))" }) -join "`n"
    throw "Contrast check failed:`n$list"
}
$rows
