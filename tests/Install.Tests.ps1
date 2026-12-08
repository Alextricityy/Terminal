#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

# End-to-end tests against a fake %LOCALAPPDATA%, so nothing on the machine
# running the tests is touched.

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $Root 'lib\DevTerminal') -Force
}

Describe 'Install-DTProfile' {
    BeforeEach {
        $script:dir = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $dir | Out-Null
        $script:path = Join-Path $dir 'Microsoft.PowerShell_profile.ps1'
        $script:loader = ". '$(Join-Path $Root 'profile\profile.ps1')'"
    }

    It 'creates a profile that loads the repo profile' {
        Install-DTProfile -Path $path 6>$null
        Get-Content $path -Raw | Should -Match ([regex]::Escape($loader))
    }
    It 'keeps an existing profile''s own lines below the loader, and backs it up' {
        Set-Content $path 'Set-Alias hi Write-Host'
        Install-DTProfile -Path $path 6>$null
        $text = Get-Content $path -Raw
        $text.IndexOf($loader) | Should -BeLessThan $text.IndexOf('Set-Alias hi Write-Host')
        Get-ChildItem $dir -Filter '*.bak-*' | Should -HaveCount 1
    }
    It 'replaces an old copy of the kit profile instead of loading both' {
        Set-Content $path "<#`n    PowerShell 7 profile  --  Node/TypeScript + .NET/C# development`n#>`nfunction gs { git status }"
        Install-DTProfile -Path $path 6>$null
        Get-Content $path -Raw | Should -Not -Match 'function gs'
    }
    It 'does nothing the second time' {
        Install-DTProfile -Path $path 6>$null
        $before = Get-Content $path -Raw
        Install-DTProfile -Path $path 6>$null
        Get-Content $path -Raw | Should -Be $before
        Get-ChildItem $dir -Filter '*.bak-*' | Should -BeNullOrEmpty
    }
    It 'writes nothing with -DryRun' {
        Install-DTProfile -Path $path -DryRun 6>$null
        $path | Should -Not -Exist
    }
}

Describe 'Install-DTNode' {
    BeforeEach {
        # A stand-in fnm: records its calls, lists $global:fnmVersions.
        $global:fnmCalls = [System.Collections.Generic.List[string]]::new()
        $global:fnmVersions = @()
        function global:fnm {
            $global:fnmCalls.Add("$args")
            $global:LASTEXITCODE = 0
            if ($args[0] -eq 'list') { $global:fnmVersions }
        }
    }
    AfterEach { Remove-Item -LiteralPath 'Function:\fnm' -ErrorAction SilentlyContinue }
    AfterAll {
        Remove-Item -LiteralPath 'Function:\fnm' -ErrorAction SilentlyContinue
        Remove-Variable fnmCalls, fnmVersions -Scope Global -ErrorAction SilentlyContinue
    }

    It 'installs the latest LTS when fnm has no Node yet' {
        $global:fnmVersions = @('* system')
        Install-DTNode 6>$null
        $global:fnmCalls | Should -Contain 'install --lts'
    }
    It 'leaves an fnm that already has a Node alone' {
        $global:fnmVersions = @('* v22.12.0 default', '* system')
        Install-DTNode 6>$null
        $global:fnmCalls | Should -Not -Contain 'install --lts'
    }
    It 'installs nothing with -DryRun' {
        Install-DTNode -DryRun 6>$null
        $global:fnmCalls | Should -Not -Contain 'install --lts'
    }
    It 'skips without fnm' {
        Remove-Item -LiteralPath 'Function:\fnm'
        Mock Get-Command -ModuleName DevTerminal -ParameterFilter { $Name -eq 'fnm' } { $null }
        { Install-DTNode 6>$null } | Should -Not -Throw
        $global:fnmCalls | Should -BeNullOrEmpty
    }
}

Describe 'Set-TerminalTheme' {
    BeforeAll {
        $script:realLocalAppData = $env:LOCALAPPDATA
        $script:realTheme = $env:DEV_TERMINAL_THEME
        $script:realFzf = $env:FZF_DEFAULT_OPTS
    }
    AfterAll {
        $env:LOCALAPPDATA = $realLocalAppData
        $env:DEV_TERMINAL_THEME = $realTheme
        $env:FZF_DEFAULT_OPTS = $realFzf
    }
    BeforeEach {
        $env:LOCALAPPDATA = Join-Path $TestDrive ([guid]::NewGuid())
        $script:wt = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
        New-Item -ItemType Directory -Path (Split-Path $wt) -Force | Out-Null
        Copy-Item (Join-Path $PSScriptRoot 'fixtures\user-settings.json') $wt
        # A full install first, as Install-DevTerminal.ps1 would do.
        Update-TerminalSettings -State (Get-DTState) -Path $wt -FontFace 'CaskaydiaCove NF' 6>$null
    }

    It 'switches Terminal, the saved state and this shell to the new theme' {
        Set-TerminalTheme Vaporwave -Glow On 6>$null
        $s = Read-DTJson $wt
        ($s.profiles.list | Where-Object name -eq 'PowerShell').colorScheme | Should -Be 'Vaporwave'
        ($s.profiles.list | Where-Object name -eq 'PowerShell')['experimental.pixelShaderPath'] | Should -Not -BeNullOrEmpty
        (Get-DTState).theme | Should -Be 'vaporwave'
        (Get-DTState).glow | Should -BeTrue
        $env:DEV_TERMINAL_THEME | Should -Be 'vaporwave'
        $env:FZF_DEFAULT_OPTS | Should -Match 'bg:#120C26'
    }
    It 'changes only what it is asked to' {
        Set-TerminalTheme Vaporwave -Glow On 6>$null
        Set-TerminalTheme -Background Static 6>$null
        (Get-DTState).theme | Should -Be 'vaporwave'
        (Get-DTState).glow | Should -BeTrue
        ((Read-DTJson $wt).profiles.list | Where-Object name -eq 'PowerShell').backgroundImage | Should -BeLike '*vaporwave.png'
    }
    It 'keeps a single rolling backup' {
        Set-TerminalTheme Vaporwave 6>$null
        Set-TerminalTheme Outrun 6>$null
        Get-ChildItem (Split-Path $wt) -Filter 'settings.json.bak-dev-terminal' | Should -HaveCount 1
    }
    It 'rejects an unknown theme without changing anything' {
        $before = Get-Content $wt -Raw
        { Set-TerminalTheme Nope 6>$null } | Should -Throw '*Unknown theme*'
        Get-Content $wt -Raw | Should -Be $before
    }
    It 'reports the current settings with no arguments' {
        (Set-TerminalTheme).Theme | Should -Be 'Outrun'
    }
}

Describe 'Relaunching in PowerShell 7' {
    BeforeAll { . (Join-Path $Root 'lib\Relaunch.ps1') }

    It 'forwards present switches by name, values as name + value, and drops absent switches' {
        $bound = [ordered]@{
            WhatIfOnly = [switch]$true
            SkipTools  = [switch]$false
            Theme      = 'Vaporwave'
            Opacity    = 0.4
        }
        ConvertTo-DTArgumentList $bound | Should -Be @('-WhatIfOnly', '-Theme', 'Vaporwave', '-Opacity', '0.4')
    }
    It 'forwards nothing when nothing was passed' {
        @(ConvertTo-DTArgumentList @{}) | Should -HaveCount 0
    }
    It 'finds this PowerShell as a 7.4+ pwsh' {
        Find-DTPwsh | Should -Not -BeNullOrEmpty
    }
}
