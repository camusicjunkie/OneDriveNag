BeforeAll {
    . (Join-Path $PSScriptRoot '..\Source\Private\Get-ODSyncDiagnostic.ps1')
}

Describe 'Get-ODSyncDiagnostic' {
    BeforeEach {
        $script:log = Join-Path $TestDrive 'SyncDiagnostics.log'
        Remove-Item $script:log -ErrorAction SilentlyContinue
        $script:sample = @'
Sync Diagnostics - Sync Progress
SyncProgressState: 16777216

Diagnostic Report
UtcNow: {0}
================
FilesToDownload = 5
FilesToUpload = 3
cid = 7ff397bd-b182-4d37-b663-8302c344beb0
device = PC-SECRET
filesToDownload = 1
numFileFailedDownloads = 0
numFileFailedUploads = 2
numDownloadErrorsReported = 0
numUploadErrorsReported = 4
syncProgressState = 16777216
syncStallDetected = 0
timeUtc = {0}
uptimeSecs = 13770
username = DOMAIN\user-SECRET
'@
    }

    It 'returns the counters and the age of the report' {
        $script:sample -f [DateTime]::UtcNow.AddMinutes(-90).ToString('o') | Set-Content $script:log

        $result = Get-ODSyncDiagnostic -Path $script:log

        $result['logStatus'] | Should -Be 'Read'
        $result['numFileFailedUploads'] | Should -Be 2
        $result['numUploadErrorsReported'] | Should -Be 4
        $result['syncProgressState'] | Should -Be 16777216
        $result['uptimeSecs'] | Should -Be 13770
        $result['logAgeMinutes'] | Should -BeIn 89, 90, 91
    }

    It 'takes the first when the file has both FilesToDownload and filesToDownload' {
        $script:sample -f '2026-12-29T10:00:35.0000000Z' | Set-Content $script:log
        (Get-ODSyncDiagnostic -Path $script:log)['FilesToDownload'] | Should -Be 5
    }

    It 'returns nothing that identifies the user or device' {
        $script:sample -f '2026-12-29T10:00:35.0000000Z' | Set-Content $script:log
        $result = Get-ODSyncDiagnostic -Path $script:log
        $result.Keys | Should -Not -Contain 'username'
        $result.Keys | Should -Not -Contain 'device'
        $result.Keys | Should -Not -Contain 'cid'
        $result.Values -join ' ' | Should -Not -Match 'SECRET'
    }

    It 'reports a missing file' {
        (Get-ODSyncDiagnostic -Path $script:log)['logStatus'] | Should -Be 'Missing'
    }

    It 'reports a file with none of the counters as unrecognised' {
        'something else' | Set-Content $script:log
        (Get-ODSyncDiagnostic -Path $script:log)['logStatus'] | Should -Be 'Unrecognised'
    }

    It 'reports a file it cannot read, and does not throw' {
        'x' | Set-Content $script:log
        Mock Get-Content { throw 'file locked' }
        $result = Get-ODSyncDiagnostic -Path $script:log
        $result['logStatus'] | Should -Be 'Unreadable'
        $result['error'] | Should -Be 'file locked'
    }
}
