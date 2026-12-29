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

        # Keep only the wanted lines, matching case: the file has both FilesToDownload and
        # filesToDownload, and ConvertFrom-StringData stops on a repeated name
        $wanted = $lines -cmatch "^\s*($($counters -join '|'))\s*=\s*-?\d+\s*$"
        if (-not $wanted) { return @{ logStatus = 'Unrecognised' } }

        $result = @{ logStatus = 'Read' }
        $values = $wanted -join "`n" | ConvertFrom-StringData
        foreach ($name in $values.Keys) { $result[$name] = [long]$values[$name] }

        $written = [DateTimeOffset]::MinValue
        $utcNow = "$($lines -match '^\s*UtcNow:' | Select-Object -First 1)" -replace '^\s*UtcNow:\s*'
        if ([DateTimeOffset]::TryParse($utcNow, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$written)) {
            $result['logAgeMinutes'] = [long][Math]::Round(([DateTimeOffset]::UtcNow - $written).TotalMinutes)
        }
        return $result
    }
    catch { return @{ logStatus = 'Unreadable'; error = $_.Exception.Message } }
}
