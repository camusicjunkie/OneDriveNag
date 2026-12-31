BeforeAll {
    $source = Join-Path $PSScriptRoot '..\source'
    . (Join-Path $source 'private\Get-ODClientPath.ps1')
    . (Join-Path $source 'private\Test-ODClientRunning.ps1')
    . (Join-Path $source 'private\Write-ODNagEvent.ps1')
    . (Join-Path $source 'public\New-ODNagLogger.ps1')
    . (Join-Path $source 'private\Start-ODClient.ps1')

    $script:log = @{ Logger = (New-ODNagLogger -LogSource 'T' -FallbackLogPath 'x.log') }
}

Describe 'Start-ODClient' {
    BeforeEach {
        Mock Get-ODClientPath { 'C:\OneDrive.exe' }
        Mock Start-Process {}
        Mock Start-Sleep {}
        Mock Write-ODNagEvent {}
    }

    It '-Background on a running client returns true without starting or sleeping' {
        Mock Test-ODClientRunning { $true }
        Start-ODClient -Background @log | Should -BeTrue
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It '-Background on a stopped client starts it hidden and settles once it appears' {
        $script:calls = 0
        Mock Test-ODClientRunning { $script:calls++; $script:calls -ge 3 }
        Start-ODClient -Background -SettleSeconds 30 @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -eq '/background' }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
    }

    It '-Background returns false when the process never appears' {
        Mock Test-ODClientRunning { $false }
        Start-ODClient -Background -TimeoutSeconds 20 @log | Should -BeFalse
        Should -Invoke Start-Sleep -Times 0 -Exactly -ParameterFilter { $Seconds -eq 30 }
    }

    It '-Reauth opens the sign-in window and leaves the client running' {
        Mock Test-ODClientRunning { $true }
        Start-ODClient -Reauth -UserEmail 'a@b.mil' @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'odopen://launch' }
    }

    It '-Reauth without the link restarts the client once the old process has exited' {
        $script:calls = 0
        $script:order = [System.Collections.Generic.List[string]]::new()
        Mock Test-ODClientRunning { $script:calls++; $script:calls -le 3 }
        Mock Start-Process {
            $script:order.Add($(if ($ArgumentList -eq '/shutdown') { 'shutdown' } else { 'start' }))
        }
        Mock Start-Process { throw 'no application is associated' } -ParameterFilter { $FilePath -like 'odopen:*' }
        Start-ODClient -Reauth @log | Should -BeTrue
        $script:order -join ',' | Should -Be 'shutdown,start'
        $script:calls | Should -BeGreaterThan 3
    }

    It '-Reauth without the link starts OneDrive.exe after 30 seconds if the old process never exits' {
        Mock Test-ODClientRunning { $true }
        Mock Start-Process { throw 'no application is associated' } -ParameterFilter { $FilePath -like 'odopen:*' }
        Start-ODClient -Reauth @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\OneDrive.exe' -and -not $ArgumentList }
    }

    It 'opens the sign-in window with <Email> filled in as <Want>' -ForEach @(
        @{ Email = 'first.last@example.mil'; Want = 'first.last@example.mil' }
        @{ Email = 'a+b&c=d@example.mil'; Want = 'a%2Bb%26c%3Dd@example.mil' }
    ) {
        Start-ODClient -UserEmail $Email @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq "odopen://sync?useremail=$Want" }
    }

    It 'starts OneDrive.exe when the address is only a logon name' {
        Start-ODClient -UserEmail 'jdoe' @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\OneDrive.exe' }
    }

    It 'starts OneDrive.exe when the sign-in link is not registered' {
        Mock Start-Process { throw 'no application is associated' } -ParameterFilter { $FilePath -like 'odopen:*' }
        Start-ODClient -UserEmail 'a@b.mil' @log | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\OneDrive.exe' }
    }

    It 'logs 1013 and starts nothing when OneDrive.exe is missing' {
        Mock Get-ODClientPath { $null }
        Mock Test-ODClientRunning { $false }
        Start-ODClient -Background @log | Should -BeFalse
        Start-ODClient -Reauth @log | Should -BeFalse
        Should -Invoke Write-ODNagEvent -Times 2 -Exactly -ParameterFilter { $Event -eq 'ClientNotFound' -and -not $Data }
        Should -Invoke Start-Process -Times 0 -Exactly
    }
}

