# What the README screenshots show. Capture-Screenshot.ps1 runs this inside a
# new Terminal window with the real profile loaded.
Set-Location (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
Clear-Host
$dim = "`e[90m"; $r = "`e[0m"
function Show-Cmd($text) { Write-Host "$dim`u{276F}$r $text" }

Show-Cmd 'ls'
eza --icons --group-directories-first
Write-Host
Show-Cmd 'git log --oneline --graph -4'
git --no-pager -c color.ui=always log --oneline --graph --decorate -4
Write-Host
Show-Cmd 'palette'
$names = 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white'
$line1 = ''; $line2 = ''
for ($i = 0; $i -lt 8; $i++) {
    $line1 += "`e[3$($i)m{0,-9}$r" -f $names[$i]
    $line2 += "`e[9$($i)m{0,-9}$r" -f ('bright' + $i)
}
Write-Host "  $line1"
Write-Host "  `e[1m$line2"
Write-Host
