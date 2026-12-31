function Import-ODNagWindow {
    <#
    .SYNOPSIS
        Reads the prompt XAML and returns the WPF window, not yet shown.
    .DESCRIPTION
        The only place the XAML is turned into a window, so tests can stand in for it. The caller
        loads the WPF assemblies first.
    #>
    [CmdletBinding()]
    param(
        # Path to the WPF XAML file for the prompt window
        [Parameter(Mandatory)]
        [string] $XamlPath,

        # Colors from Get-ODPromptTheme, put in place of the matching @Name@ in the XAML
        [Parameter(Mandatory)]
        [hashtable] $Colors
    )

    $text = Get-Content -Path $XamlPath -Raw
    foreach ($name in $Colors.Keys) { $text = $text.Replace("@$name@", $Colors[$name]) }
    [xml]$xaml = $text
    [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($xaml))
}
