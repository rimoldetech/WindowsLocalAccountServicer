# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

## [4.0.0] - 2026-12-15

### Added

- New actions: `Audit` (read-only security report, with `-StaleDays` and `-Fix`), `Ensure` (bring an account to `-State Enabled|Disabled, Admin|Standard, Hidden|Visible`, creating it if needed), `Unlock`, `Rename` (`-NewName`), `AddToGroup` and `RemoveFromGroup` (`-Group`, by name or SID).
- `-Force` overrides the safety guards, since steps like disabling the built-in Administrator after making a replacement are legitimate. Every override is logged.
- More ways to pick accounts: `-Sid`, `-Rid` (`-Rid 500` is the built-in Administrator however it was renamed), several names in `-Username`, and `-UsernameFile`.
- `-DryRun` prints a `[DRYRUN]` line per change and changes nothing. `-WhatIf` does the same. `-Confirm` asks before each change.
- `-PasswordFile` (with `-DeletePasswordFile`), `-PasswordEnvVar` and `-SecurePassword`, since a password on the command line ends up in process and RMM logs.
- `-PasswordOutput Console|None|File`, `-PasswordOutputPath` and `-EchoPassword` choose where a password goes. File mode writes a file only SYSTEM and Administrators can open.
- `-Raw` prints only the generated password, so an RMM collector task can store it cleanly.
- `-PasswordCharset Full|Safe|Alnum`, since some symbols get mangled by shells. Safe uses only `_ . @ +` as symbols. Alnum is letters and digits only.
- `Create` takes `-Group`, `-IfNotExists`, `-AccountExpires`, `-PasswordExpires`, `-MustChangePassword` and `-CannotChangePassword`. `SetInfo` takes the expiry and password options too.
- `Delete` takes `-LogOffUser` to sign the user out first, and `-ArchiveProfileTo` to move the profile folder somewhere safe before the profile is removed.
- `-OutputFormat Json` writes one JSON document with every result, for scripts that would rather parse than match text.
- `-ParametersJson`, `-ParametersBase64` and `-ParametersFile` take every parameter as one JSON object, which avoids shell quoting trouble with special characters.
- `-LogPath` also appends a line per change to a file. No log ever contains a password.
- `-ContinueOnError` carries on with an account's remaining actions after one fails.
- `-CheckUpdate` says whether a newer release is out, after any other output. On its own it exits 5 if there is one, so a scheduled RMM task can alert on it. It never offers a pre-release and never updates anything.
- The menu shows a line under the repo link when a newer release is out. `-NoUpdateCheck` turns that off, for machines that should not contact GitHub.
- `-Verbose` shows how long each phase of a run took, for chasing a slow machine.
- Every run ends with a `[SUMMARY]` line. `[NOCHANGE]`, `[SKIP]` and `[DRYRUN]` join the existing prefixes.
- Account information also shows lockout, password dates and flags, last sign-in, expiry, groups, profile, sessions and LAPS management.
- `List` points out administrators that are not local accounts.
- The menu can unlock, rename, change groups, run an audit and show the password policy. It also offers to copy a generated password to the clipboard and then clears the screen, so the password does not stay in the scrollback.
- Pester tests, PSScriptAnalyzer, and GitHub Actions workflows for lint, tests and releases. A release attaches `WLAS.ps1`, a zip of the script, README, changelog and license, and SHA-256 hashes.
- `maintenance.md`, and this changelog, filled in back to 1.0.0 from the git history.

### Changed

- Breaking: generated passwords are at least 8 characters (`-PasswordLength` 8 to 127, was 1 to 127), since shorter ones could not hold one of each character type as promised.
- Breaking: a misspelled parameter is an error instead of being ignored, since `Create` with `-Pasword` used to succeed with a random password.
- Breaking: contradictory options are refused before anything runs: Enable with Disable, Promote with Demote, Hide with Show, Delete with any other change, and `-Password` with `-NoPassword`.
- Breaking: an empty `-Password ''` is an error instead of quietly generating a password.
- Breaking: errors exit with a code for the kind of failure instead of always 1, so an RMM alert can tell them apart: 1 failed, 2 usage error, 3 account not found, 4 blocked by a guard, 5 partial success, Audit findings or an available update, 6 pre-flight failure.
- Breaking: WLAS always runs in 64-bit Windows PowerShell 5.1. Started from PowerShell 7 or a 32-bit host, it relaunches itself there and passes the output and exit code back.
- Breaking: every change is written to the Application event log (source WLAS), so there is a record of what was done. `-NoEventLog` turns it off.
- Breaking: `Delete`, `Disable` and `Demote` ask for confirmation in an interactive console. RMM runs never prompt, and `-Confirm:$false` skips it.
- `Show` deletes the sign-in screen registry value instead of setting it to 1, so nothing is left behind.
- An action with nothing to do reports `[NOCHANGE]`, so a job is safe to run again.
- A failed action stops the remaining actions for that account only. Other accounts still run.
- `Delete` first reports background processes, services and scheduled tasks that use the account, and warns that encrypted files and saved passwords go with the profile.
- Generated passwords leave out look-alike characters (`0 O o 1 l I`) and never start with a symbol.
- Usernames, full names and descriptions are checked up front with a clear message, instead of failing partway through.
- When the Windows password policy refuses a password, WLAS says so in plain words, and tries up to 3 generated ones before giving up.
- The menu hides typed passwords and asks for them twice, and `Delete` asks you to type the account name after showing what will happen.
- Startup checks (elevation, domain controller, PowerShell version, LocalAccounts module) print an `[ERROR]` line each. Domain controllers are refused, since they have no local accounts.
- Two WLAS runs at once on the same machine take turns instead of racing.

### Fixed

- `Demote` no longer reports "not an administrator" while the user stays one. This happened when Administrators held a SID Windows could not resolve, which is common after leaving a domain or Entra tenant.
- Running with no arguments under an RMM tool exits with a message instead of waiting forever in the menu.
- `Hide`, `Show` and `List` work from a 32-bit host. They used to read and write the wrong registry view and report success.
- The menu reports what actually happened. It used to say "Promoted" when nothing had changed, and dropped warnings.
- `Create` removes the account again if a later step fails, so no account with an unknown password is left behind. `-NoRollback` keeps it and prints the password first.
- `Delete` removes the account before the profile, so a failed delete no longer loses the profile of an account that still exists.
- A lookup that fails for another reason is reported as an error instead of "not found".
- `-Username '*'` no longer matches every account.
- `-Action Create,Hide` works when an RMM tool passes it as one string through `powershell -File`.
- `List` no longer cuts long names and descriptions short at 80 columns.
- Help shows up in RMM tools that drop `Write-Host`.
- Accounts WLAS sets a password on are no longer flagged "password not required" by Windows, which made them look passwordless.

### Security

- Breaking: a password you supply is no longer printed back, since it ended up in RMM logs. `-EchoPassword` brings that back. Generated passwords are still printed.
- Breaking: more actions are blocked without `-Force`, since each can lock you out or open a hole: Disable, Demote or Delete of the last enabled local administrator or of the account running WLAS in a console, Disable, Delete or ResetPassword of a Microsoft account or LAPS-managed account, Enable or Promote of Guest, DefaultAccount or WDAGUtilityAccount, and Delete of a signed-in user.
- Breaking: making an administrator with no password needs `-Force`, since anyone at the keyboard could sign in as it. When Windows only hints that an account may have no password, `Promote` warns instead.
- Hiding an administrator needs `-Force` when nothing would record it (`-NoEventLog` and no `-LogPath`), since hidden administrators are a known attacker trick.
- The password generator no longer favors some characters over others.

## [3.2.0] - 2026-07-01

### Added

- Account information and the menu's manage screen show the account's SID, since that is what the built-in account guard goes by.
- README warning about the `WsiAccount` on Entra-joined Windows 11 machines, since the guard cannot recognize it by SID.

### Fixed

- The menu's manage screen shows the full name and description, which were missing.

## [3.1.1] - 2026-06-26

### Fixed

- `Promote`, `Demote` and the menu recognize administrators added through Computer Management, `net localgroup` or Settings. `Demote` used to say they were not administrators, while `Promote` failed because they already were.

## [3.1.0] - 2026-05-31

### Added

- `Delete`, `Disable` and `Demote` refuse the built-in Administrator, Guest, DefaultAccount and WDAGUtilityAccount, since a wrong RMM argument could lock you out of a machine. They are matched by SID, so renamed ones are still caught.

### Fixed

- The menu no longer prints each result twice.
- An empty `-Username` is rejected right away with a clear error.

## [3.0.4] - 2026-05-30

### Added

- The menu asks how long a generated password should be. Enter keeps the default of 20.

### Changed

- The version number is in the comment at the top of the script, where it is easier to find.

### Fixed

- The menu rejects typed passwords over 127 characters and asks again, since Windows accepts them but they never work for sign-in.
- `-DeleteProfile` warns when Windows removed the profile but left its folder on disk, instead of reporting it deleted.

## [3.0.3] - 2026-05-29

### Fixed

- `-PasswordLength` only accepts 1 to 127, since a longer generated password could never be used to sign in.

## [3.0.2] - 2026-05-29

### Changed

- WLAS stops right away with a clear error on systems without the LocalAccounts module, instead of crashing partway through.

### Fixed

- A domain account with the same name as a local one no longer counts as that local account in group checks.
- Usernames with special characters no longer break group checks.
- No more obsolete-class warnings from the password generator in PowerShell 7.

## [3.0.1] - 2026-05-29

First public release.

### Fixed

- `-Password` and `-PasswordBase64` reject passwords over 127 characters, since Windows accepts them but they never work for sign-in.

## [3.0.0] - 2026-05-28

### Changed

- Breaking: `-Password` is always plain text, since guessing whether a password was Base64 could get a real one wrong. Use `-PasswordBase64` for encoded passwords.

### Removed

- Breaking: `-PasswordPlain`, since `-Password` now does the same thing.

### Fixed

- `Create` with `-Admin` adds the account to Users as well as Administrators.

## [2.1.2] - 2026-05-27

### Fixed

- A duplicate `Help` alias that broke the script's parameters in 2.1.1.

## [2.1.1] - 2026-05-27

### Changed

- `-help`, `/?` and `/help` show the brief help too, since people type all of these. `/?` used to point to the full `Get-Help` text.

## [2.1.0] - 2026-05-27

### Added

- `-h` and `--help` print a short summary of actions and options, since the full help is long for a quick lookup.

## [2.0.1] - 2026-05-25

### Changed

- The menu banner shows just "WLAS" and the version, to match the command-line output.

## [2.0.0] - 2026-05-24

### Added

- `-DeleteProfile` removes the user's profile folder and registry entries along with the account, since `Delete` used to leave them behind.
- `-PasswordBase64` takes an encoded password, since RMM shells mangle characters like `&`, `%` and `^`.
- `-PasswordPlain` takes a password exactly as typed.

### Changed

- Breaking: `-Password` detects Base64 and decodes it. Use `-PasswordPlain` for a plain password that happens to look like Base64.

## [1.4.0] - 2026-05-23

### Changed

- Version number only, since removing `-NoMustChangePassword` in 1.3.2 was a breaking change and deserved more than a patch number.

## [1.3.2] - 2026-05-23

### Removed

- Breaking: `-NoMustChangePassword` and the matching menu question, since Password Never Expires already stops Windows asking for a new password at sign-in.

## [1.3.1] - 2026-05-23

### Added

- The menu shows the repository link, clickable in terminals that support it.

## [1.3.0] - 2026-05-23

### Changed

- Breaking: Windows Local Account Manager (WLAM) is now Windows Local Account Servicer (WLAS), and `WLAM.ps1` is now `WLAS.ps1`, since "servicing" describes what it does better.

## [1.2.0] - 2026-05-23

### Added

- `-NoMustChangePassword`, and a matching menu question, stop Windows asking a new passwordless account to set a password at first sign-in.

### Fixed

- Accounts created with `-NoPassword` get Password Never Expires, like every other account WLAS creates.

## [1.1.0] - 2026-05-23

### Added

- `-NoPassword` creates an account with no password, or removes an existing one with `ResetPassword`.
- `-ClearFullName` and `-ClearDescription` blank those fields with `SetInfo`, since there was no way to empty them.

## [1.0.1] - 2026-05-22

### Added

- The version number shows in the output and the menu, since that makes RMM logs easier to troubleshoot.

## [1.0.0] - 2026-05-22

### Added

- First version, as Windows Local Account Manager (WLAM): one script for local Windows accounts, with a menu for use at the machine and arguments for RMM tools.
- Actions: List, Create, Delete, Enable, Disable, ResetPassword, SetInfo, Promote, Demote, Hide and Show. Several can go in one run and always execute in a safe order.
- A random password is generated when none is given. `-PasswordLength` sets its length, 20 by default.
- Groups are found by SID, so it works on Windows in any language.
- Deleting an account also removes its sign-in screen registry entry, so a later account with the same name does not start hidden.
- `[OK]`, `[INFO]`, `[WARN]` and `[ERROR]` prefixes, for matching in RMM logs.

[Unreleased]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v4.0.0...HEAD
[4.0.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v3.2.0...v4.0.0
[3.2.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v3.1.1...v3.2.0
[3.1.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v3.1.0...v3.1.1
[3.1.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v3.0.4...v3.1.0
[3.0.4]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/1e571dc...v3.0.4
[3.0.3]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/d43b169...1e571dc
[3.0.2]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/v3.0.1...d43b169
[3.0.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/4f9324e...v3.0.1
[3.0.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/ca49eb8...4f9324e
[2.1.2]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/7407c7d...ca49eb8
[2.1.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/c4fc685...7407c7d
[2.1.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/35b9daa...c4fc685
[2.0.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/bca00b2...35b9daa
[2.0.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/5034b51...bca00b2
[1.4.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/7518e6f...5034b51
[1.3.2]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/ef11385...7518e6f
[1.3.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/aa9f59b...ef11385
[1.3.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/e9ee233...aa9f59b
[1.2.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/51bf4aa...e9ee233
[1.1.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/e00171d...51bf4aa
[1.0.1]: https://github.com/rimoldetech/WindowsLocalAccountServicer/compare/908fb02...e00171d
[1.0.0]: https://github.com/rimoldetech/WindowsLocalAccountServicer/tree/908fb02
