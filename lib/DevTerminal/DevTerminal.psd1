@{
    # Loaded by name: the profile puts lib\ on $env:PSModulePath, so the
    # first call to any function below (e.g. `theme`) imports the module.
    RootModule           = 'DevTerminal.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = 'da09be27-8161-40bc-a160-eb007f0ba02a'
    Description          = 'dev-terminal: install, Windows Terminal settings merge, theme switching.'
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')

    # The single export list. Explicit, so autoloading doesn't have to load the
    # module to find out what it has.
    FunctionsToExport    = @(
        'Set-TerminalTheme'
        'Show-TerminalTheme'
        'Update-TerminalSettings'
        'Merge-TerminalSettings'
        'Resolve-DTTheme'
        'Resolve-DTThemeSet'
        'ConvertTo-DTKeyChord'
        'Install-WingetPackage'
        'Install-DTModule'
        'Install-NerdFont'
        'Install-DTProfile'
        'Set-DTGitDelta'
        'Get-DTNerdFontFace'
        'Get-DTRoot'
        'Get-DTDefaultTheme'
        'Get-DTThemeName'
        'Get-DTThemePath'
        'Resolve-DTThemeId'
        'Get-DTThemeData'
        'Get-TerminalSettingsPath'
        'Get-DTState'
        'Save-DTState'
        'Set-DTStateChoice'
        'Format-DTState'
        'Set-DTSessionColors'
        'Read-DTJson'
        'Write-DTJson'
        'Write-DTText'
        'ConvertTo-DTJsonText'
        'Write-DTStep'
        'Write-DTOk'
        'Write-DTSkip'
        'Write-DTInfo'
        'Write-DTWarn'
        'Write-DTWould'
        'Write-DTFail'
        'Get-DTFailures'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
}
