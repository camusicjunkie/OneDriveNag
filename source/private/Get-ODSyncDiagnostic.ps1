function Get-ODSyncDiagnostic {
    <#
    .SYNOPSIS
        Reads the sync counters worth reporting from OneDrive's SyncDiagnostics.log.
    .DESCRIPTION
        Microsoft doesn't document this file, so nothing here decides whether to prompt. Only the
        counters listed in the function are returned; the file also holds user, device and tenant
        details, and file names, which are never read out.

        OneDrive writes two reports to this file, Sync Progress and Sync Verification, and each has
        counters the other lacks; reportType says which it was. logStatus is Read, Missing, Unrecognised
        or Unreadable, so "no problems" can be told apart from "no data". Never throws.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # Full path to SyncDiagnostics.log
        [Parameter(Mandatory)]
        [string] $Path
    )

    $counters = 'syncProgressState', 'FilesToUpload', 'FilesToDownload', 'numFileFailedUploads', 'numFileFailedDownloads',
        'numUploadErrorsReported', 'numDownloadErrorsReported', 'syncStallDetected', 'uptimeSecs',
        'LocalDiskItemNotInCloudCount', 'syncProblems', 'diskFilesLocked', 'diskFilesOverSizeLimit', 'subScopesExceedingQuota'

    try {
        if (-not (Test-Path -Path $Path)) { return @{ logStatus = 'Missing' } }

        $lines = @(Get-Content -Path $Path -ErrorAction Stop)

        # Converted one line at a time, because a repeated name in one block is an error and the file has
        # both FilesToDownload and filesToDownload. A backslash is an escape there; no counter has one.
        $values = $lines -like '* = *' -notlike '*\*' | ConvertFrom-StringData

        $result = @{}
        foreach ($name in $counters) {
            $value = $values.$name | Where-Object { $null -ne $_ } | Select-Object -First 1
            if ($null -ne $value) { $result[$name] = $value -as [long] }
        }
        $result['logStatus'] = if ($result.Count -gt 0) { 'Read' } else { 'Unrecognised' }

        $title = $lines -like 'Sync Diagnostics - *' | Select-Object -First 1
        if ($title) { $result['reportType'] = ($title -split ' - ')[1] }

        $written = ($values.timeUtc | Where-Object { $null -ne $_ } | Select-Object -First 1) -as [datetime]
        if ($written) { $result['logAgeMinutes'] = [long](New-TimeSpan -Start $written -End (Get-Date)).TotalMinutes }
        return $result
    }
    catch { return @{ logStatus = 'Unreadable'; error = $_.Exception.Message } }
}
