function Resolve-ODHealthState {
    <#
    .SYNOPSIS
        Reads the health state and works out whether an offline client needs a sign-in.
    .DESCRIPTION
        OneDrive shows an expired sign-in and a lost connection the same way: as "Offline". When the
        client is offline this waits and reads again, so a brief drop doesn't count. If it is still
        offline while the sign-in service is reachable, the state is NeedsReauth. Otherwise it stays
        Unknown. Detail says which. Any other state is returned as read, without waiting.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        # Full path to ODSyncUtil.exe
        [Parameter(Mandatory)]
        [string] $ExePath,

        # OpenID configuration address of the sign-in service; empty leaves an offline client Unknown
        [string] $SignInUri = '',

        # Seconds to wait before reading an offline client again
        [int] $RecheckSeconds = 60
    )

    $health = Get-ODHealthState -ExePath $ExePath
    if (-not $health.Offline -or [string]::IsNullOrWhiteSpace($SignInUri)) { return $health }

    Start-Sleep -Seconds $RecheckSeconds
    $health = Get-ODHealthState -ExePath $ExePath
    if (-not $health.Offline) { return $health }

    if (Test-ODSignInReachable -Uri $SignInUri) {
        return [pscustomobject]@{ State = 'NeedsReauth'; Detail = "$($health.Detail) (offline, sign-in service reachable)"; Offline = $true }
    }
    return [pscustomobject]@{ State = 'Unknown'; Detail = "$($health.Detail) (offline, sign-in service not reachable)"; Offline = $true }
}
