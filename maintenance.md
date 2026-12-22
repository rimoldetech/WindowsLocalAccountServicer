# Maintenance

A checklist for keeping WLAS working, meant to be run every couple of months. WLAS leans on Windows itself (the LocalAccounts module, ADSI, the registry, the event log) and on GitHub's Windows runners for testing, so most breakage comes from Microsoft moving something or GitHub retiring an image. Each check says what to look at and what to change if it moved.

## Prerequisites

- A Windows 10 or 11 VM you don't mind breaking, with a snapshot to roll back to. Some checks create and delete accounts and change the Administrators group
- PowerShell 7 and Windows PowerShell 5.1 on it (5.1 is already there)
- Pester 5.5 or later and PSScriptAnalyzer: `Install-Module Pester, PSScriptAnalyzer -Scope CurrentUser`
- The repo checked out

## The checklist

1. Run the workflows from the Actions tab, each with its "Run workflow" button. A green run of both covers most of this list.
    - Lint: PSScriptAnalyzer, plain ASCII, the version check, and `-h` under 5.1 and 7.
    - Test: unit tests on Linux PowerShell 7 and Windows PowerShell 5.1, and integration tests on Windows Server 2022 and 2025 that create, change and delete real accounts, including a 32-bit host, a start from PowerShell 7, an orphaned SID in Administrators, the menu driven through stdin, and a simulated LAPS policy.
    - If one is red, the run page lists every failed test as an annotation. Start there.
    - The Test run's "WLAS phase timings" step shows how long each phase of a List run took on each image. Anything over a second deserves a look: on Windows Server 2022 an ADSI bind by computer name cost 4.7 seconds, and the Administrators read cost 5, before WLAS was changed to avoid both. Run `.\WLAS.ps1 -Action List -Verbose` on a slow machine for the same breakdown.
    - A test that couldn't run on the runner (no profile could be made, the session is session 0, and so on) shows as a skipped notice rather than a failure. Read those too: a check that used to run and now skips means the runner changed.

2. Check the runner images. GitHub retires Windows images every so often (windows-2019 went in 2025).
    - Look at the `runs-on` list in `.github/workflows/test.yml` against https://github.com/actions/runner-images.
    - Add a new Windows Server image when one appears, and drop a retired one before its jobs start failing to queue.

3. Check the actions are on their current major versions: `actions/checkout`, `actions/upload-artifact` and `actions/download-artifact` in all three workflows. A Node.js deprecation warning on the run page means it's time.

4. Check Windows PowerShell 5.1 is still on every supported Windows and still has `Microsoft.PowerShell.LocalAccounts`.
    - WLAS always relaunches into 5.1 (`Test-WlasNeedsRelaunch`, `Invoke-WlasRelaunch`). If Microsoft ever announces 5.1 is going away, that's the point to make WLAS run natively in PowerShell 7, which was a deliberate decision to put off.

5. Check the Windows LAPS policy locations still match what `Get-WlasLapsPolicy` reads. This is the least certain part of WLAS.
    - Microsoft's "Windows LAPS policy settings" page lists the registry roots: `SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS` (CSP), `SOFTWARE\Microsoft\Policies\LAPS` (Group Policy), `SOFTWARE\Microsoft\Windows\CurrentVersion\LAPS\Config` (local), and legacy `SOFTWARE\Policies\Microsoft Services\AdmPwd`.
    - The value names WLAS reads: `BackupDirectory`, `AdministratorAccountName`, `AutomaticAccountManagementEnabled`, `AutomaticAccountManagementTarget`, `AutomaticAccountManagementNameOrPrefix`, `AutomaticAccountManagementRandomizeName`, and legacy `AdmPwdEnabled` and `AdminAccountName`.
    - If any moved or a new one decides the managed account, update `$Script:LapsPolicyKeys` and `Get-WlasLapsPolicy`, and the LAPS test in `tests/Integration.Tests.ps1`.
    - On a machine with real LAPS, `.\WLAS.ps1 -Username <managed account>` should show "Managed by LAPS".

6. Check the built-in accounts. `$Script:BuiltInRids` holds 500 (Administrator), 501 (Guest), 503 (DefaultAccount) and 504 (WDAGUtilityAccount).
    - Look at Microsoft's "Well-known SIDs" page for any new local account RID Windows creates itself, and add it.
    - Check whether `WsiAccount` (Entra web sign-in) has been given a fixed RID. Today WLAS can only spot it by name.

7. Run PSScriptAnalyzer against the newest version: `Invoke-ScriptAnalyzer -Path .\WLAS.ps1 -Settings .\PSScriptAnalyzerSettings.psd1`. A new rule either gets fixed in the script or excluded in `PSScriptAnalyzerSettings.psd1` with a comment saying why. Don't exclude without the comment.

8. Check Pester. The tests need 5.5 or later. If a new major version is out, run the suites with it; if they break, either fix them or pin `-MaximumVersion` in `test.yml`.

9. Check the code-signing certificate, if the `SIGNING_CERT_PFX_BASE64` secret is set. If it expires before the next check, renew it and update both secrets. An expired certificate makes the Release workflow fail at "Sign".

9.5. Run `.\WLAS.ps1 -CheckUpdate` against the real GitHub, since CI uses a stand-in for it. It should name the newest final release, never an rc. If it can't, check the API still returns `tag_name`: `curl -s https://api.github.com/repos/rimoldetech/WindowsLocalAccountServicer/releases/latest | grep tag_name`. Release tags have to stay in the form `v4.1.0`, since the check ignores anything else.

10. Do the hand tests below on the VM, since CI can't.

11. Update the version: bump `$Script:Version` in `WLAS.ps1` (the only place it lives) and add its section to `CHANGELOG.md`. The Lint workflow fails if the two don't match.

## Hand tests

CI runs on Windows Server in a non-interactive session with no domain, no Entra, no Microsoft accounts and no real LAPS. These need a person:

- **Windows 10 and Windows 11, and Server 2016 and 2019.** Run a Create, Hide, Demote, Delete with `-DeleteProfile` and an Audit on each.
- **The menu in a real console.** Hidden password entry (nothing echoes, typing it twice), "Copy it to the clipboard?" actually copying, the screen and scrollback clearing afterwards, the repo link being clickable in Windows Terminal, Delete showing the summary and wanting the account name typed, and typing OVERRIDE on a blocked action.
- **Update notice.** With an older copy in a real console, the menu shows the yellow "Update available" line and its link is clickable. With the network unplugged the menu still opens within a couple of seconds.
- **Prompts.** `-Confirm` asking per change, Delete, Disable and Demote asking on their own in a console, and `-Confirm:$false` skipping that.
- **Last administrator.** On a VM where one local account is the only enabled admin: Demote and Disable of it must exit 4. Add an Entra or domain admin and check it still exits 4.
- **Current identity.** Signed in as an admin in a console, Disable or Demote your own account must exit 4.
- **`-LogOffUser`.** Sign a test user in (RDP or fast user switching), then Delete with `-LogOffUser -DeleteProfile`. The session should end and the profile go.
- **Entra-joined Windows 11 with a WsiAccount.** Delete of `WsiAccount` should warn. Audit should list Entra admins as information, not as local admins.
- **A Microsoft-account user.** ResetPassword and Disable should exit 4.
- **A domain controller.** Any action must exit 6 and change nothing.
- **A machine that really left a domain or an Entra tenant**, so Administrators holds SIDs that can't be resolved. List and Demote must be right. CI fakes this with a made-up SID.
- **Real Windows LAPS.** ResetPassword of the managed account must exit 4.
- **A locked-down image** where creating an event source is blocked. WLAS should warn once and carry on; `-NoEventLog` should be silent.
- **TacticalRMM.** A run with `-PasswordBase64` from a custom field, a run with `-PasswordFile`, a collector task with `-Raw` filling a custom field, a `-OutputFormat Json` run, and a `-FullName` with non-ASCII characters through `-ParametersBase64`.

## Running the tests locally

1. Unit tests, on anything with PowerShell: `.\tests\Invoke-WlasTests.ps1 -Suite Unit`. They never touch real accounts.
2. Integration tests, ONLY ON A VM YOU CAN ROLL BACK, from an elevated Windows PowerShell 5.1: `.\tests\Invoke-WlasTests.ps1 -Suite Integration`. They create and delete accounts starting with `wlt`, change Administrators, briefly set an account lockout threshold, and write a fake LAPS policy key (removed afterwards).
3. Lint: `Invoke-ScriptAnalyzer -Path .\WLAS.ps1 -Settings .\PSScriptAnalyzerSettings.psd1`. Should come back empty.

The menu test drives WLAS through redirected stdin. Normally WLAS refuses to show the menu without a console; the test sets `WLAS_TUI_ALLOW_REDIRECTED=1` to let it.

## Releasing

The Release workflow does the packaging, signing and notes. You create the release, it fills it in. The steps are in the README under "Making a release". In short:

1. Bump `$Script:Version`, add the `CHANGELOG.md` section (`## [4.1.0] - 2027-01-15`, under `## [Unreleased]`) and its link at the bottom, commit and push.
2. Create and publish the release with a new tag, `v4.1.0`, leaving the title and notes empty.
3. Actions, Release, Run workflow, pick the tag under "Use workflow from".
4. Check the release has `WLAS.ps1`, `WLAS-4.1.0.zip` and `SHA256SUMS.txt`, and the notes.

For release candidates (`v4.1.0-rc1`, ticked as a pre-release), fixes between candidates go into the same 4.1.0 section in `CHANGELOG.md` rather than one section per candidate. Update the date in its heading when the final release goes out.

`CHANGELOG.md` follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/). Newest version first, `YYYY-MM-DD` dates, and only the sections Added, Changed, Deprecated, Removed, Fixed and Security, leaving out empty ones. Write entries for people using WLAS, put the reason in the entry, and start breaking ones with "Breaking:". Work that isn't going out yet goes under `## [Unreleased]`, which Lint and the release workflow both skip.

`WLAS.ps1` keeps the same name every release, on purpose: `releases/latest/download/WLAS.ps1` always resolves to the newest final release, and the README points people there. GitHub's "latest" skips pre-releases.

Now WLAS is checked against current Windows and GitHub, linted, tested, and ready for the next couple of months.
