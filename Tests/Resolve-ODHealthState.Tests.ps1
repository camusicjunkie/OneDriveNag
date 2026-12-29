BeforeAll {
    foreach ($file in 'Invoke-ODSyncUtil', 'Get-ODHealthState', 'Test-ODSignInReachable', 'Resolve-ODHealthState') {
        . (Join-Path $PSScriptRoot "..\Source\Private\$file.ps1")
    }
}

Describe 'Resolve-ODHealthState' {
    BeforeEach {
        $script:roots = @{
            Offline = '[{"ServiceName":"Business1","CurrentState":5,"CurrentStateString":"Unknown (5)","Label":"Offline"}]'
            Closed  = '[{"ServiceName":"Business1","CurrentState":5,"CurrentStateString":"Unknown (5)","Label":"Start OneDrive"}]'
            Synced  = '[{"ServiceName":"Business1","CurrentState":0,"CurrentStateString":"Synced","Label":"OneDrive"}]'
        }
        $script:reads = @('Offline')    # one entry per ODSyncUtil call; the last repeats
        $script:readIndex = 0
        $script:reachable = $true
        Mock Invoke-ODSyncUtil {
            $read = $script:reads[[Math]::Min($script:readIndex, $script:reads.Count - 1)]
            $script:readIndex++
            [pscustomobject]@{ ExitCode = 0; Output = $script:roots[$read] }
        }
        Mock Test-ODSignInReachable { $script:reachable }
        Mock Start-Sleep {}
    }

    It 'returns <Want> when the reads are <Reads> and the sign-in service reachable is <Reachable>' -ForEach @(
        @{ Reads = @('Offline', 'Offline'); Reachable = $true; Want = 'NeedsReauth'; Detail = 'sign-in service reachable'; Sleeps = 1; Checks = 1 }
        @{ Reads = @('Offline', 'Offline'); Reachable = $false; Want = 'Unknown'; Detail = 'sign-in service not reachable'; Sleeps = 1; Checks = 1 }
        @{ Reads = @('Offline', 'Synced'); Reachable = $true; Want = 'Healthy'; Detail = 'Synced'; Sleeps = 1; Checks = 0 }
        @{ Reads = @('Synced'); Reachable = $true; Want = 'Healthy'; Detail = 'Synced'; Sleeps = 0; Checks = 0 }
        @{ Reads = @('Closed'); Reachable = $true; Want = 'Unknown'; Detail = 'Start OneDrive'; Sleeps = 0; Checks = 0 }
    ) {
        $script:reads = $Reads
        $script:reachable = $Reachable

        $health = Resolve-ODHealthState -ExePath 'x.exe' -SignInUri 'https://signin.example'

        $health.State | Should -Be $Want
        $health.Detail | Should -Match $Detail
        Should -Invoke Start-Sleep -Times $Sleeps -Exactly
        Should -Invoke Test-ODSignInReachable -Times $Checks -Exactly
    }

    It 'leaves an offline client Unknown, without waiting, when there is no SignInUri' {
        $health = Resolve-ODHealthState -ExePath 'x.exe'

        $health.State | Should -Be 'Unknown'
        Should -Invoke Start-Sleep -Times 0 -Exactly
        Should -Invoke Test-ODSignInReachable -Times 0 -Exactly
    }
}
