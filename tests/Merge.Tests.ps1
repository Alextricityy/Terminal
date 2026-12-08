#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\lib\DevTerminal') -Force

    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:Base = Read-DTJson (Join-Path $Root 'terminal\settings.json')
    $script:User = Read-DTJson (Join-Path $PSScriptRoot 'fixtures\user-settings.json')
    $script:Themes = Resolve-DTThemeSet

    $script:Layouts = Get-DTLayout
    function New-State($Theme = 'outrun', $Glow = $false, $Background = 'animated', $Opacity = $null, $Dim = $true) {
        [pscustomobject]@{ theme = $Theme; glow = $Glow; background = $Background; opacity = $Opacity; dim = $Dim }
    }
    function New-Context($Vs = $null, $FontFace = $null, $Claude = $false, [string[]]$SshHosts = @()) {
        @{ Root = $Root; Themes = $Themes; DevDir = '%USERPROFILE%\source'; VsInstall = $Vs; FontFace = $FontFace
           Claude = $Claude; SshHosts = $SshHosts; Layouts = $Layouts }
    }
    function Get-Profile($Settings, $Name) { $Settings.profiles.list | Where-Object { $_.name -eq $Name } }
    function Merge($State = (New-State), $Context = (New-Context), [switch]$ThemeOnly, $From = $User) {
        Merge-TerminalSettings -Settings $From -Base $Base -State $State -Context $Context -ThemeOnly:$ThemeOnly
    }
}

Describe 'Merge-TerminalSettings' {

    Context 'what the user had' {
        BeforeAll { $script:m = Merge }

        It 'keeps unrelated globals' { $m.myOwnGlobal | Should -Be 'keep me' }
        It 'keeps the user''s own profiles' { Get-Profile $m 'My SSH box' | Should -Not -BeNullOrEmpty }
        It 'keeps the user''s own schemes' { $m.schemes.name | Should -Contain 'My Scheme' }
        It 'keeps defaults the base file doesn''t set' { $m.profiles.defaults['experimental.retroTerminalEffect'] | Should -BeTrue }
        It 'keeps fields the base file doesn''t set on a kit profile' { (Get-Profile $m 'PowerShell').tabColor | Should -Be '#123456' }
        It 'keeps the user''s own actions and their keys' {
            $m.actions.id | Should -Contain 'User.sendInput.MINE0001'
            ($m.keybindings | Where-Object id -eq 'User.sendInput.MINE0001').keys | Should -Be 'ctrl+alt+l'
        }
        It 'does not mutate its input' { $User.myOwnGlobal | Should -Be 'keep me'; $User.schemes.Count | Should -Be 2 }
    }

    Context 'what the kit adds' {
        BeforeAll { $script:m = Merge }

        It 'sets the kit''s globals' { $m.launchMode | Should -Be 'maximized' }
        It 'sets defaults from the base file' { $m.profiles.defaults.font.size | Should -Be 11 }
        It 'adds every kit profile' {
            foreach ($p in $Base.profiles.list) { $m.profiles.list.guid | Should -Contain $p.guid }
        }
        It 'replaces a user scheme with a kit scheme name, and adds all themes'' schemes' {
            @($m.schemes | Where-Object name -eq 'Outrun').Count | Should -Be 1
            ($m.schemes | Where-Object name -eq 'Outrun').background | Should -Be '#0E0A1F'
            foreach ($t in 'Outrun', 'Vaporwave', 'Cyberpunk') {
                foreach ($n in $t, "$t Admin", "$t Night", "$t Remote", "$t Agent") { $m.schemes.name | Should -Contain $n }
            }
        }
        It 'leaves no unresolved @placeholders' {
            (ConvertTo-DTJsonText $m) | Should -Not -Match '"@[a-z]+"'
        }
        It 'rejects a placeholder it doesn''t know, or one in the wrong field' {
            foreach ($field in @{ startingDirectory = '@devdr' }, @{ startingDirectory = '@background' }) {
                $bad = Read-DTJson (Join-Path $Root 'terminal\settings.json')
                $bad.profiles.list[0][@($field.Keys)[0]] = @($field.Values)[0]
                { Merge-TerminalSettings -Settings $User -Base $bad -State (New-State) -Context (New-Context) } |
                    Should -Throw "*unknown placeholder '$(@($field.Values)[0])' in 'startingDirectory'*"
            }
        }
        It 'resolves @devdir' { (Get-Profile $m 'PowerShell').startingDirectory | Should -Be '%USERPROFILE%\source' }
        It 'never binds one key twice' {
            $chords = $m.keybindings | ForEach-Object { ConvertTo-DTKeyChord $_.keys }
            $chords | Group-Object | Where-Object Count -gt 1 | Should -BeNullOrEmpty
        }
        It 'replaces a user binding on a key the kit uses (ctrl+= is ctrl+plus)' {
            $m.keybindings.id | Should -Not -Contain 'Terminal.IncreaseFontSize'
            ($m.keybindings | Where-Object { (ConvertTo-DTKeyChord $_.keys) -eq 'ctrl+plus' }).id | Should -Be 'User.DevTerminal.FontBigger'
        }
        It 'drops a legacy action whose keys collide with the kit''s' {
            $m.actions | Where-Object { $_.command -eq 'toggleFullscreen' } | Should -BeNullOrEmpty
        }
        It 'folds a leftover duplicate action into the kit''s, keeping its custom key' {
            $m.actions.id | Should -Not -Contain 'User.splitPane.OLDKIT01'
            ($m.keybindings | Where-Object keys -eq 'ctrl+alt+9').id | Should -Be 'User.DevTerminal.SplitAuto'
        }
        It 'is idempotent' {
            $again = Merge -From $m
            ConvertTo-DTJsonText $again | Should -Be (ConvertTo-DTJsonText $m)
        }
    }

    Context 'themes' {
        It 'gives each kit profile its role''s scheme' {
            $m = Merge -State (New-State vaporwave)
            (Get-Profile $m 'PowerShell').colorScheme | Should -Be 'Vaporwave'
            (Get-Profile $m 'PowerShell (Admin)').colorScheme | Should -Be 'Vaporwave Admin'
            (Get-Profile $m 'Node REPL').colorScheme | Should -Be 'Vaporwave Night'
            $m.profiles.defaults.colorScheme | Should -Be 'Vaporwave'
        }
        It 'leaves profiles without a role alone' {
            (Get-Profile (Merge) 'Command Prompt').colorScheme | Should -Be 'Vintage'
            (Get-Profile (Merge) 'My SSH box').colorScheme | Should -Be 'My Scheme'
        }
        It 'styles generated WSL profiles that have no scheme of their own' {
            (Get-Profile (Merge) 'Ubuntu-24.04').colorScheme | Should -Be 'Outrun Night'
        }
        It 'respects a scheme the user chose for a WSL profile' {
            (Get-Profile (Merge) 'Debian').colorScheme | Should -Be 'My Scheme'
        }
        It 'points the WSL actions at the first visible WSL profile' {
            $m = Merge
            ($m.actions | Where-Object id -eq 'User.DevTerminal.SplitWsl').command.profile | Should -Be 'Ubuntu-24.04'
        }
    }

    Context 'background and glow' {
        It 'puts the theme''s background on the main profile only' {
            $m = Merge -State (New-State vaporwave)
            (Get-Profile $m 'PowerShell').backgroundImage | Should -BeLike '*themes\backgrounds\vaporwave.gif'
            (Get-Profile $m 'PowerShell').backgroundImageOpacity | Should -Be (Read-DTJson (Join-Path $Root 'themes\vaporwave.json')).background.opacity
            (Get-Profile $m 'PowerShell (Admin)').Contains('backgroundImage') | Should -BeFalse
        }
        It 'uses the static image, and an explicit opacity' {
            $p = Get-Profile (Merge -State (New-State outrun $false static 0.35)) 'PowerShell'
            $p.backgroundImage | Should -BeLike '*outrun.png'
            $p.backgroundImageOpacity | Should -Be 0.35
        }
        It 'removes every background key for -Background None' {
            $p = Get-Profile (Merge -State (New-State outrun $false none)) 'PowerShell'
            foreach ($k in 'backgroundImage', 'backgroundImageOpacity', 'backgroundImageStretchMode', 'backgroundImageAlignment') {
                $p.Contains($k) | Should -BeFalse
            }
        }
        It 'adds the glow shader to themed profiles when glow is on' {
            $on = Merge -State (New-State outrun $true)
            (Get-Profile $on 'PowerShell')['experimental.pixelShaderPath'] | Should -BeLike '*terminal\outrun-glow.hlsl'
            (Get-Profile $on 'Ubuntu-24.04')['experimental.pixelShaderPath'] | Should -BeLike '*terminal\outrun-glow.hlsl'
            (Get-Profile $on 'My SSH box').Contains('experimental.pixelShaderPath') | Should -BeFalse
        }
        It 'uses the active theme''s shaders, which carry its shadow colour' {
            (Get-Profile (Merge -State (New-State vaporwave $true)) 'PowerShell')['experimental.pixelShaderPath'] | Should -BeLike '*terminal\vaporwave-glow.hlsl'
            (Get-Profile (Merge -State (New-State vaporwave)) 'PowerShell')['experimental.pixelShaderPath'] | Should -BeLike '*terminal\vaporwave-shadow.hlsl'
        }
        It 'with glow off, uses the text-shadow shader only where there is a background image' {
            $on  = Merge -State (New-State outrun $true)
            $off = Merge -State (New-State outrun $false) -From $on
            (Get-Profile $off 'PowerShell')['experimental.pixelShaderPath'] | Should -BeLike '*terminal\outrun-shadow.hlsl'
            (Get-Profile $off 'PowerShell (Admin)').Contains('experimental.pixelShaderPath') | Should -BeFalse
            (Get-Profile $off 'Ubuntu-24.04').Contains('experimental.pixelShaderPath') | Should -BeFalse

            $none = Merge -State (New-State outrun $false none) -From $on
            (Get-Profile $none 'PowerShell').Contains('experimental.pixelShaderPath') | Should -BeFalse
        }
    }

    Context 'window theme and tab colours' {
        It 'adds every theme''s window theme and selects the active one' {
            $m = Merge -State (New-State vaporwave)
            foreach ($n in 'Outrun', 'Vaporwave', 'Cyberpunk') { $m.themes.name | Should -Contain $n }
            $m.theme | Should -Be 'Vaporwave'
            ($m.themes | Where-Object name -eq 'Vaporwave').tab.background | Should -Be 'terminalBackground'
        }
        It 'keeps the user''s own window themes' {
            $user = Read-DTJson (Join-Path $PSScriptRoot 'fixtures\user-settings.json')
            $user['themes'] = @([ordered]@{ name = 'Mine'; tab = [ordered]@{ background = '#000000' } })
            (Merge -From $user).themes.name | Should -Contain 'Mine'
        }
        It 'switches the window theme with the colours, unless the user picked their own' {
            $installed = Merge
            (Merge -ThemeOnly -State (New-State cyberpunk) -From $installed).theme | Should -Be 'Cyberpunk'
            $installed.theme = 'Mine'
            (Merge -ThemeOnly -State (New-State cyberpunk) -From $installed).theme | Should -Be 'Mine'
        }
        It 'gives role profiles the theme''s tab colour, and leaves the main profile''s alone' {
            $m = Merge -State (New-State vaporwave)
            $tabs = (Read-DTJson (Join-Path $Root 'themes\vaporwave.json')).tabs
            (Get-Profile $m 'PowerShell (Admin)').tabColor | Should -Be $tabs.admin
            (Get-Profile $m 'SSH').tabColor | Should -Be $tabs.remote
            (Get-Profile $m 'Claude Code').tabColor | Should -Be $tabs.agent
            (Get-Profile $m 'PowerShell').tabColor | Should -Be '#123456'
            (Get-Profile (Merge -ThemeOnly -State (New-State cyberpunk) -From $m) 'SSH').tabColor |
                Should -Be (Read-DTJson (Join-Path $Root 'themes\cyberpunk.json')).tabs.remote
        }
    }

    Context 'unfocused panes' {
        It 'dims unfocused panes with the theme''s dim shader, and fades the art' {
            $p = Get-Profile (Merge -State (New-State vaporwave)) 'PowerShell'
            $p.unfocusedAppearance['experimental.pixelShaderPath'] | Should -BeLike '*terminal\vaporwave-dim.hlsl'
            $p.unfocusedAppearance.backgroundImageOpacity | Should -Be ([Math]::Round($p.backgroundImageOpacity * 0.5, 3))
            (Get-Profile (Merge) 'PowerShell (Admin)').unfocusedAppearance.Contains('backgroundImageOpacity') | Should -BeFalse
        }
        It 'removes the dimming when dim is off, keeping the user''s own unfocused settings' {
            $on = Merge
            (Get-Profile $on 'PowerShell').unfocusedAppearance['cursorShape'] = 'emptyBox'
            $off = Merge -State (New-State -Dim $false) -From $on
            (Get-Profile $off 'PowerShell').unfocusedAppearance.Keys | Should -Be @('cursorShape')
            (Get-Profile $off 'PowerShell (Admin)').Contains('unfocusedAppearance') | Should -BeFalse
        }
        It 'leaves profiles without a role undimmed' {
            (Get-Profile (Merge) 'My SSH box').Contains('unfocusedAppearance') | Should -BeFalse
        }
    }

    Context 'Claude Code' {
        It 'hides the Claude Code profile and drops its actions when Claude Code is not installed' {
            $m = Merge
            (Get-Profile $m 'Claude Code').hidden | Should -BeTrue
            $m.actions.id | Should -Not -Contain 'User.DevTerminal.NewTabAgent'
            $m.newTabMenu | Where-Object { $_['profile'] -eq (Get-Profile $m 'Claude Code').guid } | Should -BeNullOrEmpty
        }
        It 'runs Claude Code in the agent colours when it is installed' {
            $m = Merge -Context (New-Context -Claude $true) -State (New-State vaporwave)
            $p = Get-Profile $m 'Claude Code'
            $p.hidden | Should -BeFalse
            $p.commandline | Should -Be 'pwsh.exe -NoLogo -NoExit -Command claude'
            $p.colorScheme | Should -Be 'Vaporwave Agent'
            ($m.actions | Where-Object id -eq 'User.DevTerminal.NewTabAgent').command.profile | Should -Be 'Claude Code'
            ($m.keybindings | Where-Object id -eq 'User.DevTerminal.NewTabAgent').keys | Should -Be 'ctrl+shift+4'
        }
    }

    Context 'SSH hosts' {
        BeforeAll {
            $script:withHosts = Merge -Context (New-Context -SshHosts 'devbox', 'vps')
            $script:guid = New-DTSshProfileGuid 'devbox'
        }

        It 'adds a profile per host, in the remote colours' {
            $p = $withHosts.profiles.list | Where-Object guid -eq $guid
            $p.name | Should -Be 'devbox'
            $p.commandline | Should -Be 'ssh.exe devbox'
            $p.colorScheme | Should -Be 'Outrun Remote'
            $p.tabColor | Should -Not -BeNullOrEmpty
        }
        It 'lists them in the new-tab menu''s Remote folder' {
            $folder = $withHosts.newTabMenu | Where-Object { $_['name'] -eq 'Remote' }
            $folder.entries.profile | Should -Be @($guid, (New-DTSshProfileGuid 'vps'))
        }
        It 'keeps the user''s own SSH profiles and their scheme' {
            (Get-Profile $withHosts 'My SSH box').colorScheme | Should -Be 'My Scheme'
        }
        It 'removes the profile of a host that has gone from ~/.ssh/config' {
            $m = Merge -Context (New-Context -SshHosts 'vps') -From $withHosts
            $m.profiles.list.guid | Should -Not -Contain $guid
            $m.profiles.list.guid | Should -Contain (New-DTSshProfileGuid 'vps')
        }
        It 'keeps a host profile the user renamed, and recolours it on a theme switch' {
            ($withHosts.profiles.list | Where-Object guid -eq $guid).name = 'homelab'
            $again = Merge -Context (New-Context -SshHosts 'devbox', 'vps') -From $withHosts
            @($again.profiles.list | Where-Object guid -eq $guid).Count | Should -Be 1
            $switched = Merge -ThemeOnly -State (New-State cyberpunk) -From $again
            ($switched.profiles.list | Where-Object guid -eq $guid).colorScheme | Should -Be 'Cyberpunk Remote'
        }
        It 'is idempotent' {
            $m = Merge -Context (New-Context -SshHosts 'devbox', 'vps')
            ConvertTo-DTJsonText (Merge -Context (New-Context -SshHosts 'devbox', 'vps') -From $m) | Should -Be (ConvertTo-DTJsonText $m)
        }
    }

    Context 'layouts' {
        It 'adds an action per layout without parameters, in the menu''s Layouts folder' {
            $m = Merge
            $m.actions.id | Should -Contain 'User.DevTerminal.Layout.agents'
            $m.actions.id | Should -Not -Contain 'User.DevTerminal.Layout.ssh'
            ($m.newTabMenu | Where-Object { $_['name'] -eq 'Layouts' }).entries.id | Should -Contain 'User.DevTerminal.Layout.dev'
        }
        It 'removes the action of a layout that no longer exists' {
            $old = Read-DTJson (Join-Path $PSScriptRoot 'fixtures\user-settings.json')
            $old.actions = @($old.actions) + [ordered]@{ id = 'User.DevTerminal.Layout.gone'; command = 'nextTab' }
            (Merge -From $old).actions.id | Should -Not -Contain 'User.DevTerminal.Layout.gone'
        }
    }

    Context 'Visual Studio' {
        It 'hides the VS profile and drops its actions when VS is not installed' {
            $m = Merge
            (Get-Profile $m 'Developer PowerShell for VS').hidden | Should -BeTrue
            $m.actions.id | Should -Not -Contain 'User.DevTerminal.SplitVs'
            $m.keybindings.id | Should -Not -Contain 'User.DevTerminal.SplitVs'
        }
        It 'builds the DevShell command line from the detected install' {
            $vs = [pscustomobject]@{ InstanceId = 'abc123'; DevShellDll = 'C:\VS\Common7\Tools\Microsoft.VisualStudio.DevShell.dll' }
            $m = Merge -Context (New-Context -Vs $vs)
            $p = Get-Profile $m 'Developer PowerShell for VS'
            $p.hidden | Should -BeFalse
            $p.commandline | Should -Match 'Enter-VsDevShell abc123'
            ($m.actions | Where-Object id -eq 'User.DevTerminal.SplitVs').command.profile | Should -Be 'Developer PowerShell for VS'
        }
    }

    Context '-ThemeOnly' {
        It 'changes theme fields but not settings changed since install' {
            $installed = Merge
            $installed.profiles.defaults.font.size = 16          # changed in Terminal's UI
            $installed.launchMode = 'fullscreen'
            $switched = Merge -ThemeOnly -State (New-State vaporwave $true) -From $installed
            $switched.profiles.defaults.font.size | Should -Be 16
            $switched.launchMode | Should -Be 'fullscreen'
            (Get-Profile $switched 'PowerShell').colorScheme | Should -Be 'Vaporwave'
            (Get-Profile $switched 'PowerShell')['experimental.pixelShaderPath'] | Should -Not -BeNullOrEmpty
        }
        It 'does not add kit profiles that are missing' {
            $switched = Merge -ThemeOnly -State (New-State vaporwave)
            Get-Profile $switched 'Node REPL' | Should -BeNullOrEmpty
        }
    }

    Context 'font' {
        It 'uses the installed Nerd Font family name when given' {
            (Merge -Context (New-Context -FontFace 'CaskaydiaCove Nerd Font')).profiles.defaults.font.face | Should -Be 'CaskaydiaCove Nerd Font'
        }
    }
}

Describe 'ConvertTo-DTKeyChord' {
    It 'normalises <In> to <Out>' -TestCases @(
        @{ In = 'Ctrl+='; Out = 'ctrl+plus' }
        @{ In = 'alt+shift+-'; Out = 'alt+shift+minus' }
        @{ In = 'shift+ctrl+p'; Out = 'ctrl+shift+p' }
        @{ In = 'ctrl+,'; Out = 'ctrl+comma' }
        @{ In = 'win+`'; Out = 'win+`' }
    ) {
        ConvertTo-DTKeyChord $In | Should -Be $Out
    }
}
