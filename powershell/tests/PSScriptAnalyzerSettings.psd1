# PSScriptAnalyzer settings for profile.ps1, Install-Profile.ps1, and the tests.
# Each excluded rule is excluded on purpose:
@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # The prompt and the installer's last line write to the console by design.
        'PSAvoidUsingWriteHost'
        # $ProfileSource, $ProfileVersion, $ProfileLoadMs, $ProfileCompletionTools
        # are meant to be read from the prompt.
        'PSAvoidGlobalVars'
        # Completer script blocks must accept PowerShell's fixed parameter list,
        # whether or not they use every parameter.
        'PSReviewUnusedParameter'
        # A profile assigns preference variables ($MaximumHistoryCount,
        # $OutputEncoding) that are read by PowerShell, not by the script.
        'PSUseDeclaredVarsMoreThanAssignments'
        # Short Linux-style names (ll, grep, df...) are the point of the profile.
        'PSUseApprovedVerbs'
        'PSUseSingularNouns'
        # Tests define small helper functions and mocks.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
