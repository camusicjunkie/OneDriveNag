function Start-ODClient {
    <#
    .SYNOPSIS
        The one way to start or background-start the OneDrive client, or open its sign-in window.
    .DESCRIPTION
        Default: launches OneDrive so it shows its sign-in UI. With -UserEmail the address is
        already filled in.
        -Background: starts the client hidden if it is not running, waits for the process to
        appear, then waits the settle time so the sync engine can register its roots. Returns
        whether the client is running; returns at once if it already is.
        -Reauth: opens OneDrive's sign-in window for an account that is already set up. When the
        link for that isn't registered, it shuts down a running client, waits up to 30 seconds for
        OneDrive.exe to exit, then starts it again.
        When OneDrive.exe cannot be found, event 1013 is logged, nothing is started and the
        result is $false.
    .NOTES
        For an expired sign-in, a restart brings up no window, and neither did the
        odopen://sync link when it was run with the client closed. After signing in through
        odopen://launch OneDrive says the account is already syncing. Syncing started again
        a few minutes later.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # Logger from New-ODNagLogger
        [Parameter(Mandatory)]
        [pscustomobject] $Logger,

        # Start the client hidden if needed and wait until it is running and settled
        [switch] $Background,

        # Open the sign-in window for an account whose sign-in has expired
        [switch] $Reauth,

        # Address to fill in on the sign-in window; ignored with -Background, -Reauth or when it has no @
        [string] $UserEmail = '',

        # With -Background: maximum seconds to wait for OneDrive.exe to appear
        [int] $TimeoutSeconds = 120,

        # With -Background: extra seconds after the process appears so the sync engine can register its roots
        [int] $SettleSeconds = 30
    )

    if ($Background -and (Test-ODClientRunning)) { return $true }

    $exe = Get-ODClientPath
    if ($null -eq $exe) {
        Write-ODNagEvent -Logger $Logger -Event 'ClientNotFound'
        return $false
    }

    if (-not $Background) {
        $link = if ($Reauth) {
            'odopen://launch'
        }
        elseif ($UserEmail -like '*@*') {
            # Microsoft's documented link for this. The @ stays as it is; everything else is escaped.
            'odopen://sync?useremail=' + [uri]::EscapeDataString($UserEmail).Replace('%40', '@')
        }
        else { $null }

        if ($link) {
            try {
                Start-Process -FilePath $link -ErrorAction Stop
                return $true
            }
            catch {
                # The link isn't registered on this PC, so OneDrive.exe is started below instead
            }
        }

        if ($Reauth -and (Test-ODClientRunning)) {
            Start-Process -FilePath $exe -ArgumentList '/shutdown' -Wait
            # Time is counted in sleeps, not read from the clock
            $waited = 0
            while ((Test-ODClientRunning) -and $waited -lt 30) {
                Start-Sleep -Seconds 1
                $waited++
            }
        }
        Start-Process -FilePath $exe
        return $true
    }

    Start-Process -FilePath $exe -ArgumentList '/background'
    $waited = 0
    while ($waited -lt $TimeoutSeconds) {
        if (Test-ODClientRunning) {
            Start-Sleep -Seconds $SettleSeconds
            return $true
        }
        Start-Sleep -Seconds 5
        $waited += 5
    }
    return $false
}
