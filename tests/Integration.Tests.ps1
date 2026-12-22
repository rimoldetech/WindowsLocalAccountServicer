# Integration tests: run WLAS for real against local accounts on a disposable
# Windows machine (the GitHub Actions Windows runners). Needs Windows PowerShell
# 5.1, elevation, and a machine you do not mind creating and deleting accounts on.
# Every account it makes starts with "wlt" and is removed afterwards.

BeforeDiscovery {
    $Script:OnWindows = $env:OS -eq 'Windows_NT'
}

BeforeAll {
    $Script:WlasPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'WLAS.ps1'
    $Script:PowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $Script:TestUserListKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'
    $Script:Made = New-Object System.Collections.Generic.List[string]
    Add-Type -AssemblyName System.DirectoryServices.AccountManagement

    function New-TestName {
        $name = 'wlt' + (-join ((48..57) + (97..122) | Get-Random -Count 6 | ForEach-Object { [char]$_ }))
        $Script:Made.Add($name)
        return $name
    }

    # Runs WLAS the way an RMM agent does: a separate powershell.exe -File.
    function Invoke-Wlas {
        param ([string[]]$Arguments, [string]$Exe = $Script:PowerShell)
        $ErrorActionPreference = 'Continue'
        $output = & $Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Script:WlasPath @Arguments 2>&1
        $text = (@($output) | ForEach-Object { "$_" }) -join "`n"
        Write-Host "---- WLAS $($Arguments -join ' ') => exit $LASTEXITCODE`n$text"
        return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $text; Lines = @($output | ForEach-Object { "$_" }) }
    }

    function Test-LocalCredential {
        param ([string]$Name, [string]$Password)
        $ctx = New-Object System.DirectoryServices.AccountManagement.PrincipalContext -ArgumentList ([System.DirectoryServices.AccountManagement.ContextType]::Machine)
        try { return $ctx.ValidateCredentials($Name, $Password) } finally { $ctx.Dispose() }
    }

    function Get-PrintedPassword {
        param ($Result)
        $m = [regex]::Match($Result.Output, '(?im)password:\s(.+)$')
        if (-not $m.Success) { return $null }
        return $m.Groups[1].Value.TrimEnd()
    }

    function Test-InGroup {
        param ([string]$Name, [string]$GroupSid)
        $user = Get-LocalUser -Name $Name
        $group = Get-LocalGroup -SID $GroupSid
        $adsi = [ADSI]("WinNT://./$($group.Name),group")
        foreach ($m in @($adsi.psbase.Invoke('Members'))) {
            $bytes = $m.GetType().InvokeMember('objectSid', 'GetProperty', $null, $m, $null)
            if ((New-Object System.Security.Principal.SecurityIdentifier -ArgumentList ([byte[]]$bytes), 0).Value -eq $user.SID.Value) { return $true }
        }
        return $false
    }

    function Get-UserListValue {
        param ([string]$Name)
        $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry64')
        try {
            $key = $base.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList')
            if (-not $key) { return $null }
            try { return $key.GetValue($Name, $null) } finally { $key.Dispose() }
        }
        finally { $base.Dispose() }
    }

    function New-PlainUser {
        param ([string]$Name, [switch]$Admin)
        $pw = 'Aa1!' + [guid]::NewGuid().ToString('N').Substring(0, 16)
        $args2 = @('-Username', $Name, '-Action', 'Create', '-Password', $pw, '-NoEventLog')
        if ($Admin) { $args2 += '-Admin' }
        $r = Invoke-Wlas $args2
        $r.Code | Should -Be 0
        return $pw
    }
}

AfterAll {
    foreach ($name in $Script:Made) {
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Remove-LocalUser -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $Script:TestUserListKey -Name $name -ErrorAction SilentlyContinue
    }
}

Describe 'Create and passwords' -Skip:(-not $Script:OnWindows) {
    It 'creates a user with a generated password that works, and prints it' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-FullName', 'Test User')
        $r.Code | Should -Be 0
        $pw = Get-PrintedPassword $r
        $pw | Should -Not -BeNullOrEmpty
        $pw.Length | Should -Be 20
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-545' | Should -BeTrue
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeFalse
        (Get-LocalUser -Name $name).PasswordExpires | Should -BeNullOrEmpty
        # New-LocalUser leaves "password not required" set; WLAS clears it.
        (Get-LocalUser -Name $name).PasswordRequired | Should -BeTrue
        $r.Output | Should -Match '\[SUMMARY\]\s+1 ok, 0 failed'
    }

    It 'does not echo a supplied password, unless -EchoPassword' {
        $name = New-TestName
        $pw = 'Xy7!' + [guid]::NewGuid().ToString('N').Substring(0, 12)
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Password', $pw)
        $r.Code | Should -Be 0
        $r.Output | Should -Not -Match ([regex]::Escape($pw))
        $r.Output | Should -Match 'as supplied'
        $pw2 = 'Zq8!' + [guid]::NewGuid().ToString('N').Substring(0, 12)
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'ResetPassword', '-Password', $pw2, '-EchoPassword')
        $r.Code | Should -Be 0
        $r.Output | Should -Match ([regex]::Escape($pw2))
        Test-LocalCredential -Name $name -Password $pw2 | Should -BeTrue
    }

    It 'prints only the password with -Raw' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Raw', '-PasswordCharset', 'Safe', '-PasswordLength', '24')
        $r.Code | Should -Be 0
        $r.Lines.Count | Should -Be 1
        $r.Lines[0].Length | Should -Be 24
        $r.Lines[0] | Should -MatchExactly '^[a-zA-Z0-9][a-zA-Z0-9_.@+]+$'
        Test-LocalCredential -Name $name -Password $r.Lines[0] | Should -BeTrue
    }

    It 'reads -PasswordFile and deletes it with -DeletePasswordFile' {
        $name = New-TestName
        $file = Join-Path $TestDrive 'pw.txt'
        $pw = 'Fi1e!' + [guid]::NewGuid().ToString('N').Substring(0, 12)
        Set-Content -LiteralPath $file -Value $pw -Encoding UTF8
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-PasswordFile', $file, '-DeletePasswordFile')
        $r.Code | Should -Be 0
        Test-Path -LiteralPath $file | Should -BeFalse
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
    }

    It 'reads -PasswordEnvVar' {
        $name = New-TestName
        $pw = 'Env1!' + [guid]::NewGuid().ToString('N').Substring(0, 12)
        $env:WLT_PW = $pw
        try { $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-PasswordEnvVar', 'WLT_PW') }
        finally { Remove-Item Env:\WLT_PW }
        $r.Code | Should -Be 0
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
    }

    It 'decodes -PasswordBase64 with shell-hostile characters' {
        $name = New-TestName
        $pw = 'P&%^a=s(s)1!' + [guid]::NewGuid().ToString('N').Substring(0, 6)
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($pw))
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-PasswordBase64', $b64)
        $r.Code | Should -Be 0
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
    }

    It 'writes -PasswordOutput File readable only by SYSTEM and Administrators' {
        $name = New-TestName
        $dir = Join-Path $TestDrive 'out'
        New-Item -ItemType Directory -Path $dir | Out-Null
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-PasswordOutput', 'File', '-PasswordOutputPath', $dir)
        $r.Code | Should -Be 0
        $file = @(Get-ChildItem -LiteralPath $dir)[0]
        $pw = (Get-Content -LiteralPath $file.FullName -TotalCount 1)
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
        $r.Output | Should -Not -Match ([regex]::Escape($pw))
        $acl = Get-Acl -LiteralPath $file.FullName
        $acl.AreAccessRulesProtected | Should -BeTrue
        $sids = @($acl.Access | ForEach-Object { $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value } | Sort-Object -Unique)
        $sids | Should -Be @('S-1-5-18', 'S-1-5-32-544')
    }

    It 'fails without -IfNotExists and reports no change with it' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Create')).Code | Should -Be 1
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-IfNotExists')
        $r.Code | Should -Be 0
        $r.Output | Should -Match '\[NOCHANGE\]'
    }

    It 'blocks -Admin -NoPassword without -Force (exit 4) and allows it with -Force' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Admin', '-NoPassword')
        $r.Code | Should -Be 4
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Admin', '-NoPassword', '-Force')
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'LimitBlankPasswordUse|no password'
        (Get-LocalUser -Name $name).PasswordRequired | Should -BeFalse
    }

    It 'warns on Promote of an existing passwordless account, but blocks it when the same run removed the password' {
        $name = New-TestName
        (Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-NoPassword')).Code | Should -Be 0
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Promote')
        $r.Code | Should -Be 0
        $r.Output | Should -Match '\[WARN\].*does not require a password'
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeTrue

        $name2 = New-TestName
        $r = Invoke-Wlas @('-Username', $name2, '-Action', 'Create,Promote', '-NoPassword')
        $r.Code | Should -Be 5
        $r.Output | Should -Match 'Blocked: .*has no password'
        Test-InGroup -Name $name2 -GroupSid 'S-1-5-32-544' | Should -BeFalse
        (Invoke-Wlas @('-Username', $name2, '-Action', 'Promote')).Code | Should -Be 0
    }

    It 'fails cleanly on an unknown -Group before creating anything' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Group', 'No Such Group Here')
        $r.Code | Should -Be 2
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'creates into extra groups' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-Group', 'S-1-5-32-555')
        $r.Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-555' | Should -BeTrue
        $rdu = [regex]::Escape((Get-LocalGroup -SID 'S-1-5-32-555').Name)
        (Invoke-Wlas @('-Username', $name)).Output | Should -Match "Groups\s+: .*$rdu"
    }

    It 'refuses a name that clashes with a local group (exit 2)' {
        $r = Invoke-Wlas @('-Username', 'Guests', '-Action', 'Create')
        $r.Code | Should -Be 2
    }
}

Describe 'Account changes' -Skip:(-not $Script:OnWindows) {
    It 'enables and disables, reporting no change when already there' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Enable')).Output | Should -Match '\[NOCHANGE\]'
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Disable')
        $r.Code | Should -Be 0
        (Get-LocalUser -Name $name).Enabled | Should -BeFalse
        (Invoke-Wlas @('-Username', $name, '-Action', 'Disable')).Output | Should -Match '\[NOCHANGE\]'
        (Invoke-Wlas @('-Username', $name, '-Action', 'Enable')).Code | Should -Be 0
        (Get-LocalUser -Name $name).Enabled | Should -BeTrue
    }

    It 'promotes and demotes, keeping Users membership' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Promote')).Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeTrue
        (Invoke-Wlas @('-Username', $name, '-Action', 'Promote')).Output | Should -Match '\[NOCHANGE\]'
        Remove-LocalGroupMember -SID 'S-1-5-32-545' -Member $name
        (Invoke-Wlas @('-Username', $name, '-Action', 'Demote')).Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeFalse
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-545' | Should -BeTrue
        (Invoke-Wlas @('-Username', $name, '-Action', 'Demote')).Output | Should -Match '\[NOCHANGE\]'
    }

    It 'hides and shows through the 64-bit registry view, deleting the value on Show' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide')).Code | Should -Be 0
        Get-UserListValue $name | Should -Be 0
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide')).Output | Should -Match '\[NOCHANGE\]'
        (Invoke-Wlas @('-Username', $name, '-Action', 'Show')).Code | Should -Be 0
        Get-UserListValue $name | Should -BeNullOrEmpty
        (Invoke-Wlas @('-Username', $name, '-Action', 'Show')).Output | Should -Match '\[NOCHANGE\]'
    }

    It 'blocks hiding an administrator when nothing would log it, and allows it with -LogPath' {
        $name = New-TestName
        [void](New-PlainUser -Name $name -Admin)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide', '-NoEventLog')).Code | Should -Be 4
        $log = Join-Path $TestDrive 'wlas.log'
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide', '-NoEventLog', '-LogPath', $log)).Code | Should -Be 0
        Get-Content -LiteralPath $log -Raw | Should -Match "Hide`t$name"
    }

    It 'resets a password, and removes it with -NoPassword' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'ResetPassword')
        $r.Code | Should -Be 0
        $pw = Get-PrintedPassword $r
        Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'ResetPassword', '-NoPassword')
        @(0, 1) | Should -Contain $r.Code
        if ($r.Code -eq 1) { $r.Output | Should -Match 'minimum length' }
    }

    It 'sets must-change-password and other SetInfo fields, and reports no change on a repeat' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'SetInfo', '-FullName', 'Full Name', '-Description', 'Desc', '-AccountExpires', '2030-01-31', '-CannotChangePassword')
        $r.Code | Should -Be 0
        $u = Get-LocalUser -Name $name
        $u.FullName | Should -Be 'Full Name'
        $u.Description | Should -Be 'Desc'
        $u.AccountExpires.Year | Should -Be 2030
        $u.UserMayChangePassword | Should -BeFalse
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'SetInfo', '-FullName', 'Full Name', '-Description', 'Desc')
        $r.Output | Should -Match '\[NOCHANGE\]'
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'SetInfo', '-MustChangePassword')
        $r.Code | Should -Be 0
        $adsi = [ADSI]"WinNT://./$name,user"
        [int]$adsi.psbase.InvokeGet('PasswordExpired') | Should -Be 1
    }

    It 'renames an account and moves its sign-in screen setting' {
        $name = New-TestName
        $new = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide')).Code | Should -Be 0
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Rename', '-NewName', $new)
        $r.Code | Should -Be 0
        Get-LocalUser -Name $new | Should -Not -BeNullOrEmpty
        Get-UserListValue $name | Should -BeNullOrEmpty
        Get-UserListValue $new | Should -Be 0
    }

    It 'adds to and removes from a group by name, and guards Users' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $rdu = (Get-LocalGroup -SID 'S-1-5-32-555').Name
        (Invoke-Wlas @('-Username', $name, '-Action', 'AddToGroup', '-Group', $rdu)).Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-555' | Should -BeTrue
        (Invoke-Wlas @('-Username', $name, '-Action', 'RemoveFromGroup', '-Group', 'S-1-5-32-555')).Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-555' | Should -BeFalse
        (Invoke-Wlas @('-Username', $name, '-Action', 'RemoveFromGroup', '-Group', 'S-1-5-32-545')).Code | Should -Be 4
    }

    It 'converges with Ensure, then reports no change on the second run' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Ensure', '-State', 'Enabled,Admin,Hidden', '-Description', 'ensured')
        $r.Code | Should -Be 0
        Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeTrue
        Get-UserListValue $name | Should -Be 0
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Ensure', '-State', 'Enabled,Admin,Hidden', '-Description', 'ensured')
        $r.Code | Should -Be 0
        $r.Output | Should -Not -Match '\[OK\]'
        $r.Output | Should -Not -Match 'Password:'
    }

    It 'unlocks a locked-out account' {
        $name = New-TestName
        $pw = New-PlainUser -Name $name
        $before = (net accounts) -join "`n"
        & net accounts /lockoutthreshold:3 | Out-Null
        try {
            if (-not ('WltLogon' -as [type])) {
                Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WltLogon {
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool LogonUser(string user, string domain, string password, int type, int provider, out IntPtr token);
}
'@
            }
            for ($i = 0; $i -lt 5; $i++) {
                $token = [IntPtr]::Zero
                [void][WltLogon]::LogonUser($name, '.', 'wrong-password', 3, 0, [ref]$token)
            }
            $adsi = [ADSI]"WinNT://./$name,user"
            if (-not $adsi.psbase.InvokeGet('IsAccountLocked')) { Set-ItResult -Skipped -Because 'the account did not lock on this runner' ; return }
            (Invoke-Wlas @('-Username', $name, '-Action', 'Unlock')).Code | Should -Be 0
            $adsi = [ADSI]"WinNT://./$name,user"
            $adsi.psbase.InvokeGet('IsAccountLocked') | Should -BeFalse
            Test-LocalCredential -Name $name -Password $pw | Should -BeTrue
        }
        finally { & net accounts /lockoutthreshold:0 | Out-Null; Write-Host $before }
    }

    It 'targets the built-in Administrator by RID and blocks Demote without -Force' {
        $r = Invoke-Wlas @('-Rid', '500', '-Action', 'Demote')
        $r.Code | Should -Be 4
        $r.Output | Should -Match 'built-in Administrator'
        (Invoke-Wlas @('-Rid', '500')).Code | Should -Be 0
    }

    It 'exits 3 for a missing account and 5 for a partial multi-account run' {
        (Invoke-Wlas @('-Username', 'wltnosuch1', '-Action', 'Enable')).Code | Should -Be 3
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $r = Invoke-Wlas @('-Username', "$name,wltnosuch2", '-Action', 'Enable')
        $r.Code | Should -Be 5
        $r.Output | Should -Match '\[SUMMARY\]\s+1 ok, 1 failed'
    }

    It 'stops at the first failure for an account unless -ContinueOnError' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'AddToGroup,Hide', '-Group', 'S-1-5-32-545,S-1-5-32-999')
        $r.Output | Should -Match '\[SKIP\]'
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'AddToGroup,Hide', '-Group', 'S-1-5-32-999', '-ContinueOnError')
        $r.Code | Should -Be 5
        Get-UserListValue $name | Should -Be 0
    }
}

Describe 'Membership with an orphaned SID in Administrators (COR-1)' -Skip:(-not $Script:OnWindows) {
    It 'still reads and changes Administrators correctly' {
        $orphan = 'S-1-5-21-1111111111-2222222222-3333333333-1234'
        $group = [ADSI]('WinNT://./' + (Get-LocalGroup -SID 'S-1-5-32-544').Name + ',group')
        try { $group.psbase.Invoke('Add', "WinNT://$orphan") }
        catch { Set-ItResult -Skipped -Because "an unresolvable SID could not be added on this runner: $($_.Exception.Message)"; return }
        try {
            $broken = $false
            try { [void](Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop) } catch { $broken = $true }
            Write-Host "Get-LocalGroupMember fails with the orphan present: $broken"
            $name = New-TestName
            [void](New-PlainUser -Name $name -Admin)
            $r = Invoke-Wlas @('-Action', 'List')
            $r.Code | Should -Be 0
            $r.Output | Should -Match "(?m)^$name\s+Yes\s+Yes"
            (Invoke-Wlas @('-Username', $name, '-Action', 'Demote')).Code | Should -Be 0
            Test-InGroup -Name $name -GroupSid 'S-1-5-32-544' | Should -BeFalse
            (Invoke-Wlas @('-Action', 'Audit')).Output | Should -Match 'Domain or unknown'
        }
        finally { try { $group.psbase.Invoke('Remove', "WinNT://$orphan") } catch { Write-Host "cleanup: $_" } }
    }
}

Describe 'Delete' -Skip:(-not $Script:OnWindows) {
    It 'deletes an account and its sign-in screen entry' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide')).Code | Should -Be 0
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Delete')
        $r.Code | Should -Be 0
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Get-UserListValue $name | Should -BeNullOrEmpty
    }

    It 'deletes the profile with -DeleteProfile, account first' {
        $name = New-TestName
        $pw = New-PlainUser -Name $name
        $cred = New-Object System.Management.Automation.PSCredential -ArgumentList $name, (ConvertTo-SecureString $pw -AsPlainText -Force)
        try {
            Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c', 'exit' -Credential $cred -LoadUserProfile -WorkingDirectory $env:SystemRoot -Wait -WindowStyle Hidden
        }
        catch { Set-ItResult -Skipped -Because "could not sign in as the test user to make a profile: $($_.Exception.Message)"; return }
        $sid = (Get-LocalUser -Name $name).SID.Value
        $profile1 = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'"
        if (-not $profile1) { Set-ItResult -Skipped -Because 'no profile was created'; return }
        $path = $profile1.LocalPath
        Start-Sleep -Seconds 3
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Delete', '-DeleteProfile')
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'EFS'
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" | Should -BeNullOrEmpty
        Test-Path -LiteralPath $path | Should -BeFalse
    }

    It 'archives the profile with -ArchiveProfileTo' {
        $name = New-TestName
        $pw = New-PlainUser -Name $name
        $cred = New-Object System.Management.Automation.PSCredential -ArgumentList $name, (ConvertTo-SecureString $pw -AsPlainText -Force)
        try { Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList '/c', 'exit' -Credential $cred -LoadUserProfile -WorkingDirectory $env:SystemRoot -Wait -WindowStyle Hidden }
        catch { Set-ItResult -Skipped -Because "could not make a profile: $($_.Exception.Message)"; return }
        $sid = (Get-LocalUser -Name $name).SID.Value
        if (-not (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'")) { Set-ItResult -Skipped -Because 'no profile was created'; return }
        Start-Sleep -Seconds 3
        $archive = Join-Path $env:TEMP "wlt-archive-$name"
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Delete', '-ArchiveProfileTo', $archive)
        $r.Code | Should -Be 0
        @(Get-ChildItem -LiteralPath $archive).Count | Should -Be 1
        Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" | Should -BeNullOrEmpty
        Remove-Item -LiteralPath $archive -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'blocks Delete while the user is signed in, unless -Force' {
        $name = New-TestName
        $pw = New-PlainUser -Name $name
        $cred = New-Object System.Management.Automation.PSCredential -ArgumentList $name, (ConvertTo-SecureString $pw -AsPlainText -Force)
        $proc = $null
        try { $proc = Start-Process -FilePath "$env:SystemRoot\System32\ping.exe" -ArgumentList '-n', '60', '127.0.0.1' -Credential $cred -WorkingDirectory $env:SystemRoot -PassThru -WindowStyle Hidden }
        catch { Set-ItResult -Skipped -Because "could not start a process as the test user: $($_.Exception.Message)"; return }
        try {
            Start-Sleep -Seconds 2
            $own = Get-Process -Id $proc.Id -IncludeUserName -ErrorAction SilentlyContinue
            if (-not $own -or $own.SessionId -eq 0) { Set-ItResult -Skipped -Because 'the runner session is session 0, so no sign-in session can be simulated'; return }
            $r = Invoke-Wlas @('-Username', $name, '-Action', 'Delete')
            $r.Code | Should -Be 4
            $r.Output | Should -Match 'signed in'
            Get-LocalUser -Name $name | Should -Not -BeNullOrEmpty
        }
        finally { if ($proc -and -not $proc.HasExited) { $proc.Kill() } }
    }
}

Describe 'Dry run, JSON and logging' -Skip:(-not $Script:OnWindows) {
    It 'changes nothing with -DryRun, and -WhatIf prints the same thing' {
        $name = New-TestName
        $a = Invoke-Wlas @('-Username', $name, '-Action', 'Create,Hide', '-DryRun')
        $b = Invoke-Wlas @('-Username', $name, '-Action', 'Create,Hide', '-WhatIf')
        $a.Code | Should -Be 0
        $b.Code | Should -Be 0
        $a.Output | Should -Match '\[DRYRUN\]'
        $a.Output | Should -Be $b.Output
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
    }

    It 'writes one parseable JSON document' {
        $r = Invoke-Wlas @('-Action', 'List', '-OutputFormat', 'Json')
        $r.Code | Should -Be 0
        $doc = $r.Output | ConvertFrom-Json
        $doc.schemaVersion | Should -Be 1
        @($doc.accounts).Count | Should -BeGreaterThan 0
        @($doc.accounts | Where-Object { $_.name -eq $env:USERNAME }).Count | Should -Be 1
    }

    It 'puts generated passwords in JSON only through the passwords list' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create', '-OutputFormat', 'Json')
        $doc = $r.Output | ConvertFrom-Json
        $doc.exitCode | Should -Be 0
        $doc.results[0].status | Should -Be 'Changed'
        Test-LocalCredential -Name $name -Password $doc.passwords[0].password | Should -BeTrue
    }

    It 'writes an Event Log entry without the password, and none with -NoEventLog' {
        $name = New-TestName
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create')
        $r.Code | Should -Be 0
        $pw = Get-PrintedPassword $r
        $events = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'WLAS' } -MaxEvents 20 | Where-Object { $_.Message -match [regex]::Escape($name) })
        $events.Count | Should -BeGreaterThan 0
        $events[0].Id | Should -Be 1000
        $events[0].Message | Should -Match 'Run by:'
        $events[0].Message | Should -Not -Match ([regex]::Escape($pw))
        $name2 = New-TestName
        (Invoke-Wlas @('-Username', $name2, '-Action', 'Create', '-NoEventLog')).Code | Should -Be 0
        @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'WLAS' } -MaxEvents 50 | Where-Object { $_.Message -match [regex]::Escape($name2) }).Count | Should -Be 0
    }

    It 'never writes the password to -LogPath' {
        $name = New-TestName
        $log = Join-Path $TestDrive 'pw.log'
        $r = Invoke-Wlas @('-Username', $name, '-Action', 'Create,ResetPassword', '-LogPath', $log, '-NoEventLog')
        $text = Get-Content -LiteralPath $log -Raw
        $text | Should -Match $name
        foreach ($m in [regex]::Matches($r.Output, '(?im)password:\s(.+)$')) { $text | Should -Not -Match ([regex]::Escape($m.Groups[1].Value.Trim())) }
    }

    It 'applies a JSON parameter payload, with command-line values winning' {
        $name = New-TestName
        # Base64, since Windows PowerShell 5.1 strips the quotes out of JSON passed to a child process.
        $toB64 = { param ($text) [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($text)) }
        $json = '{"Username":"' + $name + '","Action":["Create"],"Description":"from json"}'
        $r = Invoke-Wlas @('-ParametersBase64', (& $toB64 $json), '-Description', 'from cli')
        $r.Code | Should -Be 0
        (Get-LocalUser -Name $name).Description | Should -Be 'from cli'
        (Invoke-Wlas @('-ParametersBase64', (& $toB64 '{"Username":"x","Bogus":1}'))).Code | Should -Be 2
    }
}

Describe 'Hosts' -Skip:(-not $Script:OnWindows) {
    It 'works from 32-bit Windows PowerShell and writes the 64-bit registry view' {
        $wow = Join-Path $env:SystemRoot 'SysWOW64\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $wow)) { Set-ItResult -Skipped -Because 'no 32-bit PowerShell'; return }
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $r = Invoke-Wlas -Arguments @('-Username', $name, '-Action', 'Hide') -Exe $wow
        $r.Code | Should -Be 0
        Get-UserListValue $name | Should -Be 0
        $base32 = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', 'Registry32')
        try {
            $k = $base32.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList')
            if ($k) { try { $k.GetValue($name, $null) | Should -BeNullOrEmpty } finally { $k.Dispose() } }
        }
        finally { $base32.Dispose() }
    }

    It 'relaunches from PowerShell 7 and passes the exit code back' {
        $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
        if (-not $pwsh) { Set-ItResult -Skipped -Because 'pwsh is not installed'; return }
        $r = Invoke-Wlas -Arguments @('-Action', 'List') -Exe $pwsh.Source
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'Local user accounts'
        (Invoke-Wlas -Arguments @('-Username', 'wltnosuch3', '-Action', 'Enable') -Exe $pwsh.Source).Code | Should -Be 3
        $name = New-TestName
        $r = Invoke-Wlas -Arguments @('-Username', $name, '-Action', 'Create', '-Raw') -Exe $pwsh.Source
        $r.Code | Should -Be 0
        Test-LocalCredential -Name $name -Password $r.Lines[-1] | Should -BeTrue
    }

    It 'exits 2 quickly with no arguments and redirected input' {
        $in = Join-Path $TestDrive 'empty.txt'
        Set-Content -LiteralPath $in -Value '' -Encoding ASCII
        $p = Start-Process -FilePath $Script:PowerShell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script:WlasPath`"" `
            -RedirectStandardInput $in -RedirectStandardOutput (Join-Path $TestDrive 'o.txt') -PassThru -WindowStyle Hidden
        $null = $p.Handle   # without this, ExitCode stays empty after the process ends
        $done = $p.WaitForExit(60000)
        if (-not $done) { $p.Kill() }
        $done | Should -BeTrue
        $p.ExitCode | Should -Be 2
    }

    It 'lets two runs at once take turns' {
        $a = New-TestName
        $b = New-TestName
        $jobs = foreach ($n in @($a, $b)) {
            Start-Process -FilePath $Script:PowerShell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script:WlasPath`"", '-Username', $n, '-Action', 'Create', '-NoEventLog' -PassThru -WindowStyle Hidden
        }
        foreach ($j in $jobs) { $null = $j.Handle }
        foreach ($j in $jobs) { $j.WaitForExit(120000) | Should -BeTrue; $j.ExitCode | Should -Be 0 }
        Get-LocalUser -Name $a | Should -Not -BeNullOrEmpty
        Get-LocalUser -Name $b | Should -Not -BeNullOrEmpty
    }
}

Describe 'Audit' -Skip:(-not $Script:OnWindows) {
    It 'flags a hidden administrator and an orphaned UserList entry, and -Fix removes the orphan' {
        $name = New-TestName
        [void](New-PlainUser -Name $name -Admin)
        (Invoke-Wlas @('-Username', $name, '-Action', 'Hide')).Code | Should -Be 0
        $orphan = New-TestName
        New-ItemProperty -Path $Script:TestUserListKey -Name $orphan -Value 0 -PropertyType DWord -Force | Out-Null
        $r = Invoke-Wlas @('-Action', 'Audit')
        $r.Code | Should -Be 5
        $r.Output | Should -Match "HiddenAdmin\s+$name"
        $r.Output | Should -Match "OrphanedUserListEntry\s+$orphan"
        $r = Invoke-Wlas @('-Action', 'Audit', '-Fix')
        $r.Output | Should -Match "Removed the orphaned sign-in screen entry '$orphan'"
        Get-UserListValue $orphan | Should -BeNullOrEmpty
        $doc = (Invoke-Wlas @('-Action', 'Audit', '-OutputFormat', 'Json')).Output | ConvertFrom-Json
        @($doc.audit.findings | Where-Object { $_.code -eq 'HiddenAdmin' -and $_.account -eq $name }).Count | Should -Be 1
    }
}

Describe 'LAPS detection (simulated policy)' -Skip:(-not $Script:OnWindows) {
    It 'blocks ResetPassword on the account a LAPS policy names, unless -Force' {
        $name = New-TestName
        [void](New-PlainUser -Name $name)
        $key = 'HKLM:\SOFTWARE\Microsoft\Policies\LAPS'
        $existed = Test-Path $key
        if ($existed) { Set-ItResult -Skipped -Because 'this runner already has a LAPS policy'; return }
        New-Item -Path $key -Force | Out-Null
        try {
            New-ItemProperty -Path $key -Name 'BackupDirectory' -Value 2 -PropertyType DWord -Force | Out-Null
            New-ItemProperty -Path $key -Name 'AdministratorAccountName' -Value $name -PropertyType String -Force | Out-Null
            $r = Invoke-Wlas @('-Username', $name, '-Action', 'ResetPassword')
            $r.Code | Should -Be 4
            $r.Output | Should -Match 'LAPS'
            (Invoke-Wlas @('-Username', $name, '-Action', 'ResetPassword', '-Force')).Code | Should -Be 0
            (Invoke-Wlas @('-Username', $name)).Output | Should -Match 'Managed by LAPS'
        }
        finally { Remove-Item -Path $key -Recurse -Force }
    }
}

Describe 'Interactive menu driven through stdin' -Skip:(-not $Script:OnWindows) {
    It 'creates a user from the menu' {
        $name = New-TestName
        # Main menu 2 (create), name, full name, description, standard user,
        # generate, default length, default charset, no clipboard, clear, pause, exit.
        $keys = @('2', $name, 'Menu User', '', '1', '1', '', '', '2', '', '', '5')
        $in = Join-Path $TestDrive 'tui.txt'
        Set-Content -LiteralPath $in -Value $keys -Encoding ASCII
        $out = Join-Path $TestDrive 'tui-out.txt'
        $env:WLAS_TUI_ALLOW_REDIRECTED = '1'
        try {
            $p = Start-Process -FilePath $Script:PowerShell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script:WlasPath`"", '-NoUpdateCheck' `
                -RedirectStandardInput $in -RedirectStandardOutput $out -PassThru -WindowStyle Hidden
            $null = $p.Handle
            $done = $p.WaitForExit(120000)
            if (-not $done) { $p.Kill() }
        }
        finally { Remove-Item Env:\WLAS_TUI_ALLOW_REDIRECTED }
        Write-Host (Get-Content -LiteralPath $out -Raw)
        $done | Should -BeTrue
        (Get-LocalUser -Name $name -ErrorAction SilentlyContinue).FullName | Should -Be 'Menu User'
        $p.ExitCode | Should -Be 0
    }
}

# Uses a stand-in for GitHub on this machine, so the results do not depend on the
# network or on what is released right now.
Describe 'Update check' -Skip:(-not $Script:OnWindows) {
    BeforeAll {
        # A tiny HTTP server. It answers with -Tag, or accepts and never answers
        # when -Tag is empty, and writes a line to -Log per connection.
        function New-FakeGitHub {
            param ([string]$Tag, [string]$Log)
            $probe = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), 0
            $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
            $job = Start-Job -ArgumentList $port, $Tag, $Log -ScriptBlock {
                param ($port, $tag, $log)
                $server = New-Object System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), $port
                $server.Start()
                Set-Content -LiteralPath $log -Value 'listening'
                $open = @()
                while ($true) {
                    $client = $server.AcceptTcpClient()
                    Add-Content -LiteralPath $log -Value 'request'
                    if (-not $tag) { $open += $client; continue }
                    $stream = $client.GetStream()
                    $buffer = New-Object byte[] 4096
                    [void]$stream.Read($buffer, 0, $buffer.Length)
                    $body = '{"tag_name":"' + $tag + '"}'
                    $text = "HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n$body"
                    $bytes = [System.Text.Encoding]::ASCII.GetBytes($text)
                    $stream.Write($bytes, 0, $bytes.Length)
                    $client.Close()
                }
            }
            for ($i = 0; $i -lt 150 -and -not (Test-Path -LiteralPath $Log); $i++) { Start-Sleep -Milliseconds 200 }
            Test-Path -LiteralPath $Log | Should -BeTrue
            return [pscustomobject]@{ Job = $job; Url = "http://127.0.0.1:$port/latest"; Log = $Log }
        }

        # A copy of WLAS.ps1 that says it is -Version and asks -Url.
        function New-WlasCopy {
            param ([string]$Version, [string]$Url)
            $text = [System.IO.File]::ReadAllText($Script:WlasPath)
            $text = [regex]::Replace($text, "(?m)^\`$Script:Version = '[^']*'", "`$Script:Version = '$Version'")
            $text = [regex]::Replace($text, "(?m)^\`$Script:ReleaseApiUrl = '[^']*'", "`$Script:ReleaseApiUrl = '$Url'")
            $path = Join-Path $TestDrive ('wlas-' + [guid]::NewGuid().ToString('N') + '.ps1')
            [System.IO.File]::WriteAllText($path, $text)
            return $path
        }

        function Invoke-WlasCopy {
            param ([string]$Path, [string[]]$Arguments)
            $real = $Script:WlasPath
            $Script:WlasPath = $Path
            try { return (Invoke-Wlas $Arguments) } finally { $Script:WlasPath = $real }
        }

        # Opens the menu, refreshes once and exits.
        function Invoke-MenuCopy {
            param ([string]$Path, [string[]]$Extra = @())
            $in = Join-Path $TestDrive 'update-in.txt'
            $out = Join-Path $TestDrive 'update-out.txt'
            Set-Content -LiteralPath $in -Value @('1', '5') -Encoding ASCII
            $env:WLAS_TUI_ALLOW_REDIRECTED = '1'
            $clock = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $p = Start-Process -FilePath $Script:PowerShell -ArgumentList (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Path`"") + $Extra) `
                    -RedirectStandardInput $in -RedirectStandardOutput $out -PassThru -WindowStyle Hidden
                $null = $p.Handle
                if (-not $p.WaitForExit(60000)) { $p.Kill() }
            }
            finally { Remove-Item Env:\WLAS_TUI_ALLOW_REDIRECTED }
            $text = Get-Content -LiteralPath $out -Raw
            Write-Host "---- menu $($Extra -join ' ') => exit $($p.ExitCode) in $($clock.ElapsedMilliseconds) ms"
            return [pscustomobject]@{ Code = $p.ExitCode; Output = $text; Ms = $clock.ElapsedMilliseconds }
        }

        $Script:FakeNew = New-FakeGitHub -Tag 'v4.0.0' -Log (Join-Path $TestDrive 'new.log')
        $Script:FakeSilent = New-FakeGitHub -Tag '' -Log (Join-Path $TestDrive 'silent.log')
    }
    AfterAll {
        foreach ($fake in @($Script:FakeNew, $Script:FakeSilent)) { if ($fake) { Remove-Job -Job $fake.Job -Force } }
    }

    It 'exits 5 on its own when an rc is told about its final release' {
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '4.0.0-rc2' -Url $FakeNew.Url) -Arguments @('-CheckUpdate')
        $r.Code | Should -Be 5
        $r.Output | Should -Match '\[WARN\]\s+Update available: WLAS v4\.0\.0 \(this is v4\.0\.0-rc2\)'
    }

    It 'exits 0 on its own when this is the latest release' {
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '4.0.0' -Url $FakeNew.Url) -Arguments @('-CheckUpdate')
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'is the latest release'
    }

    It 'exits 1 on its own when GitHub cannot be reached' {
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '4.0.0' -Url 'http://127.0.0.1:9/latest') -Arguments @('-CheckUpdate')
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'Could not check for a newer release'
    }

    It 'prints after the other output and keeps its exit code' {
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '3.0.0' -Url $FakeNew.Url) -Arguments @('-Action', 'List', '-CheckUpdate')
        $r.Code | Should -Be 0
        $r.Lines[-1] | Should -Match 'Update available'
        $r.Output.IndexOf('[SUMMARY]') | Should -BeLessThan $r.Output.IndexOf('Update available')
    }

    It 'puts the answer in the JSON document' {
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '4.0.0-rc2' -Url $FakeNew.Url) -Arguments @('-CheckUpdate', '-OutputFormat', 'Json')
        $r.Code | Should -Be 5
        $doc = $r.Output | ConvertFrom-Json
        $doc.exitCode | Should -Be 5
        $doc.update.available | Should -BeTrue
        $doc.update.latest | Should -Be '4.0.0'
    }

    It 'leaves -Raw output as the password alone' {
        $name = New-TestName
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '3.0.0' -Url $FakeNew.Url) -Arguments @('-Username', $name, '-Action', 'Create', '-Raw', '-CheckUpdate')
        $r.Code | Should -Be 0
        $r.Lines.Count | Should -Be 1
        Test-LocalCredential -Name $name -Password $r.Lines[0] | Should -BeTrue
    }

    It 'does not contact GitHub in a normal run' {
        $before = @(Get-Content -LiteralPath $FakeNew.Log).Count
        $r = Invoke-WlasCopy -Path (New-WlasCopy -Version '3.0.0' -Url $FakeNew.Url) -Arguments @('-Action', 'List')
        $r.Output | Should -Not -Match 'Update available'
        @(Get-Content -LiteralPath $FakeNew.Log).Count | Should -Be $before
    }

    It 'shows the notice in the menu' {
        $r = Invoke-MenuCopy -Path (New-WlasCopy -Version '4.0.0-rc2' -Url $FakeNew.Url)
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'Update available: v4\.0\.0'
        $r.Output | Should -Match 'releases/tag/v4\.0\.0'
    }

    It 'does not contact GitHub from the menu with -NoUpdateCheck' {
        $before = @(Get-Content -LiteralPath $FakeNew.Log).Count
        $r = Invoke-MenuCopy -Path (New-WlasCopy -Version '4.0.0-rc2' -Url $FakeNew.Url) -Extra '-NoUpdateCheck'
        $r.Code | Should -Be 0
        $r.Output | Should -Not -Match 'Update available'
        @(Get-Content -LiteralPath $FakeNew.Log).Count | Should -Be $before
    }

    It 'opens and closes the menu promptly when GitHub never answers' {
        $path = New-WlasCopy -Version '4.0.0-rc2' -Url $FakeSilent.Url
        $quick = Invoke-MenuCopy -Path $path -Extra '-NoUpdateCheck'
        $r = Invoke-MenuCopy -Path $path
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'Goodbye'
        $r.Output | Should -Not -Match 'Update available'
        ($r.Ms - $quick.Ms) | Should -BeLessThan 6000
        Get-Content -LiteralPath $FakeSilent.Log | Should -Contain 'request'
    }
}

# Last on purpose: dot-sourcing WLAS.ps1 sets strict mode and its own $Script:
# variables in this file's scope, so nothing may run after it.
Describe 'Rollback (in process, with a forced group failure)' -Skip:(-not $Script:OnWindows) {
    BeforeAll {
        . $Script:WlasPath
        Import-Module Microsoft.PowerShell.LocalAccounts
    }

    It 'reads Administrators the same way through the ADSI fallback (orphaned SID case)' {
        $fast = @(Get-WlasGroupMemberSid -GroupSid 'S-1-5-32-544' | Sort-Object)
        $adsi = @(Get-WlasGroupMemberSidAdsi -GroupSid 'S-1-5-32-544' | Sort-Object)
        $fast.Count | Should -BeGreaterThan 0
        $adsi | Should -Be $fast
        Mock Get-LocalGroupMember { throw 'simulated: An error (1789) occurred while enumerating the group membership.' }
        @(Get-WlasGroupMemberSid -GroupSid 'S-1-5-32-544' | Sort-Object) | Should -Be $fast
    }

    It 'removes the new account again when a group add fails' {
        $name = New-TestName
        Initialize-WlasRun
        $Script:Run.SuppliedPassword = [pscustomobject]@{ Kind = 'Generate'; Value = $null; From = 'generated' }
        Mock Invoke-WlasGroupMembership { throw 'simulated group failure' }
        $target = [pscustomobject]@{ Label = $name; Name = $name; Sid = $null }
        $result = Invoke-WlasStep -Step (Build-WlasStep 'Create') -Target $target -Opt (ConvertTo-WlasOption -Bound @{})
        $result.Status | Should -Be 'Failed'
        $result.Message | Should -Match 'removed again'
        Get-LocalUser -Name $name -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        ($Script:Run.Queue.ToArray() | ForEach-Object { $_.Text }) -join "`n" | Should -Not -Match 'Password:'
    }

    It 'keeps the account and prints the password first with -NoRollback' {
        $name = New-TestName
        Initialize-WlasRun
        $Script:Run.SuppliedPassword = [pscustomobject]@{ Kind = 'Generate'; Value = $null; From = 'generated' }
        Mock Invoke-WlasGroupMembership { throw 'simulated group failure' }
        $target = [pscustomobject]@{ Label = $name; Name = $name; Sid = $null }
        $result = Invoke-WlasStep -Step (Build-WlasStep 'Create') -Target $target -Opt (ConvertTo-WlasOption -Bound @{ NoRollback = $true })
        $result.Status | Should -Be 'Failed'
        Get-LocalUser -Name $name | Should -Not -BeNullOrEmpty
        ($Script:Run.Queue.ToArray() | ForEach-Object { $_.Text }) -join "`n" | Should -Match 'Password:'
    }
}
