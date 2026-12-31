BeforeAll {
    $source = Join-Path $PSScriptRoot '..\source'
    foreach ($file in 'private\Get-ODPromptProfile', 'private\Get-ODClientPath', 'private\Test-ODClientRunning',
        'private\Invoke-ODSyncUtil', 'private\Find-ODDirectoryUser', 'private\Invoke-ODNagPrompt',
        'private\Show-ODNagDialog', 'private\Get-ODAccount', 'private\Resolve-ODAccountEmail',
        'private\Get-ODHealthState', 'private\Get-ODSyncDiagnostic', 'private\Test-ODSignInReachable', 'private\Resolve-ODHealthState', 'private\Get-ODNagDecision', 'private\Get-ODPromptResult',
        'private\Start-ODClient', 'private\Write-ODNagEvent', 'public\New-ODNagLogger', 'public\Invoke-ODNagRun') {
        . (Join-Path $source "$file.ps1")
    }

    # One sync root per state, as ODSyncUtil would report it
    $script:syncOutput = @{
        Healthy     = @{ ExitCode = 0; Output = '[{"ServiceName":"s","CurrentState":1,"CurrentStateString":"Up to date","Label":"OneDrive"}]' }
        NeedsReauth = @{ ExitCode = 0; Output = '[{"ServiceName":"s","CurrentState":9,"CurrentStateString":"Signed out","Label":"OneDrive"}]' }
        NotSignedIn = @{ ExitCode = 0; Output = '[]' }
        Degraded    = @{ ExitCode = 0; Output = '[{"ServiceName":"s","CurrentState":4,"CurrentStateString":"Error","Label":"OneDrive"}]' }
        Unknown     = @{ ExitCode = 1; Output = '' }
        Offline     = @{ ExitCode = 0; Output = '[{"ServiceName":"s","CurrentState":5,"CurrentStateString":"Unknown (5)","Label":"Offline"}]' }
    }
}

Describe 'Invoke-ODNagRun' {
    BeforeEach {
        $script:marker = Join-Path $TestDrive 'healthy.flag'
        Remove-Item $script:marker -ErrorAction SilentlyContinue
        $script:events = [System.Collections.Generic.List[object]]::new()
        $script:launches = [System.Collections.Generic.List[string]]::new()
        $script:clientRunning = $true
        $script:clientPath = 'C:\OneDrive.exe'
        $script:accounts = @($true)      # Configured, one entry per registry read; the last repeats
        $script:accountIndex = 0
        $script:states = @('Healthy')    # health state, one entry per ODSyncUtil call; the last repeats
        $script:stateIndex = 0
        $script:action = 'Later'
        $script:diagnostics = ''

        Mock Write-ODNagEvent { $script:events.Add([pscustomobject]@{ Event = $Event; Data = $Data; Context = $Logger.Context.Clone() }) }
        Mock Test-ODClientRunning { $script:clientRunning }
        Mock Get-ODClientPath { $script:clientPath }
        Mock Start-Process { $script:launches.Add($(if ($ArgumentList) { "$ArgumentList" } elseif ($FilePath -like 'odopen:*') { ($FilePath -split '\?')[0] } else { 'start' })) }
        Mock Start-Sleep {}
        Mock Get-ItemProperty {
            $configured = $script:accounts[[Math]::Min($script:accountIndex, $script:accounts.Count - 1)]
            $script:accountIndex++
            if ($configured) { [pscustomobject]@{ UserEmail = 'a@b.mil'; ConfiguredTenantId = 't' } } else { $null }
        }
        Mock Find-ODDirectoryUser { [pscustomobject]@{ Mail = 'ad@b.mil'; UserPrincipalName = 'ad@b.upn' } }
        Mock Invoke-ODSyncUtil {
            $state = $script:states[[Math]::Min($script:stateIndex, $script:states.Count - 1)]
            $script:stateIndex++
            [pscustomobject]$script:syncOutput[$state]
        }
        Mock Show-ODNagDialog { $script:action }

        $script:run = {
            Invoke-ODNagRun -Logger (New-ODNagLogger -LogSource 'T' -FallbackLogPath 'x.log') -ModuleRoot 'C:\mod' `
                -AccountKeyPath 'HKCU:\x' -ExpectedTenantId '' -HealthMarkerPath $script:marker `
                -ClientWaitSeconds 10 -PromptTimeoutMinutes 5 -SignInUri 'https://signin.example' -SyncDiagnosticsPath $script:diagnostics
        }
    }

    It '<Name> logs <Want> and leaves the marker <MarkerAfter>' -ForEach @(
        @{ Name = 'client not running'; Running = $false; State = 'Healthy'; Marker = $false; Want = @('StatusUnknown'); MarkerAfter = 'absent' }
        @{ Name = 'client not running, marker present'; Running = $false; State = 'Healthy'; Marker = $true; Want = @('StatusUnknown'); MarkerAfter = 'present' }
        @{ Name = 'Healthy, no marker'; Running = $true; State = 'Healthy'; Marker = $false; Want = @('Healthy'); MarkerAfter = 'present' }
        @{ Name = 'Healthy, marker present'; Running = $true; State = 'Healthy'; Marker = $true; Want = @(); MarkerAfter = 'present' }
        @{ Name = 'Degraded, marker present'; Running = $true; State = 'Degraded'; Marker = $true; Want = @('Degraded'); MarkerAfter = 'absent' }
        @{ Name = 'Unknown, no marker'; Running = $true; State = 'Unknown'; Marker = $false; Want = @('StatusUnknown'); MarkerAfter = 'absent' }
        @{ Name = 'Unknown, marker present'; Running = $true; State = 'Unknown'; Marker = $true; Want = @('StatusUnknown'); MarkerAfter = 'present' }
    ) {
        $script:clientRunning = $Running
        $script:states = @($State)
        if ($Marker) { $null = New-Item -ItemType File -Path $script:marker }

        & $script:run

        @($events.Event) | Should -Be (@('RunStarted') + $Want)
        (Test-Path $script:marker) | Should -Be ($MarkerAfter -eq 'present')
        # The hidden background start while waiting for the client is not a prompt launch
        @($launches | Where-Object { $_ -ne '/background' }) | Should -BeNullOrEmpty
        Should -Invoke Show-ODNagDialog -Times 0 -Exactly
    }

    It 'logs <Want> for <Kind> when the user chooses <Action>' -ForEach @(
        @{ Kind = 'FirstLogin'; Action = 'SignIn'; Want = @('FirstLoginShown', 'FirstLoginActed'); Launch = @('odopen://sync') }
        @{ Kind = 'FirstLogin'; Action = 'Later'; Want = @('FirstLoginShown', 'FirstLoginDeferred'); Launch = @() }
        @{ Kind = 'FirstLogin'; Action = 'TimedOut'; Want = @('FirstLoginShown', 'FirstLoginTimedOut'); Launch = @() }
        @{ Kind = 'FirstLogin'; Action = 'Dismissed'; Want = @('FirstLoginShown', 'FirstLoginDismissed'); Launch = @() }
        @{ Kind = 'Reauth'; Action = 'SignIn'; Want = @('ReauthShown', 'ReauthActed'); Launch = @('odopen://launch') }
        @{ Kind = 'Reauth'; Action = 'Later'; Want = @('ReauthShown', 'ReauthDeferred'); Launch = @() }
        @{ Kind = 'Reauth'; Action = 'TimedOut'; Want = @('ReauthShown', 'ReauthTimedOut'); Launch = @() }
        @{ Kind = 'Reauth'; Action = 'Dismissed'; Want = @('ReauthShown', 'ReauthDismissed'); Launch = @() }
    ) {
        if ($Kind -eq 'FirstLogin') { $script:accounts = @($false) } else { $script:states = @('NeedsReauth') }
        $script:action = $Action

        & $script:run

        @($events.Event) | Should -Be (@('RunStarted') + $Want)
        @($launches | Where-Object { $_ -ne '/background' }) | Should -Be $Launch
        Should -Invoke Show-ODNagDialog -Times 1 -Exactly
    }

    It 'logs <Want> and launches <Launch> for NotSignedIn when the user chooses <Action>' -ForEach @(
        @{ Action = 'SignIn'; Want = @('ReauthShown', 'ReauthActed'); Launch = @('odopen://launch') }
        @{ Action = 'Later'; Want = @('ReauthShown', 'ReauthDeferred'); Launch = @() }
        @{ Action = 'TimedOut'; Want = @('ReauthShown', 'ReauthTimedOut'); Launch = @() }
        @{ Action = 'Dismissed'; Want = @('ReauthShown', 'ReauthDismissed'); Launch = @() }
    ) {
        $script:states = @('NotSignedIn')
        $script:action = $Action

        & $script:run

        @($events.Event) | Should -Be (@('RunStarted') + $Want)
        @($launches | Where-Object { $_ -ne '/background' }) | Should -Be $Launch
    }

    It 'still shows the FirstLogin prompt when no account is configured and the client is not running' {
        $script:accounts = @($false)
        $script:clientRunning = $false

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'FirstLoginShown', 'FirstLoginDeferred')
        Should -Invoke Show-ODNagDialog -Times 1 -Exactly
    }

    It 'logs EmailLookupFailed once when the directory <Case> and a FirstLogin prompt follows' -ForEach @(
        @{ Case = 'lookup fails'; Fail = $true }
        @{ Case = 'finds nothing'; Fail = $false }
    ) {
        $script:accounts = @($false)
        $script:fail = $Fail
        Mock Find-ODDirectoryUser { if ($script:fail) { throw 'directory down' } else { $null } }

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'EmailLookupFailed', 'FirstLoginShown', 'FirstLoginDeferred')
    }

    It 'prompts for <State> and clears the marker' -ForEach @(
        @{ State = 'NeedsReauth' }
        @{ State = 'NotSignedIn' }
    ) {
        $script:states = @($State)
        $null = New-Item -ItemType File -Path $script:marker

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'ReauthShown', 'ReauthDeferred')
        (Test-Path $script:marker) | Should -BeFalse
    }

    It 'logs SignedInElsewhere and launches nothing when the <Kind> re-check finds the user signed in' -ForEach @(
        @{ Kind = 'FirstLogin'; Want = @('FirstLoginShown', 'FirstLoginSignedInElsewhere') }
        @{ Kind = 'Reauth'; Want = @('ReauthShown', 'ReauthSignedInElsewhere') }
    ) {
        if ($Kind -eq 'FirstLogin') { $script:accounts = @($false, $true) } else { $script:states = @('NeedsReauth', 'Healthy') }
        $script:action = 'SignIn'

        & $script:run

        @($events.Event) | Should -Be (@('RunStarted') + $Want)
        @($launches | Where-Object { $_ -ne '/background' }) | Should -BeNullOrEmpty
    }

    It 'logs ClientNotFound when OneDrive.exe is missing after Sign in' {
        $script:accounts = @($false)
        $script:action = 'SignIn'
        $script:clientPath = $null

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'FirstLoginShown', 'FirstLoginActed', 'ClientNotFound')
        $launches | Should -BeNullOrEmpty
    }

    It 'carries upn, clientRunning, syncState and syncDetail in the logger context' {
        $script:states = @('Healthy')

        & $script:run

        $context = $events[-1].Context
        $context['upn'] | Should -Be 'a@b.mil'
        $context['clientRunning'] | Should -BeTrue
        $context['syncState'] | Should -Be 'Healthy'
        $context['syncDetail'] | Should -Match 'Up to date'
    }

    It 'reports an unknown sync state when a configured account has no running client' {
        $script:clientRunning = $false

        & $script:run

        $context = $events[-1].Context
        $context['clientRunning'] | Should -BeFalse
        $context['syncState'] | Should -Be 'Unknown'
        $context['syncDetail'] | Should -Be 'OneDrive.exe not running in this session'
    }

    It 'looks the email up in the directory when the registry has none' {
        $script:accounts = @($false)

        & $script:run

        $events[-1].Context['upn'] | Should -Be 'ad@b.mil'
        $events[-1].Context.ContainsKey('syncState') | Should -BeFalse
    }

    It 'logs RunStarted before the client wait and without a upn' {
        Mock Start-ODClient { $script:eventsAtWait = @($script:events.Event); $true }

        & $script:run

        $script:eventsAtWait | Should -Be @('RunStarted')
        $events[0].Context.ContainsKey('upn') | Should -BeFalse
    }

    It 'logs RunFailed with the reason and rethrows when the run fails' {
        Mock Get-ODHealthState { throw 'boom' }

        { & $script:run } | Should -Throw 'boom'

        @($events.Event) | Should -Be @('RunStarted', 'RunFailed')
        $events[-1].Data['error'] | Should -Be 'boom'
    }

    It 'prompts and opens the sign-in window when it stays offline and the sign-in service is reachable' {
        $script:states = @('Offline')
        $script:action = 'SignIn'
        Mock Test-ODSignInReachable { $true }

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'ReauthShown', 'ReauthActed')
        @($launches) | Should -Be @('odopen://launch')
        $events[1].Context['syncState'] | Should -Be 'NeedsReauth'
    }

    It 'does not prompt when the client is offline and the sign-in service is unreachable' {
        $script:states = @('Offline')
        Mock Test-ODSignInReachable { $false }

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'StatusUnknown')
        Should -Invoke Show-ODNagDialog -Times 0 -Exactly
    }

    It 'logs SyncDiagnostics with the sync state before the decision, for a healthy run with nothing else to log' {
        $script:diagnostics = Join-Path $TestDrive 'SyncDiagnostics.log'
        'numFileFailedUploads = 2' | Set-Content $script:diagnostics
        $null = New-Item -ItemType File -Path $script:marker

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'SyncDiagnostics')
        $events[-1].Data['numFileFailedUploads'] | Should -Be 2
        $events[-1].Context['syncState'] | Should -Be 'Healthy'
    }

    It 'still prompts when the diagnostics log is missing' {
        $script:diagnostics = Join-Path $TestDrive 'no-such.log'
        $script:states = @('NeedsReauth')

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'SyncDiagnostics', 'ReauthShown', 'ReauthDeferred')
        $events[1].Data['logStatus'] | Should -Be 'Missing'
    }

    It 'logs no SyncDiagnostics when the client is not running' {
        $script:diagnostics = Join-Path $TestDrive 'SyncDiagnostics.log'
        $script:clientRunning = $false

        & $script:run

        @($events.Event) | Should -Be @('RunStarted', 'StatusUnknown')
    }

    It 'runs bin\ODSyncUtil.exe under the module root' {
        & $script:run
        Should -Invoke Invoke-ODSyncUtil -ParameterFilter { ($ExePath -replace '/', '\') -eq 'C:\mod\bin\ODSyncUtil.exe' }
    }

    It 'passes the theme and organization name on to the prompt' {
        Mock Invoke-ODNagPrompt {}
        $script:states = @('NeedsReauth')
        Invoke-ODNagRun -Logger (New-ODNagLogger -LogSource 'T' -FallbackLogPath 'x.log') -ModuleRoot 'C:\mod' `
            -AccountKeyPath 'HKCU:\x' -HealthMarkerPath $script:marker -Theme 'Red' -OrganizationName 'Contoso West'
        Should -Invoke Invoke-ODNagPrompt -Times 1 -Exactly -ParameterFilter { $Theme -eq 'Red' -and $OrganizationName -eq 'Contoso West' }
    }
}
