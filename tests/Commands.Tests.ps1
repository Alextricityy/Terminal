#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

# The shell commands: layouts, SSH, agent worktrees, and the installer's
# Claude Code step. Everything runs against temp files and a temp repository.

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $Root 'lib\DevTerminal') -Force
    $script:Layouts = Get-DTLayout
}

Describe 'Layouts' {
    It 'every layout opens a tab first, and names real split directions and panes already open' {
        foreach ($name in $Layouts.Keys) {
            $steps = @($Layouts[$name].steps)
            $steps[0].Contains('split') | Should -BeFalse -Because "$name's first step opens the tab"
            $steps[0].Contains('focus') | Should -BeFalse
            $opened = 1
            foreach ($s in $steps | Select-Object -Skip 1) {
                if ($s.Contains('focus')) { $s.focus | Should -BeIn @(0..($opened - 1)) }
                else { $s.split | Should -BeIn 'right', 'down'; $opened++ }
            }
        }
    }

    It 'turns a layout into wt arguments, every pane in the directory' {
        $focus = { param($pane, $times = 5) 1..$times | ForEach-Object { 'focus-pane', '-t', $pane, ';' } }
        ConvertTo-DTLayoutArgument -Layout $Layouts.agents -Directory 'C:\src\app' | Should -Be (@(
            '-w', '0',
            'new-tab', '-p', 'Claude Code', '--title', 'agents', '--suppressApplicationTitle', '-d', 'C:\src\app', ';',
            (& $focus '0'), 'split-pane', '-V', '--size', '0.5', '-p', 'Claude Code', '-d', 'C:\src\app', ';',
            (& $focus '1'), 'split-pane', '-H', '--size', '0.35', '-p', 'PowerShell', '-d', 'C:\src\app', 'pwsh.exe', '-NoLogo', '-NoExit', '-Command', 'lazygit', ';',
            (& $focus '0' 20) | ForEach-Object { $_ }) | Select-Object -SkipLast 1)
    }

    It 'keeps a drive root from escaping wt''s closing quote' {
        (ConvertTo-DTLayoutArgument -Layout $Layouts.dev -Directory 'C:\') | Should -Contain 'C:\.'
    }

    It 'fills a layout''s parameters, and refuses to run without them' {
        $a = ConvertTo-DTLayoutArgument -Layout $Layouts.ssh -Arguments @{ host = 'box' }
        $a | Should -Contain 'ssh.exe'
        $a | Should -Contain 'box'
        ($a -join ' ') | Should -Match 'ld box'
        { ConvertTo-DTLayoutArgument -Layout $Layouts.ssh } | Should -Throw '*{host}*'
    }

    It 'turns a layout into a Terminal multipleActions command' {
        $a = ConvertTo-DTLayoutAction $Layouts.agents
        $a.action | Should -Be 'multipleActions'
        $a.actions[0].action | Should -Be 'newTab'
        $a.actions[0].tabTitle | Should -Be 'agents'
        $a.actions.action | Should -Be @('newTab', 'focusPane', 'splitPane', 'focusPane', 'splitPane', 'focusPane') -Because 'each split names its pane'
        ($a.actions | Where-Object action -eq 'focusPane').id | Should -Be @(0, 1, 0)
        $a.actions[2].split | Should -Be 'right'
        $a.actions[4].commandline | Should -Be 'pwsh.exe -NoLogo -NoExit -Command lazygit'
    }

    It 'turns a startup choice into startupActions, quoting only what has spaces' {
        $s = [pscustomobject]@{ startup = [pscustomobject]@{ layout = 'hub'; target = $null; path = 'C:\src\my app;2' } }
        Resolve-DTStartupAction -State $s -Layouts $Layouts | Should -Be (@(
            'new-tab -p "Claude Code" -d "C:\src\my app\;2"'
            @('focus-pane -t 0') * 5; 'split-pane -V --size 0.6 -p "Claude Code" -d "C:\src\my app\;2" pwsh.exe -NoLogo -NoExit -Command claude agents'
            @('focus-pane -t 1') * 5; 'split-pane -V --size 0.5 -p PowerShell -d "C:\src\my app\;2"'
            @('focus-pane -t 2') * 5; 'split-pane -H --size 0.5 -p SSH -d "C:\src\my app\;2" pwsh.exe -NoLogo -NoExit -Command s -Here'
            @('focus-pane -t 0') * 20) -join ' ; ')
        $s.startup = [pscustomobject]@{ layout = 'ssh'; target = 'devbox'; path = 'C:\src' }
        Resolve-DTStartupAction -State $s -Layouts $Layouts | Should -BeLike 'new-tab -p SSH --title devbox * -d C:\src ssh.exe devbox ; *'
        Resolve-DTStartupAction -State ([pscustomobject]@{ startup = $null }) -Layouts $Layouts | Should -BeNullOrEmpty
        Resolve-DTStartupAction -State ([pscustomobject]@{ theme = 'outrun' }) -Layouts $Layouts | Should -BeNullOrEmpty
    }

    It 'only uses profiles the kit defines' {
        $names = (Read-DTJson (Join-Path $Root 'terminal\settings.json')).profiles.list.name
        foreach ($l in $Layouts.Values) { foreach ($s in $l.steps) { if ($s.Contains('profile')) { $names | Should -Contain $s.profile } } }
    }
}

Describe 'Set-TerminalStartup' {
    BeforeAll {
        # State and Terminal's settings both live under %LOCALAPPDATA%.
        $script:realLocalAppData = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $TestDrive 'startup'
        $dir = New-Item -ItemType Directory -Force (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState')
        $script:wt = Join-Path $dir 'settings.json'
        Set-Content $wt '{ "profiles": { "list": [] } }'
    }
    AfterAll { $env:LOCALAPPDATA = $realLocalAppData }

    It 'changes nothing with -WhatIfOnly' {
        Set-TerminalStartup hub -Path $TestDrive -WhatIfOnly 6>$null
        (Get-DTState).startup | Should -BeNullOrEmpty
        (Read-DTJson $wt).Contains('startupActions') | Should -BeFalse
    }
    It 'saves the choice, writes it to Terminal''s settings, and resets it' {
        Set-TerminalStartup Hub -Path $TestDrive 6>$null
        (Get-DTState).startup.layout | Should -Be 'hub'
        (Read-DTJson $wt).startupActions | Should -Match 'claude agents ; .* s -Here'
        Sync-TerminalSettings 6>$null
        (Read-DTJson $wt).startupActions | Should -Match 'claude agents' -Because 'a sync keeps the choice'
        Uninstall-TerminalSettings 6>$null
        (Read-DTJson $wt).Contains('startupActions') | Should -BeFalse
        Set-TerminalStartup -Reset 6>$null
        (Get-DTState).startup | Should -BeNullOrEmpty
        (Read-DTJson $wt).startupActions | Should -Match 'PowerShell'
    }
    It 'refuses an unknown layout, a missing or odd host, and a missing folder' {
        { Set-TerminalStartup nope } | Should -Throw '*Unknown layout*'
        { Set-TerminalStartup ssh } | Should -Throw '*needs a host*'
        { Set-TerminalStartup ssh 'a; b' } | Should -Throw '*isn''t a host name*'
        { Set-TerminalStartup hub -Path (Join-Path $TestDrive 'missing') } | Should -Throw '*No such folder*'
    }
}

Describe 'Get-SshHost' {
    BeforeAll {
        $ssh = Join-Path $TestDrive '.ssh'
        $script:config = Join-Path $ssh 'config'
        New-Item -ItemType Directory -Path (Join-Path $ssh 'config.d') -Force | Out-Null
        Set-Content (Join-Path $ssh 'config') @'
# comment
Host devbox
  HostName 192.0.2.10
Host=vps web
Host *.internal !bastion
Host *
  ServerAliveInterval 30
Include config.d/*.conf
Host devbox
'@
        Set-Content (Join-Path $ssh 'config.d\work.conf') "Host work-box`n  User me"
    }

    It 'lists each host once, in order, with included files and without patterns' {
        Get-SshHost -Path $config | Should -Be @('devbox', 'vps', 'web', 'work-box')
    }
    It 'returns nothing when there is no config' {
        Get-SshHost -Path (Join-Path $TestDrive 'missing') | Should -BeNullOrEmpty
    }
}

Describe 'New-DTSshProfileGuid' {
    It 'is a stable version 5 GUID per host, whatever the case' {
        $g = New-DTSshProfileGuid 'Devbox'
        $g | Should -Match '^\{[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\}$'
        New-DTSshProfileGuid 'devbox' | Should -Be $g
        New-DTSshProfileGuid 'vps' | Should -Not -Be $g
    }
    It 'recognises only the profiles it generated' {
        $ours = [ordered]@{ guid = (New-DTSshProfileGuid 'box'); commandline = 'ssh.exe box' }
        Get-DTSshProfileHost $ours | Should -Be 'box'
        Get-DTSshProfileHost ([ordered]@{ guid = '{aaaaaaaa-0000-0000-0000-000000000001}'; commandline = 'ssh.exe box' }) | Should -BeNullOrEmpty
    }
}

Describe 'Agent worktrees' -Skip:(-not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
    BeforeAll {
        $script:start = Get-Location
        $script:repo = Join-Path $TestDrive 'app'
        New-Item -ItemType Directory -Path $repo | Out-Null
        Set-Location $repo
        git init -q -b main 2>$null
        git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
    }
    AfterAll { Set-Location $start }

    It 'parses git worktree list' {
        $list = ConvertFrom-DTWorktreeList @(
            'worktree C:/src/app', 'HEAD 1111', 'branch refs/heads/main', '',
            'worktree C:/src/app.worktrees/fix', 'HEAD 2222', 'branch refs/heads/feature/fix', '',
            'worktree C:/src/app.worktrees/detached', 'HEAD 3333', 'detached', '')
        $list.Count | Should -Be 3
        $list[0].Main | Should -BeTrue
        $list[1].Branch | Should -Be 'feature/fix'
        $list[1].Path | Should -Be 'C:\src\app.worktrees\fix'
        $list[2].Branch | Should -BeNullOrEmpty
    }

    It 'creates a worktree next to the repository, then removes it and its merged branch' {
        Set-Location $repo
        New-AgentWorktree feature/login -Here -NoAgent 2>$null
        $dir = Join-Path $TestDrive 'app.worktrees\feature-login'
        (Get-Location).Path | Should -Be $dir
        (Get-AgentWorktree | Where-Object Branch -eq 'feature/login').Path | Should -Be $dir

        Set-Location $repo
        New-AgentWorktree feature/login -Here -NoAgent 2>$null
        (Get-Location).Path | Should -Be $dir -Because 'an existing worktree is reused'

        Remove-AgentWorktree feature/login 6>$null 2>$null
        $dir | Should -Not -Exist
        Join-Path $TestDrive 'app.worktrees' | Should -Not -Exist
        git -C $repo branch --list feature/login | Should -BeNullOrEmpty
    }

    It 'keeps a branch that isn''t merged' {
        Set-Location $repo
        New-AgentWorktree spike -Here -NoAgent 2>$null
        git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m wip
        Set-Location $repo
        Remove-AgentWorktree spike 6>$null 2>$null
        git -C $repo branch --list spike | Should -Not -BeNullOrEmpty
    }
}

Describe 'Set-DTClaudeCode' {
    BeforeEach { $script:path = Join-Path $TestDrive "$([guid]::NewGuid())\settings.json" }

    It 'adds the themed status line and the terminal bell, keeping other settings' {
        New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
        Set-Content $path '{ "model": "opus", "permissions": { "allow": [ "Bash(ls)" ] } }'
        Set-DTClaudeCode -Path $path 6>$null
        $s = Read-DTJson $path
        $s.model | Should -Be 'opus'
        $s.permissions.allow | Should -Be @('Bash(ls)')
        $s.statusLine.command | Should -Match '^oh-my-posh claude --config ".+/prompt/claude\.omp\.json"$'
        $s.preferredNotifChannel | Should -Be 'terminal_bell'
        Get-ChildItem (Split-Path $path) -Filter '*.bak-*' | Should -HaveCount 1
    }
    It 'leaves a status line and notification channel of the user''s own' {
        New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
        Set-Content $path '{ "statusLine": { "type": "command", "command": "mine.sh" }, "preferredNotifChannel": "auto" }'
        $before = Get-Content $path -Raw
        Set-DTClaudeCode -Path $path 6>$null
        Get-Content $path -Raw | Should -Be $before
    }
    It 'creates the file if there is none, and writes nothing with -DryRun' {
        Set-DTClaudeCode -Path $path -DryRun 6>$null
        $path | Should -Not -Exist
        Set-DTClaudeCode -Path $path 6>$null
        (Read-DTJson $path).preferredNotifChannel | Should -Be 'terminal_bell'
    }
}
