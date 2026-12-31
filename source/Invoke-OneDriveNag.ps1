#Requires -Version 5.1
<#
.SYNOPSIS
    Prompts the user to sign in, or sign back in, to OneDrive when needed, and logs
    telemetry events for Splunk.
.DESCRIPTION
    Deployed by a computer-side GPP Scheduled Task that runs as BUILTIN\Users with
    "Run only when user is logged on". Triggers are at logon, on session reconnect,
    and on unlock, repeating every few hours. The repeat catches the roughly weekly
    DISA token expiry in the middle of a session.

    Events are defined once, in the private event table (Get-ODNagEventTable). Their IDs and
    meanings are listed in the README. A new event goes in that table and in the README.

    Exits 1 when startup or the run fails. A startup failure (such as a module that can't be
    loaded) is written to the fallback log file as StartupFailed, because the logger isn't available yet.

.EXAMPLE
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Program Files\OneDriveNag\Invoke-OneDriveNag.ps1"
#>
[CmdletBinding()]
param(
    # Folder holding OneDriveNag.psd1/.psm1, OneDrivePrompt.xaml and bin\ODSyncUtil.exe; defaults to the script's folder
    [string] $ModuleRoot = '',

    # Seconds to wait for OneDrive.exe to start before evaluating its state
    [int] $ClientWaitSeconds = 120,

    # Minutes before an unanswered prompt closes itself and is logged as timed out
    [int] $PromptTimeoutMinutes = 30,

    # Prompt colors
    [ValidateSet('Green', 'Red')]
    [string] $Theme = 'Green',

    # Organization name shown in the prompt; empty shows none
    [string] $OrganizationName = '',

    # Optional Entra tenant GUID for a strict account match
    [string] $ExpectedTenantId = '',

    # Sign-in service checked when OneDrive is offline (US Government cloud); empty never prompts for an offline client
    [string] $SignInUri = 'https://login.microsoftonline.us/common/v2.0/.well-known/openid-configuration',

    # Registry key for the OneDrive Business sync account
    [string] $AccountKeyPath = 'HKCU:\Software\Microsoft\OneDrive\Accounts\Business1',

    # Application log source; must match the one Register-OneDriveNagSource.ps1 registers
    [string] $LogSource = 'OneDriveAdoption',

    # Flat file used only when the event source is not registered
    [string] $FallbackLogPath = (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'OneDriveAdoption\nag.log')
)

# Not a parameter default: Windows PowerShell 5.1 leaves $PSScriptRoot empty there when started with -File
if (-not $ModuleRoot) { $ModuleRoot = $PSScriptRoot }

# Remove any trailing backslash: in a quoted argument, \" escapes the closing quote
$ModuleRoot = $ModuleRoot.TrimEnd('\')

# WPF needs a single-threaded apartment; relaunch with -STA and pass the parameters along
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    # Forward the trimmed root, not the value as passed
    if ($PSBoundParameters.ContainsKey('ModuleRoot')) { $PSBoundParameters['ModuleRoot'] = $ModuleRoot }

    # Quote for the Windows command line: backslashes before a quote (or the closing quote) are
    # doubled and embedded quotes are escaped, so a trailing backslash or a quote can't break the arguments
    $quote = {
        param([string] $Value)
        '"' + ([regex]::Replace($Value, '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
    }
    $forwarded = foreach ($entry in $PSBoundParameters.GetEnumerator()) {
        '-{0}' -f $entry.Key
        & $quote ([string]$entry.Value)
    }
    $arguments = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (& $quote $PSCommandPath)) + $forwarded
    Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList $arguments
    return
}

# One run per session: a "Local\" mutex is scoped to this session, so repeat triggers can't stack dialogs
$mutex = $null
$ownsMutex = $false
try {
    try {
        $mutex = [System.Threading.Mutex]::new($false, 'Local\OneDriveNag')
        $ownsMutex = $mutex.WaitOne(0)
        if (-not $ownsMutex) { return }

        Import-Module -Name (Join-Path -Path $ModuleRoot -ChildPath 'OneDriveNag.psd1') -Force -ErrorAction Stop

        # One logger for the run; Invoke-ODNagRun adds to its context as the account and health state become known
        $logger = New-ODNagLogger -LogSource $LogSource -FallbackLogPath $FallbackLogPath
    }
    catch {
        # The module may not have loaded, so its logger can't be used: write to the fallback file.
        # Only cmdlets and core types here, so this also works in Constrained Language Mode.
        $failure = $_.Exception.Message
        try {
            $directory = Split-Path -Path $FallbackLogPath -Parent
            if (-not (Test-Path -Path $directory)) {
                $null = New-Item -ItemType Directory -Path $directory -Force -ErrorAction Stop
            }
            $record = [ordered]@{
                schema    = 2
                timestamp = (Get-Date).ToUniversalTime().ToString('o')
                stage     = 'StartupFailed'
                user      = $env:USERNAME
                computer  = $env:COMPUTERNAME
                error     = $failure
            }
            Add-Content -Path $FallbackLogPath -Value ($record | ConvertTo-Json -Compress) -ErrorAction Stop
        }
        catch {
            # Nowhere left to log; the exit code still reports the failure
        }
        exit 1
    }

    $healthMarker = Join-Path -Path $env:LOCALAPPDATA -ChildPath 'OneDriveAdoption\healthy.flag'
    $syncDiagnostics = Join-Path -Path $env:LOCALAPPDATA -ChildPath 'Microsoft\OneDrive\logs\Business1\SyncDiagnostics.log'

    try {
        Invoke-ODNagRun -Logger $logger -ModuleRoot $ModuleRoot -AccountKeyPath $AccountKeyPath `
            -ExpectedTenantId $ExpectedTenantId -HealthMarkerPath $healthMarker -SignInUri $SignInUri -SyncDiagnosticsPath $syncDiagnostics `
            -ClientWaitSeconds $ClientWaitSeconds -PromptTimeoutMinutes $PromptTimeoutMinutes `
            -Theme $Theme -OrganizationName $OrganizationName
    }
    catch {
        # Invoke-ODNagRun has already logged RunFailed; make Task Scheduler see the failure too
        exit 1
    }
}
finally {
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    if ($null -ne $mutex) { $mutex.Dispose() }
}
