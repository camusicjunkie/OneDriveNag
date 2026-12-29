# Shows the real window for a moment. WPF needs Windows and an STA thread.
BeforeDiscovery {
    $script:noWpf = [Environment]::OSVersion.Platform -ne 'Win32NT' -or
        [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'
}

Describe 'Show-ODNagDialog' -Skip:$script:noWpf {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\source\private\Show-ODNagDialog.ps1')
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        $script:xamlPath = Join-Path $PSScriptRoot '..\source\OneDrivePrompt.xaml'

        # Clicks the named buttons in the open prompt and records what it shows after the first
        $script:click = {
            param([string[]] $Names)
            $script:names = $Names
            $script:seen = $null
            $null = [Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
                [Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action] {
                    $prompt = @([Windows.PresentationSource]::CurrentSources).RootVisual |
                        Where-Object { $_ -is [Windows.Window] } | Select-Object -First 1
                    foreach ($name in $script:names) {
                        $prompt.FindName($name).RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
                        if ($null -eq $script:seen) {
                            $script:seen = @{ Email = $prompt.FindName('EmailText').Text; Copy = $prompt.FindName('CopyButton').Content }
                        }
                    }
                })
            # The one-minute timeout keeps a failure here from hanging the run
            Show-ODNagDialog -XamlPath $script:xamlPath -UserEmail 'u@example.com' -Title 'T' -Message 'M' -TimeoutMinutes 1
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
}
