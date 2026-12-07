#Requires -Version 7.4
<#
.SYNOPSIS
    Captures a README screenshot of Windows Terminal with the current theme.

.DESCRIPTION
    Opens a new Terminal window on the "PowerShell" profile (or -TerminalProfile), runs
    Demo.ps1 in it (with the real profile, so the prompt renders), sizes it to
    1500x860, captures it, and closes it. With -NoDemo the window runs the
    profile's own command line instead, for a profile that runs its own demo.

    PrintWindow(PW_RENDERFULLCONTENT) captures the window's own pixels,
    including the background image and the glow shader, so nothing else on
    screen can end up in the image. The invisible resize borders are cropped
    off.

    Switch theme first (`theme vaporwave -Glow On`), then capture.

.EXAMPLE
    ./tools/screenshots/Capture-Screenshot.ps1 -Out docs/vaporwave-glow.png
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Out,
    [string]$Demo = (Join-Path $PSScriptRoot 'Demo.ps1'),
    [string]$TerminalProfile = 'PowerShell',
    [switch]$NoDemo,
    [int]$Width = 1500,
    [int]$Height = 860,
    [int]$Wait = 6
)

$ErrorActionPreference = 'Stop'

if (-not ('DevTerminal.Win' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace DevTerminal {
    public static class Win {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
        [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
        [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int attr, out RECT r, int size);
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    }
}
'@
}
Add-Type -AssemblyName System.Drawing

function Set-Size($h) {
    [void][DevTerminal.Win]::ShowWindow($h, 9)    # SW_RESTORE: undo launchMode "maximized"
    [void][DevTerminal.Win]::SetWindowPos($h, [IntPtr]::Zero, 80, 60, $Width, $Height, 0x0004)
}

$title = 'dev-terminal'
$wtArgs = @('-w', 'new', 'new-tab', '-p', $TerminalProfile, '--title', $title, '--suppressApplicationTitle')
if (-not $NoDemo) {
    $demoPath = (Resolve-Path $Demo).Path
    $wtArgs += 'pwsh.exe', '-NoLogo', '-NoExit', '-Command', ". '$demoPath'"
}
Start-Process wt.exe -ArgumentList $wtArgs

$h = [IntPtr]::Zero
for ($i = 0; $i -lt 40 -and $h -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 250
    $h = [DevTerminal.Win]::FindWindow('CASCADIA_HOSTING_WINDOW_CLASS', $title)
}
if ($h -eq [IntPtr]::Zero) { throw 'The Terminal window did not appear.' }

# Terminal applies its launch mode after the window appears, so size it twice.
Set-Size $h
Start-Sleep -Seconds 2
Set-Size $h
Start-Sleep -Seconds $Wait

$rc = New-Object DevTerminal.Win+RECT
[void][DevTerminal.Win]::GetWindowRect($h, [ref]$rc)
$bmp = [System.Drawing.Bitmap]::new($rc.Right - $rc.Left, $rc.Bottom - $rc.Top)
try {
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    $ok = [DevTerminal.Win]::PrintWindow($h, $hdc, 2)    # PW_RENDERFULLCONTENT
    $g.ReleaseHdc($hdc); $g.Dispose()
    if (-not $ok) { throw 'PrintWindow failed.' }

    # Crop to the visible frame (DWMWA_EXTENDED_FRAME_BOUNDS), dropping the invisible resize borders.
    $vis = New-Object DevTerminal.Win+RECT
    [void][DevTerminal.Win]::DwmGetWindowAttribute($h, 9, [ref]$vis, 16)
    $crop = [System.Drawing.Rectangle]::new($vis.Left - $rc.Left, $vis.Top - $rc.Top, $vis.Right - $vis.Left, $vis.Bottom - $vis.Top)
    $cropped = $bmp.Clone($crop, $bmp.PixelFormat)
    $cropped.Save([IO.Path]::GetFullPath($Out), [System.Drawing.Imaging.ImageFormat]::Png)
    $cropped.Dispose()
}
finally {
    $bmp.Dispose()
    [void][DevTerminal.Win]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_CLOSE
}
Write-Host "Saved $Out ($($crop.Width)x$($crop.Height))"
