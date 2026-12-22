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
    It 'replaces the line that loads another checkout, so only one copy of the kit runs' {
        Set-Content $path "# dev-terminal: the shared profile lives in the repo. Your own additions go below.`n. 'D:\Old\Terminal\profile\profile.ps1'`n`nSet-Alias hi Write-Host"
        Install-DTProfile -Path $path 6>$null
        $text = Get-Content $path -Raw
        [regex]::Matches($text, "(?m)^\. '").Count | Should -Be 1
        $text | Should -Match ([regex]::Escape($loader))
        $text | Should -Match 'Set-Alias hi Write-Host'
        Get-ChildItem $dir -Filter '*.bak-*' | Should -HaveCount 1
    }
    It 'takes out another checkout''s line when this one is already loaded too' {
        Set-Content $path "$loader`n. 'D:\Old\Terminal\profile\profile.ps1'`nSet-Alias hi Write-Host"
        Install-DTProfile -Path $path 6>$null
        Get-Content $path -Raw | Should -Not -Match 'D:\\Old'
    }
    It 'writes nothing with -DryRun' {
        Install-DTProfile -Path $path -DryRun 6>$null
        $path | Should -Not -Exist
    }
}

Describe 'Uninstall-DTProfile' {
    BeforeEach {
        $script:dir = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $dir | Out-Null
        $script:path = Join-Path $dir 'Microsoft.PowerShell_profile.ps1'
    }

    It 'puts back the profile the install found, byte for byte, and backs up' {
        Set-Content $path "Set-Alias hi Write-Host`n`n# more of mine"
        $before = Get-Content $path -Raw
        Install-DTProfile -Path $path 6>$null
        Uninstall-DTProfile -Path $path 6>$null
        Get-Content $path -Raw | Should -BeExactly $before
        Get-ChildItem $dir -Filter '*.bak-*' | Should -Not -BeNullOrEmpty
    }
    It 'deletes a profile that only loaded the kit' {
        Install-DTProfile -Path $path 6>$null
        Uninstall-DTProfile -Path $path 6>$null
        $path | Should -Not -Exist
    }
    It 'finds the loader wherever the repo is' {
        Set-Content $path "# dev-terminal: the shared profile lives in the repo. Your own additions go below.`n. 'D:\Code\O''Brien\Terminal\profile\profile.ps1'`n`nSet-Alias hi Write-Host"
        Uninstall-DTProfile -Path $path 6>$null
        (Get-Content $path -Raw).Trim() | Should -BeExactly 'Set-Alias hi Write-Host'
    }
    It 'leaves a profile without the kit alone' {
        Set-Content $path 'Set-Alias hi Write-Host'
        Uninstall-DTProfile -Path $path 6>$null
        (Get-Content $path -Raw).Trim() | Should -BeExactly 'Set-Alias hi Write-Host'
        Get-ChildItem $dir -Filter '*.bak-*' | Should -BeNullOrEmpty
    }
    It 'changes nothing with -DryRun' {
        Install-DTProfile -Path $path 6>$null
        $before = Get-Content $path -Raw
        Uninstall-DTProfile -Path $path -DryRun 6>$null
        Get-Content $path -Raw | Should -BeExactly $before
    }
}

Describe 'Remove-DTClaudeCode' {
    BeforeEach {
        $script:path = Join-Path $TestDrive "$([guid]::NewGuid())\settings.json"
        New-Item -ItemType Directory -Path (Split-Path $path) | Out-Null
    }

    It 'puts back the settings the install found' {
        Write-DTJson -Path $path -Data ([ordered]@{ model = 'opus' })
        Set-DTClaudeCode -Path $path 6>$null
        (Read-DTJson $path).Contains('statusLine') | Should -BeTrue
        Remove-DTClaudeCode -Path $path 6>$null
        ConvertTo-DTJsonText (Read-DTJson $path) | Should -Be (ConvertTo-DTJsonText ([ordered]@{ model = 'opus' }))
    }
    It 'keeps a status line and notifications of the user''s own' {
        $own = [ordered]@{ statusLine = [ordered]@{ type = 'command'; command = 'my-line' }; preferredNotifChannel = 'iterm2' }
        Write-DTJson -Path $path -Data $own
        Remove-DTClaudeCode -Path $path 6>$null
        ConvertTo-DTJsonText (Read-DTJson $path) | Should -Be (ConvertTo-DTJsonText $own)
        Get-ChildItem (Split-Path $path) -Filter '*.bak-*' | Should -BeNullOrEmpty
    }
}

Describe 'Remove-DTGitSettings' -Skip:(-not (Get-Command git -ErrorAction SilentlyContinue)) {
    BeforeAll { $script:realGitGlobal = $env:GIT_CONFIG_GLOBAL }
    AfterAll { $env:GIT_CONFIG_GLOBAL = $realGitGlobal }
    BeforeEach {
        # A stand-in global git config, so the real one is never touched.
        $env:GIT_CONFIG_GLOBAL = Join-Path $TestDrive "$([guid]::NewGuid()).gitconfig"
        git config --global user.name 'Someone'
        foreach ($kv in @(
            @('core.pager', 'delta'), @('interactive.diffFilter', 'delta --color-only'), @('delta.navigate', 'true'),
            @('delta.line-numbers', 'true'), @('delta.side-by-side', 'true'), @('merge.conflictStyle', 'zdiff3'),
            @('core.sshCommand', ((Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe') -replace '\\', '/'))
        )) { git config --global $kv[0] $kv[1] }
    }

    It 'unsets what the kit set, and the emptied [delta] section' {
        Remove-DTGitSettings 6>$null
        @(git config --global --list) | Should -Be @('user.name=Someone')
        Get-Content $env:GIT_CONFIG_GLOBAL -Raw | Should -Not -Match '\[delta\]'
    }
    It 'keeps a value the user changed since' {
        git config --global core.pager 'less -R'
        git config --global delta.features 'mine'
        Remove-DTGitSettings 6>$null
        git config --global core.pager | Should -Be 'less -R'
        git config --global delta.features | Should -Be 'mine'
        git config --global merge.conflictStyle | Should -BeNullOrEmpty
    }
    It 'changes nothing with -DryRun' {
        $before = Get-Content $env:GIT_CONFIG_GLOBAL -Raw
        Remove-DTGitSettings -DryRun 6>$null
        Get-Content $env:GIT_CONFIG_GLOBAL -Raw | Should -BeExactly $before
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
    It 'reports no background for a theme without art' {
        Set-TerminalTheme Vaporwave95 6>$null
        $now = Set-TerminalTheme
        $now.Theme | Should -Be 'Vaporwave ''95'
        $now.Background | Should -BeLike 'None*'
        ((Read-DTJson $wt).profiles.list | Where-Object name -eq 'PowerShell').Contains('backgroundImage') | Should -BeFalse
    }
}

Describe 'Uninstalling' {
    BeforeAll { $script:realLocalAppData = $env:LOCALAPPDATA }
    AfterAll { $env:LOCALAPPDATA = $realLocalAppData }
    BeforeEach {
        $env:LOCALAPPDATA = Join-Path $TestDrive ([guid]::NewGuid())
        $script:wt = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
        New-Item -ItemType Directory -Path (Split-Path $wt) -Force | Out-Null
        Copy-Item (Join-Path $PSScriptRoot 'fixtures\user-settings.json') $wt
        Update-TerminalSettings -State (Get-DTState) -Path $wt -FontFace 'CaskaydiaCove NF' 6>$null
        Remove-Item (Join-Path (Split-Path $wt) 'settings.json.bak-*')
        Save-DTState (Get-DTState)
        New-Item -ItemType File -Path (Join-Path $env:LOCALAPPDATA 'pwsh-profile-cache\zoxide.ps1') -Force | Out-Null
    }

    It 'takes the kit out of Terminal''s settings, after a backup' {
        Uninstall-TerminalSettings -Path $wt 6>$null
        $s = Read-DTJson $wt
        $s.profiles.list.name | Should -Not -Contain 'PowerShell (Admin)'
        $s.profiles.list.name | Should -Contain 'My SSH box'
        $s.schemes.name | Should -Not -Contain 'Outrun'
        Get-ChildItem (Split-Path $wt) -Filter 'settings.json.bak-*' | Should -HaveCount 1
    }
    It 'leaves Terminal''s settings alone the second time' {
        Uninstall-TerminalSettings -Path $wt 6>$null
        $before = Get-Content $wt -Raw
        Uninstall-TerminalSettings -Path $wt 6>$null
        Get-Content $wt -Raw | Should -BeExactly $before
    }
    It 'deletes the saved theme and the profile''s caches' {
        Remove-DTState 6>$null
        Join-Path $env:LOCALAPPDATA 'dev-terminal' | Should -Not -Exist
        Join-Path $env:LOCALAPPDATA 'pwsh-profile-cache' | Should -Not -Exist
    }
    It 'changes nothing with -DryRun' {
        $before = Get-Content $wt -Raw
        Uninstall-TerminalSettings -Path $wt -DryRun 6>$null
        Remove-DTState -DryRun 6>$null
        Get-Content $wt -Raw | Should -BeExactly $before
        Join-Path $env:LOCALAPPDATA 'dev-terminal\state.json' | Should -Exist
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
