@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Nothing here is run by hand, so -WhatIf and -Confirm would never be used
        'PSUseShouldProcessForStateChangingFunctions'
        # Logging drops an event rather than throw, so the last catch in the chain is empty on purpose
        'PSAvoidUsingEmptyCatchBlock'
    )
    # The scheduled task runs Windows PowerShell 5.1
    Rules        = @{
        PSUseCompatibleSyntax   = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
        PSUseCompatibleCommands = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseCompatibleTypes    = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
    }
}
