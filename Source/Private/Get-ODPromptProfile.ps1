function Get-ODPromptProfile {
    <#
    .SYNOPSIS
        Returns the title and message shown for a prompt kind.
    .DESCRIPTION
        The one place the prompt text is defined. The XAML holds layout only.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # Which prompt to show
        [Parameter(Mandatory)]
        [ValidateSet('FirstLogin', 'Reauth')]
        [string] $Kind
    )

    $profiles = @{
        FirstLogin = @{
            Title   = 'Sign in to OneDrive'
            Message = 'Sign in to OneDrive to sync your Desktop, Documents, and Pictures folders. Copy the email address below and use it when OneDrive asks you to sign in.'
        }
        Reauth     = @{
            Title   = 'Sign back in to OneDrive'
            Message = 'You are signed out of OneDrive. Sign in again to keep syncing your Desktop, Documents, and Pictures folders. Copy the email address below and use it when OneDrive asks you to sign in.'
        }
    }
    $profiles[$Kind]
}
