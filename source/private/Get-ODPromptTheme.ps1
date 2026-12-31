function Get-ODPromptTheme {
    <#
    .SYNOPSIS
        Returns the prompt colors for a theme, keyed by the @Name@ they replace in OneDrivePrompt.xaml.
    .DESCRIPTION
        The one place the prompt colors are defined. A new theme needs every key, and its name in
        the ValidateSet here and in Invoke-OneDriveNag.ps1.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        # Which colors to use
        [Parameter(Mandatory)]
        [ValidateSet('Green', 'Red')]
        [string] $Theme
    )

    $themes = @{
        Green = @{
            Border         = '#FF3F5F1A'
            GradientTop    = '#FF344D1A'
            GradientMiddle = '#FF24380D'
            GradientEdge   = '#FF112101'
            Accent         = '#FF4F7A28'
            Text           = '#FFEDF2E6'
            Label          = '#FFB4C4A0'
            CopyButton     = '#FF3A5420'
            LaterButton    = '#FF2C3F18'
        }
        Red   = @{
            Border         = '#FF6B2323'
            GradientTop    = '#FF571A1A'
            GradientMiddle = '#FF3D0E0E'
            GradientEdge   = '#FF220303'
            Accent         = '#FFA83232'
            Text           = '#FFF6EAEA'
            Label          = '#FFD0AAAA'
            CopyButton     = '#FF5E2424'
            LaterButton    = '#FF471B1B'
        }
    }
    $themes[$Theme]
}
