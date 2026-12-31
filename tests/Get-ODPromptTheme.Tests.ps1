Describe 'Get-ODPromptTheme' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '..\source\private\Get-ODPromptTheme.ps1')
        $script:xaml = Get-Content -Raw (Join-Path $PSScriptRoot '..\source\OneDrivePrompt.xaml')
    }

    It 'has a color for every placeholder in the XAML, and no others (<_>)' -ForEach 'Green', 'Red' {
        $colors = Get-ODPromptTheme -Theme $_
        $placeholders = [regex]::Matches(($script:xaml -replace '<!--.*?-->'), '@(\w+)@') |
            ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique

        $placeholders | Should -Be ($colors.Keys | Sort-Object)
        foreach ($color in $colors.Values) { $color | Should -Match '^#[0-9A-F]{8}$' }
    }

    It 'rejects an unknown theme' {
        { Get-ODPromptTheme -Theme 'Blue' } | Should -Throw
    }
}
