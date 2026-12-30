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
    [string]$RepositoryPath,

    [Parameter(Mandatory=$false)]
    [string]$RepositoryUser,

    [Parameter(Mandatory=$false)]
    [string]$RepositoryPassword,

    [Parameter(Mandatory=$false)]
    [string]$Extension,

    [Parameter(Mandatory=$false)]
    [string]$Objects,

    [Parameter(Mandatory=$false)]
    [string]$ObjectsFile,

    [Parameter(Mandatory=$false)]
    [switch]$WithChildren,



    [Parameter(Mandatory=$false)]
    [switch]$All,

    [Parameter(Mandatory=$false)]
    [string]$Comment,

    [Parameter(Mandatory=$false)]
    [switch]$KeepLocked,

    [Parameter(Mandatory=$false)]
    [switch]$Force,

    [Parameter(Mandatory=$false)]
    [switch]$Revised,

    [Parameter(Mandatory=$false)]
    [string]$Version,

    [Parameter(Mandatory=$false)]
    [string]$OutputFile,


    [Parameter(Mandatory=$false)]
    [string]$NBegin,

    [Parameter(Mandatory=$false)]
    [string]$NEnd,

    [Parameter(Mandatory=$false)]
    [string]$DateBegin,

    [Parameter(Mandatory=$false)]
    [string]$DateEnd,

    [Parameter(Mandatory=$false)]
    [switch]$GroupByObject,

    [Parameter(Mandatory=$false)]
    [switch]$GroupByComment,

    [Parameter(Mandatory=$false)]
    [ValidateSet("txt", "mxl")]
    [string]$ReportFormat = "txt",


    [Parameter(Mandatory=$false)]
    [string]$NewUser,

    [Parameter(Mandatory=$false)]
    [string]$NewUserPassword,

    [Parameter(Mandatory=$false)]
    [ValidateSet("ReadOnly", "LockObjects", "ManageConfigurationVersions", "Administration")]
    [string]$Rights,

    [Parameter(Mandatory=$false)]
    [switch]$RestoreDeletedUser,

    [Parameter(Mandatory=$false)]
    [string]$SourcePath,

    [Parameter(Mandatory=$false)]
    [string]$SourceUser,

    [Parameter(Mandatory=$false)]
    [string]$SourcePassword,


    [Parameter(Mandatory=$false)]
    [switch]$NoBind,

    [Parameter(Mandatory=$false)]
    [switch]$AllowConfigurationChanges,

    [Parameter(Mandatory=$false)]
    [ValidateSet("ObjectNotEditable", "ObjectIsEditableSupportEnabled", "ObjectNotSupported")]
    [string]$ChangesAllowedRule,

    [Parameter(Mandatory=$false)]
    [ValidateSet("ObjectNotEditable", "ObjectIsEditableSupportEnabled", "ObjectNotSupported")]
    [string]$ChangesNotRecommendedRule,

    [Parameter(Mandatory=$false)]
    [switch]$ForceReplaceCfg,

    [Parameter(Mandatory=$false)]
    [switch]$ForceBindAlreadyBindedUser,

    [Parameter(Mandatory=$false)]
    [string]$Label,

    [Parameter(Mandatory=$false)]
    [ValidateSet("local", "global", "db")]
    [string]$CacheScope = "local",

    [Parameter(Mandatory=$false)]
    [string[]]$AdditionalV8Arguments = @()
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






$script:V8OwnedKeys = @(
    'DESIGNER', 'ENTERPRISE', 'CREATEINFOBASE', 'CONFIG',
    '/F', '/S', '/N', '/P', '/Out', '/DisableStartupDialogs', '/DisableStartupMessages',
    '/ConfigurationRepositoryF', '/ConfigurationRepositoryN', '/ConfigurationRepositoryP',
    '/ConfigurationRepositoryLock', '/ConfigurationRepositoryUnlock',
    '/ConfigurationRepositoryCommit', '/ConfigurationRepositoryUpdateCfg',
    '/ConfigurationRepositoryBindCfg', '/ConfigurationRepositoryUnbindCfg',
    '/ConfigurationRepositoryDumpCfg', '/ConfigurationRepositoryReport',
    '/ConfigurationRepositoryCreate', '/ConfigurationRepositoryAddUser',
    '/ConfigurationRepositoryCopyUsers', '/ConfigurationRepositorySetLabel',
    '/ConfigurationRepositoryOptimizeData', '/ConfigurationRepositoryClearCache',
    '/ConfigurationRepositoryClearLocalCache', '/ConfigurationRepositoryClearGlobalCache'
)





$script:V8BatchKeys = @(
    '/CheckConfig', '/CheckModules', '/CheckCanApplyConfigurationExtensions',
    '/DumpDBCfgList', '/DeleteCfg', '/UpdateCfg', '/CompareCfg', '/MergeCfg',
    '/ManageCfgSupport', '/RollbackCfg', '/ConvertFiles'
)

$script:IbcmdOwnedKeys = @()
$script:V8SecretKeys = @('/P', '/UC', '/WSP', '/AWSP', '/ConfigurationRepositoryP', '-Pwd')
$script:IbcmdSecretKeys = @()




$script:RepoKnownKeys = @($script:V8OwnedKeys | Where-Object { $_ -like '/ConfigurationRepository*' })

function Assert-NoTruncatedRepoKeys {
    param([string[]]$ArgList)
    foreach ($tok in $ArgList) {
        if (-not $tok.StartsWith('/ConfigurationRepository', [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $ok = $false
        foreach ($k in $script:RepoKnownKeys) { if (Test-ArgKeyMatch $tok $k) { $ok = $true; break } }
        if (-not $ok) {
            Write-Host "Error: unknown configuration repository key '$tok' — the platform would open the Designer interactively and hang instead of failing" -ForegroundColor Red
            exit 1
        }
    }
}

function Resolve-ExtraArgs {

    param([string[]]$V8Extra, [hashtable]$Hints)



    $V8Extra = @($V8Extra | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
    $extra = @(Get-ProjectExtraArgs 'v8args') + @($V8Extra)
    if ($extra.Count -gt 0) {
        Assert-ExtraArgs $extra '1cv8' $Hints
        Assert-NoTruncatedRepoKeys $extra
    }
    return $extra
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







$script:ConfigRootAliases = @('Конфигурация', 'Configuration')

function ConvertTo-XmlAttr {
    param([string]$Value)
    return $Value.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function Get-RequestedObjects {

    $list = @()
    if ($Objects) {
        $list += @($Objects -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    if ($ObjectsFile) {
        if (-not (Test-Path $ObjectsFile)) {
            Write-Host "Error: -ObjectsFile not found: $ObjectsFile" -ForegroundColor Red
            exit 1
        }
        $lines = [System.IO.File]::ReadAllLines($ObjectsFile, [System.Text.Encoding]::UTF8)
        $list += @($lines | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
    }
    return @($list | Select-Object -Unique)
}





$script:InlineChildKinds = @(
    'Реквизит', 'Attribute',
    'СтандартныйРеквизит', 'StandardAttribute',
    'РеквизитАдресации', 'AddressingAttribute',
    'ТабличнаяЧасть', 'TabularSection',
    'Измерение', 'Dimension',
    'Ресурс', 'Resource',
    'Графа', 'Column',
    'ЗначениеПеречисления', 'EnumValue',
    'ПризнакУчета', 'ПризнакУчёта', 'AccountingFlag',
    'ПризнакУчетаСубконто', 'ПризнакУчётаСубконто', 'ExtDimensionAccountingFlag'
)

function Resolve-LockableObjects {


    param([string[]]$Names)
    $out = New-Object System.Collections.Generic.List[string]
    $notes = New-Object System.Collections.Generic.List[string]
    foreach ($n in $Names) {
        $segs = $n -split '\.'
        $resolved = $n
        if ($segs.Count -ge 3 -and $script:InlineChildKinds -contains $segs[2]) {
            $resolved = "$($segs[0]).$($segs[1])"
            $notes.Add("$n -> $resolved")
        }
        if (-not $out.Contains($resolved)) { $out.Add($resolved) }
    }
    if ($notes.Count -gt 0) {
        Write-Host "[note] части объекта отдельно не захватываются — взят объект-владелец:" -ForegroundColor Yellow
        foreach ($x in $notes) { Write-Host "  $x" -ForegroundColor Yellow }
    }
    return $out.ToArray()
}

function New-ObjectsListXml {

    param([string[]]$Names, [string]$Path)
    $child = if ($WithChildren) { 'true' } else { 'false' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<Objects xmlns="http://v8.1c.ru/8.3/config/objects" version="1.0">')
    foreach ($n in $Names) {
        if ($script:ConfigRootAliases -contains $n) {


            [void]$sb.AppendLine("    <Configuration includeChildObjects=`"$child`"/>")
            continue
        }
        $esc = ConvertTo-XmlAttr $n
        $isSubsystem = $n -match '^(Подсистема|Subsystem)\.'
        if ($isSubsystem -and $WithChildren) {


            [void]$sb.AppendLine("    <Object fullName=`"$esc`" includeChildObjects=`"true`">")
            [void]$sb.AppendLine("        <Subsystem includeObjectsFromSubordinateSubsystems=`"true`"/>")
            [void]$sb.AppendLine("    </Object>")
        } else {
            [void]$sb.AppendLine("    <Object fullName=`"$esc`" includeChildObjects=`"$child`"/>")
        }
    }
    [void]$sb.AppendLine('</Objects>')
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($Path, $sb.ToString(), $utf8Bom)
    return $Path
}




function Read-RepoLog {
    param([string]$LogText)
    $r = @{
        Locked = @(); LockedByOther = @(); Received = @(); Committed = @()
        Unchanged = @(); Unlocked = @(); NotLocked = @(); Modified = @(); Missing = @()
        HasOperationBlock = $false; Raw = $LogText
    }
    if (-not $LogText) { return $r }
    $inMissing = $false
    foreach ($rawLine in ($LogText -split "`r?`n")) {
        $line = $rawLine.Trim()
        if (-not $line) { $inMissing = $false; continue }
        if ($line -match '^-+\s*Начало операции с хранилищем') { $r.HasOperationBlock = $true; $inMissing = $false; continue }
        if ($line -match '^-+\s*Операция с хранилищем') { $inMissing = $false; continue }
        if ($line -match '^Объекты, отсутствующие в обеих конфигурациях') { $inMissing = $true; continue }
        if ($inMissing) { $r.Missing += $line; continue }
        if ($line -match '^Объект захвачен для редактирования другим пользователем:\s*(.+?)\s*\((.+?)\)\s*$') {
            $r.LockedByOther += [pscustomobject]@{ Name = $Matches[1]; Holder = $Matches[2] }
        }
        elseif ($line -match '^Объект захвачен для редактирования:\s*(.+)$') { $r.Locked += $Matches[1].Trim() }
        elseif ($line -match '^Объект получен из хранилища:\s*(.+)$')        { $r.Received += $Matches[1].Trim() }
        elseif ($line -match '^Объект помещен в хранилище:\s*(.+)$')         { $r.Committed += $Matches[1].Trim() }
        elseif ($line -match '^Объект не был изменен:\s*(.+)$')              { $r.Unchanged += $Matches[1].Trim() }
        elseif ($line -match '^Захват объекта отменен:\s*(.+)$')             { $r.Unlocked += $Matches[1].Trim() }
        elseif ($line -match '^Объект не захвачен для редактирования:\s*(.+)$') { $r.NotLocked += $Matches[1].Trim() }
        elseif ($line -match "^Объект '(.+?)' был изменен")                  { $r.Modified += $Matches[1] }
    }
    return $r
}





function Get-OwnerObjects {
    param([string[]]$Names)
    $owners = New-Object System.Collections.Generic.List[string]
    foreach ($n in $Names) {
        $parts = $n -split '\.'
        if ($parts.Count -eq 1) { continue }
        $owner = if ($parts.Count -gt 2) { "$($parts[0]).$($parts[1])" } else { $n }
        if (-not $owners.Contains($owner)) { $owners.Add($owner) }
    }
    return @($owners)
}

function Write-ReceivedWarning {
    param([string[]]$Received)
    if (-not $Received -or $Received.Count -eq 0) { return }
    Write-Host ""
    Write-Host "[warning] локальная конфигурация изменена, получено объектов из хранилища: $($Received.Count)" -ForegroundColor Yellow
    $recvLimit = [Math]::Min($Received.Count, $script:ListLimit)
    foreach ($n in $Received[0..($recvLimit - 1)]) { Write-Host "  $n" -ForegroundColor Yellow }
    if ($Received.Count -gt $script:ListLimit) {
        Write-Host "  … и ещё $($Received.Count - $script:ListLimit)" -ForegroundColor Yellow
    }
    $owners = Get-OwnerObjects $Received
    $hasRoot = @($Received | Where-Object { ($_ -split '\.').Count -eq 1 }).Count -gt 0
    if ($owners.Count -gt 0) {
        $listPath = Join-Path ([IO.Path]::GetTempPath()) "db-repo-received-$(Get-Random).txt"
        $utf8Bom = New-Object System.Text.UTF8Encoding($true)
        [System.IO.File]::WriteAllLines($listPath, $owners, $utf8Bom)
        Write-Host "Исходники в проекте устарели по этим объектам. Перевыгрузите их ПЕРЕД правкой," -ForegroundColor Yellow
        Write-Host "иначе частичная загрузка старых исходников молча откатит чужие изменения:" -ForegroundColor Yellow
        Write-Host "  /db-dump-xml <база> <каталог> -Mode Partial -ObjectsFile `"$listPath`""
    }
    if ($hasRoot) {
        Write-Host "Получен корень конфигурации — по имени он частично не выгружается," -ForegroundColor Yellow
        Write-Host "используйте /db-dump-xml -Mode Changes." -ForegroundColor Yellow
    }
}




$script:CommandKeys = @{
    'lock'        = '/ConfigurationRepositoryLock'
    'unlock'      = '/ConfigurationRepositoryUnlock'
    'commit'      = '/ConfigurationRepositoryCommit'
    'update'      = '/ConfigurationRepositoryUpdateCfg'
    'connect'     = '/ConfigurationRepositoryBindCfg'
    'disconnect'  = '/ConfigurationRepositoryUnbindCfg'
    'report'      = '/ConfigurationRepositoryReport'
    'dump-cfg'    = '/ConfigurationRepositoryDumpCfg'
    'create'      = '/ConfigurationRepositoryCreate'
    'add-user'    = '/ConfigurationRepositoryAddUser'
    'copy-users'  = '/ConfigurationRepositoryCopyUsers'
    'set-label'   = '/ConfigurationRepositorySetLabel'
    'optimize'    = '/ConfigurationRepositoryOptimizeData'
    'clear-cache' = '/ConfigurationRepositoryClearCache'
}


$script:CommandAliases = @{
    'capture' = 'lock'; 'захватить' = 'lock'
    'release' = 'unlock'; 'отменить-захват' = 'unlock'
    'put' = 'commit'; 'поместить' = 'commit'
    'pull' = 'update'; 'получить' = 'update'; 'update-cfg' = 'update'
    'bind' = 'connect'
    'dumpcfg' = 'dump-cfg'; 'dump' = 'dump-cfg'
    'adduser' = 'add-user'; 'copyusers' = 'copy-users'; 'setlabel' = 'set-label'
    'clearcache' = 'clear-cache'; 'optimize-data' = 'optimize'
}

function Resolve-Command {
    param([string]$Raw)
    $c = $Raw.Trim().ToLowerInvariant()


    if ($c -eq 'unbind') {
        Write-Host "Error: 'unbind' is ambiguous — did you mean 'unlock' (release captured objects) or 'disconnect' (detach the base from the repository)?" -ForegroundColor Red
        exit 1
    }
    if ($script:CommandAliases.ContainsKey($c)) { $c = $script:CommandAliases[$c] }
    if (-not $script:CommandKeys.ContainsKey($c)) {
        Write-Host "Error: unknown command '$Raw'. Known: $(($script:CommandKeys.Keys | Sort-Object) -join ', ')" -ForegroundColor Red
        exit 1
    }
    return $c
}






function Get-ObjectKey {






    param([string]$Name)
    $segs = $Name -split '\.'
    $own = @()
    for ($i = 1; $i -lt $segs.Count; $i += 2) { $own += $segs[$i] }
    if ($own.Count -eq 0) { $own = @($segs[0]) }
    return ($own -join '.').ToLowerInvariant()
}



$script:ListLimit = 20

function Save-ObjectList {
    param([string[]]$Names, [string]$Key)
    if (-not $Key) { $Key = 'objects' }
    $path = Join-Path ([IO.Path]::GetTempPath()) "db-repo-$Key-$(Get-Random).txt"
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllLines($path, $Names, $utf8Bom)
    return $path
}

function Write-RepoObjects {
    param([string]$Title, [string[]]$Names, [string]$Color = 'Green', [string]$FileKey = 'objects')
    if (-not $Names -or $Names.Count -eq 0) { return }
    Write-Host "$Title ($($Names.Count)):" -ForegroundColor $Color
    $limit = [Math]::Min($Names.Count, $script:ListLimit)
    foreach ($n in $Names[0..($limit - 1)]) { Write-Host "  $n" }
    if ($Names.Count -gt $script:ListLimit) {
        $path = Save-ObjectList $Names $FileKey
        Write-Host "  … и ещё $($Names.Count - $script:ListLimit); полный список: $path" -ForegroundColor Yellow
    }
}

function Write-RepoVerdict {
    param([string]$Cmd, [hashtable]$Log, [int]$PlatformExit, [string[]]$Requested = @())

    if ($Log.Missing.Count -gt 0) {
        Write-Host "Error: objects not found in the configuration:" -ForegroundColor Red
        $missLimit = [Math]::Min($Log.Missing.Count, $script:ListLimit)
        foreach ($n in $Log.Missing[0..($missLimit - 1)]) { Write-Host "  $n" -ForegroundColor Red }
        if ($Log.Missing.Count -gt $script:ListLimit) {
            Write-Host "  … и ещё $($Log.Missing.Count - $script:ListLimit); полный список: $(Save-ObjectList $Log.Missing 'missing')" -ForegroundColor Red
        }
        Write-Host "Возможные причины:" -ForegroundColor Yellow
        Write-Host "  - опечатка в имени. Принимаются обе формы: Справочник.Номенклатура и Catalog.Номенклатура" -ForegroundColor Yellow
        Write-Host "  - база отстала от хранилища, объект появился позже — выполните /db-repo update" -ForegroundColor Yellow
        Write-Host "  - это не объект хранилища: реквизиты, табличные части, измерения и ресурсы" -ForegroundColor Yellow
        Write-Host "    отдельно не захватываются — указывайте объект-владельца" -ForegroundColor Yellow
        return 1
    }

    switch ($Cmd) {
        'lock' {


            Write-RepoObjects "Захвачено" $Log.Locked 'Green' 'locked'
            if ($Log.LockedByOther.Count -gt 0) {
                Write-Host "Не удалось захватить ($($Log.LockedByOther.Count)):" -ForegroundColor Yellow
                $blockedLimit = [Math]::Min($Log.LockedByOther.Count, $script:ListLimit)
                foreach ($o in $Log.LockedByOther[0..($blockedLimit - 1)]) { Write-Host "  $($o.Name) — держит $($o.Holder)" -ForegroundColor Yellow }
                if ($Log.LockedByOther.Count -gt $script:ListLimit) {
                    $blockedPath = Save-ObjectList @($Log.LockedByOther | ForEach-Object { "$($_.Name) — $($_.Holder)" }) 'blocked'
                    Write-Host "  … и ещё $($Log.LockedByOther.Count - $script:ListLimit); полный список: $blockedPath" -ForegroundColor Yellow
                }
            }
            if ($Log.Locked.Count -eq 0 -and $Log.LockedByOther.Count -gt 0) {



                $blockedKeys = @($Log.LockedByOther | ForEach-Object { Get-ObjectKey $_.Name })
                $requestedKeys = @($Requested | ForEach-Object { Get-ObjectKey $_ })
                $allBlocked = ($requestedKeys.Count -eq 0) -or
                    (@($requestedKeys | Where-Object { $blockedKeys -notcontains $_ }).Count -eq 0)
                if ($allBlocked) {
                    Write-Host "Захват не выполнен: все запрошенные объекты заняты." -ForegroundColor Red
                    Write-ReceivedWarning $Log.Received
                    return 1
                }
                Write-Host "[warning] часть запрошенного занята другими; остальное уже было захвачено вами." -ForegroundColor Yellow
                Write-Host "          Захваченное можно править: код возврата 0 именно поэтому." -ForegroundColor Yellow
                Write-ReceivedWarning $Log.Received
                return 0
            }
            if ($Log.Locked.Count -eq 0 -and $PlatformExit -eq 0) {

                Write-Host "Объекты уже захвачены вами — изменений не потребовалось." -ForegroundColor Green
                Write-ReceivedWarning $Log.Received
                return 0
            }
            if ($Log.Locked.Count -eq 0) {
                Write-Host "Захват не выполнен (код $PlatformExit)$(Get-ExitAnnotation $PlatformExit)" -ForegroundColor Red
                Write-ReceivedWarning $Log.Received
                return 1
            }
            if ($Log.LockedByOther.Count -gt 0) {
                Write-Host "[warning] захват выполнен частично — перечисленные выше объекты остались у других пользователей." -ForegroundColor Yellow
                Write-Host "          Захваченное можно править: код возврата 0 именно поэтому." -ForegroundColor Yellow
                Write-ReceivedWarning $Log.Received
                return 0
            }
            Write-ReceivedWarning $Log.Received
            return $PlatformExit
        }
        'unlock' {

            if ($PlatformExit -ne 0) {
                if ($Log.Modified.Count -gt 0) {
                    Write-Host "Отмена захвата не выполнена: у объектов есть локальные изменения ($($Log.Modified.Count)):" -ForegroundColor Red
                    $modLimit = [Math]::Min($Log.Modified.Count, $script:ListLimit)
                    foreach ($n in $Log.Modified[0..($modLimit - 1)]) { Write-Host "  $n" -ForegroundColor Red }
                    if ($Log.Modified.Count -gt $script:ListLimit) {
                        Write-Host "  … и ещё $($Log.Modified.Count - $script:ListLimit); полный список: $(Save-ObjectList $Log.Modified 'modified')" -ForegroundColor Red
                    }
                    Write-Host "Поместите их (/db-repo commit) либо откажитесь от них: -Force перезапишет объекты версией из хранилища." -ForegroundColor Yellow
                } else {
                    Write-Host "Отмена захвата не выполнена (код $PlatformExit)$(Get-ExitAnnotation $PlatformExit)" -ForegroundColor Red
                }
                return 1
            }
            Write-RepoObjects "Захват отменён" $Log.Unlocked 'Green' 'unlocked'
            Write-RepoObjects "Не были захвачены — снимать нечего" $Log.NotLocked 'Yellow' 'not-locked'
            if ($Log.Unlocked.Count -eq 0) { Write-Host "Изменений не потребовалось." -ForegroundColor Green }
            Write-ReceivedWarning $Log.Received
            return 0
        }
        'commit' {
            if ($PlatformExit -ne 0) {


                Write-Host "Помещение не выполнено (код $PlatformExit)$(Get-ExitAnnotation $PlatformExit)" -ForegroundColor Red
                Write-Host "Платформа не называет причину. Проверьте:" -ForegroundColor Yellow
                Write-Host "  - захвачен ли объект вами: /db-repo lock" -ForegroundColor Yellow
                Write-Host "  - не держит ли его другой пользователь" -ForegroundColor Yellow
                Write-Host "  - есть ли у пользователя хранилища право на помещение" -ForegroundColor Yellow
                return 1
            }
            Write-RepoObjects "Помещено в хранилище" $Log.Committed 'Green' 'committed'
            Write-RepoObjects "Без изменений — не помещались" $Log.Unchanged 'Yellow' 'unchanged'
            if ($Log.Committed.Count -eq 0) {
                Write-Host "Новая версия в хранилище НЕ создана: помещать было нечего." -ForegroundColor Yellow
            }
            return 0
        }
        'update' {
            if ($PlatformExit -ne 0) {
                Write-Host "Получение изменений не выполнено (код $PlatformExit)$(Get-ExitAnnotation $PlatformExit)" -ForegroundColor Red
                return 1
            }
            if (-not $Log.HasOperationBlock) {



                Write-Host "Error: the platform reported success but printed no repository operation block." -ForegroundColor Red
                Write-Host "       Похоже, база НЕ подключена к хранилищу — в этом случае команда заменяет" -ForegroundColor Red
                Write-Host "       всю конфигурацию базы содержимым хранилища. Проверьте состояние базы." -ForegroundColor Red
                return 1
            }
            Write-RepoObjects "Получено из хранилища" $Log.Received 'Green' 'received'
            if ($Log.Received.Count -eq 0) {
                Write-Host "Изменений в хранилище нет — конфигурация уже актуальна." -ForegroundColor Green
                return 0
            }
            Write-ReceivedWarning $Log.Received
            return 0
        }
        default {
            if ($PlatformExit -ne 0) {
                Write-Host "Команда '$Cmd' завершилась с ошибкой (код $PlatformExit)$(Get-ExitAnnotation $PlatformExit)" -ForegroundColor Red


                if ($Log.Raw -match 'связанная с данным хранилищем') {
                    Write-Host "[hint] за этим пользователем хранилища уже числится другая база." -ForegroundColor Yellow
                    Write-Host "       Подключить всё равно — -ForceBindAlreadyBindedUser." -ForegroundColor Yellow
                }
                if ($Log.Raw -match 'Конфигурация не пустая') {
                    Write-Host "[hint] в базе уже есть конфигурация. Замена её конфигурацией из хранилища —" -ForegroundColor Yellow
                    Write-Host "       -ForceReplaceCfg. Операция необратима: спросите подтверждение у пользователя." -ForegroundColor Yellow
                    Write-Host "       Если база уже была подключена, понадобится ещё -ForceBindAlreadyBindedUser." -ForegroundColor Yellow
                }
                return 1
            }
            Write-Host "Команда '$Cmd' выполнена." -ForegroundColor Green
            if ($Cmd -eq 'report' -and $ReportFormat -eq 'txt' -and (Test-Path $OutputFile)) {
                $txt = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($OutputFile))
                if ($txt.Length -gt 0 -and $txt[0] -eq [char]0xFEFF) { $txt = $txt.Substring(1) }
                $lines = @($txt.TrimEnd() -split "`r?`n")



                if ($lines.Count -le 100) {
                    Write-Host "--- $OutputFile ---"
                    Write-Host ($lines -join [Environment]::NewLine)
                    Write-Host "--- End ---"
                } else {
                    Write-Host "Отчёт не печатается целиком (строк: $($lines.Count)): $OutputFile" -ForegroundColor Yellow
                    Write-Host "Сузьте выборку: -NBegin -1 (только последняя версия), -NBegin/-NEnd (диапазон)," -ForegroundColor Yellow
                    Write-Host "-DateBegin/-DateEnd (период), -GroupByObject (сводка по объектам)." -ForegroundColor Yellow
                }
            }
            return 0
        }
    }
}



if (-not $Command) {
    Write-Host "Error: -Command is required. Known: $(($script:CommandKeys.Keys | Sort-Object) -join ', ')" -ForegroundColor Red
    exit 1
}
$cmd = Resolve-Command $Command

if (-not $InfoBasePath -and -not ($InfoBaseServer -and $InfoBaseRef)) {
    Write-Host "Error: specify -InfoBasePath, or -InfoBaseServer together with -InfoBaseRef" -ForegroundColor Red
    exit 1
}

$repo = Resolve-RepositorySettings
if (-not $repo.Path) {
    if ($Extension) {
        Write-Host "Error: repository path for extension '$Extension' is unknown — add extensions[].repository to the database record in .v8-project.json, or pass -RepositoryPath" -ForegroundColor Red
        Write-Host "       Note: an extension has its OWN repository with its own path." -ForegroundColor Yellow
    } else {
        Write-Host "Error: repository path is unknown — add repository to the database record in .v8-project.json, or pass -RepositoryPath" -ForegroundColor Red
    }
    exit 1
}





if ($cmd -eq 'update' -and -not $repo.FromRegistry -and -not $RepositoryPath) {
    Write-Host "Error: the database record in .v8-project.json declares no repository — refusing to run update" -ForegroundColor Red
    Write-Host "       On a base NOT bound to a repository this command silently REPLACES the whole configuration" -ForegroundColor Yellow
    Write-Host "       with the repository content and still reports success." -ForegroundColor Yellow
    exit 1
}

$objectAware = @('lock', 'unlock', 'commit', 'update')
$requested = @(Resolve-LockableObjects (Get-RequestedObjects))
if ($requested.Count -gt 0 -and $objectAware -notcontains $cmd) {
    Write-Host "Error: -Objects/-ObjectsFile does not apply to '$cmd'" -ForegroundColor Red
    exit 1
}




$wholeConfigAware = @('lock', 'unlock', 'commit')
if ($All -and $requested.Count -gt 0) {
    Write-Host "Error: -All (whole configuration) contradicts -Objects/-ObjectsFile — pick one" -ForegroundColor Red
    exit 1
}
if ($wholeConfigAware -contains $cmd -and $requested.Count -eq 0 -and -not $All) {
    Write-Host "Error: '$cmd' without -Objects would affect the WHOLE configuration." -ForegroundColor Red
    Write-Host "       Укажите объекты: -Objects `"Справочник.Номенклатура`"" -ForegroundColor Yellow
    Write-Host "       Это и нужно — подтвердите явно: -All" -ForegroundColor Yellow
    exit 1
}

if ($WithChildren) {
    $rootAsked = @($requested | Where-Object { $script:ConfigRootAliases -contains $_ })
    if ($rootAsked.Count -gt 0) {
        Write-Host "Error: '$($rootAsked[0])' with -WithChildren means the WHOLE configuration, not just its root." -ForegroundColor Red
        Write-Host "       Нужен только корень (чтобы добавить или удалить объект) — уберите -WithChildren." -ForegroundColor Yellow
        Write-Host "       Нужна вся конфигурация — вызовите с -All вместо -Objects." -ForegroundColor Yellow
        exit 1
    }
}

switch ($cmd) {
    'report'     {

        if (-not $OutputFile) { $OutputFile = Join-Path ([IO.Path]::GetTempPath()) "db-repo-report-$(Get-Random).$ReportFormat" }
    }
    'dump-cfg'   { if (-not $OutputFile) { Write-Host "Error: -OutputFile (path to the .cf file) is required for dump-cfg" -ForegroundColor Red; exit 1 } }
    'add-user'   { if (-not $NewUser -or -not $Rights) { Write-Host "Error: -NewUser and -Rights are required for add-user" -ForegroundColor Red; exit 1 } }
    'copy-users' { if (-not $SourcePath -or -not $SourceUser) { Write-Host "Error: -SourcePath and -SourceUser are required for copy-users" -ForegroundColor Red; exit 1 } }
    'set-label'  { if (-not $Label) { Write-Host "Error: -Label is required for set-label" -ForegroundColor Red; exit 1 } }
}

$extraArgs = @(Resolve-ExtraArgs $AdditionalV8Arguments @{})

$tempDir = Join-Path ([IO.Path]::GetTempPath()) "db_repo_$(Get-Random)"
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

    $arguments += Get-RepositoryArgs $repo


    $key = $script:CommandKeys[$cmd]
    if ($cmd -eq 'clear-cache') {
        $key = switch ($CacheScope) {
            'local'  { '/ConfigurationRepositoryClearLocalCache' }
            'global' { '/ConfigurationRepositoryClearGlobalCache' }
            'db'     { '/ConfigurationRepositoryClearCache' }
        }
    }
    $arguments += $key

    if ($cmd -eq 'dump-cfg' -or $cmd -eq 'report') { $arguments += "`"$OutputFile`"" }

    $objectsXml = $null
    if ($objectAware -contains $cmd -and $requested.Count -gt 0) {
        $objectsXml = New-ObjectsListXml $requested (Join-Path $tempDir "objects.xml")
        $arguments += "-Objects", "`"$objectsXml`""
    }

    switch ($cmd) {
        'lock' {
            if ($Revised) { $arguments += "-revised" }
        }
        'unlock' {
            if ($Force) { $arguments += "-force" }
        }
        'commit' {
            if ($Comment) {

                foreach ($line in ($Comment -split "`r?`n")) { $arguments += "-comment", "`"$line`"" }
            }
            if ($KeepLocked) { $arguments += "-keepLocked" }
            if ($Force) { $arguments += "-force" }
        }
        'update' {
            if ($Version) { $arguments += "-v", $Version }
            if ($Revised) { $arguments += "-revised" }
            if ($Force) { $arguments += "-force" }
        }
        'connect' {
            if ($ForceBindAlreadyBindedUser) { $arguments += "-forceBindAlreadyBindedUser" }
            if ($ForceReplaceCfg) { $arguments += "-forceReplaceCfg" }
        }
        'disconnect' {
            if ($Force) { $arguments += "-force" }
        }
        'dump-cfg' {
            if ($Version) { $arguments += "-v", $Version }
        }
        'report' {
            if ($NBegin) { $arguments += "-NBegin", $NBegin }
            if ($NEnd) { $arguments += "-NEnd", $NEnd }
            if ($DateBegin) { $arguments += "-DateBegin", "`"$DateBegin`"" }
            if ($DateEnd) { $arguments += "-DateEnd", "`"$DateEnd`"" }
            if ($GroupByObject) { $arguments += "-GroupByObject" }
            if ($GroupByComment) { $arguments += "-GroupByComment" }
            $arguments += "-ReportFormat", $ReportFormat
        }
        'create' {
            if ($AllowConfigurationChanges) { $arguments += "-AllowConfigurationChanges" }
            if ($ChangesAllowedRule) { $arguments += "-ChangesAllowedRule", $ChangesAllowedRule }
            if ($ChangesNotRecommendedRule) { $arguments += "-ChangesNotRecommendedRule", $ChangesNotRecommendedRule }
            if ($NoBind) { $arguments += "-NoBind" }
        }
        'add-user' {
            $arguments += "-User", "`"$NewUser`""
            if ($NewUserPassword) { $arguments += "-Pwd", "`"$NewUserPassword`"" }
            $arguments += "-Rights", $Rights
            if ($RestoreDeletedUser) { $arguments += "-RestoreDeletedUser" }
        }
        'copy-users' {
            $arguments += "-Path", "`"$SourcePath`""
            $arguments += "-User", "`"$SourceUser`""
            if ($SourcePassword) { $arguments += "-Pwd", "`"$SourcePassword`"" }
            if ($RestoreDeletedUser) { $arguments += "-RestoreDeletedUser" }
        }
        'set-label' {
            if ($Version) { $arguments += "-v", $Version }
            $arguments += "-name", "`"$Label`""
            if ($Comment) {
                foreach ($line in ($Comment -split "`r?`n")) { $arguments += "-comment", "`"$line`"" }
            }
        }
    }

    if ($Extension) { $arguments += "-Extension", "`"$Extension`"" }

    $logFile = Join-Path $tempDir "repo_log.txt"
    $arguments += "/Out", "`"$logFile`""
    $arguments += "/DisableStartupDialogs"
    $arguments += "/DisableStartupMessages"
    $arguments += $extraArgs

    $secrets = @($Password, $repo.Password, $NewUserPassword, $SourcePassword)
    Write-Host "Running: 1cv8.exe $(Protect-Secrets ((Format-ArgsForDisplay $arguments '1cv8') -join ' ') $secrets)"
    $proc = Invoke-PlatformProcess $V8Path $arguments -PreQuoted
    $exitCode = $proc.ExitCode

    $logText = ''
    if (Test-Path $logFile) {

        $logText = [System.Text.Encoding]::UTF8.GetString([System.IO.File]::ReadAllBytes($logFile))
        if ($logText.Length -gt 0 -and $logText[0] -eq [char]0xFEFF) { $logText = $logText.Substring(1) }
    }
    $log = Read-RepoLog $logText
    $verdict = Write-RepoVerdict $cmd $log $exitCode $requested

    if ($verdict -ne 0 -and $logText.Trim()) {


        $logLines = @($logText.TrimEnd() -split "`r?`n")
        $logLimit = 200
        Write-Host "--- Log ---"
        if ($logLines.Count -gt $logLimit) {
            Write-Host "[... показаны последние $logLimit строк из $($logLines.Count) ...]"
            $logLines = $logLines[($logLines.Count - $logLimit)..($logLines.Count - 1)]
        }
        Write-Host ($logLines -join [Environment]::NewLine)
        Write-Host "--- End ---"
    }




    if ($verdict -ne 0 -and $logText -match 'Соединение с хранилищем конфигурации не установлено') {
        if ($repo.Path -match '^tcp://') {
            Write-Host "[hint] сервер хранилища недоступен по адресу $($repo.Path)." -ForegroundColor Yellow
            Write-Host "       Проверьте, запущен ли сервер хранилища и верен ли порт (по умолчанию 1542)." -ForegroundColor Yellow
        } elseif ($repo.Path -match '^https?://') {
            Write-Host "[hint] хранилище недоступно по адресу $($repo.Path)." -ForegroundColor Yellow
            Write-Host "       Проверьте веб-сервер и публикацию хранилища." -ForegroundColor Yellow
        } else {
            Write-Host "[hint] хранилище недоступно по пути $($repo.Path) — проверьте путь и реквизиты." -ForegroundColor Yellow
        }
    }


    if ($verdict -eq 0 -and @('create', 'connect') -contains $cmd -and $RepositoryPath) {

        $jsonPath = $repo.Path -replace '\\', '\\'
        Write-Host ""
        Write-Host "[note] допишите хранилище в запись базы в .v8-project.json (см. /db-list):" -ForegroundColor Yellow
        if ($Extension) {
            Write-Host "  `"extensions`": [ { `"name`": `"$Extension`", `"repository`": { `"path`": `"$jsonPath`", `"user`": `"$($repo.User)`", `"password`": `"<пароль>`" } } ]"
        } else {
            Write-Host "  `"repository`": { `"path`": `"$jsonPath`", `"user`": `"$($repo.User)`", `"password`": `"<пароль>`" }"
        }
    }
    Write-PlatformOutput $proc.Output
    exit $verdict

} finally {
    if ($tempDir -and (Test-Path $tempDir)) {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
