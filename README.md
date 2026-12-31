# OneDriveNag

Prompts users to sign in to OneDrive, or to sign back in when their token expires, and logs each step to the Application event log for Splunk.

It runs in each user's own session from a scheduled task. It works the same on physical machines and Citrix VDI, and needs no image change.

## Build

The source lives under `source/` and is assembled with [ModuleBuilder](https://github.com/PoshCode/ModuleBuilder). `source/build.psd1` is the build configuration.

```powershell
Build-Module -SourcePath ./source/build.psd1
```

The output lands in `build/OneDriveNag/<version>/` (gitignored). That folder is what you deploy.

## Test

Tests are [Pester 5](https://pester.dev) and live in `tests/`, outside `source/`, so the build leaves them out of its output. Run them from the repo root:

```powershell
Invoke-Pester -Path ./tests -Output Detailed
```

They mock `Invoke-ODSyncUtil`, so they need no OneDrive or `ODSyncUtil.exe`.

| Path | Purpose |
|---|---|
| `source/public/` | The exported functions, one file each: `Invoke-ODNagRun` and `New-ODNagLogger`. The build joins them into `OneDriveNag.psm1`. `Invoke-ODNagRun` performs one Run and is tested end to end in `tests/Invoke-ODNagRun.Tests.ps1`, with mocks at the private functions and a `TestDrive:` marker path. |
| `source/private/` | Every other function. The module uses them but does not export them, such as `Invoke-ODSyncUtil`. Their unit tests dot-source the files directly. |
| `source/OneDriveNag.psd1` | Module manifest. The build stamps the exported function list into the output copy. |
| `source/Invoke-OneDriveNag.ps1` | Entry point the scheduled task runs. Relaunches with `-STA`, takes the session mutex, imports the module, creates the logger and calls `Invoke-ODNagRun`, which performs the whole Run (state checks, prompt, events, marker). |
| `source/OneDrivePrompt.xaml` | WPF layout for the prompt window. It holds no title or message text, and its colors are `@Name@` placeholders filled in from `Get-ODPromptTheme`; each prompt kind's text is defined once in the module (`Get-ODPromptProfile`) and passed to `Show-ODNagDialog` by the private `Invoke-ODNagPrompt`. `Invoke-ODNagPrompt` handles a prompt of either kind (`FirstLogin` or `Reauth`) end to end: it shows the dialog, re-checks the state, logs the events and starts or restarts the client. |
| `source/Register-OneDriveNagSource.ps1` | Optional. Registers the event log source on one machine. The GPO below does the same job. |

The build copies the script, XAML and registration script next to the module, so the output folder holds everything except `ODSyncUtil.exe`. That binary reads per-user sync status; build it and add it to a `bin` folder inside the deployed folder yourself (see [Things to check in a DoD build](#things-to-check-in-a-dod-build)).

## Changes in 0.2.0

The module now exports only `Invoke-ODNagRun` and `New-ODNagLogger`. These functions are no longer exported (they are private to the module): `Get-ODAccount`, `Start-ODClient`, `Get-ODHealthState`, `Write-ODNagEvent`, `Show-ODNagDialog`, `Show-ODNagPrompt`, `Get-ODNagDecision` and `Get-ODPromptResult`. The entry script is unaffected.

`ODSyncUtil.exe` is now read from `bin\` under the module folder. Move it there when you deploy this version; left where it was, every signed-in user logs event 1010 (Unknown) and gets no re-auth prompt.

## How it works

1. Each run holds a per-session mutex, so repeat triggers can't stack dialogs. It logs event 1009 as it starts, so a healthy run still leaves a trace.
2. It waits up to 2 minutes for `OneDrive.exe` to start. A client that hasn't started yet would otherwise look signed out.
3. If no OneDrive Business account is configured, it shows the **first-login** prompt.
4. If an account is configured, it runs `ODSyncUtil.exe -q` (`-q` skips the quota lookup, which can crash the tool) and classifies the result:
   - **Healthy:** logged once each time the account recovers; no prompt.
   - **NeedsReauth** or **NotSignedIn:** shows the **re-auth** prompt.
   - **Degraded** (paused, blocked, full, error, or state 4, taken as a warning): logged; no prompt, because signing in won't fix it.
   - **Unknown** (client not running, a closed client reporting "Start OneDrive", or ODSyncUtil unavailable): logged; no prompt.
   - **Offline:** OneDrive reports an expired sign-in and a lost connection the same way. The script waits 60 seconds and checks again. If OneDrive is still offline but the sign-in service (`-SignInUri`) is reachable, it counts as **NeedsReauth**. If not, it counts as **Unknown**.

   It also logs event 1016 with counters from OneDrive's own `SyncDiagnostics.log`, to find people who are signed in but whose files aren't uploading. Microsoft doesn't document that file, so it is only reported and never affects the prompt.

   The script only gathers these facts and carries out the result. `Get-ODNagDecision` makes the choice: what to log, which prompt to show, and whether to set, clear or keep the healthy marker. The marker is cleared on NeedsReauth, NotSignedIn and Degraded, and left alone on Unknown.
5. When the prompt closes, the state is checked again and `Get-ODPromptResult` decides what follows. A re-auth prompt is acted on only if the state is still NeedsReauth or NotSignedIn, and a first-login prompt only if no account is configured yet. If the user signed in through OneDrive's own window while the prompt was open (any other result), the button they clicked is ignored, event 1014 is logged with the action and sync state, and nothing is launched.
6. Otherwise, if the user clicked **Sign in**, OneDrive is started. For a first login its sign-in window opens with the email address filled in, using Microsoft's `odopen://sync?useremail=` link. For re-auth the window opens through `odopen://launch` with an empty email box, or OneDrive is restarted if that link isn't registered. After that sign-in OneDrive says the account is already syncing. In a test, syncing started again a few minutes later. Later, timed out and dismissed launch nothing.
7. An unanswered prompt closes itself after 30 minutes and is logged as timed out.

WPF needs a single-threaded apartment, so a script started without `-STA` relaunches itself with it. The relaunch forwards the parameters with the module root's trailing backslash removed, and quotes each value so a path ending in a backslash or containing a quote reaches the new process intact.

The prompt opens in front of other windows but doesn't stay on top. If OneDrive's own sign-in window is open too, the user can bring it forward.

The script never writes to the console. If the event source isn't registered, events go to `%LOCALAPPDATA%\OneDriveAdoption\nag.log` instead.

If the script can't start (the module is missing, unreadable or blocked), it writes a `StartupFailed` record to that same file and exits 1. That record never reaches the event log, because the logger is part of the module. If a run fails after starting, it logs event 1015 and exits 1. Task Scheduler shows the exit code as the last run result.

### Parameters

| Parameter | Default | Description |
|---|---|---|
| `-ModuleRoot` | Script folder | Folder holding the module, XAML, and `bin\ODSyncUtil.exe`. |
| `-ClientWaitSeconds` | `120` | How long to wait for `OneDrive.exe` before checking state. |
| `-PromptTimeoutMinutes` | `30` | How long an unanswered prompt stays open. |
| `-Theme` | `Green` | Prompt colors: `Green` or `Red`. |
| `-OrganizationName` | Empty | Name shown in the prompt under the email address. Empty shows none. |
| `-ExpectedTenantId` | Empty | Entra tenant GUID the account must match. Empty skips the check. |
| `-SignInUri` | `https://login.microsoftonline.us/common/v2.0/.well-known/openid-configuration` | Checked when OneDrive is offline, through the user's proxy settings. The default is the US Government cloud; commercial tenants use `login.microsoftonline.com`. Empty never prompts for an offline client. |
| `-AccountKeyPath` | `HKCU:\Software\Microsoft\OneDrive\Accounts\Business1` | Registry key for the OneDrive Business account. |
| `-LogSource` | `OneDriveAdoption` | Application log source. Must match the registered source. |
| `-FallbackLogPath` | `%LOCALAPPDATA%\OneDriveAdoption\nag.log` | File used when the event source isn't registered. |

## Deployment

Deploy everything through one GPO under **Computer Configuration**, using Group Policy Preferences. Don't use a user logon script: it runs only once per logon, and users would need write access to wherever the files go.

### 1. Files (Preferences → Windows Settings → Files)

- **Action:** Update
- **Source:** `\\<domain>\NETLOGON\OneDriveNag\*`, or a DFS share Domain Computers can read. Put the contents of `build/OneDriveNag/<version>/` there, with `ODSyncUtil.exe` in a `bin` folder.
- **Destination:** `C:\Program Files\OneDriveNag`
- **Second item for `bin`:** `*` doesn't copy subfolders, so add another Files item from `...\OneDriveNag\bin\ODSyncUtil.exe` to `C:\Program Files\OneDriveNag\bin\ODSyncUtil.exe`.

The items run as SYSTEM, so users can read the files but not change them.

### 2. Event source (Preferences → Windows Settings → Registry)

- **Key:** `HKLM\SYSTEM\CurrentControlSet\Services\EventLog\Application\OneDriveAdoption`
- **Value:** `EventMessageFile` (REG_EXPAND_SZ) = `%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\EventLogMessages.dll`

This is the same value `New-EventLog` writes, so it replaces `Register-OneDriveNagSource.ps1`.

### 3. Scheduled task (Preferences → Control Panel Settings → Scheduled Tasks → Scheduled Task (At least Windows 7))

- **Run as:** `BUILTIN\Users`, with **Run only when user is logged on**. The task then runs in each user's own session, which ODSyncUtil requires.
- **Triggers:**
  - At log on, any user, 2-minute delay, repeat every 2 hours indefinitely. The repeat catches the roughly weekly DISA token expiry mid-session.
  - On connection to user session (Citrix reconnects).
  - On workstation unlock (physical machines).
- **Settings:** Run a new instance in parallel; stop if it runs longer than 1 hour.

  This doesn't stack prompts: the script's own per-session mutex makes a second run in the same session exit at once. "Do not start a new instance" only adds a risk. If a second user is logged on (fast user switching, multi-session hosts), one user's open prompt could stop the task from starting for the other. With one user per machine the two settings behave the same.
- **Action:**

  ```
  powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Program Files\OneDriveNag\Invoke-OneDriveNag.ps1"
  ```

### 4. Item-level targeting

Target the Files and Scheduled Task items at Windows 11. Start with a pilot security group.

## Things to check in a DoD build

- **Execution policy:** An AllSigned policy set by GPO overrides `-ExecutionPolicy Bypass`. Sign `Invoke-OneDriveNag.ps1`, `OneDriveNag.psm1`, and `OneDriveNag.psd1` in the build output with your code-signing certificate. Sign after building: the build rewrites the `.psm1` and `.psd1`, which breaks any signature on the source copies.
- **WDAC/AppLocker:** These run unsigned scripts in Constrained Language Mode. CLM blocks the .NET calls the script needs, so it stops at startup: no events, a `StartupFailed` record in `nag.log`, and exit code 1.
- **ODSyncUtil.exe:** It's an unsigned binary from GitHub. Build it from source in GitLab, sign it, and allow it in WDAC.
- **First boot:** Startup policy processing is asynchronous, so the files may arrive after the first logon. The task's delay and repeat triggers handle this; an early run fails and the next one retries.
- **Console flash:** `-WindowStyle Hidden` still flashes a console briefly. On Windows 11, running the command as `conhost.exe --headless powershell.exe …` usually hides it. Test before you rely on it.

## Event IDs

All events use source `OneDriveAdoption` in the Application log. The message is JSON.

| ID | Meaning |
|---|---|
| 1000 / 1001 / 1002 / 1004 | First-login prompt shown / acted / deferred / timed out or dismissed |
| 1005 / 1006 / 1007 / 1008 | Re-auth prompt shown / acted / deferred / timed out or dismissed |
| 1003 | Healthy (logged once each time the account recovers) |
| 1009 | Run started. Logged by every run, before anything else, without `upn` |
| 1010 | Unknown: client not running, client offline with the sign-in service unreachable, or ODSyncUtil unavailable; no prompt |
| 1011 | Degraded: a problem signing in won't fix; no prompt |
| 1012 | AD email lookup failed; the logon name was used instead (warning) |
| 1013 | `OneDrive.exe` not found when starting the client (error) |
| 1014 | Signed in through OneDrive's own window while the prompt was open; no action taken. `stage` says which prompt, `action` says how it closed |
| 1015 | Run failed partway; `error` holds the reason (error) |
| 1016 | Sync counters from `SyncDiagnostics.log`, logged by every run with an account and a running client. `logStatus` is `Read`, `Missing`, `Unrecognised` or `Unreadable`; `logAgeMinutes` is how old the file's report is. `reportType` is the report OneDrive last wrote: `Sync Progress` has stalls and files waiting, `Sync Verification` has files missing from the cloud, locked or too big, so some counters are absent from each event |

Events 1004 and 1008 log two stages each: `FirstLoginTimedOut` / `FirstLoginDismissed` and `ReauthTimedOut` / `ReauthDismissed`. Events are defined once, in `source/private/Get-ODNagEventTable.ps1`.

Every event includes `stage`, `user`, `computer`, `sid`, and `session`. Status events also include `upn`, `clientRunning`, `syncState`, and `syncDetail`, where `syncDetail` is the raw ODSyncUtil state text.

### Splunk

Current state per user:

```
index=wineventlog SourceName=OneDriveAdoption
| spath input=Message
| where isnotnull(upn) AND NOT stage IN ("RunFailed","SyncDiagnostics")
| stats latest(stage) as stage latest(syncState) as syncState latest(_time) as lastSeen by upn
```

A Simple XML dashboard is in `splunk/OneDriveNag.xml`. In Splunk, create a new dashboard, choose **Source** (classic), and paste the file in. It assumes `index=wineventlog` and `SourceName=OneDriveAdoption`; change the **Index** input if yours differs. Panels:

- Computers running the task (event 1009), prompt funnel, events over time (without 1009 and 1016, which nearly every run logs), and current state per user.
- Re-auth, Degraded and Unknown events by `syncDetail`, for tuning `AuthPattern` and checking offline detection.
- Machines where a prompt was shown with no outcome logged, which points to a run that was stopped or failed while the prompt was open.
- Failures (events 1012, 1013 and 1015) by error.
- Users who clicked **Sign in now**, and how many of them were healthy afterwards.
- Possible sync problems from event 1016: files missing from the cloud, problems OneDrive counted, files too big, no storage left, failed uploads, upload errors, a stall, a report over a day old, or no readable log.

## Pilot checklist

- [ ] **Tune `AuthPattern`.** The default is `signed.?out|sign.?in (required|needed)|auth|credential`, matched per root against `CurrentStateString` and `Label` only (a bare "Signed in" label is healthy). `UnknownPattern` (default `Unknown \(\d+\)|Start OneDrive`) catches a closed client. Run the pilot for a week, then check what `syncDetail` actually says when a token has expired. Don't trust the NeedsReauth match until then. Degraded and Unknown events show where the classifier is guessing.
- [ ] **Check the re-check after re-auth.** Right after a sign-in, ODSyncUtil may still report the old auth state, so the check after the prompt misses it and "Sign in now" opens the sign-in window anyway. If 1006 events are often followed shortly by 1003 for the same user, add a short delay before the check.
- [ ] **Check offline detection.** An expired sign-in should log 1005 with `syncDetail` ending in `(offline, sign-in service reachable)`. If those users log 1010 with `not reachable` instead, the check is being blocked, for example by a proxy that needs its own sign-in.
- [ ] **Check the sync counters.** Compare event 1016 with a few PCs that really have upload problems, and see how often each `reportType` appears. The upload counters appear to reset when OneDrive restarts, so read them with `uptimeSecs`. Don't alert on any of them until then.
- [ ] **Confirm the re-auth sign-in.** With an expired sign-in, leave OneDrive alone for 15 minutes. If it recovers by itself, raise the wait before the prompt. If not, sign in through `odopen://launch` and time how long syncing takes to start again. Also try it with an account that is set up but reports no sync roots (`NotSignedIn`).
- [ ] **Confirm FullLanguage mode.** Check that your WDAC/AppLocker policy runs the signed scripts in FullLanguage mode. If they drop to Constrained Language, you'll see no events at all from that user, and a `StartupFailed` record in their `nag.log`.
