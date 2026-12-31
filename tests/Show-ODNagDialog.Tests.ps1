# Shows the real window for a moment. WPF needs Windows and an STA thread.
BeforeDiscovery {
    $script:noWpf = [Environment]::OSVersion.Platform -ne 'Win32NT' -or
        [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'
}

Describe 'Show-ODNagDialog' -Skip:$script:noWpf {
    BeforeAll {
        foreach ($name in 'Get-ODPromptProfile', 'Get-ODPromptTheme', 'Import-ODNagWindow', 'Show-ODNagDialog') {
            . (Join-Path $PSScriptRoot "..\source\private\$name.ps1")
        }
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        $script:xamlPath = Join-Path $PSScriptRoot '..\source\OneDrivePrompt.xaml'

        # Records what the open prompt shows, then clicks the named buttons. The recording comes first, because
        # a click can close the window and nothing is visible after that.
        $script:click = {
            param([string[]] $Names, [hashtable] $Extra = @{})
            $script:names = $Names
            $script:seen = $null
            $null = [Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
                [Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action] {
                    $prompt = @([Windows.PresentationSource]::CurrentSources).RootVisual |
                        Where-Object { $_ -is [Windows.Window] } | Select-Object -First 1
                    $organization = $prompt.FindName('OrganizationText')
                    $later = $prompt.FindName('LaterButton')
                    $script:seen = @{
                        Email        = $prompt.FindName('EmailText').Text
                        SignInColor  = "$($prompt.FindName('SignInButton').Background)"
                        Organization = $organization.Text
                        SpokenName   = [Windows.Automation.AutomationProperties]::GetName($organization)
                        ShowsName    = $organization.IsVisible
                        ShowsButtons = $later.IsVisible
                        NameBottom   = $organization.TranslatePoint([Windows.Point]::new(0, $organization.ActualHeight), $prompt).Y
                        ButtonTop    = $later.TranslatePoint([Windows.Point]::new(0, 0), $prompt).Y
                    }
                    foreach ($name in $script:names) {
                        $prompt.FindName($name).RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
                        if ($name -eq 'CopyButton') { $script:seen.Copy = $prompt.FindName('CopyButton').Content }
                    }
                })
            $text = @{ Title = 'T'; Message = 'M' }
            foreach ($key in @($Extra.Keys)) { $text.Remove($key) }
            # The one-minute timeout keeps a failure here from hanging the run
            Show-ODNagDialog -XamlPath $script:xamlPath -UserEmail 'u@example.com' -TimeoutMinutes 1 @text @Extra
        }
    }

    It 'copies the address and leaves the prompt open' {
        Mock Set-Clipboard {}

        # Later closes the prompt, so its result shows Copy did not
        & $script:click 'CopyButton', 'LaterButton' | Should -Be 'Later'

        Should -Invoke Set-Clipboard -Times 1 -Exactly -ParameterFilter { $Value -eq 'u@example.com' }
        $script:seen.Email | Should -Be 'u@example.com'
        $script:seen.Copy | Should -Be 'Copied'
    }

    It 'says to try again when the clipboard is locked' {
        Mock Set-Clipboard { throw 'clipboard in use' }

        & $script:click 'CopyButton', 'LaterButton' | Should -Be 'Later'

        $script:seen.Copy | Should -Be 'Try again'
    }

    It 'returns SignIn when Sign in now is clicked' {
        & $script:click 'SignInButton' | Should -Be 'SignIn'
    }

    It 'is green and shows no organization name unless told otherwise' {
        $null = & $script:click 'LaterButton'

        $script:seen.SignInColor | Should -Be '#FF4F7A28'
        $script:seen.ShowsButtons | Should -BeTrue
        $script:seen.ShowsName | Should -BeFalse
    }

    It 'shows the theme and organization name it is given' {
        $null = & $script:click 'LaterButton' @{ Theme = 'Red'; OrganizationName = 'Contoso West' }

        $script:seen.SignInColor | Should -Be '#FFA83232'
        $script:seen.ShowsName | Should -BeTrue
        $script:seen.Organization | Should -Be 'C O N T O S O   W E S T'
        $script:seen.SpokenName | Should -Be 'Contoso West'
        $script:seen.NameBottom | Should -BeLessThan $script:seen.ButtonTop
    }

    It 'fits the whole <Kind> message above the buttons' -ForEach @(@{ Kind = 'FirstLogin' }, @{ Kind = 'Reauth' }) {
        $promptText = Get-ODPromptProfile -Kind $Kind
        $null = & $script:click 'LaterButton' ($promptText + @{ OrganizationName = 'Contoso West' })

        $script:seen.ShowsName | Should -BeTrue
        $script:seen.NameBottom | Should -BeLessThan $script:seen.ButtonTop
    }
}
