BeforeAll {
    . (Join-Path $PSScriptRoot '..\source\private\Invoke-ODSyncUtil.ps1')
}

Describe 'Invoke-ODSyncUtil' {
    It 'passes only -q, so the crashing quota lookup is skipped' {
        Mock Test-Path { $true }
        function MockODSyncUtil {
            "args=$($args -join ',')"
            $global:LASTEXITCODE = 0
        }

        (Invoke-ODSyncUtil -ExePath 'MockODSyncUtil').Output | Should -Be 'args=-q'
    }
}
