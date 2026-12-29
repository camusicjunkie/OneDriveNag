Describe 'Module manifest' {
    BeforeAll {
        $source = Join-Path $PSScriptRoot '..\source'
        $manifest = Import-PowerShellDataFile (Join-Path $source 'OneDriveNag.psd1')
        $script:exported = $manifest.FunctionsToExport
        $script:public = (Get-ChildItem (Join-Path $source 'public') -Filter *.ps1).BaseName
        $script:expected = 'Invoke-ODNagRun', 'New-ODNagLogger'
    }

    It 'exports every function in source/public' {
        $missing = $script:public | Where-Object { $_ -notin $script:exported }
        $missing | Should -BeNullOrEmpty
    }

    It 'exports nothing that has no file in source/public' {
        $stale = $script:exported | Where-Object { $_ -notin $script:public }
        $stale | Should -BeNullOrEmpty
    }

    It 'exports exactly Invoke-ODNagRun and New-ODNagLogger' {
        $script:exported | Sort-Object | Should -Be ($script:expected | Sort-Object)
    }

    It 'holds only those two functions in source/public' {
        $script:public | Sort-Object | Should -Be ($script:expected | Sort-Object)
    }

    It 'is version 0.2.0' {
        $manifest = Import-PowerShellDataFile (Join-Path $PSScriptRoot '..\source\OneDriveNag.psd1')
        $manifest.ModuleVersion | Should -Be '0.2.0'
    }
}
