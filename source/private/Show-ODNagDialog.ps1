function Show-ODNagDialog {
    <#
    .SYNOPSIS
        Shows the WPF prompt and returns the action taken: SignIn, Later, TimedOut, or Dismissed.
    .DESCRIPTION
        The button handlers only record the choice and close the window. The caller
        acts on the choice after the window is gone, so a failed OneDrive launch isn't
        silently swallowed inside a WPF event handler. The timeout stops a prompt
        left open in a disconnected session from blocking every later run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # Path to the WPF XAML file for the prompt window
        [Parameter(Mandatory)]
        [string] $XamlPath,

        # Email/UPN to display in the "Sign in as" field
        [Parameter(Mandatory)]
        [string] $UserEmail,

        # Header title text
        [Parameter(Mandatory)]
        [string] $Title,

        # Body message text
        [Parameter(Mandatory)]
        [string] $Message,

        # Minutes before the prompt closes itself; 0 disables the timeout
        [int] $TimeoutMinutes = 30,

        # Color theme, from Get-ODPromptTheme
        [string] $Theme = 'Green',

        # Organization name shown under the address; empty shows none
        [string] $OrganizationName = ''
    )

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $window = Import-ODNagWindow -XamlPath $XamlPath -Colors (Get-ODPromptTheme -Theme $Theme)

    ($window.FindName('TitleText')).Text   = $Title
    ($window.FindName('MessageText')).Text = $Message
    ($window.FindName('EmailText')).Text   = $UserEmail

    if ($OrganizationName) {
        # WPF has no letter spacing, so the spaces go in the text; screen readers get the plain name
        $organization = $window.FindName('OrganizationText')
        $organization.Text = $OrganizationName.ToUpperInvariant().ToCharArray() -join ' '
        [Windows.Automation.AutomationProperties]::SetName($organization, $OrganizationName)
        ($window.FindName('OrganizationBox')).Visibility = 'Visible'
        $window.Height += 40
    }

    # The handlers record the user's choice in Tag; Alt+F4 leaves it as Dismissed
    $window.Tag = 'Dismissed'

    $window.Add_MouseLeftButtonDown({ try { $window.DragMove() } catch { } })

    # Topmost in the XAML brings the prompt in front once; drop it after that so the prompt
    # doesn't stay pinned above OneDrive's own sign-in window
    $window.Add_ContentRendered({ $null = $window.Activate(); $window.Topmost = $false })
    # The clipboard can be locked by another program; the button then says to try again
    $copyButton = $window.FindName('CopyButton')
    $copyButton.Add_Click({
            try { Set-Clipboard -Value $UserEmail -ErrorAction Stop; $copyButton.Content = 'Copied' }
            catch { $copyButton.Content = 'Try again' }
        })
    ($window.FindName('SignInButton')).Add_Click({ $window.Tag = 'SignIn'; $window.Close() })
    ($window.FindName('LaterButton')).Add_Click({ $window.Tag = 'Later'; $window.Close() })

    $timer = $null
    if ($TimeoutMinutes -gt 0) {
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [timespan]::FromMinutes($TimeoutMinutes)
        $timer.Add_Tick({ $timer.Stop(); $window.Tag = 'TimedOut'; $window.Close() })
        $timer.Start()
    }

    $null = $window.ShowDialog()
    if ($null -ne $timer) { $timer.Stop() }

    return [string]$window.Tag
}
