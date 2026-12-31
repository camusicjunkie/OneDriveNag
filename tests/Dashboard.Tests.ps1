# The stages the dashboard names are checked in Write-ODNagEvent.Tests.ps1
Describe 'Splunk dashboard' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\source\private\Get-ODSyncDiagnostic.ps1')
        $script:text = Get-Content -Raw (Join-Path $PSScriptRoot '..\splunk\OneDriveNag.xml')
        $script:xml = [xml]$script:text
        $script:queries = $script:xml.SelectNodes('//query') | ForEach-Object { $_.InnerText }
    }

    It 'has searches' {
        $script:queries | Should -Not -BeNullOrEmpty
    }

    It 'writes every literal $ as $$, so Splunk does not wait for a token that is never set' {
        $tokens = foreach ($field in $script:xml.SelectNodes('//input')) {
            if ($field.type -eq 'time') { "$($field.token).earliest"; "$($field.token).latest" } else { $field.token }
        }
        $rest = $script:text.Replace('$$', '')
        foreach ($token in $tokens) { $rest = $rest.Replace("`$$token`$", '') }
        $rest -split '\r?\n' -like '*$*' | Should -BeNullOrEmpty
    }

    It 'reads only sync fields that Get-ODSyncDiagnostic returns, in the same letter case' {
        $query = $script:queries -like '*stage="SyncDiagnostics"*'
        $fields = [regex]::Matches($query, 'latest\((\w+)\)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne '_time' }
        $fields | Should -Not -BeNullOrEmpty

        # A log holding every field the dashboard reads: whatever the function leaves out is a field it never reports
        $log = Join-Path $TestDrive 'SyncDiagnostics.log'
        @('Sync Diagnostics - Sync Progress', 'timeUtc = 2026-01-01T00:00:00.0000000Z') + ($fields -replace '$', ' = 1') | Set-Content $log
        $returned = (Get-ODSyncDiagnostic -Path $log).Keys

        $fields | Where-Object { $_ -cnotin $returned } | Should -BeNullOrEmpty
    }
}
