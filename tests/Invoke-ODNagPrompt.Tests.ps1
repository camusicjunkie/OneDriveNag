BeforeAll {
    $source = Join-Path $PSScriptRoot '..\source'
    . (Join-Path $source 'private\Get-ODPromptProfile.ps1')
    . (Join-Path $source 'private\Get-ODClientPath.ps1')
    . (Join-Path $source 'private\Test-ODClientRunning.ps1')
    . (Join-Path $source 'private\Show-ODNagDialog.ps1')
    . (Join-Path $source 'private\Get-ODAccount.ps1')
    . (Join-Path $source 'private\Get-ODHealthState.ps1')
    . (Join-Path $source 'private\Get-ODPromptResult.ps1')
    . (Join-Path $source 'private\Start-ODClient.ps1')
    . (Join-Path $source 'private\Write-ODNagEvent.ps1')
    . (Join-Path $source 'public\New-ODNagLogger.ps1')
    . (Join-Path $source 'private\Invoke-ODNagPrompt.ps1')

    $script:common = @{
        XamlPath       = 'x.xaml'
        UserEmail      = 'a@b.mil'
        Logger         = (New-ODNagLogger -LogSource 'T' -FallbackLogPath 'x.log')
        AccountKeyPath = 'HKCU:\x'
        SyncUtilPath   = 'C:\ODSyncUtil.exe'
        TimeoutMinutes = 5
    }
}

Describe 'Invoke-ODNagPrompt' {
    BeforeEach {
        $script:seen = $null
        $script:events = [System.Collections.Generic.List[string]]::new()
        $script:action = 'Later'
        Mock Show-ODNagDialog {
            $script:seen = @{ Title = $Title; Message = $Message; UserEmail = $UserEmail; TimeoutMinutes = $TimeoutMinutes; XamlPath = $XamlPath; Theme = $Theme; OrganizationName = $OrganizationName }
            $script:action
        }
        Mock Write-ODNagEvent { $script:events.Add($Event) }
        Mock Get-ODAccount { [pscustomobject]@{ Configured = $false } }
        Mock Get-ODHealthState { [pscustomobject]@{ State = 'NeedsReauth' } }
        Mock Get-ODClientPath { 'C:\OneDrive.exe' }
        Mock Test-ODClientRunning { $true }
        Mock Start-Process {}
        Mock Start-Sleep {}
    }

    It 'shows the <Kind> text and logs Shown first' -ForEach @(
        @{ Kind = 'FirstLogin'; WantTitle = 'Sign in to OneDrive'; WantMessage = 'Sign in to OneDrive to sync your Desktop, Documents, and Pictures folders. Your email address will be filled in for you.' }
        @{ Kind = 'Reauth'; WantTitle = 'Sign back in to OneDrive'; WantMessage = 'You are signed out of OneDrive. Sign in again to keep syncing your Desktop, Documents, and Pictures folders. Copy the email address below and use it when OneDrive asks you to sign in. If OneDrive says you''re already syncing this account, close that window. Syncing can take a few minutes to start again.' }
    ) {
        Invoke-ODNagPrompt -Kind $Kind @common
        Should -Invoke Show-ODNagDialog -Times 1 -Exactly
        $seen.Title | Should -Be $WantTitle
        $seen.Message | Should -Be $WantMessage
        $seen.UserEmail | Should -Be 'a@b.mil'
        $seen.TimeoutMinutes | Should -Be 5
        $seen.XamlPath | Should -Be 'x.xaml'
        $events[0] | Should -Be "${Kind}Shown"
    }

    It 'passes the theme and organization name to the dialog' {
        Invoke-ODNagPrompt -Kind 'Reauth' @common -Theme 'Red' -OrganizationName 'Contoso West'
        $seen.Theme | Should -Be 'Red'
        $seen.OrganizationName | Should -Be 'Contoso West'
    }

    It '<Kind> <Action> logs <Want> and launches nothing' -ForEach @(
        @{ Kind = 'FirstLogin'; Action = 'Later'; Want = 'FirstLoginDeferred' }
        @{ Kind = 'FirstLogin'; Action = 'TimedOut'; Want = 'FirstLoginTimedOut' }
        @{ Kind = 'FirstLogin'; Action = 'Dismissed'; Want = 'FirstLoginDismissed' }
        @{ Kind = 'Reauth'; Action = 'Later'; Want = 'ReauthDeferred' }
        @{ Kind = 'Reauth'; Action = 'TimedOut'; Want = 'ReauthTimedOut' }
        @{ Kind = 'Reauth'; Action = 'Dismissed'; Want = 'ReauthDismissed' }
    ) {
        $script:action = $Action
        Invoke-ODNagPrompt -Kind $Kind @common
        $events | Should -Be @("${Kind}Shown", $Want)
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'FirstLogin Sign in logs Acted and opens the sign-in window with the address filled in' {
        $script:action = 'SignIn'
        Invoke-ODNagPrompt -Kind FirstLogin @common
        $events | Should -Be @('FirstLoginShown', 'FirstLoginActed')
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'odopen://sync?useremail=a@b.mil' }
    }

    It 'Reauth Sign in logs Acted and opens the sign-in window without restarting the client' {
        $script:action = 'SignIn'
        Invoke-ODNagPrompt -Kind Reauth @common
        $events | Should -Be @('ReauthShown', 'ReauthActed')
        Should -Invoke Start-Process -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'odopen://launch' }
    }

    It '<Kind> Sign in with OneDrive.exe missing logs ClientNotFound' -ForEach @(
        @{ Kind = 'FirstLogin' }
        @{ Kind = 'Reauth' }
    ) {
        $script:action = 'SignIn'
        Mock Get-ODClientPath { $null }
        Invoke-ODNagPrompt -Kind $Kind @common
        $events | Should -Be @("${Kind}Shown", "${Kind}Acted", 'ClientNotFound')
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'FirstLogin closed after an account appeared logs SignedInElsewhere and launches nothing' {
        $script:action = 'SignIn'
        Mock Get-ODAccount { [pscustomobject]@{ Configured = $true } }
        Invoke-ODNagPrompt -Kind FirstLogin @common
        $events | Should -Be @('FirstLoginShown', 'FirstLoginSignedInElsewhere')
        Should -Invoke Get-ODHealthState -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'Reauth closed after the state turned Healthy logs SignedInElsewhere and launches nothing' {
        $script:action = 'SignIn'
        Mock Get-ODHealthState { [pscustomobject]@{ State = 'Healthy' } }
        Invoke-ODNagPrompt -Kind Reauth @common
        $events | Should -Be @('ReauthShown', 'ReauthSignedInElsewhere')
        Should -Invoke Get-ODAccount -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }
}
