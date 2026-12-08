#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

# The shell commands: layouts, SSH, agent worktrees, and the installer's
# Claude Code step. Everything runs against temp files and a temp repository.

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $Root 'lib\DevTerminal') -Force
    $script:Layouts = Get-DTLayout
}

Describe 'Layouts' {
    It 'every layout opens a tab first, and names real split directions and focus moves' {
        foreach ($name in $Layouts.Keys) {
            $steps = @($Layouts[$name].steps)
            $steps[0].Contains('split') | Should -BeFalse -Because "$name's first step opens the tab"
            $steps[0].Contains('focus') | Should -BeFalse
            foreach ($s in $steps | Select-Object -Skip 1) {
                if ($s.Contains('focus')) { $s.focus | Should -BeIn 'left', 'right', 'up', 'down' }
                else { $s.split | Should -BeIn 'right', 'down' }
            }
        }
    }

    It 'turns a layout into wt arguments, every pane in the directory' {
        ConvertTo-DTLayoutArgument -Layout $Layouts.agents -Directory 'C:\src\app' | Should -Be @(
            '-w', '0',
            'new-tab', '-p', 'Claude Code', '--title', 'agents', '--suppressApplicationTitle', '-d', 'C:\src\app', ';',
            'split-pane', '-V', '--size', '0.5', '-p', 'Claude Code', '-d', 'C:\src\app', ';',
            'split-pane', '-H', '--size', '0.35', '-p', 'PowerShell', '-d', 'C:\src\app', 'pwsh.exe', '-NoLogo', '-NoExit', '-Command', 'lazygit', ';',
            'move-focus', 'left')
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
        $a.actions[1].action | Should -Be 'splitPane'
        $a.actions[1].split | Should -Be 'right'
        $a.actions[2].commandline | Should -Be 'pwsh.exe -NoLogo -NoExit -Command lazygit'
        $a.actions[3].Keys | Should -Be @('action', 'direction') -Because 'focus moves carry only a direction'
        $a.actions[3].direction | Should -Be 'left'
    }

    It 'only uses profiles the kit defines' {
        $names = (Read-DTJson (Join-Path $Root 'terminal\settings.json')).profiles.list.name
        foreach ($l in $Layouts.Values) { foreach ($s in $l.steps) { if ($s.Contains('profile')) { $names | Should -Contain $s.profile } } }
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
