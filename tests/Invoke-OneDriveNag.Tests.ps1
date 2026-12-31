# Runs the entry script in its own process. -STA exists only on Windows, so these are skipped elsewhere.
BeforeDiscovery {
    $script:notWindows = [Environment]::OSVersion.Platform -ne 'Win32NT'
}

Describe 'Invoke-OneDriveNag.ps1 exit code and startup log' {
    BeforeEach {
        $script:entry = Join-Path $PSScriptRoot '..\source\Invoke-OneDriveNag.ps1'
        $script:shell = (Get-Process -Id $PID).Path
        $script:root = Join-Path $TestDrive ([guid]::NewGuid())
        $script:log = Join-Path $script:root 'logs\nag.log'
        $null = New-Item -ItemType Directory -Path $script:root
        $script:start = {
            $null = & $script:shell -STA -NoProfile -ExecutionPolicy Bypass -File $script:entry -ModuleRoot $script:root -FallbackLogPath $script:log 2>&1
            $LASTEXITCODE
        }
        # Stands in for the built module: same exports, with the given body for the run
        $script:newModule = {
            param($RunBody)
            Set-Content (Join-Path $script:root 'OneDriveNag.psm1') @"
function New-ODNagLogger { param(`$LogSource, `$FallbackLogPath) [pscustomobject]@{} }
function Invoke-ODNagRun { param(`$Logger, `$ModuleRoot, `$AccountKeyPath, `$ExpectedTenantId, `$HealthMarkerPath, `$ClientWaitSeconds, `$PromptTimeoutMinutes, `$Theme, `$OrganizationName) $RunBody }
"@
            New-ModuleManifest -Path (Join-Path $script:root 'OneDriveNag.psd1') -RootModule 'OneDriveNag.psm1' -FunctionsToExport 'New-ODNagLogger', 'Invoke-ODNagRun'
        }
    }

    It 'exits 1 and logs StartupFailed to the file when the module is missing' -Skip:$script:notWindows {
        & $script:start | Should -Be 1

        $record = Get-Content $script:log | ConvertFrom-Json
        $record.stage | Should -Be 'StartupFailed'
        $record.error | Should -Match 'OneDriveNag'
    }

    It 'exits 1 without a StartupFailed record when the run fails' -Skip:$script:notWindows {
        & $script:newModule "throw 'boom'"

        & $script:start | Should -Be 1
        Test-Path $script:log | Should -BeFalse
    }

    It 'exits 0 when the run succeeds' -Skip:$script:notWindows {
        & $script:newModule ''

        & $script:start | Should -Be 0
        Test-Path $script:log | Should -BeFalse
    }

    It 'passes on <Theme> and the organization name "<Name>" when started with <Extra>' -Skip:$script:notWindows -ForEach @(
        @{ Extra = @(); Theme = 'Green'; Name = '' }
        @{ Extra = @('-Theme', 'Red', '-OrganizationName', 'Contoso West'); Theme = 'Red'; Name = 'Contoso West' }
    ) {
        & $script:newModule "if (`$Theme -ne '$Theme' -or `$OrganizationName -ne '$Name') { throw 'wrong prompt settings' }"

        $null = & $script:shell -STA -NoProfile -ExecutionPolicy Bypass -File $script:entry -ModuleRoot $script:root -FallbackLogPath $script:log @Extra 2>&1

        $LASTEXITCODE | Should -Be 0
    }

    # The scheduled task runs exactly this way: Windows PowerShell 5.1, -File, no -ModuleRoot
    It 'finds the module beside the script when -ModuleRoot is not given (<Shell>)' -Skip:$script:notWindows -ForEach @(
        @{ Shell = 'powershell.exe' }
        @{ Shell = 'current shell' }
    ) {
        & $script:newModule ''
        Copy-Item -Path $script:entry -Destination $script:root
        $exe = if ($Shell -eq 'current shell') { $script:shell } else { $Shell }

        $null = & $exe -STA -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:root 'Invoke-OneDriveNag.ps1') -FallbackLogPath $script:log 2>&1

        $LASTEXITCODE | Should -Be 0 -Because "startup logged: $(Get-Content $script:log -Raw -ErrorAction SilentlyContinue)"
    }
}
