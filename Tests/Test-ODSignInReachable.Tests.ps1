BeforeAll {
    . (Join-Path $PSScriptRoot '..\Source\Private\Test-ODSignInReachable.ps1')
}

Describe 'Test-ODSignInReachable' {
    It 'is true for the real configuration document, using the address and timeout given' {
        Mock Invoke-RestMethod { [pscustomobject]@{ authorization_endpoint = 'https://signin.example/authorize' } }

        Test-ODSignInReachable -Uri 'https://signin.example' -TimeoutSeconds 3 | Should -BeTrue

        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://signin.example' -and $TimeoutSec -eq 3 }
    }

    It 'is false for a page that is not the configuration, such as a Wi-Fi login page' {
        Mock Invoke-RestMethod { '<html>Please log in</html>' }
        Test-ODSignInReachable -Uri 'https://signin.example' -TimeoutSeconds 3 | Should -BeFalse
    }

    It 'is false, and does not throw, when the request fails' {
        Mock Invoke-RestMethod { throw 'proxy authentication required' }
        Test-ODSignInReachable -Uri 'https://signin.example' -TimeoutSeconds 3 | Should -BeFalse
    }
}
