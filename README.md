# Windows Local Account Servicer (WLAS)

WLAS is one PowerShell script for creating, changing, auditing and removing local Windows accounts, built for [TacticalRMM](https://docs.tacticalrmm.com/) and other RMM tools, with a text menu for when you're at the machine.

Run it with arguments and it does the job, prints `[OK]` / `[WARN]` / `[ERROR]` lines and exits with a code your RMM can alert on. Run it with no arguments in a console and you get the menu.

---

## Screenshot

![TUI screenshot](screenshots/tui.png)

---

## What it does

- **Accounts:** create, delete, enable, disable, unlock, rename, and reset or remove passwords
- **Groups:** promote to or demote from Administrators, add to or remove from any local group
- **Sign-in screen:** hide or show an account
- **Converge:** `Ensure` brings an account to a stated state (exists, enabled, admin, hidden...) and reports no change on the next run
- **Audit:** a read-only report of hidden admins, enabled Guest, accounts without a password, stale accounts, orphaned entries and more
- **Safety guards:** won't disable or demote the last local admin, touch a built-in account, or delete a signed-in user unless you say `-Force`, and every override is logged
- **RMM friendly:** exit codes per outcome, `-Raw` for collector tasks, `-OutputFormat Json`, `-DryRun`, parameters as one JSON payload, and an entry in the Windows event log for every change

---

## Requirements

- Windows 10, Windows 11, or Windows Server 2016 or later. Domain controllers are refused, since they have no local accounts
- Windows PowerShell 5.1, which every supported Windows has. If you start WLAS from PowerShell 7 or a 32-bit PowerShell it relaunches itself in 64-bit Windows PowerShell 5.1 and hands the output and exit code back
- Run elevated: as Administrator, or as SYSTEM from your RMM

---

## Getting it

Every release has `WLAS.ps1` attached on its own, plus a zip with the script, README, changelog and license, plus `SHA256SUMS.txt`.

```powershell
Invoke-WebRequest https://github.com/rimoldetech/WindowsLocalAccountServicer/releases/latest/download/WLAS.ps1 -OutFile WLAS.ps1
```

Check it against the hash in the release notes before you put it in an RMM script library:

```powershell
Get-FileHash .\WLAS.ps1 -Algorithm SHA256
```

---

## Usage

### Menu

```powershell
.\WLAS.ps1
```

The menu asks GitHub once, as it opens, whether a newer release is out, and shows a yellow line under the repo link if so. It waits two seconds at most, shows nothing if GitHub can't be reached, and never updates itself. `-NoUpdateCheck` turns that off.

With no arguments and no console (an RMM job, say), WLAS prints an error and exits 2 instead of waiting for input that will never come.

### Command line and RMM

```powershell
.\WLAS.ps1 -Username <name> -Action <action[,action...]> [options]
.\WLAS.ps1 -Username <name>                     # account information
.\WLAS.ps1 -h                                   # brief help (also -help, --help, /?, /help)
```

Several actions can go in one run. They always run in this order, whatever order you give them in:

`Create, Ensure, Rename, Unlock, Enable, Disable, ResetPassword, SetInfo, Promote, Demote, AddToGroup, RemoveFromGroup, Hide, Show, Delete, List, Audit`

Contradictions (Enable with Disable, Promote with Demote, Hide with Show, Delete with anything else that changes the account) are refused before anything runs.

---

## Actions

| Action | What it does |
|---|---|
| `List` | Every local account: enabled, admin, hidden, full name, description. No `-Username` needed. |
| `Create` | New account in Users (and Administrators with `-Admin`, plus any `-Group`). Password generated unless you supply one. `-IfNotExists` makes an existing account a no-change instead of an error. |
| `Ensure` | Creates the account if it's missing, then brings it to `-State` (`Enabled` or `Disabled`, `Admin` or `Standard`, `Hidden` or `Visible`), `-Group`, `-FullName` and `-Description`. Never touches the password of an existing account. |
| `Rename` | Renames to `-NewName` and moves the sign-in screen setting with it. The profile folder keeps its old name. |
| `Unlock` | Clears a lockout. |
| `Enable` / `Disable` | Enables or disables the account. |
| `ResetPassword` | New password, generated unless you supply one. `-NoPassword` removes it. |
| `SetInfo` | Full name, description, `-AccountExpires`, `-PasswordExpires`, `-MustChangePassword`, `-CannotChangePassword`. |
| `Promote` / `Demote` | Adds to or removes from Administrators. Demote keeps the account in Users. |
| `AddToGroup` / `RemoveFromGroup` | Adds to or removes from each `-Group`, by name or SID. |
| `Hide` / `Show` | Hides the account from, or shows it on, the sign-in screen. A sign-out or restart may be needed. |
| `Delete` | Deletes the account and its sign-in screen entry. `-DeleteProfile` also removes the profile. |
| `Audit` | Read-only security report. Exits 5 when it finds something, so an RMM alert can key on it. |

Every action reports `[NOCHANGE]` instead of `[OK]` when there was nothing to do, so re-running a job is safe.

---

## Parameters

### Targets

| Parameter | Description |
|---|---|
| `-Username` | One or more account names (`-Username a,b`). Wildcards and characters Windows doesn't allow are refused. |
| `-UsernameFile` | A file with one name per line. Blank lines and `#` comments are skipped. |
| `-Sid` | One account by SID. |
| `-Rid` | One account by RID. `-Rid 500` is the built-in Administrator however it's been renamed. |

### Passwords

| Parameter | Description |
|---|---|
| (none) | A password is generated: 20 characters by default, at least one lowercase, uppercase, digit and symbol, never starting with a symbol, no look-alikes (`0 O o 1 l I`). |
| `-PasswordLength` | Generated length, 8 to 127. |
| `-PasswordCharset` | `Full` (default, symbols `!@#$%^&*()-_=+`), `Safe` (symbols `_ . @ +` only, for shells and copy-paste), `Alnum` (letters and digits only). |
| `-Password` | Plain text. An empty value is an error. A password starting with `-` has to be written `-Password:'-abc'`, or use `-PasswordBase64`. |
| `-PasswordBase64` | Base64 of the UTF-8 password, for shells that mangle `&`, `%`, `^` and friends. |
| `-PasswordFile` | First line of a file. Add `-DeletePasswordFile` to remove the file once read. |
| `-PasswordEnvVar` | Name of an environment variable holding the password. |
| `-SecurePassword` | A SecureString, if your caller has one. |
| `-NoPassword` | No password. Making that account an admin in the same run (`-Admin`, or a later Promote) needs `-Force` (see Security below). |
| `-PasswordOutput` | `Console`, `None` or `File`. Default: `Console` for a password WLAS generated, `None` for one you supplied. |
| `-PasswordOutputPath` | File or folder for `-PasswordOutput File`. Default: a new file in `%ProgramData%\WLAS`, readable by SYSTEM and Administrators only. |
| `-EchoPassword` | Print the password even if you supplied it, like 3.x did. |
| `-Raw` | Print only the password on one line and nothing else. Errors go to stderr. |

### Account fields

| Parameter | Description |
|---|---|
| `-FullName` / `-ClearFullName` | Full name, up to 256 characters, or blank it. |
| `-Description` / `-ClearDescription` | Description, up to 48 characters, or blank it. |
| `-AccountExpires` | A date (`2027-06-30`) or `Never`. |
| `-PasswordExpires` | Let the password expire under the machine's policy. New accounts get Password Never Expires otherwise, as before. On SetInfo, `-PasswordExpires:$false` turns Never Expires back on. |
| `-MustChangePassword` | Change the password at next sign-in. |
| `-CannotChangePassword` | The user can't change their own password. `-CannotChangePassword:$false` undoes it. |
| `-Admin` | With Create or Ensure, make the account an Administrator. |
| `-Group` | Group names or SIDs for Create, Ensure, AddToGroup and RemoveFromGroup. |
| `-State` | With Ensure: `Enabled`, `Disabled`, `Admin`, `Standard`, `Hidden`, `Visible`. |
| `-NewName` | With Rename. |

### Delete

| Parameter | Description |
|---|---|
| `-DeleteProfile` | Also remove the profile folder and its registry entries, the way the Delete button under System Properties, User Profiles does. |
| `-ArchiveProfileTo` | Move the profile folder into this folder first, then remove the profile's registration. Implies `-DeleteProfile`. |
| `-LogOffUser` | Sign the user out of their sessions first instead of refusing. |

### Running

| Parameter | Description |
|---|---|
| `-DryRun` | Print a `[DRYRUN]` line for each change and change nothing. `-WhatIf` does exactly the same. |
| `-Confirm` | Ask before each change. Delete, Disable and Demote also ask on their own in an interactive console; `-Confirm:$false` skips that. |
| `-Force` | Override the safety guards. Every override is printed as `[WARN]` and logged. |
| `-ContinueOnError` | Keep going with an account's remaining actions after one fails. |
| `-IfNotExists` | Create reports no change instead of failing when the account exists. |
| `-NoRollback` | If Create fails after the account was made, keep it and print its password first, instead of removing it. |
| `-OutputFormat` | `Text` (default) or `Json`. |
| `-LogPath` | Also append a line per change to this file. |
| `-NoEventLog` | Don't write to the Application event log. |
| `-StaleDays`, `-Fix` | Audit: days without a sign-in before an account counts as stale (default 90), and remove orphaned sign-in screen entries. |
| `-ParametersJson`, `-ParametersBase64`, `-ParametersFile` | Every parameter as one JSON object. Command-line values win over the payload, and unknown keys are an error. Prefer `-ParametersBase64` from an RMM tool: Windows PowerShell 5.1 and `cmd` strip the double quotes out of raw JSON on the way to the script. |
| `-CheckUpdate` | Ask GitHub whether a newer release is out, and say so after any other output. Never offers a pre-release and never updates anything. On its own it exits 5 if there's a newer release and 1 if the check failed. |
| `-NoUpdateCheck` | Keep the menu from asking GitHub about updates when it opens. |
| `-Verbose` | Also show how long each phase of the run took, for a machine where WLAS is slow. |

---

## Examples

I run most of these from TacticalRMM's script arguments box, so they're written the way they go in there.

**List accounts, or show one in detail**
```powershell
.\WLAS.ps1 -Action List
.\WLAS.ps1 -Username jdoe
```

**Create a standard user with a generated password**
```powershell
.\WLAS.ps1 -Username jdoe -Action Create -FullName "John Doe"
```

**Create a hidden admin and capture only its password**
```powershell
.\WLAS.ps1 -Username svcadmin -Action Create,Hide -Admin -Raw
```

**Make sure a service admin exists, is enabled, is an admin and is hidden (safe to run on a schedule)**
```powershell
.\WLAS.ps1 -Username svcadmin -Action Ensure -State Enabled,Admin,Hidden
```

**Reset a password from a file instead of the command line**
```powershell
.\WLAS.ps1 -Username jdoe -Action ResetPassword -PasswordFile C:\Windows\Temp\pw.txt -DeletePasswordFile
```

**Supply a password with special characters**
```powershell
# Once, in any PowerShell session:
[Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('P@ss&w0rd^'))
# Then:
.\WLAS.ps1 -Username jdoe -Action Create -PasswordBase64 <base64string>
```

**Demote and show on the sign-in screen again**
```powershell
.\WLAS.ps1 -Username jdoe -Action Demote,Show
```

**Give someone Remote Desktop access**
```powershell
.\WLAS.ps1 -Username jdoe -Action AddToGroup -Group "Remote Desktop Users"
```

**Disable the built-in Administrator once you have another admin**
```powershell
.\WLAS.ps1 -Rid 500 -Action Disable -Force
```

**Preview a delete, then do it, keeping a copy of the profile**
```powershell
.\WLAS.ps1 -Username olduser -Action Delete -DeleteProfile -DryRun
.\WLAS.ps1 -Username olduser -Action Delete -ArchiveProfileTo D:\OldProfiles
```

**Audit as JSON**
```powershell
.\WLAS.ps1 -Action Audit -OutputFormat Json
```

**Everything in one payload**
```powershell
.\WLAS.ps1 -ParametersBase64 eyJVc2VybmFtZSI6Impkb2UiLCJBY3Rpb24iOlsiQ3JlYXRlIl19
# {"Username":"jdoe","Action":["Create"]}
```

---

## Output and exit codes

Every line starts with a prefix you can match on: `[OK]`, `[INFO]`, `[WARN]`, `[ERROR]`, `[NOCHANGE]`, `[SKIP]`, `[DRYRUN]`, and a closing `[SUMMARY] 3 ok, 0 failed, 0 skipped (2 changed, 1 unchanged)`. All of it, help included, goes through `Write-Output`, so RMM tools that drop `Write-Host` still see it. With `-OutputFormat Json` stdout is one JSON document and nothing else.

| Code | Meaning |
|---|---|
| 0 | Success, including runs where nothing needed changing |
| 1 | Something failed |
| 2 | Usage error: bad or contradictory parameters, or no action and no console |
| 3 | The account doesn't exist |
| 4 | Blocked by a safety guard. `-Force` overrides it |
| 5 | Partial success (some actions or accounts failed), Audit found something, or `-CheckUpdate` on its own found a newer release |
| 6 | Pre-flight failure: not elevated, domain controller, or no Windows PowerShell 5.1 |

A misspelled parameter is rejected by PowerShell itself before WLAS starts, with PowerShell's own message and exit code.

---

## Safety guards

WLAS refuses these unless you add `-Force`. Each refusal exits 4 and says why, and each override is printed and logged.

- Disable, Demote or Delete of a built-in account (Administrator, Guest, DefaultAccount, WDAGUtilityAccount), matched by RID so renaming doesn't hide them
- Disable, Demote or Delete of the last enabled local administrator. Entra, Microsoft-account and domain admins don't count, since they need a network or cloud connection to sign in
- Disable, Demote or Delete of the account running WLAS in an interactive session
- Disable, Demote, Delete or ResetPassword on an account linked to a Microsoft account
- Enable or Promote of Guest, DefaultAccount or WDAGUtilityAccount
- Create with `-Admin -NoPassword`, or Promote of an account the same run just left without a password (Create or ResetPassword with `-NoPassword`). Promote of any other account Windows doesn't require a password for gets a `[WARN]` instead, since Windows can't say whether it actually has one
- Hide on an administrator when nothing would record it (`-NoEventLog` and no `-LogPath`)
- ResetPassword, Disable, Delete or Rename of the account Windows LAPS or legacy Microsoft LAPS manages
- Delete of a signed-in user (use `-LogOffUser` to sign them out instead) or of the automatic sign-in account
- RemoveFromGroup on Users

Before a Delete WLAS also warns about background processes, services and scheduled tasks that run as the account.

**Heads up for Entra-joined machines:** Windows 11 machines enrolled in Entra may have a `WsiAccount` used for web sign-in. Its SID isn't fixed, so WLAS can only spot it by name and warns rather than blocks. Be careful with destructive actions against it.

---

## Security considerations

**A password on the command line is not secret.** `-Password` and `-PasswordBase64` end up in the process command line (event 4688 when process auditing is on), in PowerShell script block logging (event 4104) and in your RMM's job history. Base64 gets special characters past the shell; it doesn't hide anything.

So, in order of preference:

1. Let WLAS generate the password and collect it from the output (`-Raw` makes that clean).
2. Use `-PasswordFile` with `-DeletePasswordFile`, or `-PasswordEnvVar`.
3. Use `-Password` or `-PasswordBase64` only when you have to.

A password you supply is never printed back unless you ask with `-EchoPassword`. Neither the event log nor `-LogPath` ever gets a password.

**Blank passwords.** Windows' LimitBlankPasswordUse setting stops an account with no password signing in over the network or Remote Desktop, but not at the keyboard. An admin with no password is an admin anyone at the machine can be. That's why making one needs `-Force` when WLAS knows the password is blank. When it doesn't know, it warns: the only safe hint Windows gives is the "password not required" flag, and New-LocalUser sets that even with a password. WLAS keeps the flag accurate on every account it sets or removes a password on.

**Hidden admins.** Hiding an administrator from the sign-in screen is a known attacker trick (MITRE ATT&CK T1564.002). WLAS logs every Hide, and Audit lists hidden admins, so your legitimate ones can be told apart from someone else's.

**Network access.** WLAS talks to one address, GitHub's public API for this repo's latest release, and only from the menu or with `-CheckUpdate`. It sends its own version number as the user agent and nothing about the machine or its accounts. An RMM run without `-CheckUpdate` makes no network calls.

**Audit trail.** Every change writes an Application event log entry, source `WLAS`, with who ran it, the action, the account and its SID, and the result. Event IDs: 1000 changed, 1001 no change, 1002 failed, 1003 blocked, 1004 guard overridden with `-Force`, 1005 skipped.

---

## TacticalRMM notes

- Paste `WLAS.ps1` into the script library as a PowerShell script, and put the arguments in the script arguments box. Nothing in the script needs editing per deployment. I give it a 120 second timeout.
- `-Action Create,Hide` works in the arguments box as written.
- For a password with special characters, store its Base64 in a custom field and pass `-PasswordBase64 {{agent.customfield}}`.
- To keep a generated password, run WLAS as a collector task with `-Raw` and point it at a custom field. With `-Raw` the only thing on stdout is the password, so the field gets exactly that.
- Alert on the exit code: 4 means a guard stopped something, 5 means partial success, Audit findings, or an update when you ran `-CheckUpdate` on its own.
- To hear about new versions, schedule `-CheckUpdate` on its own on ONE machine, weekly or so, and alert on exit code 5. TacticalRMM keeps one copy of the script for every agent, so one machine asking is enough.
- `-OutputFormat Json` is there when you'd rather parse than regex.

---

## Notes

- Hide only affects the account list on the sign-in screen. Settings, `net user` and other tools still show the account. A sign-out or restart may be needed either way.
- Show deletes the account's sign-in screen registry value rather than setting it to 1, so nothing is left behind. Deleting an account removes the value too, so a future account with the same name doesn't start hidden.
- WLAS always uses the 64-bit registry view and always runs in 64-bit PowerShell, so 32-bit RMM agents get the same result as everything else.
- New accounts get Password Never Expires unless you pass `-PasswordExpires` or `-MustChangePassword`. Windows won't combine Never Expires with must-change.
- `-DeleteProfile` removes the account first, then the profile. If the profile is loaded (the user or something running as them is still signed in), WLAS stops before deleting anything. Removing a profile destroys EFS-encrypted files and DPAPI-protected secrets (saved passwords, certificates) only that account could open. There's at least one edge case where Windows removes the registration but leaves the folder; WLAS warns when that happens.
- "Does not require a password" is how WLAS spots accounts that may have a blank password. Windows doesn't let anyone read a password, and WLAS won't guess at one, since every wrong guess counts towards lockout.
- Two WLAS runs at once on the same machine take turns.
- Windows LAPS is detected from its policy registry keys. If LAPS manages an account, resetting its password here puts it out of step with the password LAPS stored until the next rotation.

### Password length limit

Windows local account passwords are capped at **127 characters** by NTLM. `Set-LocalUser` accepts longer ones without complaint, but they never work for sign-in. WLAS refuses anything longer, from every source, and the generator stops at 127.

---

## Tested platforms

| Platform | Status |
|---|---|
| Windows Server 2022 and 2025, Windows PowerShell 5.1 | Tested in CI on every push, including a 32-bit host and a start from PowerShell 7 |
| Windows 10, Windows 11, Windows Server 2016 and 2019 | Expected to work. Not covered by CI, so they're on the hand-test list in `maintenance.md` |
| Domain controllers | Refused (exit 6) |

The test suites live in `tests/`. `maintenance.md` explains how to run them.

---

## Making a release

1. Bump `$Script:Version` in `WLAS.ps1`, since that's the only place the version lives.
2. In `CHANGELOG.md`, add a `## [4.1.0] - 2027-01-15` heading right under `## [Unreleased]`, so whatever was listed as unreleased now belongs to 4.1.0. The release workflow finds the section by that version number.

2.5. At the bottom of the same file, add a `[4.1.0]` compare link and point `[Unreleased]` at `v4.1.0...HEAD`, since that's what makes the version headings clickable.

3. Commit and push. Wait for Lint and Test to go green.
4. On GitHub, go to Releases, draft a new release, create a new tag there (like `v4.1.0`) and publish it. Leave the title and notes empty, since the workflow overwrites both.
5. Go to Actions, click Release, click Run workflow, pick that tag under "Use workflow from", and run it. (Typing the tag into the box works too.)
6. Check the release: titled `WLAS 4.1.0`, the `CHANGELOG.md` section as its notes with the SHA-256 hashes and a "Full changelog" link, and `WLAS.ps1`, `WLAS-4.1.0.zip` and `SHA256SUMS.txt` attached.

The workflow stops before touching anything if it was run on a branch with no tag given, if the release doesn't exist yet, if the version in `WLAS.ps1` doesn't match the tag, if `CHANGELOG.md` has no section for it, or if the release's pre-release box doesn't match the tag. Running it again on the same tag replaces the files and notes, so a fix is just a re-run.

For a release candidate, tag `v4.1.0-rc1` and tick "Set as a pre-release". The repo keeps saying 4.1.0; the attached copy gets 4.1.0-rc1 stamped in.

If the repository has `SIGNING_CERT_PFX_BASE64` and `SIGNING_CERT_PASSWORD` secrets, the workflow Authenticode-signs `WLAS.ps1` before attaching it, so it runs under an `AllSigned` execution policy. Without them the script goes out unsigned and the hashes are your check.

---

## Contributing

Contributions, bug reports, and feature requests are welcome. Please open an issue before submitting a pull request for anything beyond a minor fix so we can discuss the approach first.

---

## License

[MIT](LICENSE)
