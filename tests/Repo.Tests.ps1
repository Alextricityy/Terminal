#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0' }

BeforeDiscovery {
    $root = Split-Path -Parent $PSScriptRoot
    $script:ScriptFiles = Get-ChildItem $root -Recurse -File -Include *.ps1, *.psm1, *.psd1 |
        Where-Object FullName -notmatch '\\(\.git|node_modules)\\' |
        ForEach-Object { @{ Name = $_.FullName.Substring($root.Length + 1); Path = $_.FullName } }
    $script:ThemeNames = Get-ChildItem (Join-Path $root 'themes') -Filter *.json | ForEach-Object { @{ Name = $_.BaseName } }
    # Every compilable shader (each theme's generated pair, and the old names kept for compatibility).
    $script:Shaders = Get-ChildItem (Join-Path $root 'terminal') -File | Where-Object Extension -eq '.hlsl' | ForEach-Object Name
}

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $Root 'lib\DevTerminal') -Force
}

Describe 'Scripts' {
    It '<Name> parses' -TestCases $ScriptFiles {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }

    It 'pass PSScriptAnalyzer' -Skip:(-not (Get-Module -ListAvailable PSScriptAnalyzer)) {
        $settings = Join-Path $Root 'PSScriptAnalyzerSettings.psd1'
        $findings = $ScriptFiles | ForEach-Object { Invoke-ScriptAnalyzer -Path $_.Path -Settings $settings } |
            ForEach-Object { "$(Split-Path -Leaf $_.ScriptPath):$($_.Line) $($_.RuleName): $($_.Message)" }
        $findings | Should -BeNullOrEmpty
    }

    It 'contain no machine-specific user paths' {
        $hits = Get-ChildItem $Root -Recurse -File -Include *.ps1, *.psm1, *.json, *.md, *.hlsl, *.hlsli, *.py, *.yml |
            Where-Object FullName -notmatch '\\\.git\\' |
            Select-String -Pattern '[A-Za-z]:\\Users\\(?!you\b|<)[A-Za-z]' |
            ForEach-Object { "$($_.Filename):$($_.LineNumber)" }
        $hits | Should -BeNullOrEmpty
    }
}

Describe 'Profile' {
    It 'runs git on the first call, through the lazy posh-git wrapper' -Skip:(-not (Get-Module -ListAvailable posh-git) -or -not (Get-Command git -CommandType Application -ErrorAction SilentlyContinue)) {
        # The wrapper must remove itself before posh-git loads (posh-git runs
        # `git --version`), and cope with Git for Windows' two git.exe on PATH.
        $profilePath = Join-Path $Root 'profile\profile.ps1'
        $out = pwsh -NoLogo -NoProfile -Command ". '$profilePath' *> `$null; git --version 3>&1 2>&1; (Get-Command git).CommandType"
        $out[0] | Should -Match '^git version'
        $out[-1] | Should -Be 'Application'
        @($out).Count | Should -Be 2 -Because 'there should be no warnings or errors'
    }

    It 'has no shortcut function hidden by a built-in alias' {
        # Built-in aliases win over functions, so a profile function sharing a
        # built-in alias name (gc, gp, gl, ni, ...) never runs unless the
        # profile removes that alias first.
        $builtin = pwsh -NoLogo -NoProfile -Command 'Get-Alias | ForEach-Object Name'
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Root 'profile\profile.ps1'), [ref]$null, [ref]$null)

        $functions = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true).Name
        $removed = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.ForEachStatementAst] }, $true) |
            Where-Object { $_.Body.Extent.Text -match 'Alias:' } |
            ForEach-Object { $_.Condition.FindAll({ $args[0] -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true).Value }

        $shadowed = $functions | Where-Object { $_ -in $builtin -and $_ -notin $removed }
        $shadowed | Should -BeNullOrEmpty
    }
}

Describe 'Theme <Name>' -ForEach $ThemeNames {
    BeforeAll {
        $script:t = Read-DTJson (Join-Path $Root "themes\$Name.json")
        $script:ref = Read-DTJson (Join-Path $Root 'themes\outrun.json')
        $script:schemeKeys = 'background', 'foreground', 'cursorColor', 'selectionBackground',
            'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white',
            'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan', 'brightWhite'
    }

    It 'has a complete main scheme' {
        foreach ($k in $schemeKeys) { $t.terminal.main.Contains($k) | Should -BeTrue -Because "main needs $k" }
    }
    It 'gives every role other than main its own background' {
        foreach ($role in Get-DTRoles | Where-Object { $_ -ne 'main' }) {
            $t.terminal[$role].background | Should -Not -BeNullOrEmpty -Because "$role needs a background"
        }
    }
    It 'has a tab colour for admin, remote and agent that white tab titles read on' {
        $lum = { param($hex) $c = 1, 3, 5 | ForEach-Object { $v = [Convert]::ToInt32($hex.Substring($_, 2), 16) / 255; if ($v -le 0.04045) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }
                 0.2126 * $c[0] + 0.7152 * $c[1] + 0.0722 * $c[2] }
        foreach ($role in 'admin', 'remote', 'agent') {
            $t.tabs[$role] | Should -Match '^#[0-9A-Fa-f]{6}$'
            (1.05 / ((& $lum $t.tabs[$role]) + 0.05)) | Should -BeGreaterOrEqual 4.5 -Because "$role's tab title must stay readable"
        }
    }
    It 'has a window theme: window, tab row and tabs, in Terminal''s colour values' {
        foreach ($part in 'window', 'tabRow', 'tab') { $t.chrome.Contains($part) | Should -BeTrue }
        foreach ($v in $t.chrome.tabRow.Values + $t.chrome.tab.Values + $t.chrome.window.frame + $t.chrome.window.unfocusedFrame) {
            $v | Should -Match '^(#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?|terminalBackground|accent|always|hover|never|activeOnly)$'
        }
    }
    It 'defines the same prompt, syntax and fzf keys as Outrun' {
        @($t.prompt.PSBase.Keys | Sort-Object) | Should -Be @($ref.prompt.PSBase.Keys | Sort-Object)
        @($t.syntax.PSBase.Keys | Sort-Object) | Should -Be @($ref.syntax.PSBase.Keys | Sort-Object)
        @($t.fzf.PSBase.Keys | Sort-Object) | Should -Be @($ref.fzf.PSBase.Keys | Sort-Object)
    }
    It 'names a bat theme' {
        $t.bat | Should -Not -BeNullOrEmpty
    }
    It 'has a text shadow: a #RRGGBB colour and an opacity from 0 to 1' {
        $t.shadow.color | Should -Match '^#[0-9A-Fa-f]{6}$'
        $t.shadow.opacity | Should -BeGreaterOrEqual 0
        $t.shadow.opacity | Should -BeLessOrEqual 1
    }
    It 'uses #RRGGBB colours throughout' {
        $hex = '^#[0-9A-Fa-f]{6}$'
        foreach ($section in @($t.terminal.Values) + $t.prompt, $t.syntax, $t.fzf) {
            foreach ($v in $section.Values) { $v | Should -Match $hex }
        }
    }
    It 'has its background images' {
        Join-Path $Root "themes\$($t.background.animated)" | Should -Exist
        Join-Path $Root "themes\$($t.background.static)" | Should -Exist
    }
    It 'only lists real colours as accents' {
        foreach ($a in $t.accents) { $schemeKeys | Should -Contain $a }
    }
}

Describe 'Generated and checked files' {
    It 'prompt/dev.omp.json palettes match themes/*.json' {
        { & (Join-Path $Root 'tools\Build-Themes.ps1') -Check 6>$null } | Should -Not -Throw
    }
    It 'every theme meets its contrast requirements' -Skip:(-not $IsWindows) {
        { & (Join-Path $Root 'tools\Test-Contrast.ps1') -All -Strict | Out-Null } | Should -Not -Throw
    }
    It 'the <_> shader compiles for ps_4_0' -Skip:(-not $IsWindows) -ForEach $Shaders {
        $r = & (Join-Path $Root 'tools\Test-Shader.ps1') (Join-Path $Root "terminal\$_")
        $r.Messages | Should -BeNullOrEmpty
        $r.Success | Should -BeTrue
    }
    It 'terminal/settings.json only binds keys to actions it defines' {
        $base = Read-DTJson (Join-Path $Root 'terminal\settings.json')
        foreach ($k in $base.keybindings) { $base.actions.id | Should -Contain $k.id }
    }
}
