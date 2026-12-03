<#
    Re-running a root script in PowerShell 7.4+.

    Install-DevTerminal.ps1 and Set-TerminalTheme.ps1 dot-source this before
    they know which PowerShell they are in, so it must stay Windows
    PowerShell 5.1-compatible (CI parses it there).
#>

function Find-DTPwsh {
    <# The path of a pwsh.exe that is 7.4 or newer, or $null. #>
    $candidates = @(
        (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1)
        "$env:ProgramFiles\PowerShell\7\pwsh.exe"
    )
    foreach ($candidate in $candidates) {
        if (-not $candidate -or -not (Test-Path $candidate)) { continue }
        # Major * 100 + Minor: a preview's full version ("7.5.0-preview.3") isn't a
        # [version], and Windows PowerShell strips quotes from a native command's
        # arguments, so the query can't contain any.
        $version = & $candidate -NoLogo -NoProfile -Command '$v = $PSVersionTable.PSVersion; $v.Major * 100 + $v.Minor'
        if ("$version" -match '^\d+$' -and [int]"$version" -ge 704) { return $candidate }
    }
    $null
}

function ConvertTo-DTArgumentList {
    <# Bound parameters as command-line arguments: switches by name, values as name + value. #>
    param([System.Collections.IDictionary]$BoundParameters)
    $list = @()
    foreach ($key in $BoundParameters.Keys) {
        $value = $BoundParameters[$key]
        if ($value -is [System.Management.Automation.SwitchParameter]) {
            if ($value.IsPresent) { $list += "-$key" }
        }
        else { $list += "-$key"; $list += "$value" }
    }
    $list
}
