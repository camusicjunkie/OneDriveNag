function Get-ODSyncDiagnostic {
    <#
    .SYNOPSIS
        Reads the sync counters worth reporting from OneDrive's SyncDiagnostics.log.
    .DESCRIPTION
        Microsoft doesn't document this file, so nothing here decides whether to prompt. Only the
        counters listed in the function are returned; the file also holds user, device and tenant
        details, which are never read out. logStatus is Read, Missing, Unrecognised or Unreadable, so
        "no problems" can be told apart from "no data". Never throws.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # Full path to SyncDiagnostics.log
        [Parameter(Mandatory)]
        [string] $Path
    )

    $counters = 'syncProgressState', 'filesToUpload', 'filesToDownload', 'numFileFailedUploads', 'numFileFailedDownloads',
        'numUploadErrorsReported', 'numDownloadErrorsReported', 'syncStallDetected', 'uptimeSecs'

    try {
        if (-not (Test-Path -Path $Path)) { return @{ logStatus = 'Missing' } }

        $result = @{}
        foreach ($line in Get-Content -Path $Path -TotalCount 1000 -ErrorAction Stop) {
            if ($line -match '^\s*(\w+)\s*=\s*(-?\d+)\s*$') {
                # The file repeats some names in another case; the first one wins
                $name = $counters | Where-Object { $_ -eq $Matches[1] }
                if ($name -and -not $result.ContainsKey($name)) { $result[$name] = [long]$Matches[2] }
            }
            elseif ($line -match '^\s*UtcNow:\s*(\S+)' -and -not $result.ContainsKey('logAgeMinutes')) {
                $written = [DateTimeOffset]::MinValue
                if ([DateTimeOffset]::TryParse($Matches[1], [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$written)) {
                    $result['logAgeMinutes'] = [long][Math]::Round(([DateTimeOffset]::UtcNow - $written).TotalMinutes)
                }
            }
        }

        $found = @($result.Keys | Where-Object { $_ -ne 'logAgeMinutes' }).Count
        $result['logStatus'] = if ($found -gt 0) { 'Read' } else { 'Unrecognised' }
        return $result
    }
    catch { return @{ logStatus = 'Unreadable'; error = $_.Exception.Message } }
}
