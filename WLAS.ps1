# Windows Local Account Servicer (WLAS)
# Copyright (c) 2026 Rimolde Technology Services (RTS)
# Licensed under the MIT License - https://opensource.org/licenses/MIT
# https://github.com/rimoldetech/WindowsLocalAccountServicer
#
# The version number lives in one place only: $Script:Version below.

<#
.SYNOPSIS
    Windows Local Account Servicer (WLAS) - local account management for Windows.

.DESCRIPTION
    Services local Windows user accounts from an RMM tool, the command line, or an
    interactive text menu (run with no arguments). Creates, deletes, enables,
    disables, unlocks, renames and audits accounts, resets passwords, manages group
    membership and sign-in screen visibility. Several actions can be combined in
    one run; they always execute in a fixed, safe order.

    WLAS always runs under 64-bit Windows PowerShell 5.1. Started from PowerShell 7
    or a 32-bit host, it relaunches itself there and passes its output and exit
    code back.

.PARAMETER Username
    One or more local account names. Not needed for List or Audit. Passed without
    -Action, shows information about the account.

.PARAMETER UsernameFile
    A text file with one account name per line. Blank lines and lines starting
    with # are skipped.

.PARAMETER Sid
    Target one local account by SID instead of by name.

.PARAMETER Rid
    Target one local account by RID, for example 500 for the built-in
    Administrator however it has been renamed.

.PARAMETER Action
    One or more actions. Comma-separated or passed several times. Valid values:
        List             List local accounts
        Create           Create an account
        Ensure           Bring an account to the state given by -State (and -Group,
                         -FullName, -Description), creating it if missing
        Rename           Rename an account (-NewName)
        Unlock           Clear an account lockout
        Enable           Enable an account
        Disable          Disable an account
        ResetPassword    Set a new password (generated unless one is supplied)
        SetInfo          Change full name, description, expiry and password flags
        Promote          Add to Administrators
        Demote           Remove from Administrators (stays in Users)
        AddToGroup       Add to the groups in -Group
        RemoveFromGroup  Remove from the groups in -Group
        Hide             Hide from the sign-in screen
        Show             Show on the sign-in screen again
        Delete           Delete an account (-DeleteProfile to remove its profile too)
        Audit            Read-only security report of local accounts

.PARAMETER Password
    Password for Create, Ensure or ResetPassword, as plain text. An empty value is
    an error. Visible in the process command line and RMM logs: prefer a generated
    password, -PasswordFile or -PasswordEnvVar.

.PARAMETER PasswordBase64
    The password as Base64-encoded UTF-8, for shells that mangle special
    characters. Encode with:
    [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('YourPassword'))

.PARAMETER PasswordFile
    Read the password from the first line of this file.

.PARAMETER DeletePasswordFile
    Delete the -PasswordFile once it has been read.

.PARAMETER PasswordEnvVar
    Read the password from this environment variable.

.PARAMETER SecurePassword
    The password as a SecureString, for callers that already have one.

.PARAMETER PasswordLength
    Length of a generated password, 8 to 127. Default 20.

.PARAMETER PasswordCharset
    Characters for a generated password. Full (default): letters, digits and
    !@#$%^&*()-_=+. Safe: letters, digits and _.@+ only. Alnum: letters and
    digits only. Look-alike characters (0 O o 1 l I) are never used.

.PARAMETER PasswordOutput
    Where a password goes: Console, None or File. Default: Console for a password
    WLAS generated, None for one you supplied.

.PARAMETER PasswordOutputPath
    File or folder for -PasswordOutput File. Default: a new file in
    %ProgramData%\WLAS. The file is readable by SYSTEM and Administrators only.

.PARAMETER EchoPassword
    Print the password whatever its source. Same as -PasswordOutput Console.

.PARAMETER Raw
    Print only the generated password, on one line, and nothing else. For RMM
    collector tasks. Errors go to stderr.

.PARAMETER NoPassword
    Create the account with no password, or remove the password on ResetPassword.

.PARAMETER FullName
    Full name (up to 256 characters). Create, Ensure and SetInfo.

.PARAMETER Description
    Description (up to 48 characters). Create, Ensure and SetInfo.

.PARAMETER ClearFullName
    Blank the full name (SetInfo, Ensure).

.PARAMETER ClearDescription
    Blank the description (SetInfo, Ensure).

.PARAMETER AccountExpires
    A date the account expires, or Never. Create, Ensure and SetInfo.

.PARAMETER PasswordExpires
    Let the password expire under the machine's maximum password age. Without it,
    new accounts get Password Never Expires, as before. On SetInfo,
    -PasswordExpires:$false turns Password Never Expires back on.

.PARAMETER MustChangePassword
    The user must change the password at next sign-in. Implies -PasswordExpires.

.PARAMETER CannotChangePassword
    The user cannot change their own password. On SetInfo,
    -CannotChangePassword:$false allows it again.

.PARAMETER Admin
    With Create or Ensure, make the account an Administrator.

.PARAMETER State
    With Ensure: any of Enabled, Disabled, Admin, Standard, Hidden, Visible.

.PARAMETER Group
    Local group names or SIDs for AddToGroup, RemoveFromGroup, Create and Ensure.

.PARAMETER NewName
    The new name for Rename.

.PARAMETER IfNotExists
    Create reports no change instead of failing when the account already exists.

.PARAMETER NoRollback
    If Create fails after the account was made, leave it in place instead of
    removing it. The password is then printed before the steps that can fail.

.PARAMETER DeleteProfile
    With Delete, also remove the profile folder and its registry entries.

.PARAMETER ArchiveProfileTo
    With Delete, move the profile folder into this folder before removing the
    profile's registration. Implies -DeleteProfile.

.PARAMETER LogOffUser
    With Delete, sign the user out of their sessions first instead of refusing.

.PARAMETER Force
    Override the safety guards (built-in accounts, last administrator, signed-in
    users and so on). Every override is logged.

.PARAMETER ContinueOnError
    Carry on with the remaining actions for an account after one fails.

.PARAMETER DryRun
    Show what would change, without changing anything. Same as -WhatIf.

.PARAMETER StaleDays
    Audit: accounts unused for this many days are stale. Default 90.

.PARAMETER Fix
    Audit: remove sign-in screen entries for accounts that no longer exist.

.PARAMETER OutputFormat
    Text (default) or Json. Json writes one JSON document and nothing else.

.PARAMETER LogPath
    Also append a line per change to this file. Never contains passwords.

.PARAMETER NoEventLog
    Do not write to the Windows Application event log (source WLAS).

.PARAMETER ParametersJson
    All parameters as one JSON object, for example {"Username":"jdoe","Action":["Create"]}.
    Parameters given on the command line win over the payload.

.PARAMETER ParametersBase64
    The same JSON object, Base64-encoded UTF-8.

.PARAMETER ParametersFile
    The same JSON object, read from a UTF-8 file.

.PARAMETER CheckUpdate
    Ask GitHub whether a newer WLAS release is out, and say so after any other
    output. Pre-releases are never offered. Run on its own it exits 5 when there
    is a newer release and 1 when the check failed. Never updates anything.

.PARAMETER NoUpdateCheck
    Do not contact GitHub when the menu starts. Nothing but the menu and
    -CheckUpdate ever does.

.PARAMETER ShowHelp
    Brief help. Also -h, -help, --help, /? and /help.

.EXAMPLE
    # Launch the interactive menu
    .\WLAS.ps1

.EXAMPLE
    # List all local accounts
    .\WLAS.ps1 -Action List

.EXAMPLE
    # Create a standard user with a generated password
    .\WLAS.ps1 -Username jdoe -Action Create -FullName "John Doe"

.EXAMPLE
    # Create a hidden administrator; print only the password for an RMM collector
    .\WLAS.ps1 -Username svcadmin -Action Create,Hide -Admin -Raw

.EXAMPLE
    # Make sure an account exists, is enabled, is an administrator and is hidden
    .\WLAS.ps1 -Username svcadmin -Action Ensure -State Enabled,Admin,Hidden

.EXAMPLE
    # Reset a password from a file, then delete the file
    .\WLAS.ps1 -Username jdoe -Action ResetPassword -PasswordFile C:\temp\pw.txt -DeletePasswordFile

.EXAMPLE
    # Demote an account and show it on the sign-in screen again
    .\WLAS.ps1 -Username jdoe -Action Demote,Show

.EXAMPLE
    # Disable the built-in Administrator after making a replacement admin
    .\WLAS.ps1 -Rid 500 -Action Disable -Force

.EXAMPLE
    # Preview a delete without doing it
    .\WLAS.ps1 -Username olduser -Action Delete -DeleteProfile -DryRun

.EXAMPLE
    # Security report as JSON
    .\WLAS.ps1 -Action Audit -OutputFormat Json

.EXAMPLE
    # Brief help
    .\WLAS.ps1 -h

.NOTES
    Requires local Administrator rights and Windows PowerShell 5.1.
    Designed for TacticalRMM and similar RMM platforms.
    Exit codes: 0 success, 1 runtime failure, 2 usage error, 3 account not found,
    4 blocked by a safety guard, 5 partial success, Audit findings or an update,
    6 pre-flight failure.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param (
    [Parameter(Position = 0)]
    [string[]]$Username,

    [string]$UsernameFile,

    [string]$Sid,

    [ValidateRange(500, 2147483647)]
    [int]$Rid,

    # Checked by Assert-WlasUsage rather than ValidateSet, so "Create,Hide" also
    # works when an RMM tool passes it as one string through powershell -File.
    [string[]]$Action,

    [string]$Password,

    [string]$PasswordBase64,

    [string]$PasswordFile,

    [switch]$DeletePasswordFile,

    [string]$PasswordEnvVar,

    [securestring]$SecurePassword,

    [ValidateRange(8, 127)]
    [int]$PasswordLength,

    [ValidateSet('Full', 'Safe', 'Alnum')]
    [string]$PasswordCharset,

    [ValidateSet('Console', 'None', 'File')]
    [string]$PasswordOutput,

    [string]$PasswordOutputPath,

    [switch]$EchoPassword,

    [switch]$Raw,

    [switch]$NoPassword,

    [string]$FullName,

    [string]$Description,

    [switch]$ClearFullName,

    [switch]$ClearDescription,

    [string]$AccountExpires,

    [switch]$PasswordExpires,

    [switch]$MustChangePassword,

    [switch]$CannotChangePassword,

    [switch]$Admin,

    [string[]]$State,

    [string[]]$Group,

    [string]$NewName,

    [switch]$IfNotExists,

    [switch]$NoRollback,

    [switch]$DeleteProfile,

    [string]$ArchiveProfileTo,

    [switch]$LogOffUser,

    [switch]$Force,

    [switch]$ContinueOnError,

    [switch]$DryRun,

    [ValidateRange(1, 3650)]
    [int]$StaleDays,

    [switch]$Fix,

    [ValidateSet('Text', 'Json')]
    [string]$OutputFormat,

    [string]$LogPath,

    [switch]$NoEventLog,

    [string]$ParametersJson,

    [string]$ParametersBase64,

    [string]$ParametersFile,

    [switch]$CheckUpdate,

    [switch]$NoUpdateCheck,

    [Alias('h', 'help')]
    [switch]$ShowHelp
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

#region -- Constants -----------------------------------------------------------

# The one place the version lives. The release workflow checks it against the tag.
$Script:Version = '4.0.0'

$Script:RepoUrl = 'https://github.com/rimoldetech/WindowsLocalAccountServicer'
# GitHub's "latest" is the newest release that is not marked as a pre-release.
$Script:ReleaseApiUrl = 'https://api.github.com/repos/rimoldetech/WindowsLocalAccountServicer/releases/latest'
$Script:UpdateTimeoutSeconds = 15
$Script:UpdateMenuWaitMs = 2000   # longest the menu holds its first screen for the answer

$Script:AdminGroupSid = 'S-1-5-32-544'   # BUILTIN\Administrators
$Script:UsersGroupSid = 'S-1-5-32-545'   # BUILTIN\Users

# Accounts Windows creates itself, by RID, so renamed copies are still caught.
$Script:BuiltInRids = @{
    500 = 'Administrator'
    501 = 'Guest'
    503 = 'DefaultAccount'
    504 = 'WDAGUtilityAccount'
}
# Built-in accounts that should stay disabled and out of Administrators.
$Script:DormantBuiltInRids = @(501, 503, 504)

# Registry paths, always opened through the 64-bit view (see Open-WlasHklm).
$Script:UserListKey    = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'
$Script:WinlogonKey    = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$Script:ProfileListKey = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
$Script:ProductOptionsKey = 'SYSTEM\CurrentControlSet\Control\ProductOptions'

# Windows LAPS policy locations, highest precedence first, plus legacy Microsoft LAPS.
$Script:LapsPolicyKeys = @(
    @{ Source = 'Windows LAPS (CSP/Intune)';    Path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\LAPS' }
    @{ Source = 'Windows LAPS (Group Policy)';  Path = 'SOFTWARE\Microsoft\Policies\LAPS' }
    @{ Source = 'Windows LAPS (local config)';  Path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\LAPS\Config' }
)
$Script:LegacyLapsKey = 'SOFTWARE\Policies\Microsoft Services\AdmPwd'
$Script:LapsDefaultManagedName = 'WLapsAdmin'

$Script:EventSource = 'WLAS'
$Script:EventIds = @{
    Changed  = 1000
    NoChange = 1001
    Failed   = 1002
    Blocked  = 1003
    Override = 1004
    Skipped  = 1005
}

$Script:MutexName = 'Global\WLAS-WindowsLocalAccountServicer'
$Script:MutexWaitSeconds = 120

$Script:RelaunchEnvVar = 'WLAS_RELAUNCHED'
# Test hook: lets the CI tests drive the menu through redirected stdin.
$Script:TuiRedirectEnvVar = 'WLAS_TUI_ALLOW_REDIRECTED'

$Script:ExitCodes = @{
    Ok        = 0
    Runtime   = 1
    Usage     = 2
    NotFound  = 3
    Blocked   = 4
    Partial   = 5
    Preflight = 6
}

$Script:Defaults = @{
    PasswordLength  = 20
    PasswordCharset = 'Full'
    OutputFormat    = 'Text'
    StaleDays       = 90
}

# Parameter names, read from the param block above so the list lives in one place.
$Script:ParameterNames = @($MyInvocation.MyCommand.ScriptBlock.Ast.ParamBlock.Parameters |
    ForEach-Object { $_.Name.VariablePath.UserPath })

$Script:StateValues = @('Enabled', 'Disabled', 'Admin', 'Standard', 'Hidden', 'Visible')

# Fixed execution order, whatever order the caller passes actions in.
$Script:ActionOrder = @('Create', 'Ensure', 'Rename', 'Unlock', 'Enable', 'Disable',
                        'ResetPassword', 'SetInfo', 'Promote', 'Demote', 'AddToGroup',
                        'RemoveFromGroup', 'Hide', 'Show', 'Delete', 'List', 'Audit')
$Script:GlobalActions   = @('List', 'Audit')
$Script:PasswordActions = @('Create', 'Ensure', 'ResetPassword')
$Script:ChangingActions = @('Create', 'Ensure', 'Rename', 'Unlock', 'Enable', 'Disable',
                            'ResetPassword', 'SetInfo', 'Promote', 'Demote', 'AddToGroup',
                            'RemoveFromGroup', 'Hide', 'Show', 'Delete')

$Script:HelpTriggers = @('/?', '--help', '-help', '/help')

# Limits Windows puts on local accounts.
$Script:MaxUsernameLength    = 20
$Script:MaxPasswordLength    = 127   # NTLM limit; longer passwords are accepted but never work
$Script:MaxDescriptionLength = 48
$Script:MaxFullNameLength    = 256
$Script:UsernameIllegalChars = '"/\[]:;|=,+*?<>'

# Look-alike characters (0 O o 1 l I) are left out of every pool.
$Script:PasswordPools = @{
    Lower       = 'abcdefghijkmnpqrstuvwxyz'
    Upper       = 'ABCDEFGHJKLMNPQRSTUVWXYZ'
    Digit       = '23456789'
    SpecialFull = '!@#$%^&*()-_=+'
    SpecialSafe = '_.@+'
}
$Script:PasswordGenerateAttempts = 3

# Userflags bits (ADSI WinNT provider).
$Script:UfPasswordNotRequired = 0x20
$Script:UfDontExpirePassword = 0x10000

#endregion

#region -- Run state, output and errors ---------------------------------------

# Output is queued, then written by Publish-WlasOutput between steps. That keeps
# function return values clean (nothing leaks into the pipeline by accident) and
# lets the same messages go to stdout (CLI), the coloured menu (TUI) or one JSON
# document (-OutputFormat Json).

$Script:LinePrefixes = @{
    Info     = '[INFO]'
    Ok       = '[OK]'
    Warn     = '[WARN]'
    Error    = '[ERROR]'
    Skip     = '[SKIP]'
    NoChange = '[NOCHANGE]'
    DryRun   = '[DRYRUN]'
    Summary  = '[SUMMARY]'
}
$Script:TuiColors = @{
    Info     = 'Gray'
    Ok       = 'Green'
    Warn     = 'Yellow'
    Error    = 'Red'
    Skip     = 'DarkYellow'
    NoChange = 'DarkGray'
    DryRun   = 'Cyan'
    Summary  = 'Cyan'
    Plain    = 'Gray'
    Raw      = 'Green'
}

# -Verbose prints how long each phase took, for chasing a slow machine.
$Script:WlasClock = [System.Diagnostics.Stopwatch]::StartNew()
function Write-WlasTrace {
    param ([string]$Phase)
    Write-Verbose ('[{0,6:N0} ms] {1}' -f $Script:WlasClock.Elapsed.TotalMilliseconds, $Phase)
}

function Initialize-WlasRun {
    param (
        [string]$Mode = 'Text',
        [bool]$RawOutput = $false
    )
    $Script:Run = @{
        Mode                  = $Mode
        Raw                   = $RawOutput
        Queue                 = New-Object System.Collections.Generic.List[object]
        Messages              = New-Object System.Collections.Generic.List[object]
        Results               = New-Object System.Collections.Generic.List[object]
        Passwords             = New-Object System.Collections.Generic.List[object]
        Accounts              = $null
        AccountInfo           = New-Object System.Collections.Generic.List[object]
        Audit                 = $null
        Update                = $null
        Secrets               = New-Object System.Collections.Generic.List[string]
        SuppliedPassword      = $null
        LastGeneratedPassword = $null
        AuditFindingCount     = 0
        WhatIf                = $false
        Force                 = $false
        ContinueOnError       = $false
        Interactive           = $false
        ConfirmAll            = $false
        NoConfirm             = $false
        EventLog              = $false
        EventLogReady         = $false
        EventLogBroken        = $false
        LogPath               = $null
        LogPathBroken         = $false
        Identity              = ''
        Lock                  = $null
    }
}

Initialize-WlasRun
$Script:WlasExitCode = 0
$Script:WlasCmdlet = $null
$Script:WlasScriptPath = $PSCommandPath

function Format-WlasLine {
    param ([string]$Level, [AllowEmptyString()][string]$Text)
    if ($Script:LinePrefixes.ContainsKey($Level)) {
        return ('{0,-10} {1}' -f $Script:LinePrefixes[$Level], $Text)
    }
    return $Text
}

function Write-WlasStdErr {
    param ([string]$Text)
    [Console]::Error.WriteLine($Text)
}

function Write-WlasLine {
    param ([string]$Level, [AllowEmptyString()][string]$Text)
    $run = $Script:Run
    if ($run.Mode -eq 'Json') {
        if ($Level -ne 'Plain' -and $Level -ne 'Raw') {
            $run.Messages.Add([pscustomobject]@{ level = $Level.ToLowerInvariant(); text = $Text })
        }
        return
    }
    if ($run.Raw) {
        # -Raw: stdout carries the password and nothing else.
        if ($Level -eq 'Raw') { $run.Queue.Add([pscustomobject]@{ Level = $Level; Text = $Text }) }
        elseif ($Level -eq 'Error') { Write-WlasStdErr (Format-WlasLine -Level $Level -Text $Text) }
        return
    }
    $run.Queue.Add([pscustomobject]@{ Level = $Level; Text = $Text })
}

function Write-Info  { param ([AllowEmptyString()][string]$Msg) Write-WlasLine -Level 'Info'     -Text $Msg }
function Write-Ok    { param ([AllowEmptyString()][string]$Msg) Write-WlasLine -Level 'Ok'       -Text $Msg }
function Write-Warn  { param ([AllowEmptyString()][string]$Msg) Write-WlasLine -Level 'Warn'     -Text $Msg }
function Write-Fail  { param ([AllowEmptyString()][string]$Msg) Write-WlasLine -Level 'Error'    -Text $Msg }
function Write-Plain { param ([AllowEmptyString()][string]$Msg) Write-WlasLine -Level 'Plain'    -Text $Msg }

# Writes everything queued so far. Call only where nothing captures the output:
# Invoke-WLAS and the run loop are called bare, so Write-Output reaches stdout.
function Publish-WlasOutput {
    $run = $Script:Run
    if ($run.Queue.Count -eq 0) { return }
    $items = $run.Queue.ToArray()
    $run.Queue.Clear()
    foreach ($item in $items) {
        if ($run.Mode -eq 'Tui') {
            $colour = $Script:TuiColors[$item.Level]
            if (-not $colour) { $colour = 'Gray' }
            $line = Format-WlasLine -Level $item.Level -Text $item.Text
            if ($item.Level -ne 'Plain') { $line = '  ' + $line }
            Write-Host $line -ForegroundColor $colour
        }
        else {
            Write-Output (Format-WlasLine -Level $item.Level -Text $item.Text)
        }
    }
}

function Build-WlasError {
    param ([int]$Code, [string]$Message)
    $ex = New-Object System.Exception -ArgumentList $Message
    $ex.Data['WlasExit'] = $Code
    return $ex
}

function Get-WlasErrorCode {
    param ($ErrorRecord)
    $ex = $ErrorRecord
    if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) { $ex = $ErrorRecord.Exception }
    while ($null -ne $ex) {
        if ($ex.Data -and $ex.Data.Contains('WlasExit')) { return [int]$ex.Data['WlasExit'] }
        if ($ex -is [System.Management.Automation.ParameterBindingException]) { return $Script:ExitCodes.Usage }
        $ex = $ex.InnerException
    }
    return $Script:ExitCodes.Runtime
}

function Get-WlasErrorMessage {
    param ($ErrorRecord)
    if ($ErrorRecord -is [System.Management.Automation.ErrorRecord]) { return $ErrorRecord.Exception.Message }
    return "$ErrorRecord"
}

function Test-WlasNotFoundError {
    param ($ErrorRecord)
    $ex = $ErrorRecord.Exception
    while ($null -ne $ex) {
        if ($ex.GetType().Name -in @('UserNotFoundException', 'GroupNotFoundException', 'PrincipalNotFoundException')) {
            return $true
        }
        $ex = $ex.InnerException
    }
    return ("$($ErrorRecord.FullyQualifiedErrorId)" -like '*NotFound*')
}

function Test-WlasPasswordPolicyError {
    param ($ErrorRecord)
    $ex = $ErrorRecord.Exception
    while ($null -ne $ex) {
        if ($ex.GetType().Name -eq 'InvalidPasswordException') { return $true }
        if ($ex.Message -match 'password (does not meet|policy)') { return $true }
        $ex = $ex.InnerException
    }
    return $false
}

# Never let a password reach the Event Log or -LogPath, even inside an error text.
function Hide-WlasSecret {
    param ([AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    foreach ($secret in $Script:Run.Secrets) {
        if (-not [string]::IsNullOrEmpty($secret)) { $Text = $Text.Replace($secret, '[redacted]') }
    }
    return $Text
}

#endregion

#region -- Options -------------------------------------------------------------

$Script:CommonParameters = @('Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction',
                             'ErrorVariable', 'WarningVariable', 'InformationVariable', 'OutVariable',
                             'OutBuffer', 'PipelineVariable', 'WhatIf', 'Confirm', 'ProgressAction')

# Turns the bound parameters into one options table with defaults filled in.
# Switches become plain booleans. $o.Bound lists what the caller actually passed.
function ConvertTo-WlasOption {
    param ([hashtable]$Bound = @{})
    $o = @{}
    foreach ($key in $Script:ParameterNames) { $o[$key] = $null }
    foreach ($key in $Script:Defaults.Keys) { $o[$key] = $Script:Defaults[$key] }
    $o.Bound = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $Bound.Keys) {
        $value = $Bound[$key]
        if ($value -is [System.Management.Automation.SwitchParameter]) { $value = $value.IsPresent }
        $o[$key] = $value
        [void]$o.Bound.Add($key)
    }
    foreach ($name in @('Username', 'Action', 'State', 'Group')) {
        if ($null -eq $o[$name]) { $o[$name] = @(); continue }
        # Accept "a,b" as well as a real array: RMM tools often pass one string.
        $o[$name] = @(@($o[$name]) | ForEach-Object { "$_".Split(',') } | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    }
    # Canonical casing for actions and states, so later comparisons are simple.
    $o.Action = @($o.Action | ForEach-Object { $a = $_; $m = @($Script:ActionOrder | Where-Object { $_ -ieq $a }); if ($m.Count) { $m[0] } else { $a } })
    $o.State = @($o.State | ForEach-Object { $v = $_; $m = @($Script:StateValues | Where-Object { $_ -ieq $v }); if ($m.Count) { $m[0] } else { $v } })
    return $o
}

function Test-WlasBound {
    param ($Opt, [string]$Name)
    return $Opt.Bound.Contains($Name)
}

function Test-WlasHasAction {
    param ($Opt, [string[]]$Name)
    foreach ($n in $Name) { if (@($Opt.Action) -contains $n) { return $true } }
    return $false
}

#endregion

#region -- Validation ----------------------------------------------------------

function Build-WlasCheck {
    param ([bool]$Valid, [string]$Reason, [string]$Warning)
    return [pscustomobject]@{ Valid = $Valid; Reason = $Reason; Warning = $Warning }
}

# Checks a local account name without touching the system (SEC-8).
function Test-WlasUsername {
    param ([AllowNull()][AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrEmpty($Name)) { return (Build-WlasCheck $false 'is empty' $null) }
    if ($Name.Length -gt $Script:MaxUsernameLength) {
        return (Build-WlasCheck $false "is $($Name.Length) characters; local account names can be at most $($Script:MaxUsernameLength)" $null)
    }
    foreach ($c in $Script:UsernameIllegalChars.ToCharArray()) {
        if ($Name.IndexOf($c) -ge 0) { return (Build-WlasCheck $false "contains '$c', which is not allowed in account names" $null) }
    }
    if ($Name -match '[\x00-\x1F\x7F]') { return (Build-WlasCheck $false 'contains a control character' $null) }
    if ($Name -match '^[\s\.]+$') { return (Build-WlasCheck $false 'is only spaces or periods' $null) }
    if ($Name.Trim() -ne $Name) { return (Build-WlasCheck $false 'starts or ends with a space' $null) }
    if ($Name.EndsWith('.')) { return (Build-WlasCheck $false 'ends with a period' $null) }
    if ($Name -match '^[0-9]+$') { return (Build-WlasCheck $false 'is only digits' $null) }
    $warning = $null
    if ($Name -match '[^\x20-\x7E]') {
        $warning = "'$Name' contains non-ASCII characters, which can look like a different name. Check it is the account you mean."
    }
    return (Build-WlasCheck $true $null $warning)
}

# Checks that need the machine: a new name must not clash with the computer or a group.
function Assert-WlasNewUsername {
    param ([string]$Name)
    if ($Name -ieq $env:COMPUTERNAME) {
        throw (Build-WlasError $Script:ExitCodes.Usage "'$Name' is this computer's name. Windows does not allow an account with the same name.")
    }
    foreach ($g in @(Get-LocalGroup)) {
        if ($g.Name -ieq $Name) {
            throw (Build-WlasError $Script:ExitCodes.Usage "'$Name' is the name of the local group '$($g.Name)'. Pick another account name.")
        }
    }
}

function Test-WlasGroupReference {
    param ([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return 'is empty' }
    if ($Name -match '^S-1-[0-9-]+$') { return $null }
    if ($Name.IndexOfAny([char[]]'*?[]') -ge 0) { return 'contains a wildcard character' }
    if ($Name.Length -gt 256) { return 'is too long' }
    return $null
}

function ConvertTo-WlasExpiry {
    param ([string]$Value)
    if ($Value -ieq 'Never') { return 'Never' }
    $parsed = [datetime]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::AssumeLocal
    if ([datetime]::TryParse($Value, [System.Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$parsed)) { return $parsed }
    if ([datetime]::TryParse($Value, [System.Globalization.CultureInfo]::CurrentCulture, $styles, [ref]$parsed)) { return $parsed }
    return $null
}

function Read-WlasUsernameFile {
    param ([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw (Build-WlasError $Script:ExitCodes.Usage "-UsernameFile '$Path' does not exist.")
    }
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($line in @(Get-Content -LiteralPath $Path -Encoding UTF8)) {
        $trimmed = "$line".Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
        $names.Add($trimmed)
    }
    return $names.ToArray()
}

# Collects the names to work on from -Username and -UsernameFile, de-duplicated.
function Get-WlasRequestedName {
    param ($Opt)
    $all = New-Object System.Collections.Generic.List[string]
    foreach ($n in @($Opt.Username)) {
        if ($null -eq $n) { continue }
        # -Username 'a,b' from a shell that passes one string: split it.
        foreach ($part in "$n".Split(',')) { $all.Add($part) }
    }
    if ($Opt.UsernameFile) {
        foreach ($n in @(Read-WlasUsernameFile -Path $Opt.UsernameFile)) { $all.Add($n) }
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $unique = New-Object System.Collections.Generic.List[string]
    foreach ($n in $all) {
        if ($seen.Add($n)) { $unique.Add($n) }
        else { Write-Warn "'$n' was given more than once; it is processed once." }
    }
    return $unique.ToArray()
}

function Get-WlasStatePair {
    return @(
        @('Enabled', 'Disabled'),
        @('Admin', 'Standard'),
        @('Hidden', 'Visible')
    )
}

# All the checks that need nothing but the parameters (COR-7, SEC-4, SEC-8, COR-14).
# Runs before the relaunch and before the pre-flight, so a bad command line fails
# fast with exit code 2 on any host.
function Assert-WlasUsage {
    param ($Opt)
    $usage = $Script:ExitCodes.Usage
    $actions = @($Opt.Action)
    foreach ($a in $actions) {
        if ($Script:ActionOrder -notcontains $a) {
            throw (Build-WlasError $usage "Unknown action '$a'. Valid actions: $($Script:ActionOrder -join ', ').")
        }
    }
    foreach ($v in @($Opt.State)) {
        if ($Script:StateValues -notcontains $v) {
            throw (Build-WlasError $usage "Unknown -State '$v'. Valid values: $($Script:StateValues -join ', ').")
        }
    }
    $changing = @($actions | Where-Object { $Script:ChangingActions -contains $_ })

    # Targets
    $names = @(Get-WlasRequestedName -Opt $Opt)
    $hasSid = Test-WlasBound $Opt 'Sid'
    $hasRid = Test-WlasBound $Opt 'Rid'
    if ($hasSid -and $hasRid) { throw (Build-WlasError $usage 'Use -Sid or -Rid, not both.') }
    if (($hasSid -or $hasRid) -and $names.Count -gt 0) {
        throw (Build-WlasError $usage '-Sid and -Rid target one account; do not combine them with -Username or -UsernameFile.')
    }
    if ($hasSid -and ($Opt.Sid -notmatch '^S-1-5-21-\d+-\d+-\d+-\d+$')) {
        throw (Build-WlasError $usage "-Sid '$($Opt.Sid)' is not a local account SID (S-1-5-21-...).")
    }
    foreach ($n in $names) {
        $check = Test-WlasUsername -Name $n
        if (-not $check.Valid) { throw (Build-WlasError $usage "Username '$n' $($check.Reason).") }
        if ($check.Warning) { Write-Warn $check.Warning }
    }
    $targetCount = $names.Count
    if ($hasSid -or $hasRid) { $targetCount = 1 }

    $perTarget = @($actions | Where-Object { $Script:GlobalActions -notcontains $_ })
    if ($perTarget.Count -gt 0 -and $targetCount -eq 0) {
        throw (Build-WlasError $usage "A target is needed for: $($perTarget -join ', '). Use -Username, -UsernameFile, -Sid or -Rid.")
    }
    if ($actions.Count -gt 0 -and $perTarget.Count -eq 0 -and $targetCount -gt 0) {
        Write-Warn "The account name is ignored by $($actions -join ' and '), which cover every account."
    }
    if (($hasSid -or $hasRid) -and (Test-WlasHasAction $Opt 'Create')) {
        throw (Build-WlasError $usage 'Create needs a name. It cannot create an account from -Sid or -Rid.')
    }

    # Contradictions
    foreach ($pair in @(@('Enable', 'Disable'), @('Promote', 'Demote'), @('Hide', 'Show'), @('AddToGroup', 'RemoveFromGroup'))) {
        if ((Test-WlasHasAction $Opt $pair[0]) -and (Test-WlasHasAction $Opt $pair[1])) {
            throw (Build-WlasError $usage "$($pair[0]) and $($pair[1]) contradict each other. Pick one.")
        }
    }
    if ((Test-WlasHasAction $Opt 'Delete') -and $changing.Count -gt 1) {
        $others = @($changing | Where-Object { $_ -ne 'Delete' })
        throw (Build-WlasError $usage "Delete cannot be combined with $($others -join ', '). Run them separately.")
    }
    if (Test-WlasHasAction $Opt 'Ensure') {
        $clash = @($actions | Where-Object { @('Create', 'Enable', 'Disable', 'Promote', 'Demote', 'Hide', 'Show', 'SetInfo', 'AddToGroup', 'ResetPassword', 'Rename') -contains $_ })
        if ($clash.Count -gt 0) {
            throw (Build-WlasError $usage "Ensure already covers what $($clash -join ', ') would do, and never touches an existing password. Use Ensure alone.")
        }
    }
    if ((Test-WlasHasAction $Opt 'Rename') -and (Test-WlasHasAction $Opt 'Create')) {
        throw (Build-WlasError $usage 'Create and Rename in one run is ambiguous. Create the account with the name you want.')
    }
    if (Test-WlasHasAction $Opt 'Rename') {
        if (-not $Opt.NewName) { throw (Build-WlasError $usage 'Rename needs -NewName.') }
        if ($targetCount -gt 1) { throw (Build-WlasError $usage 'Rename works on one account at a time.') }
        $check = Test-WlasUsername -Name $Opt.NewName
        if (-not $check.Valid) { throw (Build-WlasError $usage "-NewName '$($Opt.NewName)' $($check.Reason).") }
        if ($check.Warning) { Write-Warn $check.Warning }
    }
    elseif (Test-WlasBound $Opt 'NewName') { Write-Warn '-NewName is ignored without the Rename action.' }

    # Ensure state
    $state = @($Opt.State)
    if ($Opt.Admin -and (Test-WlasHasAction $Opt 'Ensure')) { $state += 'Admin' }
    foreach ($pair in @(Get-WlasStatePair)) {
        if ($state -contains $pair[0] -and $state -contains $pair[1]) {
            throw (Build-WlasError $usage "-State $($pair[0]) and $($pair[1]) contradict each other.")
        }
    }
    if ($state.Count -gt 0 -and -not (Test-WlasHasAction $Opt 'Ensure') -and (Test-WlasBound $Opt 'State')) {
        Write-Warn '-State is ignored without the Ensure action.'
    }

    # Groups
    if ((Test-WlasHasAction $Opt @('AddToGroup', 'RemoveFromGroup')) -and @($Opt.Group).Count -eq 0) {
        throw (Build-WlasError $usage 'AddToGroup and RemoveFromGroup need -Group.')
    }
    foreach ($g in @($Opt.Group)) {
        $problem = Test-WlasGroupReference -Name $g
        if ($problem) { throw (Build-WlasError $usage "-Group '$g' $problem.") }
    }
    if (@($Opt.Group).Count -gt 0 -and -not (Test-WlasHasAction $Opt @('Create', 'Ensure', 'AddToGroup', 'RemoveFromGroup'))) {
        Write-Warn '-Group is ignored without Create, Ensure, AddToGroup or RemoveFromGroup.'
    }

    # Passwords (SEC-4, COR-14)
    $sources = @('Password', 'PasswordBase64', 'PasswordFile', 'PasswordEnvVar', 'SecurePassword') | Where-Object { Test-WlasBound $Opt $_ }
    $sources = @($sources)
    if ($sources.Count -gt 1) {
        throw (Build-WlasError $usage "Give the password one way only. Got: -$($sources -join ', -').")
    }
    if ($sources.Count -eq 1 -and $Opt.NoPassword) {
        throw (Build-WlasError $usage "-NoPassword and -$($sources[0]) contradict each other. Pick one.")
    }
    if ((Test-WlasBound $Opt 'Password') -and [string]::IsNullOrEmpty($Opt.Password)) {
        throw (Build-WlasError $usage '-Password is empty. Leave it out to get a generated password, or use -NoPassword for none.')
    }
    if ((Test-WlasBound $Opt 'Password') -and $Opt.Password.Length -gt $Script:MaxPasswordLength) {
        throw (Build-WlasError $usage "The password is $($Opt.Password.Length) characters. Windows local account passwords can be at most $($Script:MaxPasswordLength).")
    }
    if (Test-WlasBound $Opt 'PasswordBase64') {
        $decoded = ConvertFrom-WlasBase64Password -Value $Opt.PasswordBase64
        if ($decoded.Length -gt $Script:MaxPasswordLength) {
            throw (Build-WlasError $usage "The decoded password is $($decoded.Length) characters. Windows local account passwords can be at most $($Script:MaxPasswordLength).")
        }
    }
    foreach ($name in @('PasswordFile', 'PasswordEnvVar')) {
        if ((Test-WlasBound $Opt $name) -and [string]::IsNullOrWhiteSpace([string]$Opt[$name])) {
            throw (Build-WlasError $usage "-$name is empty.")
        }
    }
    $usesPassword = Test-WlasHasAction $Opt $Script:PasswordActions
    if (($sources.Count -gt 0 -or $Opt.NoPassword) -and -not $usesPassword) {
        Write-Warn 'The password options are ignored without Create, Ensure or ResetPassword.'
    }
    if ($Opt.DeletePasswordFile -and -not (Test-WlasBound $Opt 'PasswordFile')) {
        Write-Warn '-DeletePasswordFile is ignored without -PasswordFile.'
    }
    if (((Test-WlasBound $Opt 'PasswordLength') -or (Test-WlasBound $Opt 'PasswordCharset')) -and ($sources.Count -gt 0 -or $Opt.NoPassword)) {
        Write-Warn '-PasswordLength and -PasswordCharset only apply to generated passwords.'
    }

    # Password output (SEC-1)
    if ($Opt.EchoPassword -and $Opt.PasswordOutput -and $Opt.PasswordOutput -ne 'Console') {
        throw (Build-WlasError $usage "-EchoPassword means -PasswordOutput Console, which contradicts -PasswordOutput $($Opt.PasswordOutput).")
    }
    if ($Opt.Raw) {
        if ($Opt.OutputFormat -eq 'Json') { throw (Build-WlasError $usage '-Raw and -OutputFormat Json contradict each other. Pick one.') }
        if ($Opt.PasswordOutput -and $Opt.PasswordOutput -ne 'Console') {
            throw (Build-WlasError $usage "-Raw prints the password, which contradicts -PasswordOutput $($Opt.PasswordOutput).")
        }
        if ($targetCount -gt 1) { throw (Build-WlasError $usage '-Raw prints one password, so it works on one account at a time.') }
        if (-not $usesPassword) { throw (Build-WlasError $usage '-Raw needs Create, Ensure or ResetPassword.') }
    }
    if ((Test-WlasBound $Opt 'PasswordOutputPath') -and $Opt.PasswordOutput -ne 'File') {
        Write-Warn '-PasswordOutputPath is ignored without -PasswordOutput File.'
    }

    if ($Opt.CheckUpdate -and $Opt.NoUpdateCheck) {
        throw (Build-WlasError $usage '-CheckUpdate and -NoUpdateCheck contradict each other. Pick one.')
    }

    # Account fields (SEC-8)
    if ($Opt.FullName -and $Opt.FullName.Length -gt $Script:MaxFullNameLength) {
        throw (Build-WlasError $usage "-FullName is $($Opt.FullName.Length) characters. Windows allows at most $($Script:MaxFullNameLength).")
    }
    if ($Opt.Description -and $Opt.Description.Length -gt $Script:MaxDescriptionLength) {
        throw (Build-WlasError $usage "-Description is $($Opt.Description.Length) characters. Windows allows at most $($Script:MaxDescriptionLength).")
    }
    if ($Opt.ClearFullName -and $Opt.FullName) { Write-Warn '-FullName is ignored because -ClearFullName is also set.' }
    if ($Opt.ClearDescription -and $Opt.Description) { Write-Warn '-Description is ignored because -ClearDescription is also set.' }
    if (Test-WlasBound $Opt 'AccountExpires') {
        if ($null -eq (ConvertTo-WlasExpiry -Value $Opt.AccountExpires)) {
            throw (Build-WlasError $usage "-AccountExpires '$($Opt.AccountExpires)' is not a date. Use a date such as 2027-06-30, or Never.")
        }
    }
    if ($Opt.MustChangePassword -and $Opt.CannotChangePassword) {
        throw (Build-WlasError $usage '-MustChangePassword and -CannotChangePassword contradict each other.')
    }
    if ($Opt.MustChangePassword -and (Test-WlasBound $Opt 'PasswordExpires') -and -not $Opt.PasswordExpires) {
        throw (Build-WlasError $usage '-MustChangePassword needs the password to be able to expire, which contradicts -PasswordExpires:$false.')
    }
    if ((Test-WlasHasAction $Opt 'SetInfo')) {
        $fields = @('FullName', 'Description', 'ClearFullName', 'ClearDescription', 'AccountExpires', 'PasswordExpires', 'MustChangePassword', 'CannotChangePassword')
        $given = @($fields | Where-Object { Test-WlasBound $Opt $_ })
        if ($given.Count -eq 0) {
            throw (Build-WlasError $usage 'SetInfo needs at least one of -FullName, -Description, -ClearFullName, -ClearDescription, -AccountExpires, -PasswordExpires, -MustChangePassword or -CannotChangePassword.')
        }
    }

    # Ignored switches (COR-7)
    if ($Opt.Admin -and -not (Test-WlasHasAction $Opt @('Create', 'Ensure'))) { Write-Warn '-Admin is ignored without Create or Ensure. Use Promote for an existing account.' }
    if ($Opt.IfNotExists -and -not (Test-WlasHasAction $Opt 'Create')) { Write-Warn '-IfNotExists is ignored without Create.' }
    if ($Opt.NoRollback -and -not (Test-WlasHasAction $Opt @('Create', 'Ensure'))) { Write-Warn '-NoRollback is ignored without Create or Ensure.' }
    $isDelete = Test-WlasHasAction $Opt 'Delete'
    foreach ($name in @('DeleteProfile', 'ArchiveProfileTo', 'LogOffUser')) {
        if ((Test-WlasBound $Opt $name) -and $Opt[$name] -and -not $isDelete) { Write-Warn "-$name is ignored without Delete." }
    }
    if ((Test-WlasBound $Opt 'ArchiveProfileTo') -and [string]::IsNullOrWhiteSpace($Opt.ArchiveProfileTo)) {
        throw (Build-WlasError $usage '-ArchiveProfileTo is empty.')
    }
    foreach ($name in @('StaleDays', 'Fix')) {
        if ((Test-WlasBound $Opt $name) -and -not (Test-WlasHasAction $Opt 'Audit')) { Write-Warn "-$name is ignored without Audit." }
    }
    if ((Test-WlasBound $Opt 'LogPath') -and [string]::IsNullOrWhiteSpace($Opt.LogPath)) {
        throw (Build-WlasError $usage '-LogPath is empty.')
    }
}

#endregion

#region -- Passwords -------------------------------------------------------------

function ConvertFrom-WlasBase64Password {
    param ([AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw (Build-WlasError $Script:ExitCodes.Usage '-PasswordBase64 is empty.')
    }
    try {
        $decoded = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Value.Trim()))
    }
    catch {
        throw (Build-WlasError $Script:ExitCodes.Usage "-PasswordBase64 is not valid Base64: $(Get-WlasErrorMessage $_)")
    }
    if ($decoded.Length -eq 0) {
        throw (Build-WlasError $Script:ExitCodes.Usage '-PasswordBase64 decodes to an empty password. Use -NoPassword for none.')
    }
    return $decoded
}

function ConvertFrom-WlasSecureString {
    param ([securestring]$Secure)
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

function ConvertTo-WlasSecureString {
    param ([AllowEmptyString()][string]$Plain)
    if ([string]::IsNullOrEmpty($Plain)) { return (New-Object System.Security.SecureString) }
    return (ConvertTo-SecureString -String $Plain -AsPlainText -Force)
}

# Uniform random index in [0, Max) with rejection sampling, so no character is
# more likely than another (SEC-3).
function Get-WlasRandomIndex {
    param ([System.Security.Cryptography.RandomNumberGenerator]$Rng, [int]$Max)
    $buffer = New-Object byte[] 4
    $range = [uint64]4294967296
    $limit = $range - ($range % [uint64]$Max)
    while ($true) {
        $Rng.GetBytes($buffer)
        $value = [uint64][BitConverter]::ToUInt32($buffer, 0)
        if ($value -lt $limit) { return [int]($value % [uint64]$Max) }
    }
}

function Get-WlasPasswordClass {
    param ([string]$Charset = 'Full')
    $classes = @($Script:PasswordPools.Lower, $Script:PasswordPools.Upper, $Script:PasswordPools.Digit)
    switch ($Charset) {
        'Full'  { $classes += $Script:PasswordPools.SpecialFull }
        'Safe'  { $classes += $Script:PasswordPools.SpecialSafe }
        'Alnum' { }
        default { throw (Build-WlasError $Script:ExitCodes.Usage "Unknown password charset '$Charset'.") }
    }
    return $classes
}

# One character from every class, the rest from all of them, shuffled, and never
# starting with a special character (a leading - # @ or $ breaks a later
# -Password argument in PowerShell).
function Get-RandomPassword {
    param (
        [ValidateRange(8, 127)]
        [int]$Length = 20,

        [ValidateSet('Full', 'Safe', 'Alnum')]
        [string]$Charset = 'Full'
    )
    $classes = @(Get-WlasPasswordClass -Charset $Charset)
    $all = -join $classes
    $alnum = $Script:PasswordPools.Lower + $Script:PasswordPools.Upper + $Script:PasswordPools.Digit
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $chars = New-Object System.Collections.Generic.List[char]
        foreach ($class in $classes) { $chars.Add($class[(Get-WlasRandomIndex -Rng $rng -Max $class.Length)]) }
        while ($chars.Count -lt $Length) { $chars.Add($all[(Get-WlasRandomIndex -Rng $rng -Max $all.Length)]) }
        $result = $chars.ToArray()
        do {
            for ($i = $result.Length - 1; $i -gt 0; $i--) {
                $j = Get-WlasRandomIndex -Rng $rng -Max ($i + 1)
                $tmp = $result[$i]; $result[$i] = $result[$j]; $result[$j] = $tmp
            }
        } while ($alnum.IndexOf($result[0]) -lt 0)
        return (-join $result)
    }
    finally {
        $rng.Dispose()
    }
}

# Works out the password for this run once: Generate, Blank, or Supplied with its
# value. Reading -PasswordFile here means -DeletePasswordFile removes it right away.
function Resolve-WlasPasswordSource {
    param ($Opt)
    $usage = $Script:ExitCodes.Usage
    if ($Opt.NoPassword) { return [pscustomobject]@{ Kind = 'Blank'; Value = ''; From = '-NoPassword' } }
    $value = $null
    $from = $null
    if (Test-WlasBound $Opt 'Password') {
        $value = $Opt.Password; $from = '-Password'
    }
    elseif (Test-WlasBound $Opt 'PasswordBase64') {
        $value = ConvertFrom-WlasBase64Password -Value $Opt.PasswordBase64; $from = '-PasswordBase64'
    }
    elseif (Test-WlasBound $Opt 'PasswordFile') {
        $path = $Opt.PasswordFile
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw (Build-WlasError $usage "-PasswordFile '$path' does not exist.") }
        $value = "$(Get-Content -LiteralPath $path -TotalCount 1 -Encoding UTF8)".TrimEnd("`r", "`n")
        $from = '-PasswordFile'
        if ($Opt.DeletePasswordFile) {
            try { Remove-Item -LiteralPath $path -Force -ErrorAction Stop; Write-Info "Deleted the password file '$path'." }
            catch { Write-Warn "Could not delete the password file '$path': $(Get-WlasErrorMessage $_)" }
        }
        if ($value.Length -eq 0) { throw (Build-WlasError $usage "The first line of -PasswordFile '$path' is empty.") }
    }
    elseif (Test-WlasBound $Opt 'PasswordEnvVar') {
        $value = [Environment]::GetEnvironmentVariable($Opt.PasswordEnvVar, 'Process')
        $from = '-PasswordEnvVar'
        if ([string]::IsNullOrEmpty($value)) { throw (Build-WlasError $usage "The environment variable '$($Opt.PasswordEnvVar)' is not set or is empty.") }
    }
    elseif (Test-WlasBound $Opt 'SecurePassword') {
        if ($null -eq $Opt.SecurePassword) { throw (Build-WlasError $usage '-SecurePassword is empty.') }
        $value = ConvertFrom-WlasSecureString -Secure $Opt.SecurePassword
        $from = '-SecurePassword'
        if ($value.Length -eq 0) { throw (Build-WlasError $usage '-SecurePassword is empty. Use -NoPassword for none.') }
    }
    else {
        return [pscustomobject]@{ Kind = 'Generate'; Value = $null; From = 'generated' }
    }
    if ($value.Length -gt $Script:MaxPasswordLength) {
        throw (Build-WlasError $usage "The password from $from is $($value.Length) characters. Windows local account passwords can be at most $($Script:MaxPasswordLength).")
    }
    $Script:Run.Secrets.Add($value)
    return [pscustomobject]@{ Kind = 'Supplied'; Value = $value; From = $from }
}

function Get-WlasPasswordOutputMode {
    param ($Opt, [bool]$Generated)
    if ($Opt.EchoPassword) { return 'Console' }
    if ($Opt.PasswordOutput) { return $Opt.PasswordOutput }
    if ($Generated) { return 'Console' }
    return 'None'
}

# A file only SYSTEM and Administrators can open, created with that ACL from the
# start so the password is never readable by anyone else, even briefly.
function Write-WlasPasswordFile {
    param ($Opt, [string]$UserName, [string]$Password)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $fileName = 'password-{0}-{1}.txt' -f $UserName, $stamp
    $path = $Opt.PasswordOutputPath
    if ([string]::IsNullOrWhiteSpace($path)) {
        $path = Join-Path (Join-Path $env:ProgramData 'WLAS') $fileName
    }
    elseif (Test-Path -LiteralPath $path -PathType Container) {
        $path = Join-Path $path $fileName
    }
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $security = New-Object System.Security.AccessControl.FileSecurity
    $security.SetAccessRuleProtection($true, $false)
    foreach ($sidText in @('S-1-5-18', $Script:AdminGroupSid)) {
        $identity = New-Object System.Security.Principal.SecurityIdentifier -ArgumentList $sidText
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule -ArgumentList $identity, 'FullControl', 'Allow'
        $security.AddAccessRule($rule)
    }
    $stream = New-Object System.IO.FileStream -ArgumentList $path, ([System.IO.FileMode]::CreateNew),
        ([System.Security.AccessControl.FileSystemRights]::Write), ([System.IO.FileShare]::None), 4096,
        ([System.IO.FileOptions]::None), $security
    try {
        $bytes = (New-Object System.Text.UTF8Encoding -ArgumentList $false).GetBytes($Password + "`r`n")
        $stream.Write($bytes, 0, $bytes.Length)
    }
    finally {
        $stream.Dispose()
    }
    return $path
}

# Sends a password wherever -PasswordOutput says (SEC-1). The only function that
# ever prints a password; nothing here goes to the Event Log or -LogPath.
function Publish-WlasPassword {
    param ($Opt, [string]$UserName, [string]$Password, [bool]$Generated, [string]$Label = 'Password')
    if (-not $Script:Run.Secrets.Contains($Password)) { $Script:Run.Secrets.Add($Password) }
    $mode = Get-WlasPasswordOutputMode -Opt $Opt -Generated $Generated
    switch ($mode) {
        'Console' {
            if ($Script:Run.Mode -eq 'Json') {
                $Script:Run.Passwords.Add([pscustomobject]@{ user = $UserName; password = $Password; generated = $Generated })
            }
            elseif ($Script:Run.Raw) {
                Write-WlasLine -Level 'Raw' -Text $Password
            }
            elseif ($Script:Run.Mode -eq 'Tui') {
                if ($Generated) { $Script:Run.LastGeneratedPassword = $Password }
                else { Write-Info 'Password set (as supplied).' }
            }
            else {
                Write-Info "${Label}: $Password"
            }
        }
        'None' {
            if ($Generated) { Write-Warn "A password was generated for '$UserName' but not shown (-PasswordOutput None)." }
            else { Write-Info 'Password set (as supplied).' }
        }
        'File' {
            try {
                $path = Write-WlasPasswordFile -Opt $Opt -UserName $UserName -Password $Password
                Write-Warn "Password for '$UserName' written to '$path'. Collect it and delete the file."
            }
            catch {
                Write-Fail "Could not write the password file: $(Get-WlasErrorMessage $_)"
                if ($Generated) {
                    Write-Warn 'Printing the generated password instead, since it would otherwise be lost.'
                    Write-Info "${Label}: $Password"
                }
            }
        }
    }
}

#endregion

#region -- Platform, relaunch and pre-flight ---------------------------------------

function Test-WlasWindowsHost {
    return ($env:OS -eq 'Windows_NT')
}

function Test-WlasIsCore {
    return ($PSVersionTable.PSEdition -eq 'Core')
}

function Test-WlasIs32On64 {
    return ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess)
}

# WLAS always runs in 64-bit Windows PowerShell 5.1 (COR-11, COR-4).
function Test-WlasNeedsRelaunch {
    if (-not (Test-WlasWindowsHost)) { return (Test-WlasIsCore) }
    return ((Test-WlasIsCore) -or (Test-WlasIs32On64))
}

function Get-WlasWindowsPowerShellPath {
    if (-not (Test-WlasWindowsHost)) { return $null }
    $root = $env:SystemRoot
    if (-not $root) { $root = $env:windir }
    if (-not $root) { return $null }
    # A 32-bit process sees SysWOW64 when it asks for System32; Sysnative is the real one.
    $folder = 'System32'
    if (Test-WlasIs32On64) { $folder = 'Sysnative' }
    $candidate = Join-Path $root "$folder\WindowsPowerShell\v1.0\powershell.exe"
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    return $null
}

function Test-WlasInteractive {
    if (-not [Environment]::UserInteractive) { return $false }
    try { if ([Console]::IsInputRedirected) { return $false } } catch { return $false }
    foreach ($arg in [Environment]::GetCommandLineArgs()) {
        if ($arg -match '^-noni') { return $false }
    }
    return $true
}

# Turns the bound parameters into the JSON payload the relaunched process reads.
function ConvertTo-WlasRelaunchPayload {
    param ([hashtable]$Bound)
    $payload = [ordered]@{}
    foreach ($key in $Bound.Keys) {
        if ($Script:CommonParameters -contains $key) { continue }
        $value = $Bound[$key]
        if ($value -is [System.Management.Automation.SwitchParameter]) { $value = $value.IsPresent }
        elseif ($value -is [securestring]) {
            # DPAPI: only this user on this machine can decrypt it, which is exactly
            # the relaunched process.
            $value = ConvertFrom-SecureString -SecureString $value
        }
        $payload[$key] = $value
    }
    if ($Bound.ContainsKey('WhatIf') -and $Bound['WhatIf']) { $payload['DryRun'] = $true }
    return $payload
}

function Invoke-WlasRelaunch {
    param ([hashtable]$Bound)
    $preflight = $Script:ExitCodes.Preflight
    if ([Environment]::GetEnvironmentVariable($Script:RelaunchEnvVar, 'Process') -eq '1') {
        throw (Build-WlasError $preflight 'WLAS relaunched itself but is still not in 64-bit Windows PowerShell 5.1. Run it with powershell.exe directly.')
    }
    $exe = Get-WlasWindowsPowerShellPath
    if (-not $exe) {
        throw (Build-WlasError $preflight 'Windows PowerShell 5.1 (powershell.exe) was not found. WLAS needs it, since the LocalAccounts module is a Windows PowerShell module.')
    }
    $scriptPath = $Script:WlasScriptPath
    if (-not $scriptPath) { throw (Build-WlasError $preflight 'Cannot relaunch: the script path is unknown.') }

    $payload = ConvertTo-WlasRelaunchPayload -Bound $Bound
    $command = "& '{0}'" -f $scriptPath.Replace("'", "''")
    if ($payload.Count -gt 0) {
        $json = $payload | ConvertTo-Json -Compress -Depth 5
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($json))
        $command += " -ParametersBase64 '$b64'"
    }
    if ($Bound.ContainsKey('Verbose') -and $Bound['Verbose']) { $command += ' -Verbose' }
    if ($Bound.ContainsKey('Confirm')) {
        if ($Bound['Confirm']) { $command += ' -Confirm' } else { $command += ' -Confirm:$false' }
    }
    $command += '; exit $LASTEXITCODE'
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))

    $why = 'PowerShell 7'
    if (-not (Test-WlasIsCore)) { $why = '32-bit PowerShell' }
    Write-Verbose "Relaunching under 64-bit Windows PowerShell 5.1 (started from $why): $exe"

    $hostArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass')
    if (-not (Test-WlasInteractive)) { $hostArgs += '-NonInteractive' }
    $hostArgs += @('-EncodedCommand', $encoded)

    [Environment]::SetEnvironmentVariable($Script:RelaunchEnvVar, '1', 'Process')
    try {
        & $exe @hostArgs
        $Script:WlasExitCode = $LASTEXITCODE
    }
    finally {
        [Environment]::SetEnvironmentVariable($Script:RelaunchEnvVar, $null, 'Process')
    }
}

function Test-WlasElevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal -ArgumentList $identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Replaces the old #Requires lines with checks that print [ERROR] and exit 6.
function Assert-WlasPreflight {
    $code = $Script:ExitCodes.Preflight
    if (-not (Test-WlasWindowsHost)) { throw (Build-WlasError $code 'WLAS manages Windows local accounts and runs on Windows only.') }
    if ($PSVersionTable.PSVersion -lt [version]'5.1') {
        throw (Build-WlasError $code "WLAS needs Windows PowerShell 5.1; this is $($PSVersionTable.PSVersion).")
    }
    if (-not (Test-WlasElevated)) {
        throw (Build-WlasError $code 'WLAS must run elevated. Start PowerShell with "Run as administrator", or run it from your RMM as SYSTEM.')
    }
    # LanmanNt is a domain controller (WinNT a workstation, ServerNT a member server).
    # A registry read, since a CIM query can take seconds to start on some machines.
    $productType = "$(Get-WlasRegistryValue -SubKey $Script:ProductOptionsKey -Name 'ProductType' -Default '')"
    if ($productType -ieq 'LanmanNt') {
        throw (Build-WlasError $code 'This machine is a domain controller. Domain controllers have no local accounts; use the Active Directory tools instead.')
    }
    if (-not $productType) { Write-Warn 'Could not check whether this is a domain controller.' }
    Write-WlasTrace 'elevation and edition checked'
    try { Import-Module Microsoft.PowerShell.LocalAccounts -ErrorAction Stop -Verbose:$false }
    catch { throw (Build-WlasError $code "The Microsoft.PowerShell.LocalAccounts module is not available: $(Get-WlasErrorMessage $_)") }
}

#endregion

#region -- Parameter payloads (F-9) ---------------------------------------------

function Test-WlasPayloadRequest {
    param ([hashtable]$Bound)
    foreach ($key in @('ParametersJson', 'ParametersBase64', 'ParametersFile')) {
        if ($Bound.ContainsKey($key)) { return $true }
    }
    return $false
}

function Read-WlasPayload {
    param ([hashtable]$Bound)
    $usage = $Script:ExitCodes.Usage
    $given = @(@('ParametersJson', 'ParametersBase64', 'ParametersFile') | Where-Object { $Bound.ContainsKey($_) })
    if ($given.Count -gt 1) { throw (Build-WlasError $usage "Use one of -$($given -join ', -'), not several.") }
    $json = $null
    switch ($given[0]) {
        'ParametersJson' { $json = [string]$Bound['ParametersJson'] }
        'ParametersBase64' {
            try { $json = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(([string]$Bound['ParametersBase64']).Trim())) }
            catch { throw (Build-WlasError $usage "-ParametersBase64 is not valid Base64: $(Get-WlasErrorMessage $_)") }
        }
        'ParametersFile' {
            $path = [string]$Bound['ParametersFile']
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw (Build-WlasError $usage "-ParametersFile '$path' does not exist.") }
            $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8
        }
    }
    if ([string]::IsNullOrWhiteSpace($json)) { throw (Build-WlasError $usage 'The parameter payload is empty.') }
    try { $data = $json | ConvertFrom-Json }
    catch { throw (Build-WlasError $usage "The parameter payload is not valid JSON: $(Get-WlasErrorMessage $_)") }
    if ($data -isnot [System.Management.Automation.PSCustomObject]) {
        throw (Build-WlasError $usage 'The parameter payload must be a JSON object, like {"Username":"jdoe","Action":["Create"]}.')
    }
    $splat = @{}
    foreach ($prop in $data.PSObject.Properties) {
        $name = $prop.Name
        if ($name -like 'Parameters*') { throw (Build-WlasError $usage "The payload cannot contain '$name'.") }
        if ($Script:CommonParameters -contains $name) { throw (Build-WlasError $usage "The payload cannot contain '$name'. Use DryRun instead of WhatIf.") }
        if ($null -eq $prop.Value) { continue }
        $value = $prop.Value
        if ($name -ieq 'SecurePassword') {
            try { $value = ConvertTo-SecureString -String ([string]$value) -ErrorAction Stop }
            catch { throw (Build-WlasError $usage "SecurePassword in the payload could not be decrypted. It must come from ConvertFrom-SecureString by the same user on the same machine.") }
        }
        elseif ($value -is [System.Array]) { $value = @($value | ForEach-Object { "$_" }) }
        $splat[$name] = $value
    }
    return $splat
}

# Runs the script again in this process with the payload merged under the
# explicit parameters, so PowerShell itself binds and validates every value.
function Invoke-WlasPayload {
    param ([hashtable]$Bound)
    $splat = Read-WlasPayload -Bound $Bound
    foreach ($key in $Bound.Keys) {
        if ($key -like 'Parameters*') { continue }
        $splat[$key] = $Bound[$key]
    }
    if (-not $Script:WlasScriptPath) { throw (Build-WlasError $Script:ExitCodes.Usage 'Cannot apply a parameter payload: the script path is unknown.') }
    try {
        & $Script:WlasScriptPath @splat
        $Script:WlasExitCode = $LASTEXITCODE
    }
    catch [System.Management.Automation.ParameterBindingException] {
        throw (Build-WlasError $Script:ExitCodes.Usage "Parameter payload: $(Get-WlasErrorMessage $_)")
    }
}

#endregion

#region -- Registry (always the 64-bit view, COR-4) --------------------------------

function Open-WlasHklm {
    return [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,
                                                    [Microsoft.Win32.RegistryView]::Registry64)
}

function Get-WlasRegistryValue {
    param ([string]$SubKey, [string]$Name, $Default = $null)
    $base = Open-WlasHklm
    try {
        $key = $base.OpenSubKey($SubKey, $false)
        if ($null -eq $key) { return $Default }
        try { return $key.GetValue($Name, $Default) }
        finally { $key.Dispose() }
    }
    finally { $base.Dispose() }
}

function Get-WlasUserList {
    $map = @{}
    $base = Open-WlasHklm
    try {
        $key = $base.OpenSubKey($Script:UserListKey, $false)
        if ($null -ne $key) {
            try { foreach ($n in $key.GetValueNames()) { $map[$n] = $key.GetValue($n) } }
            finally { $key.Dispose() }
        }
    }
    finally { $base.Dispose() }
    return $map
}

function Write-WlasUserListValue {
    param ([string]$Name, [int]$Value)
    $base = Open-WlasHklm
    try {
        $key = $base.CreateSubKey($Script:UserListKey)
        try { $key.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::DWord) }
        finally { $key.Dispose() }
    }
    finally { $base.Dispose() }
}

function Clear-WlasUserListValue {
    param ([string]$Name)
    $base = Open-WlasHklm
    try {
        $key = $base.OpenSubKey($Script:UserListKey, $true)
        if ($null -eq $key) { return $false }
        try {
            if ($key.GetValueNames() -notcontains $Name) { return $false }
            $key.DeleteValue($Name, $false)
            return $true
        }
        finally { $key.Dispose() }
    }
    finally { $base.Dispose() }
}

function Test-WlasHiddenValue {
    param ($Value)
    if ($null -eq $Value) { return $false }
    try { return ([int]$Value -eq 0) } catch { return $false }
}

function Get-WlasProfileListSid {
    $list = New-Object System.Collections.Generic.List[object]
    $base = Open-WlasHklm
    try {
        $key = $base.OpenSubKey($Script:ProfileListKey, $false)
        if ($null -ne $key) {
            try {
                foreach ($name in $key.GetSubKeyNames()) {
                    $sub = $key.OpenSubKey($name, $false)
                    $path = $null
                    if ($sub) { try { $path = $sub.GetValue('ProfileImagePath', $null) } finally { $sub.Dispose() } }
                    $list.Add([pscustomobject]@{ Sid = $name; Path = $path })
                }
            }
            finally { $key.Dispose() }
        }
    }
    finally { $base.Dispose() }
    return $list.ToArray()
}

#endregion

#region -- Accounts and groups --------------------------------------------------

# Finds one local user. Returns $null only when the account really does not
# exist; any other failure (access denied, module trouble) is thrown (COR-10).
function Get-WlasLocalUser {
    param ([string]$Name, [string]$Sid)
    try {
        if ($Sid) { return (Get-LocalUser -SID $Sid -ErrorAction Stop) }
        return (Get-LocalUser -Name $Name -ErrorAction Stop)
    }
    catch {
        if (Test-WlasNotFoundError $_) { return $null }
        throw
    }
}

function Get-WlasMachineSid {
    param ($Users)
    foreach ($u in @($Users)) {
        $domainSid = $u.SID.AccountDomainSid
        if ($domainSid) { return $domainSid.Value }
    }
    throw (Build-WlasError $Script:ExitCodes.Runtime 'Could not work out this machine''s SID from its local accounts.')
}

function Get-WlasRid {
    param ([string]$Sid)
    $last = $Sid.Substring($Sid.LastIndexOf('-') + 1)
    $rid = 0
    if ([int]::TryParse($last, [ref]$rid)) { return $rid }
    return -1
}

# Members of a local group as SIDs, compared by SID, never by name (COR-1).
# Get-LocalGroupMember is fast but throws when the group holds a SID it cannot
# resolve (common after leaving a domain or Entra tenant). Then ADSI reads the
# raw SIDs instead. If both fail this throws: "unknown" is never "not a member".
function Get-WlasGroupMemberSid {
    param ([string]$GroupSid)
    try {
        $members = @(Get-LocalGroupMember -SID $GroupSid -ErrorAction Stop)
        return @($members | ForEach-Object { $_.SID.Value })
    }
    catch {
        Write-Verbose "Get-LocalGroupMember failed for $GroupSid, reading the members through ADSI: $(Get-WlasErrorMessage $_)"
    }
    return (Get-WlasGroupMemberSidAdsi -GroupSid $GroupSid)
}

function Get-WlasGroupMemberSidAdsi {
    param ([string]$GroupSid)
    $group = Get-LocalGroup -SID $GroupSid -ErrorAction Stop
    # "." is this machine. Naming the computer instead costs seconds per bind on
    # some machines (4.7 s on Windows Server 2022 runners) for no benefit.
    $path = 'WinNT://./{0},group' -f $group.Name
    try {
        $adsi = [ADSI]$path
        $sids = New-Object System.Collections.Generic.List[string]
        foreach ($member in @($adsi.psbase.Invoke('Members'))) {
            $bytes = $member.GetType().InvokeMember('objectSid', 'GetProperty', $null, $member, $null)
            $sids.Add(([System.Security.Principal.SecurityIdentifier]::new([byte[]]$bytes, 0)).Value)
        }
        return $sids.ToArray()
    }
    catch {
        throw (Build-WlasError $Script:ExitCodes.Runtime "Could not read the members of the '$($group.Name)' group: $(Get-WlasErrorMessage $_)")
    }
}

function Test-WlasGroupMember {
    param ([string]$GroupSid, [string]$MemberSid)
    return (@(Get-WlasGroupMemberSid -GroupSid $GroupSid) -contains $MemberSid)
}

# Adds or removes a member by SID. Tries the LocalAccounts cmdlet first and falls
# back to ADSI, which copes with groups holding orphaned SIDs.
function Invoke-WlasGroupMembership {
    param ([string]$GroupSid, $User, [switch]$Remove)
    try {
        if ($Remove) { Remove-LocalGroupMember -SID $GroupSid -Member $User -ErrorAction Stop -Confirm:$false }
        else { Add-LocalGroupMember -SID $GroupSid -Member $User -ErrorAction Stop -Confirm:$false }
        return
    }
    catch {
        $first = $_
        Write-Verbose "LocalAccounts group change failed, trying ADSI: $(Get-WlasErrorMessage $first)"
    }
    try {
        $group = Get-LocalGroup -SID $GroupSid -ErrorAction Stop
        $adsi = [ADSI]('WinNT://./{0},group' -f $group.Name)
        $memberPath = 'WinNT://{0}' -f $User.SID.Value
        if ($Remove) { $adsi.psbase.Invoke('Remove', $memberPath) } else { $adsi.psbase.Invoke('Add', $memberPath) }
    }
    catch {
        throw $first
    }
}

function Resolve-WlasGroup {
    param ([string]$Reference)
    try {
        if ($Reference -match '^S-1-[0-9-]+$') { return (Get-LocalGroup -SID $Reference -ErrorAction Stop) }
        return (Get-LocalGroup -Name $Reference -ErrorAction Stop)
    }
    catch {
        if (Test-WlasNotFoundError $_) {
            throw (Build-WlasError $Script:ExitCodes.Usage "There is no local group '$Reference'.")
        }
        throw
    }
}

function Get-WlasAdsiUser {
    param ([string]$Name)
    return [ADSI]('WinNT://./{0},user' -f $Name)
}

function Get-WlasAdsiValue {
    param ($Adsi, [string]$Property)
    try { return $Adsi.psbase.InvokeGet($Property) } catch { return $null }
}

function Test-WlasPasswordNeverExpiry {
    param ([string]$Name)
    $flags = Get-WlasAdsiValue -Adsi (Get-WlasAdsiUser -Name $Name) -Property 'UserFlags'
    if ($null -eq $flags) { return $null }
    return (([int]$flags -band $Script:UfDontExpirePassword) -ne 0)
}

# Windows LAPS and legacy Microsoft LAPS policy: which local account, if any, LAPS
# manages (F-10). Read from the policy registry keys; verify on each Windows build.
function Get-WlasLapsPolicy {
    $policies = New-Object System.Collections.Generic.List[object]
    $base = Open-WlasHklm
    try {
        foreach ($entry in $Script:LapsPolicyKeys) {
            $key = $base.OpenSubKey($entry.Path, $false)
            if ($null -eq $key) { continue }
            try {
                $backup = $key.GetValue('BackupDirectory', $null)
                if ($null -eq $backup) { continue }
                # The highest-precedence Windows LAPS source that is present wins.
                if ([int]$backup -ne 0) {
                    $policy = [pscustomobject]@{ Source = $entry.Source; Name = $null; IsPrefix = $false; BuiltIn = $false }
                    if ([int]$key.GetValue('AutomaticAccountManagementEnabled', 0) -eq 1) {
                        if ([int]$key.GetValue('AutomaticAccountManagementTarget', 0) -eq 1) {
                            $policy.Name = [string]$key.GetValue('AutomaticAccountManagementNameOrPrefix', $Script:LapsDefaultManagedName)
                            if (-not $policy.Name) { $policy.Name = $Script:LapsDefaultManagedName }
                            $policy.IsPrefix = ([int]$key.GetValue('AutomaticAccountManagementRandomizeName', 0) -eq 1)
                        }
                        else { $policy.BuiltIn = $true }
                    }
                    else {
                        $policy.Name = [string]$key.GetValue('AdministratorAccountName', '')
                        if (-not $policy.Name) { $policy.BuiltIn = $true }
                    }
                    $policies.Add($policy)
                }
                break
            }
            finally { $key.Dispose() }
        }
        $legacy = $base.OpenSubKey($Script:LegacyLapsKey, $false)
        if ($null -ne $legacy) {
            try {
                if ([int]$legacy.GetValue('AdmPwdEnabled', 0) -eq 1) {
                    $name = [string]$legacy.GetValue('AdminAccountName', '')
                    $policies.Add([pscustomobject]@{ Source = 'Legacy Microsoft LAPS'; Name = $name; IsPrefix = $false; BuiltIn = (-not $name) })
                }
            }
            finally { $legacy.Dispose() }
        }
    }
    finally { $base.Dispose() }
    return $policies.ToArray()
}

function Get-WlasLapsMatch {
    param ($Laps, $User)
    foreach ($p in @($Laps)) {
        if ($p.BuiltIn -and (Get-WlasRid $User.SID.Value) -eq 500) { return $p }
        if ($p.Name) {
            if ($p.IsPrefix -and $User.Name -like "$($p.Name)*") { return $p }
            if ($User.Name -ieq $p.Name) { return $p }
        }
    }
    return $null
}

# Everything an action needs to know about the machine, read fresh every time
# (PERF-1, PERF-3): one Get-LocalUser, one Administrators read, one UserList read.
function Get-WlasContext {
    $users = @(Get-LocalUser)
    Write-WlasTrace 'local users read'
    $adminSids = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in @(Get-WlasGroupMemberSid -GroupSid $Script:AdminGroupSid)) { [void]$adminSids.Add($s) }
    Write-WlasTrace 'Administrators read'
    $laps = @()
    try { $laps = @(Get-WlasLapsPolicy) }
    catch { Write-Verbose "Could not read the LAPS policy: $(Get-WlasErrorMessage $_)" }
    return [pscustomobject]@{
        Users      = $users
        AdminSids  = $adminSids
        UserList   = Get-WlasUserList
        MachineSid = Get-WlasMachineSid -Users $users
        Laps       = $laps
    }
}

function Test-WlasIsAdmin {
    param ($Ctx, $User)
    return $Ctx.AdminSids.Contains($User.SID.Value)
}

function Test-WlasIsHidden {
    param ($Ctx, $User)
    if (-not $Ctx.UserList.ContainsKey($User.Name)) { return $false }
    return (Test-WlasHiddenValue $Ctx.UserList[$User.Name])
}

function Test-WlasIsLocalPrincipal {
    param ($User)
    return ("$($User.PrincipalSource)" -ne 'MicrosoftAccount')
}

function Get-WlasBuiltInName {
    param ($Ctx, $User)
    $sid = $User.SID.Value
    if (-not $sid.StartsWith($Ctx.MachineSid + '-')) { return $null }
    $rid = Get-WlasRid $sid
    if ($Script:BuiltInRids.ContainsKey($rid)) { return $Script:BuiltInRids[$rid] }
    return $null
}

# Enabled local administrators, not counting Entra, Microsoft account or domain
# principals (SEC-5).
function Get-WlasEnabledLocalAdmin {
    param ($Ctx)
    return @($Ctx.Users | Where-Object {
        $_.Enabled -and (Test-WlasIsLocalPrincipal $_) -and $Ctx.AdminSids.Contains($_.SID.Value)
    })
}

function Get-WlasCurrentUserSid {
    try { return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch { return $null }
}

function Get-WlasUserProcess {
    param ([string]$Name)
    $qualified = '{0}\{1}' -f $env:COMPUTERNAME, $Name
    return @(Get-Process -IncludeUserName -ErrorAction SilentlyContinue | Where-Object {
        $_.UserName -and ($_.UserName -ieq $qualified)
    })
}

function Test-WlasAccountReference {
    param ([string]$Reference, [string]$Name, [string]$Sid)
    if ([string]::IsNullOrWhiteSpace($Reference)) { return $false }
    $r = $Reference.Trim()
    if ($Sid -and $r -ieq $Sid) { return $true }
    foreach ($prefix in @('.\', "$env:COMPUTERNAME\")) {
        if ($r.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { $r = $r.Substring($prefix.Length); break }
    }
    return ($r -ieq $Name)
}

function Get-WlasUserService {
    param ([string]$Name, [string]$Sid)
    return @(Get-CimInstance -ClassName Win32_Service -Property Name, StartName -ErrorAction Stop | Where-Object {
        Test-WlasAccountReference -Reference $_.StartName -Name $Name -Sid $Sid
    })
}

function Get-WlasUserTask {
    param ([string]$Name, [string]$Sid)
    return @(Get-ScheduledTask -ErrorAction Stop | Where-Object {
        $_.Principal -and (Test-WlasAccountReference -Reference $_.Principal.UserId -Name $Name -Sid $Sid)
    })
}

function Test-WlasAutologon {
    param ([string]$Name)
    $auto = "$(Get-WlasRegistryValue -SubKey $Script:WinlogonKey -Name 'AutoAdminLogon' -Default '')"
    if ($auto -ne '1') { return $false }
    $defaultUser = "$(Get-WlasRegistryValue -SubKey $Script:WinlogonKey -Name 'DefaultUserName' -Default '')"
    $defaultDomain = "$(Get-WlasRegistryValue -SubKey $Script:WinlogonKey -Name 'DefaultDomainName' -Default '')"
    if ($defaultUser -ine $Name) { return $false }
    return ($defaultDomain -eq '' -or $defaultDomain -eq '.' -or $defaultDomain -ieq $env:COMPUTERNAME)
}

function Get-WlasUserProfile {
    param ([string]$Sid)
    return (Get-CimInstance -ClassName Win32_UserProfile -Filter "SID='$Sid'" -ErrorAction Stop)
}

# The local groups an account is in, asked of the account itself (one ADSI call)
# rather than by reading every group, which is slow on some machines.
function Get-WlasUserGroupName {
    param ([string]$Name)
    $adsi = Get-WlasAdsiUser -Name $Name
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($g in @($adsi.psbase.Invoke('Groups'))) {
        $names.Add([string]$g.GetType().InvokeMember('Name', 'GetProperty', $null, $g, $null))
    }
    return $names.ToArray()
}

# Profile path and whether it is loaded, from the registry: ProfileList for the
# path, a hive under HKEY_USERS for "loaded". Quicker than Win32_UserProfile.
function Get-WlasProfileInfo {
    param ([string]$Sid)
    $path = $null
    $base = Open-WlasHklm
    try {
        $key = $base.OpenSubKey("$($Script:ProfileListKey)\$Sid", $false)
        if ($null -ne $key) { try { $path = $key.GetValue('ProfileImagePath', $null) } finally { $key.Dispose() } }
    }
    finally { $base.Dispose() }
    if (-not $path) { return $null }
    $users = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::Users, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $hive = $users.OpenSubKey($Sid, $false)
        $loaded = $null -ne $hive
        if ($hive) { $hive.Dispose() }
    }
    finally { $users.Dispose() }
    return [pscustomobject]@{ Path = [string]$path; Loaded = $loaded }
}

#endregion

#region -- Audit trail (SEC-6) and run lock (F-12) ----------------------------------

function Initialize-WlasEventLog {
    $run = $Script:Run
    if (-not $run.EventLog -or $run.EventLogReady -or $run.EventLogBroken) { return }
    try {
        if (-not [System.Diagnostics.EventLog]::SourceExists($Script:EventSource)) {
            New-EventLog -LogName Application -Source $Script:EventSource -ErrorAction Stop
        }
        $run.EventLogReady = $true
    }
    catch {
        $run.EventLogBroken = $true
        Write-Warn "Could not set up the '$($Script:EventSource)' event source, so this run is not in the Application log: $(Get-WlasErrorMessage $_)"
    }
}

# One entry per state-changing action: who ran it, what, on which account, and how
# it went. Never the password. A logging failure warns once and never blocks.
function Write-WlasAudit {
    param (
        [string]$Action,
        [string]$Target,
        [string]$Sid,
        [string]$Result,
        [AllowEmptyString()][string]$Detail,
        [ValidateSet('Information', 'Warning', 'Error')]
        [string]$EntryType = 'Information',
        [int]$EventId = 1000
    )
    $run = $Script:Run
    if ($run.WhatIf) { return }
    $Detail = Hide-WlasSecret $Detail
    if ($run.EventLog -and -not $run.EventLogBroken) {
        Initialize-WlasEventLog
        if ($run.EventLogReady) {
            $message = "WLAS {0}`r`nAction: {1}`r`nTarget: {2}`r`nSID: {3}`r`nResult: {4}`r`nRun by: {5}`r`nDetail: {6}" -f `
                $Script:Version, $Action, $Target, $Sid, $Result, $run.Identity, $Detail
            try {
                Write-EventLog -LogName Application -Source $Script:EventSource -EventId $EventId -EntryType $EntryType -Message $message -ErrorAction Stop
            }
            catch {
                $run.EventLogBroken = $true
                Write-Warn "Could not write to the Application event log: $(Get-WlasErrorMessage $_)"
            }
        }
    }
    if ($run.LogPath -and -not $run.LogPathBroken) {
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        $line = ($stamp, "WLAS $($Script:Version)", $run.Identity, $Action, $Target, $Sid, $Result, $Detail) -join "`t"
        try { Add-Content -LiteralPath $run.LogPath -Value $line -Encoding UTF8 -ErrorAction Stop }
        catch {
            $run.LogPathBroken = $true
            Write-Warn "Could not write to -LogPath '$($run.LogPath)': $(Get-WlasErrorMessage $_)"
        }
    }
}

function Test-WlasAuditSink {
    return ($Script:Run.EventLog -or [bool]$Script:Run.LogPath)
}

# A machine-wide lock so two WLAS runs (two RMM tasks, say) take turns.
function Enter-WlasLock {
    param ([int]$TimeoutSeconds = $Script:MutexWaitSeconds)
    $mutex = New-Object System.Threading.Mutex -ArgumentList $false, $Script:MutexName
    $acquired = $false
    try { $acquired = $mutex.WaitOne([TimeSpan]::FromSeconds($TimeoutSeconds)) }
    catch [System.Threading.AbandonedMutexException] { $acquired = $true }
    if (-not $acquired) {
        $mutex.Dispose()
        throw (Build-WlasError $Script:ExitCodes.Runtime "Another WLAS run has been busy for $TimeoutSeconds seconds. Try again once it finishes.")
    }
    return $mutex
}

function Exit-WlasLock {
    param ($Mutex)
    if ($null -eq $Mutex) { return }
    try { $Mutex.ReleaseMutex() } catch { Write-Verbose "Releasing the WLAS lock: $(Get-WlasErrorMessage $_)" }
    $Mutex.Dispose()
}

#endregion

#region -- Results, guards and confirmation ------------------------------------------

# Every action returns one of these. CLI, TUI and JSON all render from it (COR-5).
# Status: Changed, NoChange, Warning, Done (read-only), DryRun, Skipped, Blocked, Failed.
function Build-WlasResult {
    param (
        $Step,
        $Target,
        [string]$Status,
        [string]$Message,
        [int]$ExitClass = 0,
        $Data = $null
    )
    $label = ''
    $sidText = ''
    if ($null -ne $Target) {
        $label = $Target.Label
        if ($Target.Name) { $label = $Target.Name }
        if ($Target.Sid) { $sidText = $Target.Sid }
    }
    $actionName = ''
    $actionLabel = ''
    if ($null -ne $Step) { $actionName = $Step.Action; $actionLabel = $Step.Label }
    return [pscustomobject]@{
        Action    = $actionName
        Label     = $actionLabel
        Target    = $label
        Sid       = $sidText
        Status    = $Status
        Message   = $Message
        ExitClass = $ExitClass
        Data      = $Data
    }
}

function Write-WlasResult {
    param ($Result)
    switch ($Result.Status) {
        'Changed'  { Write-WlasLine -Level 'Ok' -Text $Result.Message }
        'NoChange' { Write-WlasLine -Level 'NoChange' -Text $Result.Message }
        'Warning'  { Write-WlasLine -Level 'Warn' -Text $Result.Message }
        'DryRun'   { Write-WlasLine -Level 'DryRun' -Text $Result.Message }
        'Skipped'  { Write-WlasLine -Level 'Skip' -Text $Result.Message }
        'Blocked'  { Write-WlasLine -Level 'Error' -Text "Blocked: $($Result.Message)" }
        'Failed'   { Write-WlasLine -Level 'Error' -Text $Result.Message }
        default    { }
    }
}

function Add-WlasResult {
    param ($Result)
    $Script:Run.Results.Add($Result)
    Write-WlasResult -Result $Result
    if ($Script:ChangingActions -contains $Result.Action -or ($Result.Action -eq 'Audit' -and $Result.Data -and $Result.Data.Fixed)) {
        $map = @{
            Changed  = @('Information', $Script:EventIds.Changed)
            NoChange = @('Information', $Script:EventIds.NoChange)
            Warning  = @('Warning', $Script:EventIds.Changed)
            Failed   = @('Error', $Script:EventIds.Failed)
            Blocked  = @('Warning', $Script:EventIds.Blocked)
            Skipped  = @('Information', $Script:EventIds.Skipped)
        }
        if ($map.ContainsKey($Result.Status)) {
            Write-WlasAudit -Action $Result.Label -Target $Result.Target -Sid $Result.Sid -Result $Result.Status `
                -Detail $Result.Message -EntryType $map[$Result.Status][0] -EventId $map[$Result.Status][1]
        }
    }
}

# Turns guard findings into a Blocked result, or with -Force into logged
# warnings and a go-ahead (SEC-5).
function Resolve-WlasGuard {
    param ($Findings, $Opt, $Step, $Target)
    $list = @($Findings | Where-Object { $_ })
    if ($list.Count -eq 0) { return $null }
    if ($Opt.Force) {
        foreach ($f in $list) {
            Write-Warn "Safety guard overridden with -Force: $f"
            Write-WlasAudit -Action $Step.Label -Target $Target.Name -Sid $Target.Sid -Result 'Override' `
                -Detail "Safety guard overridden with -Force: $f" -EntryType 'Warning' -EventId $Script:EventIds.Override
        }
        return $null
    }
    $text = ($list -join ' ') + ' Use -Force to override.'
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Blocked' -Message $text -ExitClass $Script:ExitCodes.Blocked)
}

# The checks that stop an action hurting the machine. Each finding is a sentence;
# none of them stops a run with -Force, and every override is logged.
function Get-WlasGuardFinding {
    param ([string]$Action, $User, $Ctx, $Opt)
    $findings = New-Object System.Collections.Generic.List[string]
    $name = $User.Name
    $sid = $User.SID.Value
    $builtIn = Get-WlasBuiltInName -Ctx $Ctx -User $User
    $rid = Get-WlasRid $sid
    $isAdmin = Test-WlasIsAdmin -Ctx $Ctx -User $User
    $isLocal = Test-WlasIsLocalPrincipal $User

    if (@('Delete', 'Disable', 'Demote') -contains $Action) {
        if ($builtIn) {
            $findings.Add("'$name' is the built-in $builtIn account (RID $rid). $Action on it can lock you out.")
        }
        if ($isAdmin -and $User.Enabled -and $isLocal) {
            $others = @(Get-WlasEnabledLocalAdmin -Ctx $Ctx | Where-Object { $_.SID.Value -ne $sid })
            if ($others.Count -eq 0) {
                $findings.Add("'$name' is the last enabled local administrator. Entra, Microsoft and domain accounts do not count, since they need a network or cloud connection to sign in.")
            }
        }
        if ($Script:Run.Interactive -and $sid -eq (Get-WlasCurrentUserSid)) {
            $findings.Add("'$name' is the account running WLAS right now.")
        }
        if ($name -ieq 'WsiAccount') {
            Write-Warn "'$name' looks like the WsiAccount Windows uses for Entra web sign-in. Its SID is not fixed, so WLAS can only go by the name."
        }
    }
    if (@('Delete', 'Disable', 'Demote', 'ResetPassword') -contains $Action -and -not $isLocal) {
        $findings.Add("'$name' is linked to a Microsoft account. Its password and sign-in belong to that account; change it through Microsoft or Settings instead.")
    }
    if (@('Enable', 'Promote') -contains $Action -and $Script:DormantBuiltInRids -contains $rid -and $builtIn) {
        $findings.Add("'$name' is the built-in $builtIn account, which Windows keeps disabled and out of Administrators on purpose.")
    }
    if ($Action -eq 'Hide' -and $isAdmin -and -not (Test-WlasAuditSink)) {
        $findings.Add("'$name' is an administrator, and hidden administrators are a known persistence trick (MITRE ATT&CK T1564.002). With -NoEventLog and no -LogPath nothing would record this.")
    }
    if (@('ResetPassword', 'Disable', 'Delete', 'Rename') -contains $Action) {
        $laps = Get-WlasLapsMatch -Laps $Ctx.Laps -User $User
        if ($laps) {
            $findings.Add("'$name' is managed by $($laps.Source). Changing it here puts it out of step with the password LAPS has stored until the next rotation.")
        }
    }
    return $findings.ToArray()
}

# Dry run, the -Confirm prompt and the default prompt for destructive actions in
# an interactive console (F-8). Returns $null to go ahead, or the result to report.
function Get-WlasGate {
    param ($Step, $Target, [string]$Preview, [switch]$HighImpact)
    $run = $Script:Run
    if ($run.WhatIf) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'DryRun' -Message "Would $Preview.")
    }
    if ($run.NoConfirm -or $null -eq $Script:WlasCmdlet) { return $null }
    $ok = $true
    if ($run.ConfirmAll) {
        $ok = $Script:WlasCmdlet.ShouldProcess($Target.Name, $Preview)
    }
    elseif ($HighImpact -and $run.Interactive -and -not $run.Force) {
        $ok = $Script:WlasCmdlet.ShouldContinue("$Preview?", 'WLAS')
    }
    if ($ok) { return $null }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Skipped' -Message "Skipped: $Preview was declined at the prompt.")
}

#endregion

#region -- Actions ----------------------------------------------------------------

function Get-WlasNeverExpiry {
    param ($Opt)
    if ($Opt.MustChangePassword) { return $false }
    if (Test-WlasBound $Opt 'PasswordExpires') { return (-not $Opt.PasswordExpires) }
    return $true
}

# New-LocalUser leaves "password not required" set even when it sets a password,
# so the flag says nothing about whether an account really has one. WLAS keeps it
# honest on every account it sets a password on: cleared with a password, set
# without one.
function Invoke-WlasPasswordRequiredFlag {
    param ([string]$Name, [bool]$Required)
    $adsi = Get-WlasAdsiUser -Name $Name
    $flags = [int](Get-WlasAdsiValue -Adsi $adsi -Property 'UserFlags')
    $wanted = $flags -bor $Script:UfPasswordNotRequired
    if ($Required) { $wanted = $flags -band (-bnot $Script:UfPasswordNotRequired) }
    if ($wanted -eq $flags) { return }
    $adsi.psbase.InvokeSet('UserFlags', $wanted)
    $adsi.psbase.CommitChanges()
}

function Invoke-WlasMustChangePassword {
    param ([string]$Name, [bool]$Value)
    $adsi = Get-WlasAdsiUser -Name $Name
    $flag = 0
    if ($Value) { $flag = 1 }
    $adsi.psbase.InvokeSet('PasswordExpired', $flag)
    $adsi.psbase.CommitChanges()
}

# Generates or uses the run's password; retries a generated one when the machine's
# password policy refuses it (SEC-3).
function Invoke-WlasWithPassword {
    param ($Opt, [scriptblock]$Apply)
    $source = $Script:Run.SuppliedPassword
    if ($source.Kind -eq 'Blank') {
        $out = & $Apply ''
        return [pscustomobject]@{ Value = ''; Generated = $false; Output = $out }
    }
    if ($source.Kind -eq 'Supplied') {
        try { $out = & $Apply $source.Value }
        catch {
            if (Test-WlasPasswordPolicyError $_) {
                throw (Build-WlasError $Script:ExitCodes.Runtime "Windows refused the password from $($source.From): it does not meet this machine's password policy (see 'net accounts').")
            }
            throw
        }
        return [pscustomobject]@{ Value = $source.Value; Generated = $false; Output = $out }
    }
    for ($attempt = 1; $attempt -le $Script:PasswordGenerateAttempts; $attempt++) {
        $candidate = Get-RandomPassword -Length $Opt.PasswordLength -Charset $Opt.PasswordCharset
        try {
            $out = & $Apply $candidate
            $Script:Run.Secrets.Add($candidate)
            return [pscustomobject]@{ Value = $candidate; Generated = $true; Output = $out }
        }
        catch {
            if (-not (Test-WlasPasswordPolicyError $_)) { throw }
            Write-Verbose "Generated password refused by the password policy (attempt $attempt)."
            if ($attempt -eq $Script:PasswordGenerateAttempts) {
                throw (Build-WlasError $Script:ExitCodes.Runtime "Windows refused $attempt generated passwords under this machine's password policy (see 'net accounts'). Try a longer -PasswordLength or the Full charset.")
            }
        }
    }
}

function Invoke-WlasCreate {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $name = $Target.Name
    if ($User) {
        if ($Step.IfNotExists -or $Opt.IfNotExists) {
            return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' already exists.")
        }
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
            -Message "User '$($User.Name)' already exists. Use -IfNotExists (or Ensure) to treat that as success.")
    }
    if (-not $name) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.NotFound `
            -Message "No account has SID $($Target.Sid), and an account cannot be created from a SID.")
    }
    Assert-WlasNewUsername -Name $name

    $state = @($Opt.State)
    $makeAdmin = $Opt.Admin -or ($Step.Ensure -and $state -contains 'Admin')
    $blank = $Script:Run.SuppliedPassword.Kind -eq 'Blank'
    if ($makeAdmin -and $blank) {
        $blocked = Resolve-WlasGuard -Findings @("An administrator with no password can sign in at the keyboard with no password at all. LimitBlankPasswordUse only stops network and Remote Desktop sign-in.") -Opt $Opt -Step $Step -Target $Target
        if ($blocked) { return $blocked }
    }

    # Resolve extra groups before creating anything, so a typo fails cleanly.
    $groups = New-Object System.Collections.Generic.List[object]
    $groups.Add((Get-LocalGroup -SID $Script:UsersGroupSid))
    if ($makeAdmin) { $groups.Add((Get-LocalGroup -SID $Script:AdminGroupSid)) }
    foreach ($ref in @($Opt.Group)) {
        $g = Resolve-WlasGroup -Reference $ref
        if (-not ($groups | Where-Object { $_.SID.Value -eq $g.SID.Value })) { $groups.Add($g) }
    }
    $groupNames = ($groups | ForEach-Object { $_.Name }) -join ', '

    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "create user '$name' in $groupNames"
    if ($gate) { return $gate }

    $neverExpires = Get-WlasNeverExpiry -Opt $Opt
    $newParams = @{ Name = $name; ErrorAction = 'Stop'; Confirm = $false }
    if ($Opt.FullName -and -not $Opt.ClearFullName) { $newParams.FullName = $Opt.FullName }
    if ($Opt.Description -and -not $Opt.ClearDescription) { $newParams.Description = $Opt.Description }
    if (Test-WlasBound $Opt 'AccountExpires') {
        $expiry = ConvertTo-WlasExpiry -Value $Opt.AccountExpires
        if ($expiry -eq 'Never') { $newParams.AccountNeverExpires = $true } else { $newParams.AccountExpires = $expiry }
    }
    if ($Opt.CannotChangePassword) { $newParams.UserMayNotChangePassword = $true }
    if ($Step.Ensure -and $state -contains 'Disabled') { $newParams.Disabled = $true }

    # The script block runs inside Invoke-WlasWithPassword and sees this
    # function's variables through PowerShell's dynamic scoping.
    $pw = Invoke-WlasWithPassword -Opt $Opt -Apply {
        param ($plain)
        $p = $newParams.Clone()
        if ($blank) { $p.NoPassword = $true }
        else {
            $p.Password = ConvertTo-WlasSecureString -Plain $plain
            if ($neverExpires) { $p.PasswordNeverExpires = $true }
        }
        New-LocalUser @p
    }
    $created = @($pw.Output | Where-Object { $null -ne $_ }) | Select-Object -First 1
    if ($null -eq $created) { $created = Get-WlasLocalUser -Name $name }
    $Target.Sid = $created.SID.Value
    $Target.Name = $created.Name

    $published = $false
    if ($Opt.NoRollback -and -not $blank) {
        Publish-WlasPassword -Opt $Opt -UserName $name -Password $pw.Value -Generated $pw.Generated
        $published = $true
    }

    $stage = 'setting the password flags'
    try {
        if (-not $blank) { Invoke-WlasPasswordRequiredFlag -Name $name -Required $true }
        if ($blank -and $neverExpires) {
            # New-LocalUser cannot combine -NoPassword with -PasswordNeverExpires.
            Set-LocalUser -SID $created.SID -PasswordNeverExpires $true -ErrorAction Stop -Confirm:$false
        }
        if ($Opt.MustChangePassword) { Invoke-WlasMustChangePassword -Name $name -Value $true }
        foreach ($g in $groups) {
            $stage = "adding it to '$($g.Name)'"
            if (-not (Test-WlasGroupMember -GroupSid $g.SID.Value -MemberSid $created.SID.Value)) {
                Invoke-WlasGroupMembership -GroupSid $g.SID.Value -User $created
            }
        }
    }
    catch {
        $err = Get-WlasErrorMessage $_
        if ($Opt.NoRollback) {
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "Created '$name' but failed while $stage`: $err. The account was left in place (-NoRollback).")
        }
        try {
            Remove-LocalUser -SID $created.SID -ErrorAction Stop -Confirm:$false
            $Target.Sid = $null
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "Creating '$name' failed while $stage`: $err. The account was removed again, so nothing changed.")
        }
        catch {
            if (-not $blank -and -not $published) {
                Publish-WlasPassword -Opt $Opt -UserName $name -Password $pw.Value -Generated $pw.Generated
            }
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "Creating '$name' failed while $stage`: $err. Removing it again also failed ($(Get-WlasErrorMessage $_)), so the account still exists.")
        }
    }

    if ($blank) {
        Write-Info 'No password set.'
        Add-WlasKnownBlank -Target $Target
        if ($makeAdmin) { Write-Warn "'$name' is an administrator with no password. Anyone at the keyboard can sign in as it." }
    }
    elseif (-not $published) {
        Publish-WlasPassword -Opt $Opt -UserName $name -Password $pw.Value -Generated $pw.Generated
    }
    if ($pw.Generated -and -not $Script:Run.Raw) {
        Write-Info "Generated a random $($Opt.PasswordLength)-character password ($($Opt.PasswordCharset) charset)."
    }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Created user '$name' and added it to $groupNames.")
}

function Invoke-WlasResetPassword {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'ResetPassword' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $blank = $Script:Run.SuppliedPassword.Kind -eq 'Blank'
    $preview = "reset the password of '$($User.Name)'"
    if ($blank) { $preview = "remove the password of '$($User.Name)'" }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview $preview
    if ($gate) { return $gate }

    $sid = $User.SID
    $wasRequired = [bool]$User.PasswordRequired
    try {
        # Windows refuses a blank password while the account requires one.
        if ($blank) { Invoke-WlasPasswordRequiredFlag -Name $User.Name -Required $false }
        $pw = Invoke-WlasWithPassword -Opt $Opt -Apply {
            param ($plain)
            Set-LocalUser -SID $sid -Password (ConvertTo-WlasSecureString -Plain $plain) -ErrorAction Stop -Confirm:$false
        }
        if (-not $blank) { Invoke-WlasPasswordRequiredFlag -Name $User.Name -Required $true }
    }
    catch {
        if ($blank -and $wasRequired) {
            try { Invoke-WlasPasswordRequiredFlag -Name $User.Name -Required $true }
            catch { Write-Verbose "Restoring the password-required flag: $(Get-WlasErrorMessage $_)" }
        }
        if ($blank) {
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "Windows refused a blank password for '$($User.Name)', most likely because the password policy sets a minimum length (see 'net accounts'). Set a password instead. ($(Get-WlasErrorMessage $_))")
        }
        throw
    }
    if ((Test-WlasBound $Opt 'PasswordExpires') -or $Opt.MustChangePassword) {
        Set-LocalUser -SID $sid -PasswordNeverExpires (Get-WlasNeverExpiry -Opt $Opt) -ErrorAction Stop -Confirm:$false
    }
    if (Test-WlasBound $Opt 'CannotChangePassword') {
        Set-LocalUser -SID $sid -UserMayChangePassword (-not $Opt.CannotChangePassword) -ErrorAction Stop -Confirm:$false
    }
    if (Test-WlasBound $Opt 'MustChangePassword') { Invoke-WlasMustChangePassword -Name $User.Name -Value $Opt.MustChangePassword }

    if ($blank) {
        if (Test-WlasIsAdmin -Ctx $Ctx -User $User) {
            Write-Warn "'$($User.Name)' is an administrator with no password. Anyone at the keyboard can sign in as it."
        }
        Add-WlasKnownBlank -Target $Target
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Password removed for '$($User.Name)'.")
    }
    Publish-WlasPassword -Opt $Opt -UserName $User.Name -Password $pw.Value -Generated $pw.Generated -Label 'New password'
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Password reset for '$($User.Name)'.")
}

function Invoke-WlasSetInfo {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $name = $User.Name
    $set = @{}
    $changes = New-Object System.Collections.Generic.List[string]
    if ($Opt.ClearFullName) {
        if ($User.FullName) { $set.FullName = ''; $changes.Add('full name cleared') }
    }
    elseif ((Test-WlasBound $Opt 'FullName') -and $Opt.FullName -cne $User.FullName) {
        $set.FullName = $Opt.FullName; $changes.Add("full name '$($Opt.FullName)'")
    }
    if ($Opt.ClearDescription) {
        if ($User.Description) { $set.Description = ''; $changes.Add('description cleared') }
    }
    elseif ((Test-WlasBound $Opt 'Description') -and $Opt.Description -cne $User.Description) {
        $set.Description = $Opt.Description; $changes.Add("description '$($Opt.Description)'")
    }
    if (Test-WlasBound $Opt 'AccountExpires') {
        $expiry = ConvertTo-WlasExpiry -Value $Opt.AccountExpires
        if ($expiry -eq 'Never') {
            if ($null -ne $User.AccountExpires) { $set.AccountNeverExpires = $true; $changes.Add('account never expires') }
        }
        elseif ($null -eq $User.AccountExpires -or $User.AccountExpires -ne $expiry) {
            $set.AccountExpires = $expiry; $changes.Add("account expires $($expiry.ToString('yyyy-MM-dd HH:mm'))")
        }
    }
    if ((Test-WlasBound $Opt 'PasswordExpires') -or $Opt.MustChangePassword) {
        $wantNever = Get-WlasNeverExpiry -Opt $Opt
        $isNever = Test-WlasPasswordNeverExpiry -Name $name
        if ($isNever -ne $wantNever) {
            $set.PasswordNeverExpires = $wantNever
            if ($wantNever) { $changes.Add('password never expires') } else { $changes.Add('password can expire') }
        }
    }
    if ((Test-WlasBound $Opt 'CannotChangePassword') -and $User.UserMayChangePassword -eq $Opt.CannotChangePassword) {
        $set.UserMayChangePassword = (-not $Opt.CannotChangePassword)
        if ($Opt.CannotChangePassword) { $changes.Add('user cannot change the password') } else { $changes.Add('user can change the password') }
    }
    $mustChange = $null
    if (Test-WlasBound $Opt 'MustChangePassword') {
        $current = [int](Get-WlasAdsiValue -Adsi (Get-WlasAdsiUser -Name $name) -Property 'PasswordExpired') -eq 1
        if ($current -ne $Opt.MustChangePassword) {
            $mustChange = $Opt.MustChangePassword
            if ($mustChange) { $changes.Add('must change the password at next sign-in') } else { $changes.Add('no forced password change') }
        }
    }
    if ($changes.Count -eq 0) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "Nothing to change for '$name'.")
    }
    $summary = $changes -join ', '
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "update '$name': $summary"
    if ($gate) { return $gate }
    if ($set.Count -gt 0) { Set-LocalUser -SID $User.SID @set -ErrorAction Stop -Confirm:$false }
    if ($null -ne $mustChange) { Invoke-WlasMustChangePassword -Name $name -Value $mustChange }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Updated '$name': $summary.")
}

function Invoke-WlasEnable {
    param ($Step, $Target, $Opt, $User, $Ctx)
    if ($User.Enabled) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "Account '$($User.Name)' is already enabled.") }
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'Enable' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "enable account '$($User.Name)'"
    if ($gate) { return $gate }
    Enable-LocalUser -SID $User.SID -ErrorAction Stop -Confirm:$false
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Enabled account '$($User.Name)'.")
}

function Invoke-WlasDisable {
    param ($Step, $Target, $Opt, $User, $Ctx)
    if (-not $User.Enabled) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "Account '$($User.Name)' is already disabled.") }
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'Disable' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "disable account '$($User.Name)'" -HighImpact
    if ($gate) { return $gate }
    Disable-LocalUser -SID $User.SID -ErrorAction Stop -Confirm:$false
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Disabled account '$($User.Name)'.")
}

function Invoke-WlasUnlock {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $adsi = Get-WlasAdsiUser -Name $User.Name
    $locked = Get-WlasAdsiValue -Adsi $adsi -Property 'IsAccountLocked'
    if (-not $locked) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "Account '$($User.Name)' is not locked out.") }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "unlock account '$($User.Name)'"
    if ($gate) { return $gate }
    $adsi.psbase.InvokeSet('IsAccountLocked', $false)
    $adsi.psbase.CommitChanges()
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Unlocked account '$($User.Name)'.")
}

# Remembers that this run left the account with no password (Create or
# ResetPassword with -NoPassword), so a later Promote in the same run knows it.
function Add-WlasKnownBlank {
    param ($Target)
    $Target | Add-Member -NotePropertyName KnownBlank -NotePropertyValue $true -Force
}

function Test-WlasKnownBlank {
    param ($Target)
    return [bool]($Target.PSObject.Properties['KnownBlank'] -and $Target.KnownBlank)
}

function Invoke-WlasPromote {
    param ($Step, $Target, $Opt, $User, $Ctx)
    if (Test-WlasIsAdmin -Ctx $Ctx -User $User) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' is already in the Administrators group.")
    }
    $findings = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-WlasGuardFinding -Action 'Promote' -User $User -Ctx $Ctx -Opt $Opt)) { $findings.Add($f) }
    # Block only when WLAS knows there is no password. The "password not required"
    # flag alone is only a hint: New-LocalUser sets it even with a password.
    $blankNote = 'A blank password stops network and Remote Desktop sign-in (LimitBlankPasswordUse) but not sign-in at the keyboard.'
    if (Test-WlasKnownBlank -Target $Target) {
        $findings.Add("'$($User.Name)' has no password: this run just left it without one. $blankNote")
    }
    elseif ($User.PasswordRequired -eq $false) {
        Write-Warn "Windows does not require a password for '$($User.Name)', so it may have none. $blankNote Accounts made with New-LocalUser carry this flag even with a password; a ResetPassword through WLAS clears it."
    }
    $blocked = Resolve-WlasGuard -Findings $findings.ToArray() -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "add '$($User.Name)' to Administrators"
    if ($gate) { return $gate }
    Invoke-WlasGroupMembership -GroupSid $Script:AdminGroupSid -User $User
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Promoted '$($User.Name)' to Administrator.")
}

function Invoke-WlasDemote {
    param ($Step, $Target, $Opt, $User, $Ctx)
    if (-not (Test-WlasIsAdmin -Ctx $Ctx -User $User)) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' is not in the Administrators group.")
    }
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'Demote' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "remove '$($User.Name)' from Administrators" -HighImpact
    if ($gate) { return $gate }
    Invoke-WlasGroupMembership -GroupSid $Script:AdminGroupSid -User $User -Remove
    if (Test-WlasGroupMember -GroupSid $Script:AdminGroupSid -MemberSid $User.SID.Value) {
        throw (Build-WlasError $Script:ExitCodes.Runtime "Windows reported success, but '$($User.Name)' is still in Administrators.")
    }
    if (-not (Test-WlasGroupMember -GroupSid $Script:UsersGroupSid -MemberSid $User.SID.Value)) {
        Invoke-WlasGroupMembership -GroupSid $Script:UsersGroupSid -User $User
        Write-Info "Added '$($User.Name)' to the Users group."
    }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Demoted '$($User.Name)' from Administrator.")
}

function Invoke-WlasGroupChange {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $group = Resolve-WlasGroup -Reference $Step.Group
    $groupSid = $group.SID.Value
    $remove = $Step.Action -eq 'RemoveFromGroup'
    # Administrators goes through Promote/Demote so it gets the same guards.
    if ($groupSid -eq $Script:AdminGroupSid) {
        if ($remove) { return (Invoke-WlasDemote -Step $Step -Target $Target -Opt $Opt -User $User -Ctx $Ctx) }
        return (Invoke-WlasPromote -Step $Step -Target $Target -Opt $Opt -User $User -Ctx $Ctx)
    }
    $isMember = Test-WlasGroupMember -GroupSid $groupSid -MemberSid $User.SID.Value
    if ($remove) {
        if (-not $isMember) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "'$($User.Name)' is not in '$($group.Name)'.") }
        if ($groupSid -eq $Script:UsersGroupSid) {
            $blocked = Resolve-WlasGuard -Findings @("Removing '$($User.Name)' from Users stops it signing in normally and is rarely what you want.") -Opt $Opt -Step $Step -Target $Target
            if ($blocked) { return $blocked }
        }
        $gate = Get-WlasGate -Step $Step -Target $Target -Preview "remove '$($User.Name)' from '$($group.Name)'"
        if ($gate) { return $gate }
        Invoke-WlasGroupMembership -GroupSid $groupSid -User $User -Remove
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Removed '$($User.Name)' from '$($group.Name)'.")
    }
    if ($isMember) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "'$($User.Name)' is already in '$($group.Name)'.") }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "add '$($User.Name)' to '$($group.Name)'"
    if ($gate) { return $gate }
    Invoke-WlasGroupMembership -GroupSid $groupSid -User $User
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Added '$($User.Name)' to '$($group.Name)'.")
}

function Invoke-WlasHide {
    param ($Step, $Target, $Opt, $User, $Ctx)
    if (Test-WlasIsHidden -Ctx $Ctx -User $User) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' is already hidden from the sign-in screen.")
    }
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'Hide' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    if (Test-WlasIsAdmin -Ctx $Ctx -User $User) {
        Write-Warn "Hiding an administrator. This is logged, and Audit lists hidden administrators."
    }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "hide '$($User.Name)' from the sign-in screen"
    if ($gate) { return $gate }
    # The value name uses the account's own casing (COR-12).
    Write-WlasUserListValue -Name $User.Name -Value 0
    if (-not (Test-WlasHiddenValue (Get-WlasUserList)[$User.Name])) {
        throw (Build-WlasError $Script:ExitCodes.Runtime "The UserList registry value for '$($User.Name)' did not stick.")
    }
    Write-Info 'Hide only affects the account list on the sign-in screen. Settings, net user and other tools still show the account.'
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "User '$($User.Name)' is hidden from the sign-in screen. A sign-out or restart may be needed.")
}

function Invoke-WlasShow {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $hasValue = $Ctx.UserList.ContainsKey($User.Name)
    if (-not $hasValue) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' is already shown on the sign-in screen.")
    }
    $wasHidden = Test-WlasHiddenValue $Ctx.UserList[$User.Name]
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "show '$($User.Name)' on the sign-in screen"
    if ($gate) { return $gate }
    # Delete the value rather than writing 1, so nothing is left behind (COR-12).
    [void](Clear-WlasUserListValue -Name $User.Name)
    if (-not $wasHidden) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$($User.Name)' was already shown. Removed a leftover UserList value.")
    }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "User '$($User.Name)' is shown on the sign-in screen again. A sign-out or restart may be needed.")
}

function Invoke-WlasRename {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $old = $User.Name
    $new = $Opt.NewName
    if ($old -ceq $new) { return (Build-WlasResult -Step $Step -Target $Target -Status 'NoChange' -Message "User '$old' already has that name.") }
    if ($old -ine $new) {
        Assert-WlasNewUsername -Name $new
        if (Get-WlasLocalUser -Name $new) { throw (Build-WlasError $Script:ExitCodes.Usage "There is already a user called '$new'.") }
    }
    $blocked = Resolve-WlasGuard -Findings (Get-WlasGuardFinding -Action 'Rename' -User $User -Ctx $Ctx -Opt $Opt) -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview "rename '$old' to '$new'"
    if ($gate) { return $gate }
    Rename-LocalUser -SID $User.SID -NewName $new -ErrorAction Stop -Confirm:$false
    $Target.Name = $new
    if ($Ctx.UserList.ContainsKey($old)) {
        $value = $Ctx.UserList[$old]
        [void](Clear-WlasUserListValue -Name $old)
        Write-WlasUserListValue -Name $new -Value ([int]$value)
        Write-Info "Moved the sign-in screen setting from '$old' to '$new'."
    }
    Write-Warn "The profile folder keeps its old name. Windows tracks profiles by SID, so the user keeps their files."
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Renamed '$old' to '$new'.")
}

function Wait-WlasProfileUnload {
    param ([string]$Sid, [int]$Seconds = 30)
    for ($i = 0; $i -lt $Seconds; $i++) {
        $p = Get-WlasUserProfile -Sid $Sid
        if (-not $p -or -not $p.Loaded) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

# What stands in the way of deleting an account (COR-9): guard findings and
# blockers (signed-in sessions, autologon), plus warnings that do not block.
function Get-WlasDeleteCheck {
    param ($User, $Ctx, $Opt)
    $name = $User.Name
    $sid = $User.SID.Value
    $findings = New-Object System.Collections.Generic.List[string]
    $warnings = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-WlasGuardFinding -Action 'Delete' -User $User -Ctx $Ctx -Opt $Opt)) { $findings.Add($f) }
    $processes = @(Get-WlasUserProcess -Name $name)
    $sessionIds = @($processes | Where-Object { $_.SessionId -gt 0 } | ForEach-Object { $_.SessionId } | Sort-Object -Unique)
    if ($sessionIds.Count -gt 0 -and -not $Opt.LogOffUser) {
        $findings.Add("'$name' is signed in (session $($sessionIds -join ', ')). Sign them out first, or add -LogOffUser.")
    }
    $background = @($processes | Where-Object { $_.SessionId -eq 0 })
    if ($background.Count -gt 0) {
        $warnings.Add("$($background.Count) background process(es) run as '$name': $((@($background | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)) -join ', ').")
    }
    if (Test-WlasAutologon -Name $name) {
        $findings.Add("Automatic sign-in (Winlogon AutoAdminLogon) is set up for '$name'.")
    }
    try {
        $services = @(Get-WlasUserService -Name $name -Sid $sid)
        if ($services.Count -gt 0) { $warnings.Add("Services that run as '$name' will stop working: $((@($services | ForEach-Object { $_.Name })) -join ', ').") }
    }
    catch { $warnings.Add("Could not check services: $(Get-WlasErrorMessage $_)") }
    try {
        $tasks = @(Get-WlasUserTask -Name $name -Sid $sid)
        if ($tasks.Count -gt 0) { $warnings.Add("Scheduled tasks that run as '$name' will stop working: $((@($tasks | ForEach-Object { $_.TaskName })) -join ', ').") }
    }
    catch { $warnings.Add("Could not check scheduled tasks: $(Get-WlasErrorMessage $_)") }
    return [pscustomobject]@{ Findings = $findings.ToArray(); Warnings = $warnings.ToArray(); SessionIds = $sessionIds }
}

function Invoke-WlasDelete {
    param ($Step, $Target, $Opt, $User, $Ctx)
    $name = $User.Name
    $sid = $User.SID.Value
    $deleteProfile = $Opt.DeleteProfile -or [bool]$Opt.ArchiveProfileTo

    $check = Get-WlasDeleteCheck -User $User -Ctx $Ctx -Opt $Opt
    foreach ($w in $check.Warnings) { Write-Warn $w }
    $sessionIds = @($check.SessionIds)
    $blocked = Resolve-WlasGuard -Findings $check.Findings -Opt $Opt -Step $Step -Target $Target
    if ($blocked) { return $blocked }

    $userProfile = $null
    if ($deleteProfile) {
        $userProfile = Get-WlasUserProfile -Sid $sid
        if ($userProfile -and $userProfile.Loaded -and $sessionIds.Count -eq 0) {
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "The profile of '$name' is loaded (a process or service is using it), so it cannot be removed. Nothing was deleted.")
        }
    }

    $preview = "delete user '$name'"
    if ($deleteProfile -and $userProfile) { $preview += " and its profile at '$($userProfile.LocalPath)'" }
    elseif ($deleteProfile) { $preview += ' (it has no profile)' }
    if ($Opt.LogOffUser -and $sessionIds.Count -gt 0) { $preview += ", signing it out of session $($sessionIds -join ', ') first" }
    $gate = Get-WlasGate -Step $Step -Target $Target -Preview $preview -HighImpact
    if ($gate) { return $gate }

    if ($Opt.LogOffUser -and $sessionIds.Count -gt 0) {
        $logoff = Join-Path $env:SystemRoot 'System32\logoff.exe'
        foreach ($id in $sessionIds) {
            $null = & $logoff ([string][int]$id)
            Write-Info "Signed '$name' out of session $id."
        }
        if ($deleteProfile -and $userProfile -and -not (Wait-WlasProfileUnload -Sid $sid)) {
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.Runtime `
                -Message "Signed '$name' out, but its profile is still loaded after 30 seconds. Nothing was deleted.")
        }
    }

    if ($deleteProfile) {
        Write-Warn 'Removing the profile also destroys EFS-encrypted files and DPAPI-protected secrets (saved passwords, certificates) only this account could open.'
    }

    # Account first, then the profile (COR-8): if removing the account fails, the
    # profile is still there.
    Remove-LocalUser -SID $sid -ErrorAction Stop -Confirm:$false
    $notes = New-Object System.Collections.Generic.List[string]
    if (Clear-WlasUserListValue -Name $name) { Write-Info "Removed the sign-in screen registry entry for '$name'." }

    if ($deleteProfile) {
        $userProfile = Get-WlasUserProfile -Sid $sid
        if (-not $userProfile) {
            Write-Warn "No profile found for '$name'. The account may never have been signed in to."
        }
        else {
            $profilePath = $userProfile.LocalPath
            $removeRegistration = $true
            if ($Opt.ArchiveProfileTo) {
                try {
                    if (-not (Test-Path -LiteralPath $Opt.ArchiveProfileTo)) { New-Item -ItemType Directory -Path $Opt.ArchiveProfileTo -Force | Out-Null }
                    $dest = Join-Path $Opt.ArchiveProfileTo ('{0}-{1}' -f $name, (Get-Date -Format 'yyyyMMdd-HHmmss'))
                    Move-Item -LiteralPath $profilePath -Destination $dest -ErrorAction Stop
                    Write-Ok "Profile moved to '$dest'."
                }
                catch {
                    $removeRegistration = $false
                    $notes.Add("the profile could not be archived ($(Get-WlasErrorMessage $_)), so it was left at '$profilePath'")
                }
            }
            if ($removeRegistration) {
                $userProfile | Remove-CimInstance -ErrorAction Stop -Confirm:$false
                if (-not $Opt.ArchiveProfileTo -and (Test-Path -LiteralPath $profilePath)) {
                    $notes.Add("the profile was removed from Windows but the folder '$profilePath' is still there; delete it by hand")
                }
                elseif (-not $Opt.ArchiveProfileTo) {
                    Write-Ok "Profile deleted: $profilePath"
                }
            }
        }
    }
    if ($notes.Count -gt 0) {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Warning' -Message "Deleted user '$name', but $($notes -join '; ').")
    }
    return (Build-WlasResult -Step $Step -Target $Target -Status 'Changed' -Message "Deleted user '$name'.")
}

#endregion

#region -- Read-only views: List, account info, Audit -------------------------------

function Format-WlasDate {
    param ($Value, [switch]$Iso)
    if ($null -eq $Value) { return $null }
    if ($Iso) { return ([datetime]$Value).ToString('o') }
    return ([datetime]$Value).ToString('yyyy-MM-dd HH:mm')
}

function Format-WlasYesNo {
    param ($Value)
    if ($Value) { return 'Yes' }
    return 'No'
}

function Format-WlasTable {
    param ($Rows)
    $text = ($Rows | Format-Table -AutoSize | Out-String -Width 4096)
    foreach ($line in $text.Split("`n")) {
        $clean = $line.TrimEnd()
        if ($clean) { Write-Plain $clean }
    }
}

function Get-WlasSidKind {
    param ([string]$Sid, [string]$MachineSid)
    if ($Sid.StartsWith($MachineSid + '-')) { return 'Local' }
    if ($Sid.StartsWith('S-1-12-1-')) { return 'Entra ID' }
    if ($Sid.StartsWith('S-1-5-21-')) { return 'Domain or unknown' }
    if ($Sid.StartsWith('S-1-5-32-')) { return 'Built-in group' }
    return 'Other'
}

function Invoke-WlasList {
    param ($Step, $Opt)
    $ctx = Get-WlasContext
    $accounts = foreach ($u in $ctx.Users) {
        [pscustomobject]@{
            name            = $u.Name
            sid             = $u.SID.Value
            enabled         = [bool]$u.Enabled
            admin           = Test-WlasIsAdmin -Ctx $ctx -User $u
            hidden          = Test-WlasIsHidden -Ctx $ctx -User $u
            principalSource = "$($u.PrincipalSource)"
            fullName        = $u.FullName
            description     = $u.Description
            lastLogon       = Format-WlasDate $u.LastLogon -Iso
        }
    }
    $accounts = @($accounts)
    $Script:Run.Accounts = $accounts
    if ($Script:Run.Mode -ne 'Json') {
        Write-Info 'Local user accounts on this machine:'
        $rows = foreach ($a in $accounts) {
            [pscustomobject]@{
                Name        = $a.name
                Enabled     = Format-WlasYesNo $a.enabled
                Admin       = Format-WlasYesNo $a.admin
                Hidden      = Format-WlasYesNo $a.hidden
                FullName    = $a.fullName
                Description = $a.description
            }
        }
        Format-WlasTable -Rows $rows
        $localSids = @($ctx.Users | ForEach-Object { $_.SID.Value })
        $others = @($ctx.AdminSids | Where-Object { $localSids -notcontains $_ })
        if ($others.Count -gt 0) {
            Write-Info "Administrators also has $($others.Count) member(s) that are not local accounts. Run -Action Audit for details."
        }
    }
    return (Build-WlasResult -Step $Step -Target $null -Status 'Done' -Message "Listed $($accounts.Count) accounts.")
}

# Everything known about one account (F-11). Used by -Username without -Action and
# by the menu.
function Get-WlasAccountDetail {
    param ($User, $Ctx)
    $name = $User.Name
    $sid = $User.SID.Value
    $adsi = Get-WlasAdsiUser -Name $name
    $locked = Get-WlasAdsiValue -Adsi $adsi -Property 'IsAccountLocked'
    $neverExpires = Test-WlasPasswordNeverExpiry -Name $name
    $mustChange = [int](Get-WlasAdsiValue -Adsi $adsi -Property 'PasswordExpired') -eq 1
    $profilePath = $null
    $profileLoaded = $null
    try {
        $p = Get-WlasProfileInfo -Sid $sid
        if ($p) { $profilePath = $p.Path; $profileLoaded = $p.Loaded }
    }
    catch { Write-Verbose "Profile lookup: $(Get-WlasErrorMessage $_)" }
    $groups = @()
    try { $groups = @(Get-WlasUserGroupName -Name $name) }
    catch { $groups = @("(could not be read: $(Get-WlasErrorMessage $_))") }
    $sessions = @(Get-WlasUserProcess -Name $name | Where-Object { $_.SessionId -gt 0 } | ForEach-Object { $_.SessionId } | Sort-Object -Unique)
    $laps = Get-WlasLapsMatch -Laps $Ctx.Laps -User $User
    $lapsText = $null
    if ($laps) { $lapsText = $laps.Source }
    return [pscustomobject][ordered]@{
        name                  = $name
        sid                   = $sid
        enabled               = [bool]$User.Enabled
        admin                 = Test-WlasIsAdmin -Ctx $Ctx -User $User
        hidden                = Test-WlasIsHidden -Ctx $Ctx -User $User
        lockedOut             = [bool]$locked
        fullName              = $User.FullName
        description           = $User.Description
        principalSource       = "$($User.PrincipalSource)"
        builtIn               = Get-WlasBuiltInName -Ctx $Ctx -User $User
        passwordRequired      = [bool]$User.PasswordRequired
        userMayChangePassword = [bool]$User.UserMayChangePassword
        passwordNeverExpires  = $neverExpires
        mustChangePassword    = $mustChange
        passwordLastSet       = Format-WlasDate $User.PasswordLastSet -Iso
        passwordExpires       = Format-WlasDate $User.PasswordExpires -Iso
        accountExpires        = Format-WlasDate $User.AccountExpires -Iso
        lastLogon             = Format-WlasDate $User.LastLogon -Iso
        groups                = $groups
        profilePath           = $profilePath
        profileLoaded         = $profileLoaded
        sessions              = $sessions
        lapsManagedBy         = $lapsText
    }
}

function Format-WlasAccountDetail {
    param ($Detail)
    $none = '(none)'
    $lines = New-Object System.Collections.Generic.List[string]
    $add = { param ($label, $value) $lines.Add(('  {0,-22}: {1}' -f $label, $value)) }
    $short = { param ($iso) if ($iso) { ([datetime]$iso).ToString('yyyy-MM-dd HH:mm') } else { $null } }
    & $add 'Enabled' (Format-WlasYesNo $Detail.enabled)
    & $add 'Admin' (Format-WlasYesNo $Detail.admin)
    & $add 'Hidden' (Format-WlasYesNo $Detail.hidden)
    & $add 'Locked out' (Format-WlasYesNo $Detail.lockedOut)
    & $add 'Full Name' $(if ($Detail.fullName) { $Detail.fullName } else { $none })
    & $add 'Description' $(if ($Detail.description) { $Detail.description } else { $none })
    & $add 'SID' $Detail.sid
    & $add 'Source' $Detail.principalSource
    if ($Detail.builtIn) { & $add 'Built-in account' $Detail.builtIn }
    & $add 'Password required' (Format-WlasYesNo $Detail.passwordRequired)
    & $add 'User can change pw' (Format-WlasYesNo $Detail.userMayChangePassword)
    & $add 'Password never expires' $(if ($null -eq $Detail.passwordNeverExpires) { 'unknown' } else { Format-WlasYesNo $Detail.passwordNeverExpires })
    & $add 'Must change password' (Format-WlasYesNo $Detail.mustChangePassword)
    & $add 'Password last set' $(if ($Detail.passwordLastSet) { & $short $Detail.passwordLastSet } else { 'never' })
    & $add 'Password expires' $(if ($Detail.passwordExpires) { & $short $Detail.passwordExpires } else { 'never' })
    & $add 'Account expires' $(if ($Detail.accountExpires) { & $short $Detail.accountExpires } else { 'never' })
    & $add 'Last sign-in' $(if ($Detail.lastLogon) { & $short $Detail.lastLogon } else { 'never' })
    & $add 'Groups' $(if (@($Detail.groups).Count) { @($Detail.groups) -join ', ' } else { $none })
    & $add 'Profile' $(if ($Detail.profilePath) { "$($Detail.profilePath)$(if ($Detail.profileLoaded) { ' (loaded)' })" } else { $none })
    & $add 'Signed-in sessions' $(if (@($Detail.sessions).Count) { @($Detail.sessions) -join ', ' } else { $none })
    if ($Detail.lapsManagedBy) { & $add 'Managed by LAPS' $Detail.lapsManagedBy }
    return $lines.ToArray()
}

function Show-WlasUserInfo {
    param ($Target)
    $user = Find-WlasTargetUser -Target $Target
    if (-not $user) {
        throw (Build-WlasError $Script:ExitCodes.NotFound "User '$($Target.Label)' does not exist.")
    }
    $detail = Get-WlasAccountDetail -User $user -Ctx (Get-WlasContext)
    $Script:Run.AccountInfo.Add($detail)
    if ($Script:Run.Mode -ne 'Json') {
        Write-Info "Account information for '$($user.Name)':"
        foreach ($line in (Format-WlasAccountDetail -Detail $detail)) { Write-Plain $line }
    }
}

function Build-WlasFinding {
    param ([string]$Severity, [string]$Code, [string]$Account, [string]$Detail, [bool]$Fixable = $false)
    return [pscustomobject]@{ severity = $Severity; code = $Code; account = $Account; detail = $Detail; fixable = $Fixable }
}

# Read-only security report (F-1). Info findings are context only; Low and up
# make the run exit 5 so an RMM alert can key on it.
function Get-WlasAuditFinding {
    param ($Ctx, [int]$StaleDays)
    $findings = New-Object System.Collections.Generic.List[object]
    $now = Get-Date
    $localSids = @($Ctx.Users | ForEach-Object { $_.SID.Value })
    foreach ($u in $Ctx.Users) {
        $name = $u.Name
        $isAdmin = Test-WlasIsAdmin -Ctx $Ctx -User $u
        $builtIn = Get-WlasBuiltInName -Ctx $Ctx -User $u
        $rid = Get-WlasRid $u.SID.Value
        if (Test-WlasIsHidden -Ctx $Ctx -User $u) {
            if ($isAdmin) { $findings.Add((Build-WlasFinding 'High' 'HiddenAdmin' $name 'Administrator hidden from the sign-in screen (MITRE ATT&CK T1564.002).')) }
            else { $findings.Add((Build-WlasFinding 'Low' 'HiddenAccount' $name 'Hidden from the sign-in screen.')) }
        }
        if ($u.Enabled -and $rid -eq 501 -and $builtIn) { $findings.Add((Build-WlasFinding 'High' 'GuestEnabled' $name 'The built-in Guest account is enabled.')) }
        if ($u.Enabled -and $rid -eq 503 -and $builtIn) { $findings.Add((Build-WlasFinding 'Medium' 'DefaultAccountEnabled' $name 'The built-in DefaultAccount is enabled.')) }
        if ($u.Enabled -and $u.PasswordRequired -eq $false) {
            $sev = 'Low'
            if ($isAdmin) { $sev = 'Medium' }
            $findings.Add((Build-WlasFinding $sev 'PasswordNotRequired' $name 'Enabled, and Windows does not require a password for it, so it may have none. New-LocalUser sets this even with a password; a ResetPassword through WLAS clears it.'))
        }
        if ($u.Enabled -and $isAdmin) {
            $never = Test-WlasPasswordNeverExpiry -Name $name
            if ($never) { $findings.Add((Build-WlasFinding 'Low' 'AdminPasswordNeverExpires' $name 'Administrator whose password never expires.')) }
        }
        if ($u.Enabled -and -not $builtIn) {
            if ($null -eq $u.LastLogon) {
                $findings.Add((Build-WlasFinding 'Info' 'NeverSignedIn' $name 'Enabled but has never signed in.'))
            }
            elseif (($now - [datetime]$u.LastLogon).TotalDays -gt $StaleDays) {
                $days = [int]($now - [datetime]$u.LastLogon).TotalDays
                $findings.Add((Build-WlasFinding 'Low' 'Stale' $name "Enabled but last signed in $days days ago (more than $StaleDays)."))
            }
        }
        if (-not (Test-WlasIsLocalPrincipal $u)) {
            $findings.Add((Build-WlasFinding 'Info' 'MicrosoftAccount' $name 'Linked to a Microsoft account.'))
        }
        if ($name -ieq 'WsiAccount') {
            $findings.Add((Build-WlasFinding 'Info' 'WsiAccount' $name 'Entra web sign-in account. WLAS can only recognise it by name.'))
        }
        $laps = Get-WlasLapsMatch -Laps $Ctx.Laps -User $u
        if ($laps) { $findings.Add((Build-WlasFinding 'Info' 'LapsManaged' $name "Password managed by $($laps.Source).")) }
    }
    foreach ($memberSid in $Ctx.AdminSids) {
        if ($localSids -contains $memberSid) { continue }
        $kind = Get-WlasSidKind -Sid $memberSid -MachineSid $Ctx.MachineSid
        if ($kind -eq 'Local') {
            $findings.Add((Build-WlasFinding 'Medium' 'OrphanedAdminSid' $memberSid 'In Administrators, but no local account has this SID any more.'))
        }
        elseif ($kind -ne 'Built-in group') {
            $findings.Add((Build-WlasFinding 'Info' 'NonLocalAdmin' $memberSid "$kind principal in Administrators. Does not count as a local administrator."))
        }
    }
    $names = @($Ctx.Users | ForEach-Object { $_.Name })
    foreach ($entry in $Ctx.UserList.Keys) {
        if (-not ($names | Where-Object { $_ -ieq $entry })) {
            $findings.Add((Build-WlasFinding 'Low' 'OrphanedUserListEntry' $entry 'Sign-in screen entry for an account that does not exist. A future account with this name would start hidden.' $true))
        }
    }
    foreach ($p in @(Get-WlasProfileListSid)) {
        if (-not $p.Sid.StartsWith($Ctx.MachineSid + '-')) { continue }
        if ($localSids -contains $p.Sid) { continue }
        $findings.Add((Build-WlasFinding 'Low' 'OrphanedProfile' $p.Sid "Profile of a deleted local account: $($p.Path)"))
    }
    return $findings.ToArray()
}

function Invoke-WlasAudit {
    param ($Step, $Opt)
    $ctx = Get-WlasContext
    $findings = @(Get-WlasAuditFinding -Ctx $ctx -StaleDays $Opt.StaleDays)
    $fixed = New-Object System.Collections.Generic.List[string]
    if ($Opt.Fix) {
        foreach ($f in @($findings | Where-Object { $_.fixable })) {
            $fakeTarget = [pscustomobject]@{ Label = $f.account; Name = $f.account; Sid = '' }
            $gate = Get-WlasGate -Step $Step -Target $fakeTarget -Preview "remove the orphaned sign-in screen entry '$($f.account)'"
            if ($gate) { Write-WlasResult -Result $gate; continue }
            if (Clear-WlasUserListValue -Name $f.account) {
                $fixed.Add($f.account)
                Write-Ok "Removed the orphaned sign-in screen entry '$($f.account)'."
                Write-WlasAudit -Action 'Audit -Fix' -Target $f.account -Sid '' -Result 'Changed' -Detail 'Removed an orphaned UserList entry.'
            }
        }
        $findings = @($findings | Where-Object { -not ($_.fixable -and $fixed -contains $_.account) })
    }
    $counted = @($findings | Where-Object { $_.severity -ne 'Info' })
    $Script:Run.AuditFindingCount = $counted.Count
    $Script:Run.Audit = [pscustomobject]@{ staleDays = $Opt.StaleDays; findings = $findings; fixed = $fixed.ToArray() }
    if ($Script:Run.Mode -ne 'Json') {
        if ($findings.Count -eq 0) { Write-Ok 'Audit: no findings.' }
        else {
            $level = 'Info'
            if ($counted.Count -gt 0) { $level = 'Warn' }
            Write-WlasLine -Level $level -Text "Audit: $($counted.Count) finding(s), plus $($findings.Count - $counted.Count) for information."
            $order = @{ High = 0; Medium = 1; Low = 2; Info = 3 }
            $rows = $findings | Sort-Object { $order[$_.severity] }, account | ForEach-Object {
                [pscustomobject]@{ Severity = $_.severity; Finding = $_.code; Account = $_.account; Detail = $_.detail }
            }
            Format-WlasTable -Rows $rows
        }
    }
    $data = [pscustomobject]@{ Fixed = ($fixed.Count -gt 0) }
    return (Build-WlasResult -Step $Step -Target $null -Status 'Done' -Message "Audit found $($counted.Count) finding(s)." -Data $data)
}

#endregion

#region -- Planning and running steps -------------------------------------------

function Build-WlasStep {
    param ([string]$Action, [string]$Label, [string]$GroupRef, [bool]$Ensure = $false, [bool]$IfNotExists = $false)
    if (-not $Label) { $Label = $Action }
    return [pscustomobject]@{ Action = $Action; Label = $Label; Group = $GroupRef; Ensure = $Ensure; IfNotExists = $IfNotExists }
}

# Expands the requested actions into ordered steps. Ensure becomes the steps it
# needs; each -Group becomes its own step so each gets its own result.
function Get-WlasPlan {
    param ($Opt)
    $perTarget = New-Object System.Collections.Generic.List[object]
    $global = New-Object System.Collections.Generic.List[object]
    foreach ($a in $Script:ActionOrder) {
        if (-not (Test-WlasHasAction $Opt $a)) { continue }
        switch ($a) {
            'Ensure' {
                $state = @($Opt.State)
                if ($Opt.Admin) { $state += 'Admin' }
                $perTarget.Add((Build-WlasStep 'Create' 'Ensure/Create' $null $true $true))
                $infoFields = @('FullName', 'Description', 'ClearFullName', 'ClearDescription', 'AccountExpires', 'PasswordExpires', 'MustChangePassword', 'CannotChangePassword')
                if (@($infoFields | Where-Object { Test-WlasBound $Opt $_ }).Count -gt 0) {
                    $perTarget.Add((Build-WlasStep 'SetInfo' 'Ensure/SetInfo' $null $true))
                }
                if ($state -contains 'Enabled')  { $perTarget.Add((Build-WlasStep 'Enable' 'Ensure/Enable' $null $true)) }
                if ($state -contains 'Disabled') { $perTarget.Add((Build-WlasStep 'Disable' 'Ensure/Disable' $null $true)) }
                if ($state -contains 'Admin')    { $perTarget.Add((Build-WlasStep 'Promote' 'Ensure/Promote' $null $true)) }
                if ($state -contains 'Standard') { $perTarget.Add((Build-WlasStep 'Demote' 'Ensure/Demote' $null $true)) }
                foreach ($g in @($Opt.Group)) { $perTarget.Add((Build-WlasStep 'AddToGroup' "Ensure/AddToGroup ($g)" $g $true)) }
                if ($state -contains 'Hidden')   { $perTarget.Add((Build-WlasStep 'Hide' 'Ensure/Hide' $null $true)) }
                if ($state -contains 'Visible')  { $perTarget.Add((Build-WlasStep 'Show' 'Ensure/Show' $null $true)) }
            }
            { $_ -in @('AddToGroup', 'RemoveFromGroup') } {
                foreach ($g in @($Opt.Group)) { $perTarget.Add((Build-WlasStep $a "$a ($g)" $g)) }
            }
            { $Script:GlobalActions -contains $_ } { $global.Add((Build-WlasStep $a)) }
            default { $perTarget.Add((Build-WlasStep $a)) }
        }
    }
    return [pscustomobject]@{ TargetSteps = $perTarget.ToArray(); GlobalSteps = $global.ToArray() }
}

function Get-WlasTarget {
    param ($Opt)
    $targets = New-Object System.Collections.Generic.List[object]
    if (Test-WlasBound $Opt 'Sid') {
        $targets.Add([pscustomobject]@{ Label = $Opt.Sid; Name = $null; Sid = $Opt.Sid; DryRunCreated = $false })
    }
    elseif (Test-WlasBound $Opt 'Rid') {
        $machineSid = Get-WlasMachineSid -Users @(Get-LocalUser)
        $sidText = '{0}-{1}' -f $machineSid, $Opt.Rid
        $targets.Add([pscustomobject]@{ Label = "RID $($Opt.Rid)"; Name = $null; Sid = $sidText; DryRunCreated = $false })
    }
    else {
        foreach ($n in @(Get-WlasRequestedName -Opt $Opt)) {
            $targets.Add([pscustomobject]@{ Label = $n; Name = $n; Sid = $null; DryRunCreated = $false })
        }
    }
    return $targets.ToArray()
}

# Looks the target up by SID once known (so a rename in the same run is followed),
# otherwise by name, and keeps the target's name and SID current.
function Find-WlasTargetUser {
    param ($Target)
    $user = $null
    if ($Target.Sid) { $user = Get-WlasLocalUser -Sid $Target.Sid }
    else { $user = Get-WlasLocalUser -Name $Target.Name }
    if ($user) {
        $Target.Name = $user.Name
        $Target.Sid = $user.SID.Value
    }
    return $user
}

function Invoke-WlasStep {
    param ($Step, $Target, $Opt)
    try {
        if ($Script:GlobalActions -contains $Step.Action) {
            switch ($Step.Action) {
                'List'  { return (Invoke-WlasList -Step $Step -Opt $Opt) }
                'Audit' { return (Invoke-WlasAudit -Step $Step -Opt $Opt) }
            }
        }
        $ctx = Get-WlasContext
        $user = Find-WlasTargetUser -Target $Target
        if (-not $user -and $Step.Action -ne 'Create') {
            # In a dry run, a Create earlier in the plan only pretended to create it.
            $planned = $Target.PSObject.Properties['DryRunCreated'] -and $Target.DryRunCreated
            if ($Script:Run.WhatIf -and $planned) {
                return (Build-WlasResult -Step $Step -Target $Target -Status 'DryRun' -Message "Would run $($Step.Label) on '$($Target.Label)' once it is created.")
            }
            return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass $Script:ExitCodes.NotFound `
                -Message "User '$($Target.Label)' does not exist.")
        }
        $common = @{ Step = $Step; Target = $Target; Opt = $Opt; User = $user; Ctx = $ctx }
        switch ($Step.Action) {
            'Create'          { return (Invoke-WlasCreate @common) }
            'Rename'          { return (Invoke-WlasRename @common) }
            'Unlock'          { return (Invoke-WlasUnlock @common) }
            'Enable'          { return (Invoke-WlasEnable @common) }
            'Disable'         { return (Invoke-WlasDisable @common) }
            'ResetPassword'   { return (Invoke-WlasResetPassword @common) }
            'SetInfo'         { return (Invoke-WlasSetInfo @common) }
            'Promote'         { return (Invoke-WlasPromote @common) }
            'Demote'          { return (Invoke-WlasDemote @common) }
            'AddToGroup'      { return (Invoke-WlasGroupChange @common) }
            'RemoveFromGroup' { return (Invoke-WlasGroupChange @common) }
            'Hide'            { return (Invoke-WlasHide @common) }
            'Show'            { return (Invoke-WlasShow @common) }
            'Delete'          { return (Invoke-WlasDelete @common) }
        }
        throw (Build-WlasError $Script:ExitCodes.Usage "Unknown action '$($Step.Action)'.")
    }
    catch {
        return (Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass (Get-WlasErrorCode $_) `
            -Message (Get-WlasErrorMessage $_))
    }
}

# Runs every step for every target. Called bare from Invoke-WLAS so the output it
# publishes reaches stdout as it goes.
function Invoke-WlasRun {
    param ($Opt, $Targets, $Plan)
    $multi = (@($Plan.TargetSteps).Count * @($Targets).Count + @($Plan.GlobalSteps).Count) -gt 1
    foreach ($target in @($Targets)) {
        $stopReason = $null
        foreach ($step in @($Plan.TargetSteps)) {
            if ($stopReason) {
                Add-WlasResult (Build-WlasResult -Step $step -Target $target -Status 'Skipped' -Message "Skipped $($step.Label) for '$($target.Label)': $stopReason")
                Publish-WlasOutput
                continue
            }
            if ($multi) { Write-Info "--- $($step.Label): $($target.Label) ---" }
            $result = Invoke-WlasStep -Step $step -Target $target -Opt $Opt
            Write-WlasTrace "$($step.Label) done"
            Add-WlasResult $result
            Publish-WlasOutput
            if ($step.Action -eq 'Create' -and $result.Status -eq 'DryRun') { $target.DryRunCreated = $true }
            if ($result.Status -in @('Failed', 'Blocked')) {
                if ($result.ExitClass -eq $Script:ExitCodes.NotFound) { $stopReason = 'the account does not exist.' }
                elseif (-not $Opt.ContinueOnError) { $stopReason = 'an earlier step failed (use -ContinueOnError to carry on).' }
            }
        }
    }
    foreach ($step in @($Plan.GlobalSteps)) {
        if ($multi) { Write-Info "--- $($step.Label) ---" }
        $result = Invoke-WlasStep -Step $step -Target $null -Opt $Opt
        Write-WlasTrace "$($step.Label) done"
        Add-WlasResult $result
        Publish-WlasOutput
    }
}

function Get-WlasSummary {
    $results = $Script:Run.Results.ToArray()
    $count = { param ($statuses) @($results | Where-Object { $statuses -contains $_.Status }).Count }
    return [pscustomobject]@{
        ok        = & $count @('Changed', 'NoChange', 'Warning', 'Done', 'DryRun')
        failed    = & $count @('Failed', 'Blocked')
        skipped   = & $count @('Skipped')
        changed   = & $count @('Changed', 'Warning')
        unchanged = & $count @('NoChange')
        dryRun    = & $count @('DryRun')
    }
}

function Write-WlasSummary {
    if ($Script:Run.Results.Count -eq 0) { return }
    $s = Get-WlasSummary
    $detail = "$($s.changed) changed, $($s.unchanged) unchanged"
    if ($s.dryRun -gt 0) { $detail += ", $($s.dryRun) dry run" }
    Write-WlasLine -Level 'Summary' -Text ("{0} ok, {1} failed, {2} skipped ({3})" -f $s.ok, $s.failed, $s.skipped, $detail)
}

# Exit code from the results (section 5 of the spec).
function Get-WlasRunExitCode {
    $results = $Script:Run.Results.ToArray()
    $failures = @($results | Where-Object { $_.Status -in @('Failed', 'Blocked') })
    $successes = @($results | Where-Object { $_.Status -in @('Changed', 'NoChange', 'Warning', 'Done', 'DryRun') })
    if ($failures.Count -gt 0) {
        if ($successes.Count -gt 0) { return $Script:ExitCodes.Partial }
        $code = [int]$failures[0].ExitClass
        if ($code -eq 0) { $code = $Script:ExitCodes.Runtime }
        return $code
    }
    if ($Script:Run.AuditFindingCount -gt 0) { return $Script:ExitCodes.Partial }
    return $Script:ExitCodes.Ok
}

#endregion

#region -- Help ---------------------------------------------------------------------

function Write-WlasHelp {
    $lines = @(
        "Windows Local Account Servicer (WLAS) v$($Script:Version)"
        $Script:RepoUrl
        ''
        'USAGE'
        '  .\WLAS.ps1                                     Interactive menu'
        '  .\WLAS.ps1 -Username <user> -Action <action> [options]'
        '  .\WLAS.ps1 -Username <user>                    Account information'
        '  .\WLAS.ps1 -h  |  -help  |  --help  |  /?  |  /help'
        ''
        'ACTIONS'
        '  List             List local accounts'
        '  Create           Create an account            [-Admin -Group -IfNotExists -NoRollback]'
        '  Ensure           Converge an account          [-State Enabled|Disabled,Admin|Standard,Hidden|Visible]'
        '  Rename           Rename an account            [-NewName]'
        '  Unlock           Clear a lockout'
        '  Enable / Disable Enable or disable an account'
        '  ResetPassword    New password (generated unless supplied), or -NoPassword'
        '  SetInfo          Full name, description, expiry and password flags'
        '  Promote / Demote Add to or remove from Administrators'
        '  AddToGroup       Add to -Group'
        '  RemoveFromGroup  Remove from -Group'
        '  Hide / Show      Hide from or show on the sign-in screen'
        '  Delete           Delete an account            [-DeleteProfile -ArchiveProfileTo -LogOffUser]'
        '  Audit            Security report              [-StaleDays 90 -Fix]'
        ''
        'TARGETS'
        '  -Username <a,b>          One or more names'
        '  -UsernameFile <path>     One name per line'
        '  -Sid <sid> | -Rid <n>    One account by SID or RID (-Rid 500 = built-in Administrator)'
        ''
        'PASSWORDS'
        '  (none given)             Generated: -PasswordLength 8-127 [20], -PasswordCharset Full|Safe|Alnum'
        '  -Password <str>          Plain text (shows up in logs; prefer the options below)'
        '  -PasswordBase64 <str>    Base64 of the UTF-8 password'
        '  -PasswordFile <path>     First line of a file  [-DeletePasswordFile]'
        '  -PasswordEnvVar <name>   From an environment variable'
        '  -NoPassword              No password'
        '  -PasswordOutput Console|None|File   [default: Console if generated, None if supplied]'
        '  -EchoPassword            Print the password whatever its source'
        '  -Raw                     Print only the password (RMM collector tasks)'
        ''
        'ACCOUNT FIELDS'
        '  -FullName -Description -ClearFullName -ClearDescription -AccountExpires <date|Never>'
        '  -PasswordExpires -MustChangePassword -CannotChangePassword'
        ''
        'RUN CONTROL'
        '  -DryRun (or -WhatIf)     Show what would change'
        '  -Force                   Override the safety guards (always logged)'
        '  -ContinueOnError         Keep going after a failed step'
        '  -OutputFormat Text|Json  Json writes one JSON document'
        '  -LogPath <file>          Also log changes to a file  (Event Log is on unless -NoEventLog)'
        '  -ParametersJson | -ParametersBase64 | -ParametersFile   All parameters as one JSON object'
        '  -CheckUpdate             Say whether a newer release is out (on its own: exits 5 if so)'
        '  -NoUpdateCheck           Keep the menu from asking GitHub about updates'
        ''
        'EXIT CODES'
        '  0 ok   1 failed   2 usage error   3 not found   4 blocked by a guard'
        '  5 partial success, Audit findings or an update   6 pre-flight failure'
    )
    foreach ($line in $lines) { Write-Plain $line }
}

#endregion

#region -- Update check (tells you, never updates) ----------------------------------

# Asks GitHub for the latest release tag. A script block, so -CheckUpdate can call
# it directly and the menu can run the same code in the background.
$Script:LatestTagRequest = {
    param ([string]$Uri, [string]$Agent, [int]$Seconds)
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $release = Invoke-RestMethod -Uri $Uri -UseBasicParsing -TimeoutSec $Seconds -Headers @{ 'User-Agent' = $Agent }
    "$($release.tag_name)"
}

# Compares this version with the latest release tag. A pre-release counts as older
# than the release it leads up to, so 9.1.0-rc2 is told about 9.1.0. Only a plain
# x.y.z tag is accepted: that keeps pre-releases out even if one was published
# without the pre-release box ticked, and nothing odd from the network is printed.
function Get-WlasUpdateInfo {
    param ([string]$Current, [string]$LatestTag)
    if ($LatestTag -notmatch '^[vV]?([0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9})\z') {
        throw (Build-WlasError $Script:ExitCodes.Runtime 'GitHub did not return a usable version for the latest release.')
    }
    $latest = $Matches[1]
    $base = $Current.Split('-')[0]
    $newer = ([version]$latest -gt [version]$base) -or ([version]$latest -eq [version]$base -and $Current.Contains('-'))
    return [pscustomobject][ordered]@{
        current   = $Current
        latest    = $latest
        available = $newer
        url       = "$($Script:RepoUrl)/releases/tag/$LatestTag"
    }
}

# -CheckUpdate. Alone, it sets the exit code so a scheduled RMM task can alert on
# it. Next to other work it only prints, and never changes how that work is judged.
function Invoke-WlasCheckUpdate {
    param ([bool]$Alone)
    # With -Raw nothing but the password may reach stdout, so there is no point asking.
    if ($Script:Run.Raw) { return }
    try {
        $tag = & $Script:LatestTagRequest $Script:ReleaseApiUrl "WLAS/$($Script:Version)" $Script:UpdateTimeoutSeconds
        $info = Get-WlasUpdateInfo -Current $Script:Version -LatestTag "$tag"
        $Script:Run.Update = $info
        if ($info.available) {
            Write-Warn "Update available: WLAS v$($info.latest) (this is v$($info.current)). $($info.url)"
            if ($Alone) { $Script:WlasExitCode = $Script:ExitCodes.Partial }
        }
        elseif ($info.latest -eq $info.current) { Write-Ok "WLAS v$($info.current) is the latest release." }
        else { Write-Ok "No newer release. This is WLAS v$($info.current), and the latest release is v$($info.latest)." }
    }
    catch {
        $text = "Could not check for a newer release: $(Get-WlasErrorMessage $_)"
        if ($Alone) {
            Write-Fail $text
            $Script:WlasExitCode = $Script:ExitCodes.Runtime
        }
        else { Write-Warn $text }
    }
}

# The menu's check runs in the background, so a machine that cannot reach GitHub
# never holds the menu up for more than UpdateMenuWaitMs.
$Script:MenuUpdate = @{ Shell = $null; Handle = $null; Waited = $false; Info = $null }

function Invoke-WlasBackgroundUpdateCheck {
    try {
        $shell = [powershell]::Create()
        [void]$shell.AddScript($Script:LatestTagRequest.ToString())
        [void]$shell.AddArgument($Script:ReleaseApiUrl).AddArgument("WLAS/$($Script:Version)").AddArgument($Script:UpdateTimeoutSeconds)
        $Script:MenuUpdate = @{ Shell = $shell; Handle = $shell.BeginInvoke(); Waited = $false; Info = $null }
    }
    catch { Write-Verbose "Update check not started: $(Get-WlasErrorMessage $_)" }
}

# The answer once it is in, or $null. The first call waits a moment for it; later
# ones only look. A failed check stays quiet: the menu is not the place for it.
function Get-WlasBackgroundUpdate {
    $check = $Script:MenuUpdate
    if ($null -ne $check.Shell) {
        $wait = 0
        if (-not $check.Waited) { $wait = $Script:UpdateMenuWaitMs; $check.Waited = $true }
        if ($check.Handle.AsyncWaitHandle.WaitOne($wait)) {
            try {
                $tag = @($check.Shell.EndInvoke($check.Handle)) | Select-Object -Last 1
                $check.Info = Get-WlasUpdateInfo -Current $Script:Version -LatestTag "$tag"
            }
            catch { Write-Verbose "Update check failed: $(Get-WlasErrorMessage $_)" }
            finally { $check.Shell.Dispose(); $check.Shell = $null }
        }
    }
    return $check.Info
}

#endregion

#region -- JSON output --------------------------------------------------------------

function Write-WlasJsonDocument {
    $run = $Script:Run
    $results = foreach ($r in $run.Results) {
        [pscustomobject][ordered]@{
            action  = $r.Label
            target  = $r.Target
            sid     = $r.Sid
            status  = $r.Status
            message = $r.Message
        }
    }
    $doc = [ordered]@{
        schemaVersion = 1
        tool          = 'WLAS'
        version       = $Script:Version
        computer      = $env:COMPUTERNAME
        timestamp     = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        exitCode      = $Script:WlasExitCode
        dryRun        = [bool]$run.WhatIf
        summary       = Get-WlasSummary
        results       = @($results)
        messages      = @($run.Messages.ToArray())
    }
    if ($null -ne $run.Accounts) { $doc.accounts = @($run.Accounts) }
    if ($run.AccountInfo.Count -gt 0) { $doc.accountInfo = @($run.AccountInfo.ToArray()) }
    if ($null -ne $run.Audit) { $doc.audit = $run.Audit }
    if ($null -ne $run.Update) { $doc.update = $run.Update }
    if ($run.Passwords.Count -gt 0) { $doc.passwords = @($run.Passwords.ToArray()) }
    Write-Output ($doc | ConvertTo-Json -Depth 8)
}

#endregion

#region -- Main ---------------------------------------------------------------------

function Test-WlasHelpRequest {
    param ($Opt)
    if ($Opt.ShowHelp) { return $true }
    foreach ($n in @($Opt.Username)) { if ($Script:HelpTriggers -contains "$n") { return $true } }
    return $false
}

function Get-WlasRunMode {
    param ($Opt)
    if (@($Opt.Action).Count -gt 0) { return 'Actions' }
    $hasTarget = (@($Opt.Username).Count -gt 0) -or $Opt.UsernameFile -or (Test-WlasBound $Opt 'Sid') -or (Test-WlasBound $Opt 'Rid')
    if ($hasTarget) { return 'Info' }
    if ($Opt.CheckUpdate) { return 'CheckUpdate' }
    return 'Tui'
}

# The whole run. Sets $Script:WlasExitCode; call it bare (never capture its
# output), since it writes to stdout as it goes.
function Invoke-WLAS {
    param ([hashtable]$Bound = @{})
    # -WhatIf and -Confirm set these for everything the script calls, module
    # auto-loading included. WLAS reads them from $Bound and does its own dry
    # run and prompts, so the cmdlets it calls must neither pretend nor ask.
    $WhatIfPreference = $false
    $ConfirmPreference = 'None'
    $Script:WlasExitCode = 0
    $o = ConvertTo-WlasOption -Bound $Bound
    $format = 'Text'
    if ($o.OutputFormat -eq 'Json') { $format = 'Json' }
    Initialize-WlasRun -Mode $format -RawOutput ([bool]$o.Raw)
    $handOff = $false
    try {
        if (Test-WlasPayloadRequest -Bound $Bound) {
            Invoke-WlasPayload -Bound $Bound
            # The inner run printed its own output, JSON included.
            $handOff = $true
            return
        }
        if (Test-WlasHelpRequest -Opt $o) {
            if ($Script:Run.Mode -eq 'Json') { $Script:Run.Mode = 'Text' }
            $Script:Run.Raw = $false
            Write-WlasHelp
            return
        }

        Assert-WlasUsage -Opt $o
        Write-WlasTrace 'parameters checked'
        $mode = Get-WlasRunMode -Opt $o
        $tuiAllowed = [Environment]::GetEnvironmentVariable($Script:TuiRedirectEnvVar, 'Process') -eq '1'
        if ($mode -eq 'Tui' -and -not (Test-WlasInteractive) -and -not $tuiAllowed) {
            throw (Build-WlasError $Script:ExitCodes.Usage 'No action specified, and there is no console to show the menu in. Run with -h for help.')
        }

        if (Test-WlasNeedsRelaunch) {
            # The relaunched copy repeats any warnings itself.
            $Script:Run.Queue.Clear()
            $Script:Run.Messages.Clear()
            Invoke-WlasRelaunch -Bound $Bound
            $handOff = $true
            return
        }
        [Environment]::SetEnvironmentVariable($Script:RelaunchEnvVar, $null, 'Process')

        Assert-WlasPreflight
        Write-WlasTrace 'pre-flight done'

        $run = $Script:Run
        $run.WhatIf = [bool]$o.DryRun -or ($Bound.ContainsKey('WhatIf') -and [bool]$Bound['WhatIf'])
        $run.Force = [bool]$o.Force
        $run.ContinueOnError = [bool]$o.ContinueOnError
        $run.Interactive = Test-WlasInteractive
        $run.ConfirmAll = $Bound.ContainsKey('Confirm') -and [bool]$Bound['Confirm']
        $run.NoConfirm = $Bound.ContainsKey('Confirm') -and -not [bool]$Bound['Confirm']
        $run.EventLog = -not $o.NoEventLog
        $run.LogPath = $o.LogPath
        $run.Identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        Write-WlasTrace 'identity read'

        if ($mode -ne 'Tui') { Write-Info "WLAS v$($Script:Version)" }
        if ($run.WhatIf) { Write-Info 'Dry run: nothing will be changed.' }
        Publish-WlasOutput

        switch ($mode) {
            'CheckUpdate' { }
            'Tui' {
                Invoke-TUI -NoUpdateCheck ([bool]$o.NoUpdateCheck)
                return
            }
            'Info' {
                foreach ($t in @(Get-WlasTarget -Opt $o)) {
                    Show-WlasUserInfo -Target $t
                    Publish-WlasOutput
                }
            }
            'Actions' {
                $plan = Get-WlasPlan -Opt $o
                $targets = @(Get-WlasTarget -Opt $o)
                $changes = @($plan.TargetSteps).Count -gt 0 -or $o.Fix
                if ($changes -and -not $run.WhatIf) { $run.Lock = Enter-WlasLock }
                if (Test-WlasHasAction $o $Script:PasswordActions) {
                    $run.SuppliedPassword = Resolve-WlasPasswordSource -Opt $o
                }
                Invoke-WlasRun -Opt $o -Targets $targets -Plan $plan
                Write-WlasSummary
                $Script:WlasExitCode = Get-WlasRunExitCode
            }
        }
        if ($o.CheckUpdate) {
            # The account work is done, so another waiting run need not wait for GitHub.
            Exit-WlasLock -Mutex $run.Lock
            $run.Lock = $null
            Publish-WlasOutput
            Invoke-WlasCheckUpdate -Alone ($mode -eq 'CheckUpdate')
        }
    }
    catch {
        $code = Get-WlasErrorCode $_
        $Script:WlasExitCode = $code
        Write-Fail (Get-WlasErrorMessage $_)
        if ($code -eq $Script:ExitCodes.Usage) { Write-WlasLine -Level 'Info' -Text 'Run with -h for help.' }
    }
    finally {
        Exit-WlasLock -Mutex $Script:Run.Lock
        $Script:Run.Lock = $null
        if ($Script:Run.Mode -eq 'Json' -and -not $handOff) { Write-WlasJsonDocument }
        else { Publish-WlasOutput }
    }
}

#endregion

#region -- Interactive menu (TUI) ---------------------------------------------------

function Clear-WlasScreen {
    try { Clear-Host } catch { Write-Verbose 'This host cannot clear the screen.' }
}

function Test-WlasVirtualTerminal {
    try {
        if ([Console]::IsOutputRedirected) { return $false }
        return [bool]$Host.UI.SupportsVirtualTerminal
    }
    catch { return $false }
}

# OSC 8 makes a link clickable in Windows Terminal, VS Code and most SSH clients.
function Format-TuiLink {
    param ([string]$Url)
    if (-not (Test-WlasVirtualTerminal)) { return $Url }
    $esc = [char]27
    return "$esc]8;;$Url$esc\$Url$esc]8;;$esc\"
}

function Write-TuiBanner {
    Clear-WlasScreen
    $title = "   WLAS v$($Script:Version)   "
    $bar = '  +' + ('-' * $title.Length) + '+'
    Write-Host ''
    Write-Host $bar -ForegroundColor Cyan
    Write-Host "  |$title|" -ForegroundColor Cyan
    Write-Host $bar -ForegroundColor Cyan
    Write-Host "  $(Format-TuiLink $Script:RepoUrl)" -ForegroundColor DarkGray
    $update = Get-WlasBackgroundUpdate
    if ($update -and $update.available) {
        Write-Host "  Update available: v$($update.latest)" -ForegroundColor Yellow
        Write-Host "  $(Format-TuiLink $update.url)" -ForegroundColor Yellow
    }
}

function Write-TuiSection {
    param ([string]$Title)
    Write-Host ''
    Write-Host "  -- $Title --" -ForegroundColor DarkCyan
}

function Read-TuiLine {
    param ([string]$Prompt)
    if ($Prompt) { $value = Read-Host "  $Prompt" } else { $value = Read-Host }
    # Redirected input that runs out returns $null; stop rather than loop forever.
    if ($null -eq $value) { throw (Build-WlasError $Script:ExitCodes.Runtime 'Input ended.') }
    return $value.Trim()
}

function Read-TuiChoice {
    param ([string]$Prompt, [string[]]$Valid)
    while ($true) {
        $choice = Read-TuiLine $Prompt
        if ($Valid -contains $choice) { return $choice }
        Write-Host '  Invalid selection. Please try again.' -ForegroundColor Yellow
    }
}

function Read-TuiOptional {
    param ([string]$Prompt, [int]$MaxLength)
    while ($true) {
        $value = Read-TuiLine $Prompt
        if ($value.Length -le $MaxLength) { return $value }
        Write-Host "  That is $($value.Length) characters; the limit is $MaxLength." -ForegroundColor Yellow
    }
}

function Read-TuiNonEmpty {
    param ([string]$Prompt, [int]$MaxLength = 256)
    while ($true) {
        $value = Read-TuiOptional -Prompt $Prompt -MaxLength $MaxLength
        if ($value) { return $value }
        Write-Host '  Value cannot be empty.' -ForegroundColor Yellow
    }
}

function Read-TuiSecret {
    param ([string]$Prompt)
    $secure = Read-Host "  $Prompt" -AsSecureString
    if ($null -eq $secure) { throw (Build-WlasError $Script:ExitCodes.Runtime 'Input ended.') }
    return (ConvertFrom-WlasSecureString -Secure $secure)
}

# A name for a new account, checked the same way as on the command line (UX-4).
function Read-TuiNewUsername {
    param ([string]$Prompt = 'Username (Enter to cancel)')
    while ($true) {
        $name = Read-TuiLine $Prompt
        if (-not $name) { return $null }
        $check = Test-WlasUsername -Name $name
        if (-not $check.Valid) { Write-Host "  '$name' $($check.Reason)." -ForegroundColor Yellow; continue }
        if ($check.Warning) { Write-Host "  $($check.Warning)" -ForegroundColor Yellow }
        try { Assert-WlasNewUsername -Name $name }
        catch { Write-Host "  $(Get-WlasErrorMessage $_)" -ForegroundColor Yellow; continue }
        if (Get-WlasLocalUser -Name $name) { Write-Host "  User '$name' already exists." -ForegroundColor Yellow; continue }
        return $name
    }
}

function Read-TuiExistingUser {
    while ($true) {
        $name = Read-TuiLine 'Username (Enter to cancel)'
        if (-not $name) { return $null }
        $check = Test-WlasUsername -Name $name
        if (-not $check.Valid) { Write-Host "  '$name' $($check.Reason)." -ForegroundColor Yellow; continue }
        $user = Get-WlasLocalUser -Name $name
        if ($user) { return $user }
        Write-Host "  User '$name' not found. Try again." -ForegroundColor Yellow
    }
}

# Asks how to set a password. Typed passwords are hidden and asked twice (UX-1).
function Read-TuiPassword {
    param ([string]$Context = 'Password')
    Write-Host ''
    Write-Host "  ${Context}:  [1] Generate random   [2] Type one (hidden)   [3] No password"
    switch (Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2', '3')) {
        '1' {
            $length = $Script:Defaults.PasswordLength
            $text = Read-TuiLine "Length, 8 to 127 (Enter for $length)"
            if ($text) {
                $parsed = 0
                if ([int]::TryParse($text, [ref]$parsed) -and $parsed -ge 8 -and $parsed -le $Script:MaxPasswordLength) { $length = $parsed }
                else { Write-Host "  Not a length between 8 and $($Script:MaxPasswordLength). Using $length." -ForegroundColor Yellow }
            }
            Write-Host '  Characters:  [1] Letters, digits and symbols   [2] Shell-safe symbols only (_.@+)   [3] Letters and digits only'
            $charset = 'Full'
            switch (Read-TuiChoice -Prompt 'Choice (Enter for 1)' -Valid @('', '1', '2', '3')) {
                '2' { $charset = 'Safe' }
                '3' { $charset = 'Alnum' }
            }
            return [pscustomobject]@{ Kind = 'Generate'; Value = $null; From = 'generated'; Length = $length; Charset = $charset }
        }
        '2' {
            while ($true) {
                $first = Read-TuiSecret 'Password'
                if (-not $first) { Write-Host '  The password cannot be empty. Choose "No password" for none.' -ForegroundColor Yellow; continue }
                if ($first.Length -gt $Script:MaxPasswordLength) {
                    Write-Host "  That is $($first.Length) characters; Windows allows at most $($Script:MaxPasswordLength)." -ForegroundColor Yellow
                    continue
                }
                $second = Read-TuiSecret 'Type it again'
                if ($first -cne $second) { Write-Host '  The two did not match. Try again.' -ForegroundColor Yellow; continue }
                $Script:Run.Secrets.Add($first)
                return [pscustomobject]@{ Kind = 'Supplied'; Value = $first; From = 'the menu'; Length = 0; Charset = '' }
            }
        }
        '3' { return [pscustomobject]@{ Kind = 'Blank'; Value = ''; From = 'the menu'; Length = 0; Charset = '' } }
    }
}

function Use-TuiPasswordChoice {
    param ($Choice, [hashtable]$Settings)
    $Script:Run.SuppliedPassword = $Choice
    switch ($Choice.Kind) {
        'Generate' { $Settings.PasswordLength = $Choice.Length; $Settings.PasswordCharset = $Choice.Charset }
        'Blank'    { $Settings.NoPassword = $true }
    }
}

function Show-TuiUserTable {
    Write-TuiSection 'Local Users'
    $ctx = Get-WlasContext
    $rows = foreach ($u in $ctx.Users) {
        [pscustomobject]@{
            Name    = $u.Name
            Enabled = Format-WlasYesNo $u.Enabled
            Admin   = Format-WlasYesNo (Test-WlasIsAdmin -Ctx $ctx -User $u)
            Hidden  = Format-WlasYesNo (Test-WlasIsHidden -Ctx $ctx -User $u)
        }
    }
    Write-Host ($rows | Format-Table -AutoSize | Out-String -Width 4096).TrimEnd()
}

function Show-TuiPolicyHint {
    try {
        $computer = [ADSI]'WinNT://.'
        $minLength = $computer.psbase.InvokeGet('MinPasswordLength')
        $maxAge = [int64]$computer.psbase.InvokeGet('MaxPasswordAge')
        $lockout = $computer.psbase.InvokeGet('MaxBadPasswordsAllowed')
        $ageText = 'never'
        if ($maxAge -gt 0 -and $maxAge -lt [uint32]::MaxValue) { $ageText = "$([int]($maxAge / 86400)) days" }
        $lockText = 'off'
        if ([int]$lockout -gt 0) { $lockText = "after $lockout bad attempts" }
        Write-Host ''
        Write-Host "  Password policy: minimum length $minLength, maximum age $ageText, lockout $lockText." -ForegroundColor DarkGray
    }
    catch { Write-Verbose "Password policy hint unavailable: $(Get-WlasErrorMessage $_)" }
}

function Invoke-TuiPause {
    Write-Host ''
    Write-Host '  Press Enter to continue...' -ForegroundColor DarkGray
    [void](Read-TuiLine '')
}

# After a generated password: offer the clipboard, then clear the screen so the
# password does not sit in the scrollback (UX-2).
function Show-TuiPasswordReveal {
    $pw = $Script:Run.LastGeneratedPassword
    if (-not $pw) { return }
    $Script:Run.LastGeneratedPassword = $null
    Write-Host ''
    Write-Host "  Password: $pw" -ForegroundColor Green
    Write-Host '  Copy it to the clipboard?  [1] Yes   [2] No'
    if ((Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2')) -eq '1') {
        try { Set-Clipboard -Value $pw; Write-Host '  Copied. Paste it somewhere safe, then clear the clipboard.' -ForegroundColor Green }
        catch { Write-Host "  Could not copy it: $(Get-WlasErrorMessage $_)" -ForegroundColor Yellow }
    }
    Write-Host '  Press Enter to clear the screen, so the password does not stay in the scrollback.' -ForegroundColor DarkGray
    [void](Read-TuiLine '')
    Clear-WlasScreen
    if (Test-WlasVirtualTerminal) { Write-Host "$([char]27)[3J" -NoNewline }
}

# Runs one step through the same engine as the command line. A blocked step can be
# overridden by typing OVERRIDE, which is the menu's -Force and is logged.
function Invoke-TuiStep {
    param ($Step, $Target, [hashtable]$Settings = @{})
    $opt = ConvertTo-WlasOption -Bound $Settings
    $result = $null
    for ($pass = 0; $pass -lt 2; $pass++) {
        $lock = $null
        try {
            $lock = Enter-WlasLock -TimeoutSeconds 30
            $result = Invoke-WlasStep -Step $Step -Target $Target -Opt $opt
        }
        catch {
            $result = Build-WlasResult -Step $Step -Target $Target -Status 'Failed' -ExitClass (Get-WlasErrorCode $_) -Message (Get-WlasErrorMessage $_)
        }
        finally { Exit-WlasLock -Mutex $lock }
        Add-WlasResult $result
        Publish-WlasOutput
        if ($result.Status -ne 'Blocked' -or $opt.Force) { break }
        Write-Host '  Type OVERRIDE to do it anyway (this is logged), or press Enter to cancel.' -ForegroundColor Yellow
        if ((Read-TuiLine 'Override') -cne 'OVERRIDE') { Write-Host '  Cancelled.' -ForegroundColor Yellow; break }
        $opt.Force = $true
    }
    Show-TuiPasswordReveal
    return $result
}

function Invoke-TuiCreateUser {
    Write-TuiBanner
    Write-TuiSection 'Create New User'
    $name = Read-TuiNewUsername
    if (-not $name) { return }
    $settings = @{}
    $fullName = Read-TuiOptional -Prompt 'Full name (Enter to skip)' -MaxLength $Script:MaxFullNameLength
    if ($fullName) { $settings.FullName = $fullName }
    $desc = Read-TuiOptional -Prompt 'Description (Enter to skip)' -MaxLength $Script:MaxDescriptionLength
    if ($desc) { $settings.Description = $desc }
    Write-Host ''
    Write-Host '  Account type:  [1] Standard user   [2] Administrator'
    if ((Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2')) -eq '2') { $settings.Admin = $true }
    Use-TuiPasswordChoice -Choice (Read-TuiPassword -Context 'Password') -Settings $settings
    $target = [pscustomobject]@{ Label = $name; Name = $name; Sid = $null }
    Write-Host ''
    [void](Invoke-TuiStep -Step (Build-WlasStep 'Create') -Target $target -Settings $settings)
    Invoke-TuiPause
}

function Read-TuiGroup {
    $groups = @(Get-LocalGroup | Sort-Object Name)
    Write-Host ''
    for ($i = 0; $i -lt $groups.Count; $i++) { Write-Host ('    [{0}] {1}' -f ($i + 1), $groups[$i].Name) }
    $valid = @('') + @(1..$groups.Count | ForEach-Object { "$_" })
    $choice = Read-TuiChoice -Prompt 'Group number (Enter to cancel)' -Valid $valid
    if (-not $choice) { return $null }
    return $groups[[int]$choice - 1].SID.Value
}

function Read-TuiInfoChange {
    param ($User)
    $settings = @{}
    $none = '(none)'
    $current = $User.FullName
    if (-not $current) { $current = $none }
    Write-Host "  Current full name  : $current"
    Write-Host '    [1] Keep   [2] Set a new one   [3] Clear'
    switch (Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2', '3')) {
        '2' { $settings.FullName = Read-TuiNonEmpty -Prompt 'New full name' -MaxLength $Script:MaxFullNameLength }
        '3' { $settings.ClearFullName = $true }
    }
    $current = $User.Description
    if (-not $current) { $current = $none }
    Write-Host "  Current description: $current"
    Write-Host '    [1] Keep   [2] Set a new one   [3] Clear'
    switch (Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2', '3')) {
        '2' { $settings.Description = Read-TuiNonEmpty -Prompt 'New description' -MaxLength $Script:MaxDescriptionLength }
        '3' { $settings.ClearDescription = $true }
    }
    return $settings
}

# Delete from the menu: guards first, then a summary, then type the name (UX-3).
function Invoke-TuiDelete {
    param ($Target, $User)
    Write-Host '  Also delete the profile folder?  [1] Yes   [2] No'
    $settings = @{ DeleteProfile = ((Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2')) -eq '1') }
    $check = Get-WlasDeleteCheck -User $User -Ctx (Get-WlasContext) -Opt (ConvertTo-WlasOption -Bound $settings)
    foreach ($w in $check.Warnings) { Write-Host "  [WARN] $w" -ForegroundColor Yellow }
    if (@($check.Findings).Count -gt 0) {
        foreach ($f in $check.Findings) { Write-Host "  [BLOCKED] $f" -ForegroundColor Red }
        Write-Host '  Type OVERRIDE to continue anyway (this is logged), or press Enter to cancel.' -ForegroundColor Yellow
        if ((Read-TuiLine 'Override') -cne 'OVERRIDE') { Write-Host '  Cancelled.' -ForegroundColor Yellow; return $false }
        $settings.Force = $true
    }
    if (@($check.SessionIds).Count -gt 0) {
        Write-Host "  '$($User.Name)' is signed in.  [1] Sign them out first   [2] Delete without signing out"
        if ((Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2')) -eq '1') { $settings.LogOffUser = $true }
    }
    Write-Host ''
    Write-Host '  This will:' -ForegroundColor Yellow
    Write-Host "    - delete the account '$($User.Name)' ($($User.SID.Value))"
    Write-Host '    - remove its sign-in screen entry, if it has one'
    if ($settings.DeleteProfile) {
        Write-Host '    - delete its profile folder and everything in it. EFS-encrypted files and saved passwords cannot be recovered.'
    }
    else { Write-Host '    - leave its profile folder in place' }
    $typed = Read-TuiLine "Type the username ($($User.Name)) to confirm, or press Enter to cancel"
    if ($typed -ine $User.Name) { Write-Host '  Cancelled.' -ForegroundColor Yellow; return $false }
    $result = Invoke-TuiStep -Step (Build-WlasStep 'Delete') -Target $Target -Settings $settings
    return ($result.Status -in @('Changed', 'Warning'))
}

function Invoke-TuiManageUser {
    Write-TuiBanner
    Show-TuiUserTable
    Write-Host ''
    $user = Read-TuiExistingUser
    if (-not $user) { return }
    $target = [pscustomobject]@{ Label = $user.Name; Name = $user.Name; Sid = $user.SID.Value }

    while ($true) {
        Write-TuiBanner
        $user = Find-WlasTargetUser -Target $target
        if (-not $user) {
            Write-Host "  User '$($target.Label)' no longer exists." -ForegroundColor Red
            Invoke-TuiPause
            return
        }
        Write-TuiSection "Managing: $($user.Name)"
        foreach ($line in (Format-WlasAccountDetail -Detail (Get-WlasAccountDetail -User $user -Ctx (Get-WlasContext)))) {
            Write-Host $line
        }
        Write-Host ''
        Write-Host '    [1] Reset password          [8]  Show on sign-in screen'
        Write-Host '    [2] Enable account          [9]  Update full name / description'
        Write-Host '    [3] Disable account         [10] Rename'
        Write-Host '    [4] Unlock account          [11] Add to a group'
        Write-Host '    [5] Promote to Administrator [12] Remove from a group'
        Write-Host '    [6] Demote from Administrator [13] Delete account'
        Write-Host '    [7] Hide from sign-in screen [0]  Back to main menu'
        Write-Host ''
        $choice = Read-TuiChoice -Prompt 'Action' -Valid @('0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13')
        if ($choice -eq '0') { return }
        $simple = @{ '2' = 'Enable'; '3' = 'Disable'; '4' = 'Unlock'; '5' = 'Promote'; '6' = 'Demote'; '7' = 'Hide'; '8' = 'Show' }
        if ($simple.ContainsKey($choice)) {
            [void](Invoke-TuiStep -Step (Build-WlasStep $simple[$choice]) -Target $target)
        }
        else {
            switch ($choice) {
                '1' {
                    $settings = @{}
                    Use-TuiPasswordChoice -Choice (Read-TuiPassword -Context 'New password') -Settings $settings
                    [void](Invoke-TuiStep -Step (Build-WlasStep 'ResetPassword') -Target $target -Settings $settings)
                }
                '9' {
                    $settings = Read-TuiInfoChange -User $user
                    if ($settings.Count -eq 0) { Write-Host '  Nothing to change.' -ForegroundColor DarkGray }
                    else { [void](Invoke-TuiStep -Step (Build-WlasStep 'SetInfo') -Target $target -Settings $settings) }
                }
                '10' {
                    $newName = Read-TuiNewUsername -Prompt 'New name (Enter to cancel)'
                    if ($newName) { [void](Invoke-TuiStep -Step (Build-WlasStep 'Rename') -Target $target -Settings @{ NewName = $newName }) }
                }
                { $_ -in @('11', '12') } {
                    $groupSid = Read-TuiGroup
                    if ($groupSid) {
                        $actionName = 'AddToGroup'
                        if ($choice -eq '12') { $actionName = 'RemoveFromGroup' }
                        [void](Invoke-TuiStep -Step (Build-WlasStep $actionName "$actionName ($groupSid)" $groupSid) -Target $target)
                    }
                }
                '13' {
                    if (Invoke-TuiDelete -Target $target -User $user) { Invoke-TuiPause; return }
                }
            }
        }
        Invoke-TuiPause
    }
}

function Invoke-TuiAudit {
    Write-TuiBanner
    Write-TuiSection 'Audit'
    [void](Invoke-TuiStep -Step (Build-WlasStep 'Audit') -Target $null)
    $fixable = @()
    if ($Script:Run.Audit) { $fixable = @($Script:Run.Audit.findings | Where-Object { $_.fixable }) }
    if ($fixable.Count -gt 0) {
        Write-Host ''
        Write-Host "  Remove the $($fixable.Count) orphaned sign-in screen entr$(if ($fixable.Count -eq 1) { 'y' } else { 'ies' })?  [1] Yes   [2] No"
        if ((Read-TuiChoice -Prompt 'Choice' -Valid @('1', '2')) -eq '1') {
            [void](Invoke-TuiStep -Step (Build-WlasStep 'Audit') -Target $null -Settings @{ Fix = $true })
        }
    }
    Invoke-TuiPause
}

function Invoke-TUI {
    param ([bool]$NoUpdateCheck)
    if (-not $NoUpdateCheck) { Invoke-WlasBackgroundUpdateCheck }
    $run = $Script:Run
    $run.Mode = 'Tui'
    $run.NoConfirm = $true
    $run.Interactive = $true
    while ($true) {
        Write-TuiBanner
        try {
            Show-TuiUserTable
            Show-TuiPolicyHint
        }
        catch { Write-Host "  Could not read the local accounts: $(Get-WlasErrorMessage $_)" -ForegroundColor Red }
        Write-Host ''
        Write-Host '  Main Menu'
        Write-Host '  ---------'
        Write-Host '    [1] Refresh user list'
        Write-Host '    [2] Create new user'
        Write-Host '    [3] Manage existing user'
        Write-Host '    [4] Audit this machine'
        Write-Host '    [5] Exit'
        Write-Host ''
        switch (Read-TuiChoice -Prompt 'Selection' -Valid @('1', '2', '3', '4', '5')) {
            '2' { Invoke-TuiCreateUser }
            '3' { Invoke-TuiManageUser }
            '4' { Invoke-TuiAudit }
            '5' {
                Write-Host ''
                Write-Host '  Goodbye.' -ForegroundColor DarkGray
                Write-Host ''
                return
            }
        }
    }
}

#endregion

#region -- Entry point ----------------------------------------------------------------

# Dot-sourcing (". .\WLAS.ps1", as the tests do) only loads the functions.
if ($MyInvocation.InvocationName -ne '.') {
    $Script:WlasCmdlet = $PSCmdlet
    $Script:WlasScriptPath = $PSCommandPath
    $bound = @{}
    foreach ($key in $PSBoundParameters.Keys) { $bound[$key] = $PSBoundParameters[$key] }
    Invoke-WLAS -Bound $bound
    exit $Script:WlasExitCode
}

#endregion
