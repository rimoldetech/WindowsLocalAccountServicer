# PSScriptAnalyzer settings for WLAS. CI fails on any Warning or Error that is not
# excluded here, and every exclusion says why.
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # The interactive menu draws coloured text with Write-Host on purpose. CLI
        # and RMM output never uses it: it goes through Write-Output (UX-6).
        'PSAvoidUsingWriteHost'

        # RMM tools can only pass plain strings, so -Password, -PasswordBase64 and
        # friends are strings. -SecurePassword, -PasswordFile and -PasswordEnvVar
        # exist for callers that can do better, and the README says so (SEC-2).
        'PSAvoidUsingPlainTextForPassword'
        'PSAvoidUsingUsernameAndPasswordParams'

        # The LocalAccounts cmdlets need a SecureString. A supplied or generated
        # password has to be converted at some point; WLAS does it right before the
        # cmdlet call and nowhere else.
        'PSAvoidUsingConvertToSecureStringWithPlainText'

        # WLAS implements -WhatIf/-DryRun and -Confirm itself (Get-WlasGate), so a
        # dry run prints one [DRYRUN] line per change in every output format. The
        # analyzer cannot see that through $Script:WlasCmdlet.
        'PSShouldProcess'

        # Every action function takes the same parameters so the dispatcher can
        # splat one table into all of them; not every action needs all of them.
        'PSReviewUnusedParameter'
    )
}
