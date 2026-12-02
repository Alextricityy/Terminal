# PSScriptAnalyzer settings, used by CI and tests/Lint.Tests.ps1.
# All default rules run except these, which don't fit an interactive setup kit:
@{
    ExcludeRules = @(
        # The installer and theme switcher talk to a person at a console.
        'PSAvoidUsingWriteHost'
        # Install-/Set- helpers take -DryRun instead of -WhatIf/-Confirm.
        'PSUseShouldProcessForStateChangingFunctions'
        # Names like Merge-TerminalSettings follow the domain ("settings", "colors").
        'PSUseSingularNouns'
        # Internal helpers have short header comments rather than full help.
        'PSProvideCommentHelp'
        # The profile sets $Global:Dev and $Global:DevTerminalRoot on purpose.
        'PSAvoidGlobalVars'
        # oh-my-posh's documented init is `oh-my-posh init pwsh | Invoke-Expression`.
        'PSAvoidUsingInvokeExpression'
        # Argument completer and key handler script blocks must declare positional
        # parameters they don't use.
        'PSReviewUnusedParameter'
        # Shorthand wrappers like `nx` pass @args straight through to npx.
        'PSAvoidUsingPositionalParameters'
    )
}
