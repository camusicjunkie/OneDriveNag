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

    $counters = 'syncProgressState', 'FilesToUpload', 'FilesToDownload', 'numFileFailedUploads', 'numFileFailedDownloads',
        'numUploadErrorsReported', 'numDownloadErrorsReported', 'syncStallDetected', 'uptimeSecs'

    try {
        if (-not (Test-Path -Path $Path)) { return @{ logStatus = 'Missing' } }

        $lines = @(Get-Content -Path $Path -ErrorAction Stop)

        # The file has both FilesToDownload and filesToDownload, and ConvertFrom-StringData stops on a
        # repeated name, so keep the first of each. It also reads a backslash as an escape.
        $pairs = $lines -like '* = *' | Group-Object { $_.Split('=')[0].Trim() } | ForEach-Object { $_.Group[0] }
        if (-not $pairs) { return @{ logStatus = 'Unrecognised' } }
        $values = ($pairs -join "`n").Replace('\', '\\') | ConvertFrom-StringData

        $result = @{}
        foreach ($name in $counters) {
            if ($values.ContainsKey($name)) { $result[$name] = $values[$name] -as [long] }
        }
        $result['logStatus'] = if ($result.Count -gt 0) { 'Read' } else { 'Unrecognised' }

        $written = $values['timeUtc'] -as [DateTimeOffset]
        if ($written) { $result['logAgeMinutes'] = [long]([DateTimeOffset]::UtcNow - $written).TotalMinutes }
        return $result
    }
    catch { return @{ logStatus = 'Unreadable'; error = $_.Exception.Message } }
}
