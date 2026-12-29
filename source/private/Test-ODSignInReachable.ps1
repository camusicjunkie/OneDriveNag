function Test-ODSignInReachable {
    <#
    .SYNOPSIS
        Returns $true when Microsoft's sign-in service answers with its real configuration document.
    .DESCRIPTION
        Uses the user's own proxy settings. Checking the content, not just for an answer, keeps a
        proxy error or a Wi-Fi login page from counting as reachable. Any failure is $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # OpenID configuration address of the cloud the tenant signs in to
        [Parameter(Mandatory)]
        [string] $Uri,

        # Seconds before the request gives up
        [int] $TimeoutSeconds = 10
    )

    # The progress bar would be console output
    $ProgressPreference = 'SilentlyContinue'
    try {
        $configuration = Invoke-RestMethod -Uri $Uri -TimeoutSec $TimeoutSeconds -UseBasicParsing -ErrorAction Stop
        return -not [string]::IsNullOrWhiteSpace($configuration.authorization_endpoint)
    }
    catch { return $false }
}
