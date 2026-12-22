# Changes

2026.12.15 - 4.0.0, safety, correctness and RMM overhaul

* BREAKING: generated passwords are at least 8 characters (`-PasswordLength` 8 to 127, was 1 to 127). Below 4 the "one of each character class" promise was false
* BREAKING: misspelled parameters are an error instead of being silently ignored. A Create with `-Pasword` used to succeed with a random password
* BREAKING: contradictory actions are an error before anything runs: Enable with Disable, Promote with Demote, Hide with Show, Delete with any other change, `-Password` with `-NoPassword`
* BREAKING: a password you supply is no longer printed back. `-EchoPassword` (or `-PasswordOutput Console`) brings the old behaviour back. Generated passwords are still printed by default
* BREAKING: an explicitly empty `-Password ''` is an error instead of quietly generating a password
* BREAKING: stricter safety guards. Disable, Demote and Delete refuse the last enabled local administrator, the account running WLAS in an interactive session, and Microsoft-account users; Enable and Promote refuse Guest, DefaultAccount and WDAGUtilityAccount. `-Force` overrides any of them and every override is logged
* BREAKING: WLAS writes an entry to the Application event log (source WLAS) for every change. `-NoEventLog` turns it off
* BREAKING: WLAS always runs in 64-bit Windows PowerShell 5.1. Started from PowerShell 7 or a 32-bit host, it relaunches itself there and passes the output and exit code back
* Group membership is compared by SID. When an orphaned domain or Entra SID makes Get-LocalGroupMember fail, WLAS reads the raw SIDs through ADSI instead, so Demote no longer reports "not an administrator" while the user stays one. A membership that can't be read either way is an error, never a silent "no"
* Running with no arguments under an RMM tool exits 2 with a message instead of waiting forever in the menu
* Hide, Show and List always use the 64-bit registry view, so a 32-bit host no longer writes to WOW6432Node and reports success
* Show deletes the UserList value instead of writing 1. Hide on a hidden account and Show on a visible one report `[NOCHANGE]`
* Every action returns a result (changed, no change, warning, failed, blocked, skipped, dry run), and the CLI, the menu and JSON all show the same thing. The menu no longer says "Promoted" when nothing happened, and no longer drops warnings
* Create rolls the account back if adding it to a group fails, so no orphan account with an unknown password is left behind. `-NoRollback` keeps it and prints the password first
* Each action runs on its own: a failure stops the remaining actions for that account (`-ContinueOnError` carries on), other accounts still run, and a `[SUMMARY]` line ends every run
* Exit codes: 0 ok, 1 failed, 2 usage error, 3 account not found, 4 blocked by a guard, 5 partial success or Audit findings, 6 pre-flight failure
* Pre-flight checks replace `#Requires`: elevation, domain controller (refused), PowerShell version and the LocalAccounts module, each with an `[ERROR]` line
* Delete removes the account first and the profile second, so a failed delete never leaves a deleted profile behind. Before deleting it reports signed-in sessions and autologon (both block unless `-Force` or `-LogOffUser`), background processes, services and scheduled tasks running as the account, and warns that EFS files and DPAPI secrets go with the profile
* New Delete options: `-LogOffUser` signs the user out first, `-ArchiveProfileTo` moves the profile folder somewhere before it is removed
* Lookups that fail for any reason other than "no such user" are reported as errors instead of "not found"
* Usernames are checked before use: no wildcards or illegal characters, 20 characters at most, not all digits, no trailing period, not the computer's name or a group's name. Non-ASCII names get a warning. `-Username '*'` used to match every account
* Description (48) and full name (256) lengths are checked up front with a clear message
* Accounts are found once and then handled by SID, so a rename partway through a run is followed
* New password sources that stay off the command line: `-PasswordFile` (with `-DeletePasswordFile`), `-PasswordEnvVar`, `-SecurePassword`
* New `-PasswordOutput Console|None|File` and `-PasswordOutputPath`. File mode writes a file only SYSTEM and Administrators can open
* New `-Raw` prints only the generated password, for RMM collector tasks
* Password generator: no modulo bias, one RNG, look-alike characters (`0 O o 1 l I`) left out of every set, never starts with a special character, and retries up to 3 times if the password policy refuses one
* New `-PasswordCharset Full|Safe|Alnum`. Safe uses only `_ . @ +` as symbols; Alnum is letters and digits only
* Create, Ensure and ResetPassword explain a password-policy refusal instead of passing on Windows' error. A blank password refused by a minimum-length policy says so
* `-Admin -NoPassword`, and Promote of an account the same run left without a password, need `-Force`, since LimitBlankPasswordUse does not stop sign-in at the keyboard. Promote of any other account Windows does not require a password for warns instead of blocking, since Windows gives no safe way to tell whether it really has one
* WLAS clears Windows' "password not required" flag on any account it sets a password on, and sets it when it removes one. New-LocalUser leaves the flag set even when it gives the account a password, which made every such account look passwordless
* Hiding an administrator needs `-Force` when nothing would record it (`-NoEventLog` and no `-LogPath`)
* New `-LogPath` appends a line per change to a file. Neither log ever contains a password
* New actions: Audit (read-only security report, with `-StaleDays` and `-Fix`), Ensure (converge an account to `-State Enabled|Disabled, Admin|Standard, Hidden|Visible`), Unlock, Rename (`-NewName`), AddToGroup and RemoveFromGroup (`-Group`, by name or SID)
* Create takes `-Group`, `-IfNotExists`, `-AccountExpires`, `-PasswordExpires`, `-MustChangePassword` and `-CannotChangePassword`. SetInfo takes the same account fields, and reports `[NOCHANGE]` when nothing differs
* Enable on an enabled account and Disable on a disabled one report `[NOCHANGE]`
* New targets: `-Sid`, `-Rid` (for example `-Rid 500` for the built-in Administrator however it was renamed), several names in `-Username`, and `-UsernameFile`
* New `-DryRun` (and `-WhatIf`, which does the same) prints a `[DRYRUN]` line per change and changes nothing. `-Confirm` prompts per change, and Delete, Disable and Demote ask in an interactive console
* New `-OutputFormat Json` writes one JSON document with every result, plus the accounts for List, the details for an info lookup and the findings for Audit
* New `-ParametersJson`, `-ParametersBase64` and `-ParametersFile` take every parameter as one JSON object, which avoids shell quoting and code page trouble with special characters in names and descriptions
* Windows LAPS and legacy Microsoft LAPS are detected from their policy keys. ResetPassword, Disable, Delete and Rename on the managed account need `-Force`
* `-Action Create,Hide` also works when an RMM tool passes it as one string through `powershell -File`
* Account information shows lockout, password dates and flags, last sign-in, expiry, groups, profile, sessions and LAPS management
* List no longer cuts long names and descriptions short at 80 columns, and calls out administrators that are not local accounts
* Two WLAS runs at once (two RMM tasks) take turns instead of racing
* New `-CheckUpdate` says whether a newer release is out. It never updates anything
* Menu: hidden password entry typed twice, an offer to copy a generated password to the clipboard and clear the screen afterwards, Delete asks you to type the account name after showing what will happen, guards show before any prompt and can be overridden by typing OVERRIDE, new Unlock, Rename, group, Audit and password-policy screens, and every name is checked as on the command line
* Help (`-h`, `-help`, `--help`, `/?`, `/help`) goes through Write-Output, so RMM tools that drop Write-Host still show it
* ADSI is always bound as `WinNT://./`, never by computer name, which cost 4.7 seconds per bind on Windows Server 2022
* `-Verbose` shows how long each phase of a run took
* The version number lives in one place, `$Script:Version`
* The entry point is `Invoke-WLAS`, so the script can be dot-sourced for testing without running
* New Pester unit and integration tests, PSScriptAnalyzer, and GitHub Actions workflows for lint, tests (Windows Server 2022 and 2025, 32-bit host, PowerShell 7 relaunch) and releases. A release attaches WLAS.ps1, a zip of the script, README, changelog and license, and SHA-256 hashes
* New `maintenance.md` and this changelog, filled in back to 1.0.0 from the git history

Reasons for changes: a review of 3.2.0 found Demote could silently fail on machines with orphaned SIDs, supplied passwords were echoed into RMM logs, typos were ignored, an argument-less run hung under RMM, 32-bit hosts wrote to the wrong registry view, the menu reported things that had not happened, and a failed Create could leave an account nobody knew the password to. The rest makes WLAS easier and safer to drive from an RMM tool. The user base is small, so it all ships at once as 4.0.0.

2026.07.01 - 3.2.0, SID on the info screens

* Account information (`-Username` without `-Action`) shows the account's SID
* The menu's manage screen shows the full name, description and SID
* README: warning about the `WsiAccount` on Entra-joined Windows 11 machines, which the built-in guard cannot recognise by SID

Reasons for changes: the SID is what the built-in account guard goes by, so it helps to see it.

2026.06.26 - 3.1.1, admin detection fix

* Group membership checks no longer filter on `PrincipalSource -eq 'Local'`, which the LocalAccounts module reports unreliably for accounts added by other tools
* Matching is anchored to `COMPUTERNAME\Name` instead, which still keeps a same-named domain account out

Reasons for changes: Promote and Demote disagreed with reality for accounts added to Administrators through Computer Management, `net localgroup` or Settings.

2026.05.31 - 3.1.0, built-in account guard

* Delete, Disable and Demote refuse the built-in Administrator, Guest and DefaultAccount (RIDs 500, 501, 503), matched by SID so renamed accounts are still caught
* WDAGUtilityAccount (RID 504, used by Application Guard and Windows Sandbox) added to the guard
* The menu no longer prints each result twice
* `-Username` rejects empty values at parameter binding

Reasons for changes: an RMM job aimed at the wrong account could lock a machine out.

2026.05.30 - 3.0.4, password length in the menu, profile deletion feedback

* The menu asks how long a generated password should be, and caps typed passwords at 127 characters
* `-PasswordLength` is validated (1 to 127)
* `-DeleteProfile` checks the profile folder is really gone and warns when Windows removed the registration but left the folder
* The version number moved to the header comment

Reasons for changes: the generator and the menu could still produce passwords Windows would never accept, and a half-removed profile went unreported.

2026.05.29 - 3.0.3, generator respects the 127-character limit

* The random password generator enforces the 127-character limit too

Reasons for changes: `-PasswordLength 128` produced a password that could never be used to sign in.

2026.05.29 - 3.0.2, hardening

* `RandomNumberGenerator.Create()` replaces the obsolete `RNGCryptoServiceProvider`
* `#Requires -Modules Microsoft.PowerShell.LocalAccounts` fails early on systems without the module
* Group membership matching excludes non-local principals and escapes the username in its regex

Reasons for changes: community feedback after the first public release.

2026.05.28 - 3.0.1, 127-character password limit (first public release)

* Supplied passwords over 127 characters are rejected. Windows accepts them but they never work for sign-in
* README section on the limit

Reasons for changes: Set-LocalUser silently accepts passwords that NTLM can never use.

2026.05.28 - 3.0.0, plain-text -Password

* BREAKING: `-Password` is always plain text. The Base64 auto-detection is gone, and so is `-PasswordPlain`
* `-PasswordBase64` is unchanged and is the way to pass special characters

Reasons for changes: guessing whether a password was Base64 got real passwords wrong.

2026.05.27 - 2.1.2, help alias fix

* Fixed a duplicate `Help` alias that broke parameter binding

Reasons for changes: bug fix.

2026.05.27 - 2.1.1, more ways to ask for help

* The help switch is now `-ShowHelp`, with `-h` and `-help` as aliases. `--help`, `/?` and `/help` also work

Reasons for changes: people type all of these.

2026.05.27 - 2.1.0, brief help

* New `-h` / `--help` prints a summary of actions and options

Reasons for changes: the full comment-based help is long for a quick lookup.

2026.05.25 - 2.0.1, shorter menu banner

* The menu banner shows "WLAS" and the version, matching the CLI output

Reasons for changes: consistency between the two modes.

2026.05.24 - 2.0.0, profile deletion and new password handling

* New `-DeleteProfile` for Delete removes the profile folder and its registry entries through `Win32_UserProfile`
* BREAKING: new password handling. `-Password` detects Base64 and decodes it, `-PasswordBase64` always decodes, `-PasswordPlain` never does

Reasons for changes: deleting an account left its profile behind, and RMM shells mangled passwords with special characters.

2026.05.23 - 1.4.0, version bump for the removed switch

* Version bumped because removing `-NoMustChangePassword` in 1.3.2 broke existing command lines

Reasons for changes: the removal was technically a breaking change.

2026.05.23 - 1.3.2, password never expires

* Accounts are created with Password Never Expires, which also clears "must change password at next sign-in"
* `-NoMustChangePassword` removed, since there is nothing left for it to do

Reasons for changes: the separate switch was redundant.

2026.05.23 - 1.3.1, repo link in the menu

* The menu shows the repository URL, clickable in terminals that support it

Reasons for changes: easier to find the project and its docs.

2026.05.23 - 1.3.0, renamed to WLAS

* Windows Local Account Manager (WLAM) is now Windows Local Account Servicer (WLAS), and `WLAM.ps1` is `WLAS.ps1`

Reasons for changes: "servicing" describes what the script does better than "managing".

2026.05.23 - 1.2.0, -NoMustChangePassword

* New `-NoMustChangePassword` stops Windows asking a passwordless account to set a password at next sign-in

Reasons for changes: passwordless kiosk-style accounts were prompted on first sign-in.

2026.05.23 - 1.1.0, -NoPassword and clearing fields

* New `-NoPassword` for Create and ResetPassword
* New `-ClearFullName` and `-ClearDescription` for SetInfo

Reasons for changes: there was no way to create a passwordless account or blank a field.

2026.05.22 - 1.0.1, version in the output

* The version number is printed in the CLI output and shown in the menu

Reasons for changes: easier troubleshooting from RMM logs.

2026.05.22 - 1.0.0, initial release (as WLAM)

* Windows Local Account Manager: one script for local accounts with an interactive menu and an argument-driven mode for RMM tools
* Actions: List, Create, Delete, Enable, Disable, ResetPassword, Promote, Demote, Hide, Show, SetInfo, combinable in one run in a fixed order
* Cryptographically random passwords when none is given (`-PasswordLength`, default 20)
* Groups resolved by SID, so it works on any Windows language
* `[OK]`, `[INFO]`, `[WARN]` and `[ERROR]` prefixes for RMM log parsing

Reasons for changes: first version.
