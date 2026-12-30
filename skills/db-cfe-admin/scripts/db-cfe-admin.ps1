[CmdletBinding(PositionalBinding=$false)]
param(


    [Parameter(Mandatory=$false)]
    [string]$Command,

    [Parameter(Mandatory=$false)]
    [string]$V8Path,

    [Parameter(Mandatory=$false)]
    [string]$InfoBasePath,

    [Parameter(Mandatory=$false)]
    [string]$InfoBaseServer,

    [Parameter(Mandatory=$false)]
    [string]$InfoBaseRef,

    [Parameter(Mandatory=$false)]
    [string]$UserName,

    [Parameter(Mandatory=$false)]
    [string]$Password,

    [Parameter(Mandatory=$false)]
    [string]$Name,

    [Parameter(Mandatory=$false)]
    [switch]$All,

    [Parameter(Mandatory=$false)]
    [string]$Checks,

    [Parameter(Mandatory=$false)]
    [string]$Context,




    [Parameter(Mandatory=$false)]
    [ValidateSet("on", "off", "yes", "no", "+", "-")]
    [string]$SafeMode,

    [Parameter(Mandatory=$false)]
    [ValidateSet("on", "off", "yes", "no", "+", "-")]
    [string]$Active,

    [Parameter(Mandatory=$false)]
    [ValidateSet("on", "off", "yes", "no", "+", "-")]
    [string]$UnsafeActionProtection,

    [Parameter(Mandatory=$false)]
    [ValidateSet("on", "off", "yes", "no", "+", "-")]
    [string]$UsedInDistributedInfobase,

    [Parameter(Mandatory=$false)]
    [ValidateSet("infobase", "data-separation")]
    [string]$Scope,

    [Parameter(Mandatory=$false)]
    [string]$SecurityProfile,

    [Parameter(Mandatory=$false)]
    [string]$RepositoryPath,

    [Parameter(Mandatory=$false)]
    [string]$RepositoryUser,

    [Parameter(Mandatory=$false)]
    [string]$RepositoryPassword,

    [Parameter(Mandatory=$false)]
    [string[]]$AdditionalV8Arguments = @(),

    [Parameter(Mandatory=$false)]
    [string[]]$AdditionalIbcmdArguments = @()
)

try {
	$utf8 = New-Object System.Text.UTF8Encoding $false
	[Console]::InputEncoding = $utf8
	[Console]::OutputEncoding = $utf8
	$OutputEncoding = $utf8
} catch {}




trap { Write-Host "Error: $($_.Exception.Message) ($($_.InvocationInfo.ScriptName):$($_.InvocationInfo.ScriptLineNumber))" -ForegroundColor Red; exit 1 }

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8



$Extension = $Name





function Find-V8Project([string]$startDir) {
	$d = $startDir
	for ($i = 0; $i -lt 20 -and $d; $i++) {
		$pj = Join-Path $d ".v8-project.json"
		if (Test-Path $pj) { return $pj }
		$parent = [System.IO.Path]::GetDirectoryName($d)
		if ($parent -eq $d) { break }
		$d = $parent
	}
	return $null
}
function Test-SamePath {
    param([string]$A, [string]$B)
    if (-not $A -or -not $B) { return $false }
    try {
        $na = [System.IO.Path]::GetFullPath($A).TrimEnd('\', '/')
        $nb = [System.IO.Path]::GetFullPath($B).TrimEnd('\', '/')
        return $na.Equals($nb, [System.StringComparison]::OrdinalIgnoreCase)
    } catch { return $false }
}

function Find-ProjectDatabase {

    $pf = Find-V8Project (Get-Location).Path
    if (-not $pf) { return $null }
    try { $proj = Get-Content $pf -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    if (-not $proj.databases) { return $null }
    foreach ($db in $proj.databases) {
        if ($InfoBasePath -and $db.path -and (Test-SamePath $db.path $InfoBasePath)) { return $db }
        if ($InfoBaseServer -and $InfoBaseRef -and $db.server -and $db.ref) {
            if ($db.server.Equals($InfoBaseServer, [System.StringComparison]::OrdinalIgnoreCase) -and
                $db.ref.Equals($InfoBaseRef, [System.StringComparison]::OrdinalIgnoreCase)) { return $db }
        }
    }
    return $null
}



if (-not $UserName -or -not $Password) {
    $dbRecCred = Find-ProjectDatabase
    $credFrom = @()
    if (-not $UserName) {
        if ($dbRecCred -and $dbRecCred.user) { $UserName = [string]$dbRecCred.user; $credFrom += 'user from .v8-project.json' }
        elseif ($env:V8_DB_USER) { $UserName = $env:V8_DB_USER; $credFrom += 'user from V8_DB_USER' }
    }
    if (-not $Password) {
        if ($dbRecCred -and $dbRecCred.password) { $Password = [string]$dbRecCred.password; $credFrom += 'password from .v8-project.json' }
        elseif ($env:V8_DB_PASSWORD) { $Password = $env:V8_DB_PASSWORD; $credFrom += 'password from V8_DB_PASSWORD' }
    }
    if ($credFrom.Count) { Write-Host ("Infobase credentials (" + ($credFrom -join ', ') + ") — not passed on the command line.") }
}


function Resolve-RepositorySettings {

    $dbRec = Find-ProjectDatabase
    $rec = $null
    if ($dbRec) {
        if ($Extension) {


            if ($dbRec.extensions) {
                foreach ($ext in $dbRec.extensions) {
                    if ($ext.name -and $ext.name.Equals($Extension, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $rec = $ext.repository
                        break
                    }
                }
            }
        } else {
            $rec = $dbRec.repository
        }
    }
    $path = if ($RepositoryPath) { $RepositoryPath } elseif ($rec -and $rec.path) { [string]$rec.path } else { $null }
    $user = if ($RepositoryUser) { $RepositoryUser } elseif ($rec -and $rec.user) { [string]$rec.user } else { $null }

    $pwd  = if ($RepositoryPassword) { $RepositoryPassword } elseif ($rec -and $rec.password) { [string]$rec.password } else { $null }
    return @{
        Path         = if ($path) { $path.Trim().Trim('"') } else { $null }
        User         = $user
        Password     = $pwd
        FromRegistry = [bool]($rec -and $rec.path)
        DbRecord     = $dbRec
    }
}

function Get-RepositoryArgs {

    param([hashtable]$Repo)
    $a = @()
    if (-not $Repo -or -not $Repo.Path) { return $a }
    $a += "/ConfigurationRepositoryF`"$($Repo.Path)`""
    if ($Repo.User) { $a += "/ConfigurationRepositoryN`"$($Repo.User)`"" }
    if ($Repo.Password) { $a += "/ConfigurationRepositoryP`"$($Repo.Password)`"" }
    return $a
}

function Protect-Secrets {

    param([string]$Text, [string[]]$Secrets)
    foreach ($s in $Secrets) { if ($s) { $Text = $Text.Replace($s, '***') } }
    return $Text
}

function Get-ExitAnnotation {




    param([int]$Code)
    $win = @{
        -1073741819 = "0xC0000005 (access violation)"
        -1073741515 = "0xC0000135 (missing DLL)"
        -1073740791 = "0xC0000409 (stack overrun)"
    }
    if ($win.ContainsKey($Code)) {
        return " — abnormal termination, exception $($win[$Code]); the infobase may be left in an inconsistent state; verify it before retrying"
    }
    return ""
}


$script:V8OwnedKeys = @(
    'DESIGNER', 'ENTERPRISE', 'CREATEINFOBASE', 'CONFIG',
    '/F', '/S', '/N', '/P', '/Out', '/DisableStartupDialogs',
    '/UseTemplate', '/AddToList', '/Execute', '/C', '/URL', '/UC',
    '/DumpIB', '/RestoreIB', '/DumpCfg', '/LoadCfg',
    '/DumpConfigToFiles', '/LoadConfigFromFiles', '/UpdateDBCfg',
    '/DumpExternalDataProcessorOrReportToFiles', '/LoadExternalDataProcessorOrReportFromFiles'
)





$script:V8BatchKeys = @(
    '/CheckConfig', '/CheckModules', '/CheckCanApplyConfigurationExtensions',
    '/DumpDBCfgList', '/DeleteCfg', '/UpdateCfg', '/CompareCfg', '/MergeCfg',
    '/ManageCfgSupport', '/RollbackCfg', '/ConvertFiles'
)

$script:IbcmdOwnedKeys = @(
    '--db-path', '--data', '--out', '--file', '--load', '--restore',
    '--import', '--export', '--apply', '--force', '--create-database',
    '--user', '--password'
)
$script:V8SecretKeys = @('/P', '/UC', '/WSP', '/AWSP', '/ConfigurationRepositoryP')
$script:IbcmdSecretKeys = @('--password', '--token', '--db-pwd')

function Test-ArgKeyMatch {



    param([string]$Token, [string]$Key)
    if ($Token.Length -lt $Key.Length) { return $false }
    if (-not $Token.Substring(0, $Key.Length).Equals($Key, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ($Token.Length -eq $Key.Length) { return $true }
    return -not [char]::IsLetter($Token[$Key.Length])
}

function Get-ProjectExtraArgs {

    param([string]$Name)
    $dir = (Get-Location).Path
    while ($dir) {
        $pf = Join-Path $dir ".v8-project.json"
        if (Test-Path $pf) {
            try {
                $j = Get-Content $pf -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($j.$Name) { return @($j.$Name | ForEach-Object { [string]$_ }) }
            } catch {}
            return @()
        }
        $parent = Split-Path $dir -Parent
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    return @()
}

function Assert-ExtraArgs {


    param([string[]]$ExtraArgs, [string]$Engine, [hashtable]$Hints)
    $paramName = if ($Engine -eq 'ibcmd') { '-AdditionalIbcmdArguments' } else { '-AdditionalV8Arguments' }
    $owned = if ($Engine -eq 'ibcmd') { $script:IbcmdOwnedKeys } else { $script:V8OwnedKeys }
    foreach ($tok in $ExtraArgs) {
        if ($Engine -eq 'ibcmd' -and $tok -notmatch '^-') {
            Write-Host "Error: '$tok' is a positional token — pass values as --key=value ($paramName cannot extend the ibcmd command)" -ForegroundColor Red
            exit 1
        }
        if ($Engine -ne 'ibcmd') {
            foreach ($b in $script:V8BatchKeys) {
                if (Test-ArgKeyMatch $tok $b) {
                    Write-Host "Error: $b is a batch command; passed via $paramName it would replace the skill's own operation (a command line runs only its last batch command)" -ForegroundColor Red
                    exit 1
                }
            }
        }
        foreach ($k in $owned) {
            if (Test-ArgKeyMatch $tok $k) {
                $hint = ''
                if ($Hints -and $Hints.ContainsKey($k)) { $hint = " (use $($Hints[$k]))" }
                Write-Host "Error: $k is controlled by the skill and cannot be passed via $paramName$hint" -ForegroundColor Red
                exit 1
            }
        }
    }
}

function Resolve-ExtraArgs {



    param([string]$Engine, [string[]]$V8Extra, [string[]]$IbcmdExtra, [hashtable]$Hints)




    $V8Extra = @($V8Extra | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
    $IbcmdExtra = @($IbcmdExtra | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
    if ($Engine -eq 'ibcmd' -and $V8Extra.Count -gt 0) {
        Write-Host "Error: -AdditionalV8Arguments applies to 1cv8 only; the selected engine is ibcmd (use -AdditionalIbcmdArguments)" -ForegroundColor Red
        exit 1
    }
    if ($Engine -ne 'ibcmd' -and $IbcmdExtra.Count -gt 0) {
        Write-Host "Error: -AdditionalIbcmdArguments applies to ibcmd only; the selected engine is 1cv8 (use -AdditionalV8Arguments)" -ForegroundColor Red
        exit 1
    }
    if ($Engine -eq 'ibcmd') {
        $extra = @(Get-ProjectExtraArgs 'ibcmdargs') + @($IbcmdExtra)
    } else {
        $extra = @(Get-ProjectExtraArgs 'v8args') + @($V8Extra)
    }
    if ($extra.Count -gt 0) { Assert-ExtraArgs $extra $Engine $Hints }


    return $extra
}

function Format-ArgsForDisplay {



    param([string[]]$ArgList, [string]$Engine)
    $keys = if ($Engine -eq 'ibcmd') { $script:IbcmdSecretKeys } else { $script:V8SecretKeys }
    $res = @()
    $maskNext = $false
    foreach ($tok in $ArgList) {
        if ($maskNext) { $res += '***'; $maskNext = $false; continue }
        $hit = $null
        foreach ($k in $keys) {
            if ($tok.Length -ge $k.Length -and $tok.Substring(0, $k.Length).Equals($k, [System.StringComparison]::OrdinalIgnoreCase)) { $hit = $k; break }
        }
        if (-not $hit) { $res += $tok; continue }
        if ($tok.Length -eq $hit.Length) { $res += $tok; $maskNext = $true }
        elseif ($tok[$hit.Length] -eq '=') { $res += ($hit + '=***') }
        else { $res += ($hit + '***') }
    }
    return ,$res
}

function ConvertTo-CleanPath {




    param([string]$Value, [string]$ParamName)
    if (-not $Value) { return $Value }
    $v = $Value.Trim()
    if ($v.Length -ge 2 -and $v[0] -eq $v[-1] -and ($v[0] -eq '"' -or $v[0] -eq "'")) {
        $v = $v.Substring(1, $v.Length - 2).Trim()
    }
    if ($v.Length -gt 3 -and ($v[-1] -eq '\' -or $v[-1] -eq '/')) { $v = $v.Substring(0, $v.Length - 1) }
    if ($v.Contains('"')) {
        Write-Host "Error: $ParamName contains a quote character: $Value" -ForegroundColor Red
        exit 1
    }
    return $v
}

$V8Path = ConvertTo-CleanPath $V8Path '-V8Path'
$InfoBasePath = ConvertTo-CleanPath $InfoBasePath '-InfoBasePath'

function Assert-InfoBaseExists {


    param([string]$Path)
    if (-not $Path) { return }
    if (-not (Test-Path (Join-Path $Path "1Cv8.1CD"))) {
        Write-Host "Error: information base not found at $Path (no 1Cv8.1CD)" -ForegroundColor Red
        exit 1
    }
}

Assert-InfoBaseExists $InfoBasePath


function Find-ProjectV8Path {


    $dbRec = Find-ProjectDatabase
    if ($dbRec -and $dbRec.v8path) { return [string]$dbRec.v8path }
    $dir = (Get-Location).Path
    while ($dir) {
        $pf = Join-Path $dir ".v8-project.json"
        if (Test-Path $pf) {
            try {
                $j = Get-Content $pf -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($j.v8path) { return [string]$j.v8path }
            } catch {}
            return $null
        }
        $parent = Split-Path $dir -Parent
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    return $null
}

if (-not $V8Path) {
    $V8Path = Find-ProjectV8Path
}
if (-not $V8Path) {
    $found = Get-ChildItem @("C:\Program Files\1cv8\*\bin\1cv8.exe", "C:\Program Files (x86)\1cv8\*\bin\1cv8.exe") -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]$_.Directory.Parent.Name } catch { [version]"0.0" } } -Descending |
        Select-Object -First 1
    if ($found) {
        $V8Path = $found.FullName
        Write-Host "Auto-selected platform $($found.Directory.Parent.Name): $V8Path" -ForegroundColor Yellow
    } else {
        Write-Host "Error: 1C executable not found. Specify -V8Path" -ForegroundColor Red
        exit 1
    }
}
if (Test-Path $V8Path -PathType Container) {
    $V8Path = Join-Path $V8Path "1cv8.exe"
}

if (-not (Test-Path $V8Path)) {
    Write-Host "Error: 1C executable not found at $V8Path" -ForegroundColor Red
    exit 1
}


function ConvertFrom-PlatformBytes {



    param([byte[]]$Bytes)
    if (-not $Bytes -or $Bytes.Length -eq 0) { return '' }
    try {
        $strict = New-Object System.Text.UTF8Encoding($false, $true)
        return $strict.GetString($Bytes)
    } catch {
        return [System.Text.Encoding]::GetEncoding(866).GetString($Bytes)
    }
}

function Invoke-PlatformProcess {









    param([string]$Exe, [string[]]$ProcArgs, [switch]$PreQuoted)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = if ($PreQuoted) {
        $ProcArgs -join ' '
    } else {
        ($ProcArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
    }
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $p.StandardInput.Close()


    $errMs = New-Object System.IO.MemoryStream
    $errTask = $p.StandardError.BaseStream.CopyToAsync($errMs)
    $outMs = New-Object System.IO.MemoryStream
    $p.StandardOutput.BaseStream.CopyTo($outMs)
    $errTask.Wait()
    $p.WaitForExit()
    $out = ConvertFrom-PlatformBytes $outMs.ToArray()
    $err = ConvertFrom-PlatformBytes $errMs.ToArray()
    if ($err) { $out += $err }
    return [pscustomobject]@{ Output = $out; ExitCode = $p.ExitCode }
}

function Write-PlatformOutput {


    param([string]$Text)
    if (-not $Text) { return }
    $t = $Text.TrimEnd()
    if (-not $t) { return }
    $limit = 65536
    if ($t.Length -gt $limit) {
        $t = "[... обрезано, показаны последние $limit символов ...]`r`n" + $t.Substring($t.Length - $limit)
    }
    Write-Host "--- Вывод платформы ---"
    Write-Host $t
    Write-Host "--- End ---"
}



$binDir = Split-Path $V8Path -Parent
$exeLeaf = Split-Path $V8Path -Leaf

$exeSuffix = [System.IO.Path]::GetExtension($V8Path)
if ($exeLeaf -match '^ibcmd') {
    $ibcmdExe = $V8Path
    $v8Exe = Join-Path $binDir ("1cv8" + $exeSuffix)
} else {
    $v8Exe = $V8Path
    $ibcmdExe = Join-Path $binDir ("ibcmd" + $exeSuffix)
}
$hasV8 = Test-Path $v8Exe
$hasIbcmd = Test-Path $ibcmdExe


$knownCommands = @('list', 'check', 'set-properties', 'delete')
$cmd = if ($Command) { $Command.Trim().ToLower() } else { '' }
if (-not $cmd) {
    Write-Host "Error: specify a command: $($knownCommands -join ' | ')" -ForegroundColor Red
    exit 1
}
if ($knownCommands -notcontains $cmd) {
    Write-Host "Error: unknown command '$Command' (expected: $($knownCommands -join ' | '))" -ForegroundColor Red
    exit 1
}



if ($PSBoundParameters.ContainsKey('Name') -and [string]::IsNullOrWhiteSpace($Name)) {
    Write-Host "Error: -Name is empty; omit it to address all extensions, or pass a name" -ForegroundColor Red
    exit 1
}
$hasName = -not [string]::IsNullOrWhiteSpace($Name)
if ($hasName) { $Name = $Name.Trim() }

if ($All -and $cmd -ne 'delete') {
    Write-Host "Error: -All applies to delete only (list and check address all extensions when -Name is omitted)" -ForegroundColor Red
    exit 1
}
if ($cmd -eq 'delete') {
    if ($hasName -and $All) {
        Write-Host "Error: -Name and -All are mutually exclusive - pass one or the other" -ForegroundColor Red
        exit 1
    }
    if (-not $hasName -and -not $All) {
        Write-Host "Error: specify -Name <extension> or -All (an omitted name never means all)" -ForegroundColor Red
        exit 1
    }
}
if ($cmd -eq 'set-properties' -and -not $hasName) {
    Write-Host "Error: set-properties needs -Name <extension>" -ForegroundColor Red
    exit 1
}


$knownChecks = @('apply', 'modules', 'config')
$checkList = @()
if ($Checks) {
    $checkList = @($Checks -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ })
    foreach ($c in $checkList) {
        if ($knownChecks -notcontains $c) {
            Write-Host "Error: unknown check '$c' (expected: $($knownChecks -join ', '))" -ForegroundColor Red
            exit 1
        }
    }
}
if ($checkList.Count -eq 0) { $checkList = @('apply', 'modules') }

$knownContexts = @('ThinClient', 'WebClient', 'MobileClient', 'MobileClientStandalone', 'MobileAppClient',
    'Server', 'MobileAppServer', 'ExternalConnection', 'ExternalConnectionServer',
    'ThickClientManagedApplication', 'ThickClientServerManagedApplication',
    'ThickClientOrdinaryApplication', 'ThickClientServerOrdinaryApplication')
$contextList = @()
if ($Context) {
    foreach ($c in @($Context -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
        $match = $knownContexts | Where-Object { $_.Equals($c, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if (-not $match) {
            Write-Host "Error: unknown context '$c' (expected: $($knownContexts -join ', '))" -ForegroundColor Red
            exit 1
        }
        $contextList += $match
    }
}
if ($Context -and $checkList.Count -gt 0 -and $checkList -notcontains 'modules') {
    Write-Host "Error: -Context applies to the syntax check - add 'modules' to -Checks" -ForegroundColor Red
    exit 1
}
if ($contextList.Count -eq 0) { $contextList = @('ThinClient', 'Server') }


$script:propRu = @{
    'safe-mode' = 'безопасный режим'
    'active' = 'активно'
    'unsafe-action-protection' = 'защита от опасных действий'
    'used-in-distributed-infobase' = 'используется в РИБ'
    'scope' = 'область действия'
    'security-profile-name' = 'профиль безопасности'
    'purpose' = 'назначение'
    'version' = 'версия'
}
function Get-PropRu {
    param([string]$Key)
    if ($script:propRu.ContainsKey($Key)) { return $script:propRu[$Key] }
    return $Key
}

function Convert-FlagValue {
    param([string]$Value)
    if (@('on', 'yes', '+') -contains $Value.ToLower()) { return 'yes' }
    return 'no'
}

$propFlags = [ordered]@{}
if ($SafeMode) { $propFlags['safe-mode'] = (Convert-FlagValue $SafeMode) }
if ($Active) { $propFlags['active'] = (Convert-FlagValue $Active) }
if ($UnsafeActionProtection) { $propFlags['unsafe-action-protection'] = (Convert-FlagValue $UnsafeActionProtection) }
if ($UsedInDistributedInfobase) { $propFlags['used-in-distributed-infobase'] = (Convert-FlagValue $UsedInDistributedInfobase) }
if ($Scope) { $propFlags['scope'] = $Scope }
if ($PSBoundParameters.ContainsKey('SecurityProfile')) { $propFlags['security-profile-name'] = $SecurityProfile }
if ($cmd -eq 'set-properties' -and $propFlags.Count -eq 0) {
    Write-Host "Error: set-properties needs at least one property (-SafeMode, -Active, -UnsafeActionProtection, -UsedInDistributedInfobase, -Scope, -SecurityProfile)" -ForegroundColor Red
    exit 1
}


if (-not $InfoBasePath -and (-not $InfoBaseServer -or -not $InfoBaseRef)) {
    Write-Host "Error: specify -InfoBasePath or -InfoBaseServer + -InfoBaseRef" -ForegroundColor Red
    exit 1
}


$argHints = @{ '/F' = '-InfoBasePath'; '/S' = '-InfoBaseServer + -InfoBaseRef'; '/N' = '-UserName'; '/P' = '-Password'; '--db-path' = '-InfoBasePath'; '--user' = '-UserName'; '--password' = '-Password' }
$v8Extra = @(Resolve-ExtraArgs '1cv8' $AdditionalV8Arguments @() $argHints)
$ibExtra = @(Resolve-ExtraArgs 'ibcmd' @() $AdditionalIbcmdArguments $argHints)
if ($AdditionalIbcmdArguments.Count -gt 0 -and @('check', 'delete') -contains $cmd) {
    Write-Host "Error: -AdditionalIbcmdArguments does not apply to '$cmd' - it runs the Designer only" -ForegroundColor Red
    exit 1
}

$script:repoSettings = Resolve-RepositorySettings
$baseLabel = if ($InfoBasePath) { $InfoBasePath } else { "$InfoBaseServer/$InfoBaseRef" }


function Invoke-Designer {
    param([string[]]$OpArgs)
    if (-not $hasV8) {
        Write-Host "Error: 1C executable not found at $v8Exe" -ForegroundColor Red
        exit 1
    }
    $tempDir = Join-Path ([IO.Path]::GetTempPath()) "db_cfe_admin_$(Get-Random)"
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    try {
        $arguments = @("DESIGNER")
        if ($InfoBaseServer -and $InfoBaseRef) {
            $arguments += "/S", "`"$InfoBaseServer/$InfoBaseRef`""
        } else {
            $arguments += "/F", "`"$InfoBasePath`""
        }
        if ($UserName) { $arguments += "/N`"$UserName`"" }
        if ($Password) { $arguments += "/P`"$Password`"" }

        $arguments += Get-RepositoryArgs $script:repoSettings
        $arguments += $OpArgs
        $outFile = Join-Path $tempDir "out.txt"
        $arguments += "/Out", "`"$outFile`""
        $arguments += "/DisableStartupDialogs"
        $arguments += $v8Extra
        Write-Host "Running: 1cv8.exe $(Protect-Secrets ((Format-ArgsForDisplay $arguments '1cv8') -join ' ') @($Password, $UserName, $script:repoSettings.Password))"
        $res = Invoke-PlatformProcess $v8Exe $arguments -PreQuoted
        $log = ''
        if (Test-Path $outFile) {
            $raw = Get-Content $outFile -Raw -ErrorAction SilentlyContinue
            if ($raw) { $log = $raw.Trim() }
        }
        return @{
            ExitCode = $res.ExitCode
            Log      = $log
            Output   = $res.Output
        }
    } finally {
        if ($tempDir -and (Test-Path $tempDir)) { Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Invoke-Ibcmd {
    param([string[]]$OpArgs)
    $arguments = @($OpArgs)
    $arguments += "--db-path=$InfoBasePath"
    if ($UserName) { $arguments += "--user=$UserName" }
    if ($Password) { $arguments += "--password=$Password" }
    $arguments += $ibExtra
    Write-Host "Running: ibcmd $(Protect-Secrets ((Format-ArgsForDisplay $arguments 'ibcmd') -join ' ') @($Password, $UserName))"
    $res = Invoke-PlatformProcess $ibcmdExe $arguments
    return @{ ExitCode = $res.ExitCode; Output = $res.Output }
}

function Write-PlatformFailure {

    param($Result, [string]$What)
    Write-Host "Error: $What (code: $($Result.ExitCode))$(Get-ExitAnnotation $Result.ExitCode)" -ForegroundColor Red
    if ($Result.Log) {
        Write-Host "--- Log ---"
        Write-Host $Result.Log
        Write-Host "--- End ---"
    }
    Write-PlatformOutput $Result.Output
}


function Get-PropertiesUnavailableReason {
    if (-not $InfoBasePath) { return "свойства читает ibcmd, а он подключается к файловой базе (--db-path)" }
    if (-not $hasIbcmd) { return "рядом с 1cv8 нет ibcmd ($ibcmdExe) - эта установка платформы его не содержит" }
    return $null
}

function ConvertFrom-IbcmdRecords {

    param([string]$Text)
    $records = @()
    $cur = [ordered]@{}
    foreach ($line in ($Text -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            if ($cur.Count -gt 0) { $records += ,$cur; $cur = [ordered]@{} }
            continue
        }
        $idx = $line.IndexOf(':')
        if ($idx -lt 0) { continue }
        $key = $line.Substring(0, $idx).Trim()
        $val = $line.Substring($idx + 1).Trim().Trim('"')
        if ($key) { $cur[$key] = $val }
    }
    if ($cur.Count -gt 0) { $records += ,$cur }
    return $records
}

function Get-ExtensionProperties {

    if (Get-PropertiesUnavailableReason) { return @{} }
    $r = Invoke-Ibcmd @('infobase', 'config', 'extension', 'list')
    if ($r.ExitCode -ne 0) { return @{} }
    $map = @{}
    foreach ($rec in (ConvertFrom-IbcmdRecords $r.Output)) {
        if ($rec['name']) { $map[[string]$rec['name']] = $rec }
    }
    return $map
}

function Get-ExtensionNames {

    $r = Invoke-Designer @('/DumpDBCfgList', '-AllExtensions')
    if ($r.ExitCode -ne 0) {
        Write-PlatformFailure $r "cannot list extensions"
        exit 1
    }
    return @($r.Log -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}


$script:flagRu = @{ 'yes' = 'да'; 'no' = 'нет' }
$script:scopeRu = @{ 'infobase' = 'Информационная база'; 'data-separation' = 'Область данных' }
$script:purposeRu = @{ 'customization' = 'Адаптация'; 'add-on' = 'Дополнение'; 'patch' = 'Исправление' }

function Format-PropValue {
    param([string]$Key, $Value)
    if ($null -eq $Value -or $Value -eq '') { return '' }
    $v = [string]$Value
    if ($Key -eq 'scope' -and $script:scopeRu.ContainsKey($v)) { return $script:scopeRu[$v] }
    if ($Key -eq 'purpose' -and $script:purposeRu.ContainsKey($v)) { return $script:purposeRu[$v] }
    if ($script:flagRu.ContainsKey($v)) { return $script:flagRu[$v] }
    return $v
}

function Get-PropCell {

    param($Record, [string]$Key)
    if (-not $Record) { return '—' }
    if ($Record[$Key]) { return (Format-PropValue $Key $Record[$Key]) }
    return ''
}

function Write-Table {
    param([string[]]$Headers, $Rows)
    $widths = @()
    for ($i = 0; $i -lt $Headers.Count; $i++) {
        $w = $Headers[$i].Length
        foreach ($row in $Rows) { if (([string]$row[$i]).Length -gt $w) { $w = ([string]$row[$i]).Length } }
        $widths += $w
    }
    $line = '  '
    for ($i = 0; $i -lt $Headers.Count; $i++) { $line += $Headers[$i].PadRight($widths[$i] + 2) }
    Write-Host $line.TrimEnd()
    foreach ($row in $Rows) {
        $l = '  '
        for ($i = 0; $i -lt $Headers.Count; $i++) { $l += ([string]$row[$i]).PadRight($widths[$i] + 2) }
        Write-Host $l.TrimEnd()
    }
}





if ($cmd -eq 'list') {
    $names = @(Get-ExtensionNames)
    if ($hasName) {
        $names = @($names | Where-Object { $_.Equals($Name, [System.StringComparison]::OrdinalIgnoreCase) })
        if ($names.Count -eq 0) {
            Write-Host "[РАСШИРЕНИЯ] $baseLabel   (0)"
            Write-Host "  расширение '$Name' в базе не найдено"
            exit 1
        }
    }
    Write-Host "[РАСШИРЕНИЯ] $baseLabel   ($($names.Count))"
    if ($names.Count -eq 0) {
        Write-Host "  расширений нет"
        exit 0
    }
    $props = Get-ExtensionProperties
    $reason = Get-PropertiesUnavailableReason
    $rows = @()
    foreach ($n in $names) {
        $rec = $props[$n]
        $rows += ,@($n,
            (Get-PropCell $rec 'purpose'),
            (Get-PropCell $rec 'active'),
            (Get-PropCell $rec 'safe-mode'),
            (Get-PropCell $rec 'unsafe-action-protection'),
            (Get-PropCell $rec 'used-in-distributed-infobase'),
            (Get-PropCell $rec 'scope'))
    }
    Write-Table @('Имя', 'Назначение', 'Активно', 'Безопасный режим', 'Защита', 'РИБ', 'Область') $rows
    if ($reason) { Write-Host "  свойства недоступны: $reason" }
    exit 0
}

if ($cmd -eq 'check') {


    $target = if ($hasName) { $Name } else { $null }
    if ($target) {
        Write-Host "[ПРОВЕРКА] $baseLabel · $target"
    } else {
        Write-Host "[ПРОВЕРКА] $baseLabel · все расширения"
    }

    $failed = 0
    $done = 0
    $rows = @()




    if ($checkList -contains 'apply') {
        $opArgs = @('/CheckCanApplyConfigurationExtensions')
        if ($target) { $opArgs += '-Extension', "`"$target`"" }
        $r = Invoke-Designer $opArgs
        $done++
        $logLines = @($r.Log -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
        if ($r.ExitCode -eq 0) {
            $rows += ,@{ Label = 'применимость'; Status = 'ОК'; Note = ''; Lines = @() }
        } elseif ($r.ExitCode -eq 1) {
            $failed++
            $rows += ,@{ Label = 'применимость'; Status = 'ОШИБКА'; Note = ''; Lines = $logLines }
        } else {
            $failed++
            $rows += ,@{ Label = 'применимость'; Status = 'СБОЙ'; Note = "код $($r.ExitCode)$(Get-ExitAnnotation $r.ExitCode)"; Lines = $logLines }
        }
    }




    $wantModules = $checkList -contains 'modules'
    $wantConfig = $checkList -contains 'config'
    if ($wantModules -or $wantConfig) {
        $opArgs = @('/CheckConfig')
        if ($wantModules) { foreach ($c in $contextList) { $opArgs += "-$c" } }
        if ($wantConfig) {
            $opArgs += '-ConfigLogIntegrity', '-IncorrectReferences', '-UnreferenceProcedures', '-HandlersExistence', '-EmptyHandlers'
        }
        if ($target) { $opArgs += '-Extension', "`"$target`"" } else { $opArgs += '-AllExtensions' }
        $r = Invoke-Designer $opArgs
        $label = if ($wantModules -and $wantConfig) { 'модули и конфигурация' } elseif ($wantModules) { 'модули' } else { 'конфигурация' }
        $done++
        $logLines = @($r.Log -split "`r?`n" | Where-Object { $_.Trim() -ne '' })
        if ($r.ExitCode -eq 0) {
            $note = if ($wantModules) { "($($contextList -join ', '))" } else { '' }
            $rows += ,@{ Label = $label; Status = 'ОК'; Note = $note; Lines = @() }
        } elseif ($r.ExitCode -eq 1 -or $r.ExitCode -eq 101) {
            $failed++
            $rows += ,@{ Label = $label; Status = 'ОШИБКА'; Note = ''; Lines = $logLines }
        } else {
            $failed++
            $rows += ,@{ Label = $label; Status = 'СБОЙ'; Note = "код $($r.ExitCode)$(Get-ExitAnnotation $r.ExitCode)"; Lines = $logLines }
        }
    }



    $w = 0
    foreach ($row in $rows) { if ($row.Label.Length -gt $w) { $w = $row.Label.Length } }
    foreach ($row in $rows) {
        $l = '  ' + $row.Label.PadRight($w + 2) + $row.Status.PadRight(9)
        if ($row.Note) { $l += $row.Note }
        Write-Host $l.TrimEnd()
        foreach ($line in $row.Lines) { Write-Host ("      " + $line.Trim()) }
    }
    if ($failed -gt 0) {
        Write-Host "Итог: провалено $failed из $done"
        exit 1
    }
    Write-Host "Итог: пройдено $done из $done"
    exit 0
}

if ($cmd -eq 'set-properties') {
    $reason = Get-PropertiesUnavailableReason
    if ($reason) {
        Write-Host "Error: cannot set properties - $reason" -ForegroundColor Red
        exit 1
    }
    $before = Get-ExtensionProperties
    if (-not $before.ContainsKey($Name)) {
        Write-Host "Error: extension '$Name' not found in the infobase" -ForegroundColor Red
        exit 1
    }
    $opArgs = @('infobase', 'config', 'extension', 'update', "--name=$Name")
    foreach ($k in $propFlags.Keys) { $opArgs += "--$k=$($propFlags[$k])" }
    $r = Invoke-Ibcmd $opArgs
    if ($r.ExitCode -ne 0) {
        Write-Host "Error: cannot set properties (code: $($r.ExitCode))$(Get-ExitAnnotation $r.ExitCode)" -ForegroundColor Red
        Write-PlatformOutput $r.Output
        exit 1
    }

    $after = Get-ExtensionProperties
    if (-not $after.ContainsKey($Name)) {
        Write-Host "Error: extension '$Name' disappeared after the update" -ForegroundColor Red
        exit 1
    }
    Write-Host "[СВОЙСТВА] $baseLabel · $Name"
    $changed = 0
    $stale = @()
    foreach ($k in $propFlags.Keys) {
        $was = Format-PropValue $k $before[$Name][$k]
        $now = Format-PropValue $k $after[$Name][$k]
        $want = Format-PropValue $k $propFlags[$k]
        if ($was -ne $now) {
            Write-Host ('  ' + (Get-PropRu $k).PadRight(30) + "$was → $now")
            $changed++
        } elseif ($now -ne $want) {
            $stale += "$(Get-PropRu $k): просили '$want', в базе осталось '$now'"
        }
    }
    if ($stale.Count -gt 0) {
        foreach ($s in $stale) { Write-Host "  $s" -ForegroundColor Yellow }
        Write-Host "Итог: изменено $changed, не применено $($stale.Count)"
        exit 1
    }
    if ($changed -eq 0) { Write-Host "  свойства уже в этом состоянии" }
    Write-Host "Итог: изменено $changed"
    exit 0
}

if ($cmd -eq 'delete') {
    $names = @(Get-ExtensionNames)
    if ($names.Count -eq 0) {
        Write-Host "[УДАЛЕНИЕ] $baseLabel"
        Write-Host "  расширений нет - удалять нечего"
        exit 0
    }
    $targets = @()
    if ($hasName) {
        $match = @($names | Where-Object { $_.Equals($Name, [System.StringComparison]::OrdinalIgnoreCase) })
        if ($match.Count -eq 0) {
            Write-Host "Error: extension '$Name' not found in the infobase" -ForegroundColor Red
            exit 1
        }
        $targets = $match
    } else {
        $targets = $names
    }
    Write-Host "[УДАЛЕНИЕ] $baseLabel   (будет удалено: $($targets.Count))"
    foreach ($t in $targets) {

        $r = Invoke-Designer @('/DeleteCfg', '-Extension', "`"$t`"")
        if ($r.ExitCode -ne 0) {
            Write-PlatformFailure $r "cannot delete extension '$t'"
            exit 1
        }
        Write-Host "  удалено: $t"
    }

    $rest = @(Get-ExtensionNames)
    foreach ($t in $targets) {
        if ($rest | Where-Object { $_.Equals($t, [System.StringComparison]::OrdinalIgnoreCase) }) {
            Write-Host "Error: platform reported success, but '$t' is still in the infobase" -ForegroundColor Red
            exit 1
        }
    }
    Write-Host "Итог: удалено $($targets.Count), осталось $($rest.Count)"
    exit 0
}
