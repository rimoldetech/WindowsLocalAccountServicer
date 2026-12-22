# Unit tests for WLAS.ps1. They dot-source the script (which only loads its
# functions) and never touch real accounts, so they run on Linux PowerShell 7 and
# on Windows PowerShell 5.1 alike, without elevation.

BeforeAll {
    $Script:WlasPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'WLAS.ps1'
    . $Script:WlasPath
    $Script:WlasScriptPath = $Script:WlasPath

    # Runs WLAS as its own process, the way an RMM tool does.
    function Invoke-WlasProcess {
        param ([string[]]$Arguments)
        # The dot-sourced script set Stop; a child writing to stderr must not throw here.
        $ErrorActionPreference = 'Continue'
        $exe = 'pwsh'
        if ($PSVersionTable.PSEdition -ne 'Core') { $exe = 'powershell.exe' }
        $output = & $exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Script:WlasPath @Arguments 2>&1
        return [pscustomobject]@{ Code = $LASTEXITCODE; Output = (@($output) | ForEach-Object { "$_" }) -join "`n" }
    }

    function Get-UsageResult {
        param ([hashtable]$Bound)
        Initialize-WlasRun
        $code = 0
        try { Assert-WlasUsage -Opt (ConvertTo-WlasOption -Bound $Bound) }
        catch { $code = Get-WlasErrorCode $_ }
        $warnings = @($Script:Run.Queue.ToArray() | Where-Object { $_.Level -eq 'Warn' } | ForEach-Object { $_.Text })
        return [pscustomobject]@{ Code = $code; Warnings = $warnings }
    }

    function New-FakeUser {
        param ([string]$Name, [string]$Sid, [bool]$Enabled = $true, [string]$Source = 'Local', $PasswordRequired = $true)
        return [pscustomobject]@{
            Name             = $Name
            SID              = [pscustomobject]@{ Value = $Sid }
            Enabled          = $Enabled
            PrincipalSource  = $Source
            PasswordRequired = $PasswordRequired
        }
    }

    function New-FakeContext {
        param ([object[]]$Users, [string[]]$AdminSids, [hashtable]$UserList = @{}, $Laps = @())
        $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($s in $AdminSids) { [void]$set.Add($s) }
        return [pscustomobject]@{
            Users      = $Users
            AdminSids  = $set
            UserList   = $UserList
            MachineSid = 'S-1-5-21-100-200-300'
            Laps       = $Laps
        }
    }
}

Describe 'Password generator' {
    It 'keeps the class guarantee for <Charset> at every length from 8 to 127' -ForEach @(
        @{ Charset = 'Full' }, @{ Charset = 'Safe' }, @{ Charset = 'Alnum' }
    ) {
        $special = @{ Full = $Script:PasswordPools.SpecialFull; Safe = $Script:PasswordPools.SpecialSafe; Alnum = '' }[$Charset]
        foreach ($length in 8..127) {
            $pw = Get-RandomPassword -Length $length -Charset $Charset
            $pw.Length | Should -Be $length
            $pw | Should -MatchExactly '[a-z]'
            $pw | Should -MatchExactly '[A-Z]'
            $pw | Should -Match '[0-9]'
            if ($special) {
                @($pw.ToCharArray() | Where-Object { $special.IndexOf($_) -ge 0 }).Count | Should -BeGreaterThan 0
            }
            else {
                $pw | Should -MatchExactly '^[a-zA-Z0-9]+$'
            }
        }
    }

    It 'never uses look-alike characters or anything outside the <Charset> set' -ForEach @(
        @{ Charset = 'Full' }, @{ Charset = 'Safe' }, @{ Charset = 'Alnum' }
    ) {
        $allowed = -join (Get-WlasPasswordClass -Charset $Charset)
        for ($i = 0; $i -lt 300; $i++) {
            $pw = Get-RandomPassword -Length 30 -Charset $Charset
            $pw | Should -Not -MatchExactly '[0Oo1lI]'
            foreach ($c in $pw.ToCharArray()) { $allowed.IndexOf($c) | Should -BeGreaterOrEqual 0 }
        }
    }

    It 'never starts with a special character' {
        for ($i = 0; $i -lt 2000; $i++) {
            $pw = Get-RandomPassword -Length 8 -Charset 'Full'
            $pw[0] | Should -MatchExactly '[a-zA-Z0-9]'
        }
    }

    It 'rejects lengths below 8 and above 127' {
        { Get-RandomPassword -Length 7 } | Should -Throw
        { Get-RandomPassword -Length 128 } | Should -Throw
    }

    It 'draws indexes without modulo bias' {
        $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
        try {
            $counts = @(0) * 7
            $n = 70000
            for ($i = 0; $i -lt $n; $i++) { $counts[(Get-WlasRandomIndex -Rng $rng -Max 7)]++ }
        }
        finally { $rng.Dispose() }
        # Each bucket expects 10000; 4.5 standard deviations is about +-430.
        foreach ($c in $counts) { $c | Should -BeGreaterThan 9500; $c | Should -BeLessThan 10500 }
    }

    It 'uses every character of the pool over many passwords (distribution sanity)' {
        $seen = @{}
        for ($i = 0; $i -lt 400; $i++) { foreach ($c in (Get-RandomPassword -Length 40 -Charset 'Full').ToCharArray()) { $seen["$c"] = $true } }
        $pool = -join (Get-WlasPasswordClass -Charset 'Full')
        foreach ($c in $pool.ToCharArray()) { $seen.ContainsKey("$c") | Should -BeTrue -Because "'$c' is in the pool" }
    }
}

Describe 'Username validation' {
    It 'accepts <Name>' -ForEach @(
        @{ Name = 'jdoe' }, @{ Name = 'svc-admin' }, @{ Name = 'John Doe' }, @{ Name = 'a' },
        @{ Name = 'x' * 20 }, @{ Name = 'user.name' }, @{ Name = 'user@corp' }, @{ Name = '1user' }
    ) {
        (Test-WlasUsername -Name $Name).Valid | Should -BeTrue
    }

    It 'rejects <Name> because it <Why>' -ForEach @(
        @{ Name = ''; Why = 'is empty' }
        @{ Name = 'x' * 21; Why = 'is too long' }
        @{ Name = '*'; Why = 'is a wildcard' }
        @{ Name = 'a?b'; Why = 'has a wildcard' }
        @{ Name = 'a[b]'; Why = 'has brackets' }
        @{ Name = 'a/b'; Why = 'has a slash' }
        @{ Name = 'a\b'; Why = 'has a backslash' }
        @{ Name = 'a"b'; Why = 'has a quote' }
        @{ Name = 'a:b'; Why = 'has a colon' }
        @{ Name = 'a;b'; Why = 'has a semicolon' }
        @{ Name = 'a|b'; Why = 'has a pipe' }
        @{ Name = 'a=b'; Why = 'has an equals sign' }
        @{ Name = 'a,b'; Why = 'has a comma' }
        @{ Name = 'a+b'; Why = 'has a plus' }
        @{ Name = 'a<b'; Why = 'has a less-than' }
        @{ Name = 'a>b'; Why = 'has a greater-than' }
        @{ Name = 'name.'; Why = 'ends with a period' }
        @{ Name = '   '; Why = 'is all spaces' }
        @{ Name = '...'; Why = 'is all periods' }
        @{ Name = '12345'; Why = 'is all digits' }
        @{ Name = ' jdoe'; Why = 'has a leading space' }
        @{ Name = "a`tb"; Why = 'has a control character' }
    ) {
        (Test-WlasUsername -Name $Name).Valid | Should -BeFalse
    }

    It 'warns about non-ASCII names' {
        $check = Test-WlasUsername -Name ('j' + [char]0x0430 + 'doe')
        $check.Valid | Should -BeTrue
        $check.Warning | Should -Match 'non-ASCII'
    }
}

Describe 'Options' {
    It 'splits comma-separated actions and fixes their casing' {
        $o = ConvertTo-WlasOption -Bound @{ Action = @('create,HIDE', 'enable') }
        $o.Action | Should -Be @('Create', 'Hide', 'Enable')
    }

    It 'fills in defaults and remembers what was bound' {
        $o = ConvertTo-WlasOption -Bound @{ Username = 'jdoe' }
        $o.PasswordLength | Should -Be 20
        $o.PasswordCharset | Should -Be 'Full'
        $o.StaleDays | Should -Be 90
        Test-WlasBound $o 'Username' | Should -BeTrue
        Test-WlasBound $o 'Password' | Should -BeFalse
        $o.Password | Should -BeNullOrEmpty
    }

    It 'has a key for every script parameter' {
        $o = ConvertTo-WlasOption -Bound @{}
        foreach ($name in $Script:ParameterNames) { $o.ContainsKey($name) | Should -BeTrue -Because $name }
        $Script:ParameterNames | Should -Contain 'Username'
        $Script:ParameterNames | Should -Contain 'ShowHelp'
    }
}

Describe 'Usage checks (exit code 2)' {
    It 'rejects <Case>' -ForEach @(
        @{ Case = 'Enable with Disable';          Bound = @{ Username = 'u'; Action = 'Enable', 'Disable' } }
        @{ Case = 'Promote with Demote';          Bound = @{ Username = 'u'; Action = 'Promote', 'Demote' } }
        @{ Case = 'Hide with Show';               Bound = @{ Username = 'u'; Action = 'Hide', 'Show' } }
        @{ Case = 'Delete with another change';   Bound = @{ Username = 'u'; Action = 'Delete', 'Hide' } }
        @{ Case = 'Ensure with Create';           Bound = @{ Username = 'u'; Action = 'Ensure', 'Create' } }
        @{ Case = 'Ensure with ResetPassword';    Bound = @{ Username = 'u'; Action = 'Ensure', 'ResetPassword' } }
        @{ Case = 'an unknown action';            Bound = @{ Username = 'u'; Action = 'Explode' } }
        @{ Case = 'an unknown state';             Bound = @{ Username = 'u'; Action = 'Ensure'; State = 'Sideways' } }
        @{ Case = 'contradictory states';         Bound = @{ Username = 'u'; Action = 'Ensure'; State = 'Enabled', 'Disabled' } }
        @{ Case = '-Admin with -State Standard';  Bound = @{ Username = 'u'; Action = 'Ensure'; State = 'Standard'; Admin = $true } }
        @{ Case = 'no target';                    Bound = @{ Action = 'Enable' } }
        @{ Case = 'a wildcard username';          Bound = @{ Username = '*'; Action = 'Enable' } }
        @{ Case = '-Sid with -Rid';               Bound = @{ Sid = 'S-1-5-21-1-2-3-1001'; Rid = 500; Action = 'Enable' } }
        @{ Case = '-Sid with -Username';          Bound = @{ Sid = 'S-1-5-21-1-2-3-1001'; Username = 'u'; Action = 'Enable' } }
        @{ Case = 'a non-local -Sid';             Bound = @{ Sid = 'S-1-5-18'; Action = 'Enable' } }
        @{ Case = 'Create by -Rid';               Bound = @{ Rid = 1001; Action = 'Create' } }
        @{ Case = 'Rename without -NewName';      Bound = @{ Username = 'u'; Action = 'Rename' } }
        @{ Case = 'Rename of two accounts';       Bound = @{ Username = 'u', 'v'; Action = 'Rename'; NewName = 'w' } }
        @{ Case = 'Create with Rename';           Bound = @{ Username = 'u'; Action = 'Create', 'Rename'; NewName = 'w' } }
        @{ Case = 'AddToGroup without -Group';    Bound = @{ Username = 'u'; Action = 'AddToGroup' } }
        @{ Case = 'a wildcard group';             Bound = @{ Username = 'u'; Action = 'AddToGroup'; Group = 'Remote*' } }
        @{ Case = 'an empty -Password';           Bound = @{ Username = 'u'; Action = 'Create'; Password = '' } }
        @{ Case = '-Password with -NoPassword';   Bound = @{ Username = 'u'; Action = 'Create'; Password = 'x'; NoPassword = $true } }
        @{ Case = 'two password sources';         Bound = @{ Username = 'u'; Action = 'Create'; Password = 'x'; PasswordEnvVar = 'PW' } }
        @{ Case = 'a 128-character password';     Bound = @{ Username = 'u'; Action = 'Create'; Password = ('x' * 128) } }
        @{ Case = 'bad Base64';                   Bound = @{ Username = 'u'; Action = 'Create'; PasswordBase64 = '!!!' } }
        @{ Case = 'Base64 of nothing';            Bound = @{ Username = 'u'; Action = 'Create'; PasswordBase64 = '' } }
        @{ Case = '-Raw with Json';               Bound = @{ Username = 'u'; Action = 'Create'; Raw = $true; OutputFormat = 'Json' } }
        @{ Case = '-Raw with two accounts';       Bound = @{ Username = 'u', 'v'; Action = 'Create'; Raw = $true } }
        @{ Case = '-Raw without a password action'; Bound = @{ Username = 'u'; Action = 'Enable'; Raw = $true } }
        @{ Case = '-Raw with -PasswordOutput None'; Bound = @{ Username = 'u'; Action = 'Create'; Raw = $true; PasswordOutput = 'None' } }
        @{ Case = '-EchoPassword with -PasswordOutput File'; Bound = @{ Username = 'u'; Action = 'Create'; EchoPassword = $true; PasswordOutput = 'File' } }
        @{ Case = '-CheckUpdate with -NoUpdateCheck'; Bound = @{ CheckUpdate = $true; NoUpdateCheck = $true } }
        @{ Case = 'a 49-character description';   Bound = @{ Username = 'u'; Action = 'Create'; Description = ('d' * 49) } }
        @{ Case = 'a 257-character full name';    Bound = @{ Username = 'u'; Action = 'Create'; FullName = ('f' * 257) } }
        @{ Case = 'a bad -AccountExpires';        Bound = @{ Username = 'u'; Action = 'SetInfo'; AccountExpires = 'someday' } }
        @{ Case = 'SetInfo with nothing to set';  Bound = @{ Username = 'u'; Action = 'SetInfo' } }
        @{ Case = 'must and cannot change password'; Bound = @{ Username = 'u'; Action = 'Create'; MustChangePassword = $true; CannotChangePassword = $true } }
    ) {
        (Get-UsageResult -Bound $Bound).Code | Should -Be 2
    }

    It 'accepts <Case>' -ForEach @(
        @{ Case = 'a plain create';               Bound = @{ Username = 'u'; Action = 'Create' } }
        @{ Case = 'List with no target';          Bound = @{ Action = 'List' } }
        @{ Case = 'Audit with no target';         Bound = @{ Action = 'Audit' } }
        @{ Case = 'Ensure with states';           Bound = @{ Username = 'u'; Action = 'Ensure'; State = 'Enabled', 'Admin', 'Hidden' } }
        @{ Case = '-Rid 500 Disable';             Bound = @{ Rid = 500; Action = 'Disable'; Force = $true } }
        @{ Case = 'Never as an expiry';           Bound = @{ Username = 'u'; Action = 'SetInfo'; AccountExpires = 'Never' } }
        @{ Case = 'an ISO date expiry';           Bound = @{ Username = 'u'; Action = 'SetInfo'; AccountExpires = '2027-06-30' } }
        @{ Case = 'a whitespace-only password';   Bound = @{ Username = 'u'; Action = 'Create'; Password = '   ' } }
        @{ Case = 'two accounts';                 Bound = @{ Username = 'u,v'; Action = 'Enable' } }
        @{ Case = 'a group by SID';               Bound = @{ Username = 'u'; Action = 'AddToGroup'; Group = 'S-1-5-32-555' } }
    ) {
        (Get-UsageResult -Bound $Bound).Code | Should -Be 0
    }

    It 'warns about the ignored switch in <Case>' -ForEach @(
        @{ Case = '-Admin without Create';          Bound = @{ Username = 'u'; Action = 'Enable'; Admin = $true };            Pattern = '-Admin' }
        @{ Case = '-DeleteProfile without Delete';  Bound = @{ Username = 'u'; Action = 'Enable'; DeleteProfile = $true };    Pattern = '-DeleteProfile' }
        @{ Case = '-ClearFullName with -FullName';  Bound = @{ Username = 'u'; Action = 'SetInfo'; ClearFullName = $true; FullName = 'X' }; Pattern = '-FullName is ignored' }
        @{ Case = 'a password with Enable';         Bound = @{ Username = 'u'; Action = 'Enable'; Password = 'x' };         Pattern = 'password options' }
        @{ Case = '-State without Ensure';          Bound = @{ Username = 'u'; Action = 'Enable'; State = 'Hidden' };       Pattern = '-State' }
        @{ Case = '-Fix without Audit';             Bound = @{ Action = 'List'; Fix = $true };                             Pattern = '-Fix' }
    ) {
        $r = Get-UsageResult -Bound $Bound
        $r.Code | Should -Be 0
        ($r.Warnings -join "`n") | Should -Match ([regex]::Escape($Pattern))
    }
}

Describe 'Plan' {
    It 'orders actions the same way whatever order they are given in' {
        $plan = Get-WlasPlan -Opt (ConvertTo-WlasOption -Bound @{ Action = 'Hide', 'Promote', 'Create', 'List' })
        @($plan.TargetSteps | ForEach-Object { $_.Action }) | Should -Be @('Create', 'Promote', 'Hide')
        @($plan.GlobalSteps | ForEach-Object { $_.Action }) | Should -Be @('List')
    }

    It 'expands Ensure into the steps it needs' {
        $plan = Get-WlasPlan -Opt (ConvertTo-WlasOption -Bound @{ Action = 'Ensure'; State = 'Hidden', 'Admin', 'Disabled'; Group = 'Remote Desktop Users'; Description = 'd' })
        @($plan.TargetSteps | ForEach-Object { $_.Label }) | Should -Be @(
            'Ensure/Create', 'Ensure/SetInfo', 'Ensure/Disable', 'Ensure/Promote', 'Ensure/AddToGroup (Remote Desktop Users)', 'Ensure/Hide')
        $plan.TargetSteps[0].IfNotExists | Should -BeTrue
    }

    It 'gives every -Group its own step' {
        $plan = Get-WlasPlan -Opt (ConvertTo-WlasOption -Bound @{ Action = 'AddToGroup'; Group = 'A', 'B' })
        @($plan.TargetSteps | ForEach-Object { $_.Group }) | Should -Be @('A', 'B')
    }
}

Describe 'Exit codes and summary' {
    BeforeEach { Initialize-WlasRun }

    It 'is <Expected> for <Case>' -ForEach @(
        @{ Case = 'all changed';             Statuses = @('Changed', 'NoChange');            Classes = @(0, 0); Expected = 0 }
        @{ Case = 'all unchanged';           Statuses = @('NoChange');                       Classes = @(0);    Expected = 0 }
        @{ Case = 'a dry run';               Statuses = @('DryRun', 'DryRun');               Classes = @(0, 0); Expected = 0 }
        @{ Case = 'not found';               Statuses = @('Failed', 'Skipped');              Classes = @(3, 0); Expected = 3 }
        @{ Case = 'blocked';                 Statuses = @('Blocked');                        Classes = @(4);    Expected = 4 }
        @{ Case = 'a runtime failure';       Statuses = @('Failed');                         Classes = @(1);    Expected = 1 }
        @{ Case = 'partial success';         Statuses = @('Changed', 'Failed', 'Skipped');   Classes = @(0, 1, 0); Expected = 5 }
    ) {
        for ($i = 0; $i -lt $Statuses.Count; $i++) {
            $Script:Run.Results.Add([pscustomobject]@{ Status = $Statuses[$i]; ExitClass = $Classes[$i] })
        }
        Get-WlasRunExitCode | Should -Be $Expected
    }

    It 'is 5 when Audit has findings' {
        $Script:Run.Results.Add([pscustomobject]@{ Status = 'Done'; ExitClass = 0 })
        $Script:Run.AuditFindingCount = 2
        Get-WlasRunExitCode | Should -Be 5
    }

    It 'writes a summary line' {
        $Script:Run.Results.Add([pscustomobject]@{ Status = 'Changed'; ExitClass = 0 })
        $Script:Run.Results.Add([pscustomobject]@{ Status = 'Failed'; ExitClass = 1 })
        $Script:Run.Results.Add([pscustomobject]@{ Status = 'Skipped'; ExitClass = 0 })
        Write-WlasSummary
        $line = $Script:Run.Queue.ToArray() | Where-Object { $_.Level -eq 'Summary' }
        Format-WlasLine -Level $line.Level -Text $line.Text | Should -Be '[SUMMARY]  1 ok, 1 failed, 1 skipped (1 changed, 0 unchanged)'
    }
}

Describe 'Output' {
    It 'prefixes <Level> lines with <Prefix>' -ForEach @(
        @{ Level = 'Ok'; Prefix = '[OK]' }, @{ Level = 'Info'; Prefix = '[INFO]' }, @{ Level = 'Warn'; Prefix = '[WARN]' }
        @{ Level = 'Error'; Prefix = '[ERROR]' }, @{ Level = 'Skip'; Prefix = '[SKIP]' }, @{ Level = 'NoChange'; Prefix = '[NOCHANGE]' }
        @{ Level = 'DryRun'; Prefix = '[DRYRUN]' }, @{ Level = 'Summary'; Prefix = '[SUMMARY]' }
    ) {
        (Format-WlasLine -Level $Level -Text 'x').StartsWith($Prefix) | Should -BeTrue
    }

    It 'renders <Status> results as <Level>' -ForEach @(
        @{ Status = 'Changed'; Level = 'Ok' }, @{ Status = 'NoChange'; Level = 'NoChange' }, @{ Status = 'Warning'; Level = 'Warn' }
        @{ Status = 'Failed'; Level = 'Error' }, @{ Status = 'Blocked'; Level = 'Error' }, @{ Status = 'Skipped'; Level = 'Skip' }
        @{ Status = 'DryRun'; Level = 'DryRun' }
    ) {
        Initialize-WlasRun
        Write-WlasResult -Result ([pscustomobject]@{ Status = $Status; Message = 'm' })
        $Script:Run.Queue[0].Level | Should -Be $Level
    }

    It 'keeps stdout to the password alone in -Raw mode' {
        Initialize-WlasRun -RawOutput $true
        Write-Info 'hello'
        Write-Warn 'careful'
        Write-WlasLine -Level 'Raw' -Text 'S3cret'
        @($Script:Run.Queue.ToArray()).Count | Should -Be 1
        $Script:Run.Queue[0].Text | Should -Be 'S3cret'
    }

    It 'collects messages instead of printing in Json mode' {
        Initialize-WlasRun -Mode 'Json'
        Write-Warn 'careful'
        Write-Plain 'table row'
        $Script:Run.Queue.Count | Should -Be 0
        $Script:Run.Messages.Count | Should -Be 1
        $Script:Run.Messages[0].level | Should -Be 'warn'
    }

    It 'redacts known passwords before logging' {
        Initialize-WlasRun
        $Script:Run.Secrets.Add('Hunter2!')
        Hide-WlasSecret 'failed with Hunter2! in it' | Should -Be 'failed with [redacted] in it'
    }
}

Describe 'Password sources and output' {
    BeforeEach { Initialize-WlasRun }

    It 'generates when no source is given' {
        (Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{})).Kind | Should -Be 'Generate'
    }

    It 'is blank with -NoPassword' {
        (Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ NoPassword = $true })).Kind | Should -Be 'Blank'
    }

    It 'decodes -PasswordBase64' {
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('P@ss&%^w0rd'))
        $r = Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ PasswordBase64 = $b64 })
        $r.Kind | Should -Be 'Supplied'
        $r.Value | Should -BeExactly 'P@ss&%^w0rd'
    }

    It 'reads the first line of -PasswordFile and deletes it with -DeletePasswordFile' {
        $file = Join-Path $TestDrive 'pw.txt'
        Set-Content -LiteralPath $file -Value @('Line0ne!', 'second') -Encoding UTF8
        $r = Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ PasswordFile = $file; DeletePasswordFile = $true })
        $r.Value | Should -BeExactly 'Line0ne!'
        Test-Path -LiteralPath $file | Should -BeFalse
    }

    It 'fails with exit code 2 on a missing -PasswordFile' {
        $code = 0
        try { [void](Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ PasswordFile = (Join-Path $TestDrive 'nope.txt') })) }
        catch { $code = Get-WlasErrorCode $_ }
        $code | Should -Be 2
    }

    It 'reads -PasswordEnvVar and fails when it is unset' {
        [Environment]::SetEnvironmentVariable('WLAS_TEST_PW', 'FromEnv9', 'Process')
        try {
            (Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ PasswordEnvVar = 'WLAS_TEST_PW' })).Value | Should -BeExactly 'FromEnv9'
        }
        finally { [Environment]::SetEnvironmentVariable('WLAS_TEST_PW', $null, 'Process') }
        $code = 0
        try { [void](Resolve-WlasPasswordSource -Opt (ConvertTo-WlasOption -Bound @{ PasswordEnvVar = 'WLAS_TEST_PW' })) }
        catch { $code = Get-WlasErrorCode $_ }
        $code | Should -Be 2
    }

    It 'sends a password to <Expected> when generated=<Generated> and <Case>' -ForEach @(
        @{ Case = 'nothing is set';           Bound = @{};                              Generated = $true;  Expected = 'Console' }
        @{ Case = 'nothing is set';           Bound = @{};                              Generated = $false; Expected = 'None' }
        @{ Case = '-EchoPassword is set';     Bound = @{ EchoPassword = $true };        Generated = $false; Expected = 'Console' }
        @{ Case = '-PasswordOutput None';     Bound = @{ PasswordOutput = 'None' };     Generated = $true;  Expected = 'None' }
        @{ Case = '-PasswordOutput File';     Bound = @{ PasswordOutput = 'File' };     Generated = $false; Expected = 'File' }
    ) {
        Get-WlasPasswordOutputMode -Opt (ConvertTo-WlasOption -Bound $Bound) -Generated $Generated | Should -Be $Expected
    }

    It 'does not echo a supplied password by default' {
        Publish-WlasPassword -Opt (ConvertTo-WlasOption -Bound @{}) -UserName 'u' -Password 'Supplied1!' -Generated $false
        ($Script:Run.Queue.ToArray() | ForEach-Object { $_.Text }) -join "`n" | Should -Not -Match 'Supplied1!'
        ($Script:Run.Queue.ToArray() | ForEach-Object { $_.Text }) -join "`n" | Should -Match 'as supplied'
    }

    It 'prints a generated password by default' {
        Publish-WlasPassword -Opt (ConvertTo-WlasOption -Bound @{}) -UserName 'u' -Password 'Gen3rated!' -Generated $true
        $Script:Run.Queue[0].Text | Should -Be 'Password: Gen3rated!'
    }
}

Describe 'Guards' {
    BeforeAll {
        $machine = 'S-1-5-21-100-200-300'
        $Script:Admin500 = New-FakeUser 'Administrator' "$machine-500"
        $Script:Alice = New-FakeUser 'alice' "$machine-1001"
        $Script:Bob = New-FakeUser 'bob' "$machine-1002"
        $Script:Guest = New-FakeUser 'Guest' "$machine-501" -Enabled $false
        $Script:MsUser = New-FakeUser 'msuser' "$machine-1003" -Source 'MicrosoftAccount'
        $Script:NoPw = New-FakeUser 'nopw' "$machine-1004" -PasswordRequired $false
        $Script:Opt = ConvertTo-WlasOption -Bound @{}
    }
    BeforeEach {
        Initialize-WlasRun
        $Script:Run.EventLog = $true
    }

    It 'blocks Demote of the last enabled local administrator' {
        $ctx = New-FakeContext -Users @($Alice, $Bob) -AdminSids @($Alice.SID.Value)
        @(Get-WlasGuardFinding -Action 'Demote' -User $Alice -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'last enabled local administrator'
    }

    It 'does not count Entra, Microsoft or domain administrators' {
        $ctx = New-FakeContext -Users @($Alice, $MsUser) -AdminSids @($Alice.SID.Value, $MsUser.SID.Value, 'S-1-12-1-111-222-333-444', 'S-1-5-21-9-9-9-1105')
        @(Get-WlasGuardFinding -Action 'Disable' -User $Alice -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'last enabled local administrator'
    }

    It 'allows Demote when another enabled local administrator remains' {
        $ctx = New-FakeContext -Users @($Alice, $Bob) -AdminSids @($Alice.SID.Value, $Bob.SID.Value)
        @(Get-WlasGuardFinding -Action 'Demote' -User $Alice -Ctx $ctx -Opt $Opt).Count | Should -Be 0
    }

    It 'blocks <Action> on the built-in Administrator by RID' -ForEach @(@{ Action = 'Delete' }, @{ Action = 'Disable' }, @{ Action = 'Demote' }) {
        $ctx = New-FakeContext -Users @($Admin500, $Alice) -AdminSids @($Admin500.SID.Value, $Alice.SID.Value)
        @(Get-WlasGuardFinding -Action $Action -User $Admin500 -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'built-in Administrator'
    }

    It 'blocks Enable and Promote of the built-in Guest' {
        $ctx = New-FakeContext -Users @($Guest, $Alice) -AdminSids @($Alice.SID.Value)
        @(Get-WlasGuardFinding -Action 'Enable' -User $Guest -Ctx $ctx -Opt $Opt).Count | Should -Be 1
        @(Get-WlasGuardFinding -Action 'Promote' -User $Guest -Ctx $ctx -Opt $Opt).Count | Should -Be 1
    }

    It 'blocks password and removal actions on Microsoft-account users' {
        $ctx = New-FakeContext -Users @($Alice, $MsUser) -AdminSids @($Alice.SID.Value)
        @(Get-WlasGuardFinding -Action 'ResetPassword' -User $MsUser -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'Microsoft account'
    }

    It 'only warns on Promote when the password-not-required flag is the only sign of a blank password' {
        Mock Invoke-WlasGroupMembership { }
        $ctx = New-FakeContext -Users @($Alice, $NoPw) -AdminSids @($Alice.SID.Value)
        @(Get-WlasGuardFinding -Action 'Promote' -User $NoPw -Ctx $ctx -Opt $Opt).Count | Should -Be 0
        $target = [pscustomobject]@{ Label = 'nopw'; Name = 'nopw'; Sid = $NoPw.SID.Value }
        $result = Invoke-WlasPromote -Step (Build-WlasStep 'Promote') -Target $target -Opt $Opt -User $NoPw -Ctx $ctx
        $result.Status | Should -Be 'Changed'
        @($Script:Run.Queue.ToArray() | Where-Object { $_.Level -eq 'Warn' }).Count | Should -Be 1
        Should -Invoke Invoke-WlasGroupMembership -Times 1 -Exactly
    }

    It 'blocks Promote when this run left the account without a password, unless -Force' {
        Mock Invoke-WlasGroupMembership { }
        $ctx = New-FakeContext -Users @($Alice, $NoPw) -AdminSids @($Alice.SID.Value)
        $target = [pscustomobject]@{ Label = 'nopw'; Name = 'nopw'; Sid = $NoPw.SID.Value }
        Add-WlasKnownBlank -Target $target
        $result = Invoke-WlasPromote -Step (Build-WlasStep 'Promote') -Target $target -Opt $Opt -User $NoPw -Ctx $ctx
        $result.Status | Should -Be 'Blocked'
        $result.ExitClass | Should -Be 4
        $result.Message | Should -Match 'LimitBlankPasswordUse'
        Should -Invoke Invoke-WlasGroupMembership -Times 0 -Exactly
        $forced = Invoke-WlasPromote -Step (Build-WlasStep 'Promote') -Target $target -Opt (ConvertTo-WlasOption -Bound @{ Force = $true }) -User $NoPw -Ctx $ctx
        $forced.Status | Should -Be 'Changed'
    }

    It 'blocks hiding an administrator only when nothing would log it' {
        $ctx = New-FakeContext -Users @($Alice, $Bob) -AdminSids @($Alice.SID.Value, $Bob.SID.Value)
        @(Get-WlasGuardFinding -Action 'Hide' -User $Alice -Ctx $ctx -Opt $Opt).Count | Should -Be 0
        $Script:Run.EventLog = $false
        @(Get-WlasGuardFinding -Action 'Hide' -User $Alice -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'T1564.002'
        $Script:Run.LogPath = 'C:\log.txt'
        @(Get-WlasGuardFinding -Action 'Hide' -User $Alice -Ctx $ctx -Opt $Opt).Count | Should -Be 0
    }

    It 'blocks <Action> on a LAPS-managed account' -ForEach @(@{ Action = 'ResetPassword' }, @{ Action = 'Disable' }, @{ Action = 'Delete' }, @{ Action = 'Rename' }) {
        $laps = @([pscustomobject]@{ Source = 'Windows LAPS (Group Policy)'; Name = 'bob'; IsPrefix = $false; BuiltIn = $false })
        $ctx = New-FakeContext -Users @($Alice, $Bob) -AdminSids @($Alice.SID.Value, $Bob.SID.Value) -Laps $laps
        @(Get-WlasGuardFinding -Action $Action -User $Bob -Ctx $ctx -Opt $Opt) -join ' ' | Should -Match 'LAPS'
    }

    It 'matches LAPS policies by name, prefix and built-in RID' {
        Get-WlasLapsMatch -Laps @([pscustomobject]@{ Source = 's'; Name = 'WLapsAdmin'; IsPrefix = $true; BuiltIn = $false }) -User (New-FakeUser 'WLapsAdminX7' 'S-1-5-21-1-2-3-1009') | Should -Not -BeNullOrEmpty
        Get-WlasLapsMatch -Laps @([pscustomobject]@{ Source = 's'; Name = $null; IsPrefix = $false; BuiltIn = $true }) -User $Admin500 | Should -Not -BeNullOrEmpty
        Get-WlasLapsMatch -Laps @([pscustomobject]@{ Source = 's'; Name = 'carol'; IsPrefix = $false; BuiltIn = $false }) -User $Alice | Should -BeNullOrEmpty
    }

    It 'turns findings into Blocked (exit 4), or logged warnings with -Force' {
        $step = Build-WlasStep 'Disable'
        $target = [pscustomobject]@{ Label = 'alice'; Name = 'alice'; Sid = $Alice.SID.Value }
        $Script:Run.EventLog = $false
        $blocked = Resolve-WlasGuard -Findings @('nope.') -Opt (ConvertTo-WlasOption -Bound @{}) -Step $step -Target $target
        $blocked.Status | Should -Be 'Blocked'
        $blocked.ExitClass | Should -Be 4
        Resolve-WlasGuard -Findings @('nope.') -Opt (ConvertTo-WlasOption -Bound @{ Force = $true }) -Step $step -Target $target | Should -BeNullOrEmpty
        ($Script:Run.Queue.ToArray() | ForEach-Object { $_.Text }) -join ' ' | Should -Match 'overridden with -Force'
    }
}

Describe 'Payloads and relaunch' {
    It 'reads a JSON payload, keeping arrays and switches' {
        $splat = Read-WlasPayload -Bound @{ ParametersJson = '{"Username":"jdoe","Action":["Create","Hide"],"Admin":true,"PasswordLength":24}' }
        $splat.Username | Should -Be 'jdoe'
        $splat.Action | Should -Be @('Create', 'Hide')
        $splat.Admin | Should -BeTrue
        $splat.PasswordLength | Should -Be 24
    }

    It 'reads a Base64 payload' {
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes('{"Action":"List","FullName":"J\u00f6rg"}'))
        $splat = Read-WlasPayload -Bound @{ ParametersBase64 = $b64 }
        $splat.FullName | Should -Be ('J' + [char]0x00F6 + 'rg')
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'two payloads';      Bound = @{ ParametersJson = '{}'; ParametersBase64 = 'e30=' } }
        @{ Case = 'nested payloads';   Bound = @{ ParametersJson = '{"ParametersFile":"x"}' } }
        @{ Case = 'common parameters'; Bound = @{ ParametersJson = '{"WhatIf":true}' } }
        @{ Case = 'a JSON array';      Bound = @{ ParametersJson = '["a"]' } }
        @{ Case = 'invalid JSON';      Bound = @{ ParametersJson = '{nope' } }
    ) {
        $code = 0
        try { [void](Read-WlasPayload -Bound $Bound) } catch { $code = Get-WlasErrorCode $_ }
        $code | Should -Be 2
    }

    It 'builds the relaunch payload with plain booleans and -WhatIf as DryRun' {
        $p = ConvertTo-WlasRelaunchPayload -Bound @{ Username = @('jdoe'); Force = [System.Management.Automation.SwitchParameter]::new($true); WhatIf = [System.Management.Automation.SwitchParameter]::new($true); Verbose = $true }
        $p.Force | Should -BeOfType [bool]
        $p.DryRun | Should -BeTrue
        $p.Contains('WhatIf') | Should -BeFalse
        $p.Contains('Verbose') | Should -BeFalse
    }
}

Describe 'Helpers' {
    It 'matches service and task account references' {
        Test-WlasAccountReference -Reference '.\jdoe' -Name 'jdoe' -Sid 'S-1-5-21-1-2-3-1001' | Should -BeTrue
        Test-WlasAccountReference -Reference "$env:COMPUTERNAME\JDOE" -Name 'jdoe' -Sid '' | Should -BeTrue
        Test-WlasAccountReference -Reference 'S-1-5-21-1-2-3-1001' -Name 'x' -Sid 'S-1-5-21-1-2-3-1001' | Should -BeTrue
        Test-WlasAccountReference -Reference 'OTHER\jdoe' -Name 'jdoe' -Sid '' | Should -BeFalse
        Test-WlasAccountReference -Reference 'LocalSystem' -Name 'jdoe' -Sid '' | Should -BeFalse
    }

    It 'parses expiry dates' {
        ConvertTo-WlasExpiry -Value 'never' | Should -Be 'Never'
        (ConvertTo-WlasExpiry -Value '2027-06-30').Year | Should -Be 2027
        ConvertTo-WlasExpiry -Value 'tomorrowish' | Should -BeNullOrEmpty
    }

    It 'classifies SIDs' {
        Get-WlasSidKind -Sid 'S-1-5-21-100-200-300-1001' -MachineSid 'S-1-5-21-100-200-300' | Should -Be 'Local'
        Get-WlasSidKind -Sid 'S-1-12-1-1-2-3-4' -MachineSid 'S-1-5-21-100-200-300' | Should -Be 'Entra ID'
        Get-WlasSidKind -Sid 'S-1-5-21-9-9-9-500' -MachineSid 'S-1-5-21-100-200-300' | Should -Be 'Domain or unknown'
    }

    It 'gets the RID from a SID' {
        Get-WlasRid 'S-1-5-21-100-200-300-500' | Should -Be 500
    }
}

Describe 'Audit findings' {
    BeforeAll {
        Mock Test-WlasPasswordNeverExpiry { $true }
        Mock Get-WlasProfileListSid { @([pscustomobject]@{ Sid = 'S-1-5-21-100-200-300-1999'; Path = 'C:\Users\gone' }) }
    }

    It 'flags hidden admins, enabled Guest, blank-password accounts, orphans and stale accounts' {
        $machine = 'S-1-5-21-100-200-300'
        $hiddenAdmin = New-FakeUser 'ghost' "$machine-1001"
        $guest = New-FakeUser 'Guest' "$machine-501"
        $nopw = New-FakeUser 'nopw' "$machine-1002" -PasswordRequired $false
        foreach ($u in @($hiddenAdmin, $guest, $nopw)) {
            $u | Add-Member -NotePropertyName LastLogon -NotePropertyValue (Get-Date).AddDays(-200)
        }
        $ctx = New-FakeContext -Users @($hiddenAdmin, $guest, $nopw) -AdminSids @($hiddenAdmin.SID.Value, "$machine-1500") -UserList @{ ghost = 0; departed = 0 }
        $codes = @(Get-WlasAuditFinding -Ctx $ctx -StaleDays 90 | ForEach-Object { $_.code })
        $codes | Should -Contain 'HiddenAdmin'
        $codes | Should -Contain 'GuestEnabled'
        $codes | Should -Contain 'PasswordNotRequired'
        $codes | Should -Contain 'AdminPasswordNeverExpires'
        $codes | Should -Contain 'Stale'
        $codes | Should -Contain 'OrphanedAdminSid'
        $codes | Should -Contain 'OrphanedUserListEntry'
        $codes | Should -Contain 'OrphanedProfile'
    }
}

Describe 'Update check' {
    BeforeAll {
        $Script:RealVersion = $Script:Version
        $Script:RealRequest = $Script:LatestTagRequest
    }
    BeforeEach {
        Initialize-WlasRun
        $Script:WlasExitCode = 0
        $Script:Version = '4.0.0-rc2'
    }
    AfterAll {
        $Script:Version = $Script:RealVersion
        $Script:LatestTagRequest = $Script:RealRequest
    }

    It 'says available=<Expected> for <Current> when the latest is <Tag>' -ForEach @(
        @{ Current = '4.0.0-rc2'; Tag = 'v3.2.0';  Expected = $false }
        @{ Current = '4.0.0-rc2'; Tag = 'v4.0.0';  Expected = $true }
        @{ Current = '4.0.0-rc2'; Tag = 'v4.0.1';  Expected = $true }
        @{ Current = '4.1.0-rc1'; Tag = 'v4.0.0';  Expected = $false }
        @{ Current = '4.0.0';     Tag = 'v4.0.0';  Expected = $false }
        @{ Current = '4.0.0';     Tag = '4.0.1';   Expected = $true }
        @{ Current = '4.9.0';     Tag = 'v4.10.0'; Expected = $true }
        @{ Current = '4.1.0';     Tag = 'v4.0.0';  Expected = $false }
    ) {
        (Get-WlasUpdateInfo -Current $Current -LatestTag $Tag).available | Should -Be $Expected
    }

    It 'refuses the tag <Tag>' -ForEach @(
        @{ Tag = 'v4.0.0-rc3' }, @{ Tag = '' }, @{ Tag = 'nightly' }, @{ Tag = 'v4.0' }, @{ Tag = "v4.0.0`n[OK] fake" }
    ) {
        { Get-WlasUpdateInfo -Current '4.0.0-rc2' -LatestTag $Tag } | Should -Throw
    }

    It 'warns and exits 5 when run on its own and there is an update' {
        $Script:LatestTagRequest = { 'v4.0.0' }
        Invoke-WlasCheckUpdate -Alone $true
        $Script:WlasExitCode | Should -Be 5
        $Script:Run.Queue[0].Level | Should -Be 'Warn'
        $Script:Run.Queue[0].Text | Should -Match 'Update available: WLAS v4\.0\.0 .*releases/tag/v4\.0\.0'
    }

    It 'exits 0 when there is no update' {
        $Script:LatestTagRequest = { 'v3.2.0' }
        Invoke-WlasCheckUpdate -Alone $true
        $Script:WlasExitCode | Should -Be 0
        $Script:Run.Queue[0].Level | Should -Be 'Ok'
    }

    It 'exits 1 when run on its own and the check fails' {
        $Script:LatestTagRequest = { throw 'no network' }
        Invoke-WlasCheckUpdate -Alone $true
        $Script:WlasExitCode | Should -Be 1
        $Script:Run.Queue[0].Level | Should -Be 'Error'
    }

    It 'never changes the exit code of other work' {
        $Script:LatestTagRequest = { 'v4.0.0' }
        Invoke-WlasCheckUpdate -Alone $false
        $Script:LatestTagRequest = { throw 'no network' }
        Invoke-WlasCheckUpdate -Alone $false
        $Script:WlasExitCode | Should -Be 0
        @($Script:Run.Queue.ToArray() | ForEach-Object { $_.Level }) | Should -Be @('Warn', 'Warn')
    }

    It 'does not even ask with -Raw' {
        Initialize-WlasRun -RawOutput $true
        $Script:LatestTagRequest = { throw 'should not run' }
        Invoke-WlasCheckUpdate -Alone $false
        $Script:Run.Queue.Count | Should -Be 0
    }

    It 'gives the menu the answer from the background' {
        $Script:LatestTagRequest = { 'v4.0.0' }
        Invoke-WlasBackgroundUpdateCheck
        (Get-WlasBackgroundUpdate).latest | Should -Be '4.0.0'
        (Get-WlasBackgroundUpdate).available | Should -BeTrue
    }

    It 'holds the menu once and briefly when GitHub does not answer' {
        $Script:LatestTagRequest = { Start-Sleep -Seconds 6; 'v4.0.0' }
        Invoke-WlasBackgroundUpdateCheck
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        Get-WlasBackgroundUpdate | Should -BeNullOrEmpty
        $clock.ElapsedMilliseconds | Should -BeLessThan 4000
        $clock.Restart()
        Get-WlasBackgroundUpdate | Should -BeNullOrEmpty
        $clock.ElapsedMilliseconds | Should -BeLessThan 500
        [void]$Script:MenuUpdate.Handle.AsyncWaitHandle.WaitOne(15000)
        (Get-WlasBackgroundUpdate).available | Should -BeTrue
    }

    It 'stays quiet in the menu when the check fails' {
        $Script:LatestTagRequest = { throw 'no network' }
        Invoke-WlasBackgroundUpdateCheck
        Get-WlasBackgroundUpdate | Should -BeNullOrEmpty
    }
}

Describe 'Script entry point (as a process)' {
    It 'prints help and exits 0 for <Arg>' -ForEach @(@{ Arg = '-h' }, @{ Arg = '-help' }, @{ Arg = '--help' }, @{ Arg = '/?' }, @{ Arg = '/help' }) {
        $r = Invoke-WlasProcess -Arguments @($Arg)
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'Windows Local Account Servicer'
        $r.Output | Should -Match 'EXIT CODES'
    }

    It 'exits 2 on a usage error before doing anything else' {
        $r = Invoke-WlasProcess -Arguments @('-Username', 'jdoe', '-Action', 'Enable,Disable')
        $r.Code | Should -Be 2
        $r.Output | Should -Match '\[ERROR\]'
    }

    It 'exits 2 when an empty -Password is given' {
        # Windows PowerShell 5.1 drops an empty argument on its way to a child process.
        $empty = ''
        if ($PSVersionTable.PSEdition -ne 'Core') { $empty = '""' }
        $r = Invoke-WlasProcess -Arguments @('-Username', 'jdoe', '-Action', 'Create', '-Password', $empty)
        $r.Code | Should -Be 2
    }

    It 'exits 2 with no arguments and no console, instead of waiting for input' {
        $r = Invoke-WlasProcess -Arguments @()
        $r.Code | Should -Be 2
        $r.Output | Should -Match 'No action specified'
    }

    It 'rejects a misspelled parameter instead of ignoring it' {
        $r = Invoke-WlasProcess -Arguments @('-Username', 'jdoe', '-Action', 'Create', '-Pasword', 'x')
        $r.Code | Should -Not -Be 0
        $r.Output | Should -Match 'Pasword'
    }

    It 'writes one JSON document in Json mode, even for an error' {
        # Not a wildcard name here: PowerShell on Linux would expand it as a file glob.
        $r = Invoke-WlasProcess -Arguments @('-Username', 'jdoe', '-Action', 'Enable,Disable', '-OutputFormat', 'Json')
        $r.Code | Should -Be 2
        $doc = $r.Output | ConvertFrom-Json
        $doc.tool | Should -Be 'WLAS'
        $doc.exitCode | Should -Be 2
    }

    It 'keeps the version in one place' {
        $text = Get-Content -LiteralPath $Script:WlasPath -Raw
        ([regex]::Matches($text, [regex]::Escape($Script:Version))).Count | Should -Be 1
    }

    It 'is plain ASCII, so Windows PowerShell 5.1 reads it correctly without a BOM' {
        $bytes = [System.IO.File]::ReadAllBytes($Script:WlasPath)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }
}
