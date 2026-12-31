# Checks the conventions in CLAUDE.md that PSScriptAnalyzer has no rule for
BeforeDiscovery {
    $source = Join-Path $PSScriptRoot '..\source'
    $script:functionFiles = Get-ChildItem (Join-Path $source 'public'), (Join-Path $source 'private') -Filter *.ps1 |
        ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
    $script:taskFiles = $script:functionFiles + @{ Name = 'Invoke-OneDriveNag.ps1'; Path = (Join-Path $source 'Invoke-OneDriveNag.ps1') }
}

Describe 'Conventions' {
    BeforeAll {
        $script:find = {
            param($Path, $Type)
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
            $ast.FindAll({ $args[0] -is $Type }.GetNewClosure(), $true)
        }
    }

    It '<Name> keeps no state in $script: or $global: variables' -ForEach $script:functionFiles {
        $variables = & $script:find $Path ([System.Management.Automation.Language.VariableExpressionAst])
        $variables | Where-Object { $_.VariablePath.IsScript -or $_.VariablePath.IsGlobal } | Should -BeNullOrEmpty
    }

    It '<Name> logs with Write-ODNagEvent and never writes to the console' -ForEach $script:taskFiles {
        $commands = & $script:find $Path ([System.Management.Automation.Language.CommandAst])
        $commands | Where-Object { $_.GetCommandName() -in 'Write-Host', 'Write-Warning', 'Write-Verbose', 'Write-Information', 'Write-Debug' } |
            Should -BeNullOrEmpty
    }
}
