[CmdletBinding(PositionalBinding=$false)]
param(
	[Parameter(Mandatory)]
	[Alias('Path')]
	[string]$TemplatePath,

	[string]$OutputPath
)

try {
	$utf8 = New-Object System.Text.UTF8Encoding $false
	[Console]::InputEncoding = $utf8
	[Console]::OutputEncoding = $utf8
	$OutputEncoding = $utf8
} catch {}

$ErrorActionPreference = "Stop"








function ConvertFrom-JsonInput([string]$text, [string]$source, [string]$expected, [switch]$Inline) {
	try {


		if ([string]::IsNullOrWhiteSpace($text)) { throw 'input is empty' }
		$parsed = $text | ConvertFrom-Json
	} catch {
		$what = if ($expected) { "$source expects $expected" } else { "Invalid JSON in $source" }
		if ($Inline) {
			$got = ($text -replace '\s+', ' ').Trim()
			$label = 'got'
			if (-not $got) { $got = '(empty)' }
			elseif ($got.Length -gt 60) { $label = 'got (first 60 chars)'; $got = $got.Substring(0, 60) }
			$what = "${what}, ${label}: ${got}"
		}
		[Console]::Error.WriteLine("[ERROR] ${what} ($($_.Exception.Message))")
		exit 1
	}
	Write-Output -NoEnumerate $parsed
}






function Read-JsonInputFile([string]$path) {



	if (-not (Test-Path -LiteralPath $path)) {
		[Console]::Error.WriteLine("[ERROR] File not found: $path")
		exit 1
	}
	if (Test-Path -LiteralPath $path -PathType Container) {
		[Console]::Error.WriteLine("[ERROR] Expected a JSON file, got a directory: $path")
		exit 1
	}
	$bytes = [System.IO.File]::ReadAllBytes($path)
	if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
		return [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
	}
	if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
		return [System.Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
	}
	if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
		return [System.Text.Encoding]::BigEndianUnicode.GetString($bytes, 2, $bytes.Length - 2)
	}
	try {
		return (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes)
	} catch {
		$detail = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
		[Console]::Error.WriteLine("[ERROR] ${path} is not valid UTF-8: ${detail} - save the file as UTF-8, or add a BOM if it is UTF-16")
		exit 1
	}
}
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8



if (-not (Test-Path $TemplatePath)) {
	Write-Error "Template not found: $TemplatePath"
	exit 1
}

$TemplatePath = (Resolve-Path $TemplatePath).Path

$xmlDoc = New-Object System.Xml.XmlDocument
$xmlDoc.PreserveWhitespace = $false
$xmlDoc.Load($TemplatePath)

$root = $xmlDoc.DocumentElement


if ($root.LocalName -ne 'DataCompositionSchema') {
	[Console]::Error.WriteLine("skd-decompile: корневой элемент <$($root.LocalName)> не <DataCompositionSchema> — это не схема СКД (возможно, табличный документ — используй /mxl-decompile).")
	exit 2
}



$NS_SCHEMA = "http://v8.1c.ru/8.1/data-composition-system/schema"
$NS_COM    = "http://v8.1c.ru/8.1/data-composition-system/common"
$NS_COR    = "http://v8.1c.ru/8.1/data-composition-system/core"
$NS_SET    = "http://v8.1c.ru/8.1/data-composition-system/settings"
$NS_AT     = "http://v8.1c.ru/8.1/data-composition-system/area-template"
$NS_V8     = "http://v8.1c.ru/8.1/data/core"
$NS_V8UI   = "http://v8.1c.ru/8.1/data/ui"
$NS_XS     = "http://www.w3.org/2001/XMLSchema"
$NS_XSI    = "http://www.w3.org/2001/XMLSchema-instance"
$NS_CFG    = "http://v8.1c.ru/8.1/data/enterprise/current-config"

$ns = New-Object System.Xml.XmlNamespaceManager($xmlDoc.NameTable)
$ns.AddNamespace("r",      $NS_SCHEMA)
$ns.AddNamespace("dcscom", $NS_COM)
$ns.AddNamespace("dcscor", $NS_COR)
$ns.AddNamespace("dcsset", $NS_SET)
$ns.AddNamespace("dcsat",  $NS_AT)
$ns.AddNamespace("v8",     $NS_V8)
$ns.AddNamespace("v8ui",   $NS_V8UI)
$ns.AddNamespace("xs",     $NS_XS)
$ns.AddNamespace("xsi",    $NS_XSI)



function Fail-Ring3 {
	param([string]$kind, [string]$loc)
	[Console]::Error.WriteLine("skd-decompile: декомпиляция не поддерживает $kind (path: $loc)")
	[Console]::Error.WriteLine("Для точечной работы с этим отчётом используй /skd-edit.")
	exit 3
}


foreach ($el in $xmlDoc.SelectNodes("//*[local-name()='item']")) {
	$xsi = $el.GetAttribute("type", "http://www.w3.org/2001/XMLSchema-instance")
	if ($xsi -match 'Picture$' -and $el.NamespaceURI -eq "http://v8.1c.ru/8.1/data-composition-system/area-template") {
		Fail-Ring3 -kind "Picture cell в шаблоне" -loc "template/.../item[@xsi:type=Picture]"
	}
}


foreach ($vt in $xmlDoc.SelectNodes("//*[local-name()='Type']")) {
	$inner = $vt.InnerText
	if ($inner -match '^v8:ValueStorage$|:ValueStorage$') {
		Fail-Ring3 -kind "параметр типа ХранилищеЗначения" -loc "valueType[v8:Type=ValueStorage]"
	}
}


foreach ($t in $xmlDoc.SelectNodes("//*[local-name()='templateCondition']")) {
	Fail-Ring3 -kind "templateCondition (вариативные шаблоны)" -loc "template/templateCondition"
}


foreach ($ns_el in $xmlDoc.SelectNodes("//*[local-name()='nestedSchema']")) {
	Fail-Ring3 -kind "nestedSchema (вложенные подсхемы)" -loc "nestedSchema"
}




if ($xmlDoc.SelectNodes("//*[local-name()='dataSet']").Count -eq 0) {
	Fail-Ring3 -kind "отчёт без dataSet (служебный шаблон-обёртка)" -loc "DataCompositionSchema/dataSet"
}



$script:warnings = @()
$script:warningCounter = 0

function Add-Warning {
	param([string]$kind, [string]$loc, [string]$detail)
	$script:warningCounter++
	$id = "W{0:D3}" -f $script:warningCounter
	$script:warnings += [ordered]@{ id = $id; kind = $kind; loc = $loc; detail = $detail }
	return $id
}

function New-Sentinel {
	param([string]$kind, [string]$loc, [string]$detail)
	$id = Add-Warning -kind $kind -loc $loc -detail $detail
	return [ordered]@{ '__unsupported__' = [ordered]@{ id = $id; kind = $kind; loc = $loc } }
}








function Convert-StringToJsonLiteral {
	param([string]$s)
	if ($null -eq $s) { return 'null' }
	$sb = New-Object System.Text.StringBuilder
	[void]$sb.Append('"')
	foreach ($ch in $s.ToCharArray()) {
		$code = [int]$ch
		if ($code -eq 0x22)     { [void]$sb.Append('\"') }
		elseif ($code -eq 0x5C) { [void]$sb.Append('\\') }
		elseif ($code -eq 0x08) { [void]$sb.Append('\b') }
		elseif ($code -eq 0x09) { [void]$sb.Append('\t') }
		elseif ($code -eq 0x0A) { [void]$sb.Append('\n') }
		elseif ($code -eq 0x0C) { [void]$sb.Append('\f') }
		elseif ($code -eq 0x0D) { [void]$sb.Append('\r') }
		elseif ($code -lt 0x20) { [void]$sb.AppendFormat('\u{0:x4}', $code) }
		else { [void]$sb.Append($ch) }
	}
	[void]$sb.Append('"')
	return $sb.ToString()
}



function Try-InlineJson {
	param($obj)
	if ($null -eq $obj) { return 'null' }
	if ($obj -is [bool]) { if ($obj) { return 'true' } else { return 'false' } }
	if ($obj -is [string]) { return (Convert-StringToJsonLiteral $obj) }
	if ($obj -is [int] -or $obj -is [long]) { return "$obj" }
	if ($obj -is [double] -or $obj -is [single] -or $obj -is [decimal]) {
		return ([System.Convert]::ToString($obj, [System.Globalization.CultureInfo]::InvariantCulture))
	}
	if ($obj -is [System.Collections.IDictionary]) {
		if ($obj.Count -eq 0) { return '{}' }
		$parts = @()
		foreach ($k in $obj.Keys) {
			$v = Try-InlineJson $obj[$k]
			if ($null -eq $v) { return $null }
			$parts += "$(Convert-StringToJsonLiteral "$k"): $v"
		}
		return '{ ' + ($parts -join ', ') + ' }'
	}
	if ($obj -is [System.Management.Automation.PSCustomObject]) {
		$props = @($obj.PSObject.Properties)
		if ($props.Count -eq 0) { return '{}' }
		$parts = @()
		foreach ($p in $props) {
			$v = Try-InlineJson $p.Value
			if ($null -eq $v) { return $null }
			$parts += "$(Convert-StringToJsonLiteral "$($p.Name)"): $v"
		}
		return '{ ' + ($parts -join ', ') + ' }'
	}
	if ($obj -is [array] -or $obj -is [System.Collections.IList]) {
		$items = @($obj)
		if ($items.Count -eq 0) { return '[]' }
		$parts = @()
		foreach ($it in $items) {
			$v = Try-InlineJson $it
			if ($null -eq $v) { return $null }
			$parts += $v
		}
		return '[' + ($parts -join ', ') + ']'
	}
	return $null
}

function ConvertTo-CompactJson {
	param($obj, [int]$depth = 0, [string]$indentUnit = '  ', [int]$lineLimit = 400)
	$indent = $indentUnit * $depth
	$childIndent = $indentUnit * ($depth + 1)

	if ($null -eq $obj) { return 'null' }
	if ($obj -is [bool]) { if ($obj) { return 'true' } else { return 'false' } }
	if ($obj -is [string]) { return (Convert-StringToJsonLiteral $obj) }
	if ($obj -is [int] -or $obj -is [long]) { return "$obj" }
	if ($obj -is [double] -or $obj -is [single] -or $obj -is [decimal]) {
		return ([System.Convert]::ToString($obj, [System.Globalization.CultureInfo]::InvariantCulture))
	}


	$isContainer = ($obj -is [System.Collections.IDictionary]) -or ($obj -is [System.Management.Automation.PSCustomObject]) -or ($obj -is [array]) -or ($obj -is [System.Collections.IList])
	if ($isContainer) {
		$inlineAttempt = Try-InlineJson $obj
		if ($null -ne $inlineAttempt -and ($indent.Length + $inlineAttempt.Length) -le $lineLimit) {
			return $inlineAttempt
		}
	}


	if ($obj -is [System.Collections.IDictionary]) {
		$keys = @($obj.Keys)
		if ($keys.Count -eq 0) { return '{}' }
		$parts = @()
		foreach ($k in $keys) {
			$val = ConvertTo-CompactJson -obj $obj[$k] -depth ($depth + 1) -indentUnit $indentUnit -lineLimit $lineLimit
			$parts += "$childIndent$(Convert-StringToJsonLiteral "$k"): $val"
		}
		return "{`n" + ($parts -join ",`n") + "`n$indent}"
	}
	if ($obj -is [System.Management.Automation.PSCustomObject]) {
		$props = @($obj.PSObject.Properties)
		if ($props.Count -eq 0) { return '{}' }
		$parts = @()
		foreach ($p in $props) {
			$val = ConvertTo-CompactJson -obj $p.Value -depth ($depth + 1) -indentUnit $indentUnit -lineLimit $lineLimit
			$parts += "$childIndent$(Convert-StringToJsonLiteral "$($p.Name)"): $val"
		}
		return "{`n" + ($parts -join ",`n") + "`n$indent}"
	}

	if ($obj -is [array] -or $obj -is [System.Collections.IList]) {
		$items = @($obj)
		if ($items.Count -eq 0) { return '[]' }
		$parts = @($items | ForEach-Object { "$childIndent$(ConvertTo-CompactJson -obj $_ -depth ($depth + 1) -indentUnit $indentUnit -lineLimit $lineLimit)" })
		return "[`n" + ($parts -join ",`n") + "`n$indent]"
	}

	return (Convert-StringToJsonLiteral "$obj")
}

function Get-Text {
	param($node, [string]$xpath)
	if (-not $node) { return $null }
	if ([string]::IsNullOrEmpty($xpath)) { return $node.InnerText }
	$n = $node.SelectSingleNode($xpath, $ns)
	if ($n) { return $n.InnerText } else { return $null }
}


function Get-MLText {
	param($node)
	if (-not $node) { return $null }
	$items = $node.SelectNodes("v8:item", $ns)
	if ($items.Count -eq 0) { return $null }
	$dict = [ordered]@{}
	foreach ($it in $items) {
		$lang = Get-Text $it "v8:lang"
		$content = Get-Text $it "v8:content"
		if ($lang) { $dict[$lang] = if ($content) { $content } else { "" } }
	}
	if ($dict.Count -eq 1 -and $dict.Contains('ru')) { return $dict['ru'] }
	return $dict
}


function Get-LocalXsiType {
	param($node)
	if (-not $node) { return $null }
	$t = $node.GetAttribute("type", $NS_XSI)
	if ($t -match ':(.+)$') { return $matches[1] }
	return $t
}


function Get-OneTypeShorthand {
	param($typeNode, $qualNumber, $qualString, $qualDate)
	$raw = $typeNode.InnerText.Trim()

	$local = $raw
	if ($raw -match '^([^:]+):(.+)$') {
		$prefix = $matches[1]
		$local  = $matches[2]

		$uri = $typeNode.GetNamespaceOfPrefix($prefix)
		if ($uri -eq $NS_CFG) {
			return $local
		}
		if ($uri -eq $NS_XS) {
			switch ($local) {
				'string'   {
					if ($qualString) {
						$len = [int](Get-Text $qualString "v8:Length")
						$allowed = Get-Text $qualString "v8:AllowedLength"
						if ($len -eq 0) { return 'string' }
						if ($allowed -eq 'Fixed') { return "string($len,fix)" }
						return "string($len)"
					}
					return 'string'
				}
				'boolean'  { return 'boolean' }
				'decimal'  {
					if ($qualNumber) {
						$d = [int](Get-Text $qualNumber "v8:Digits")
						$f = [int](Get-Text $qualNumber "v8:FractionDigits")
						$sign = Get-Text $qualNumber "v8:AllowedSign"
						$signSuf = ''
						if ($sign -eq 'Nonnegative') { $signSuf = ',nonneg' }

						if ($f -eq 0) { return "decimal($d$signSuf)" }
						if ($signSuf) { return "decimal($d,$f$signSuf)" }
						return "decimal($d,$f)"
					}
					return 'decimal'
				}
				'dateTime' {
					$frac = if ($qualDate) { Get-Text $qualDate "v8:DateFractions" } else { 'DateTime' }
					switch ($frac) {
						'Date'     { return 'date' }
						'Time'     { return 'time' }
						default    { return 'dateTime' }
					}
				}
				default    { return $local }
			}
		}
		if ($uri -eq $NS_V8) {

			return $local
		}
	}
	return $local
}


function Get-ValueTypeShorthand {
	param($valueTypeNode)
	if (-not $valueTypeNode) { return $null }
	$types = $valueTypeNode.SelectNodes("v8:Type", $ns)
	$typeSets = $valueTypeNode.SelectNodes("v8:TypeSet", $ns)
	if ($types.Count -eq 0 -and $typeSets.Count -eq 0) { return $null }
	$qualN = $valueTypeNode.SelectSingleNode("v8:NumberQualifiers", $ns)
	$qualS = $valueTypeNode.SelectSingleNode("v8:StringQualifiers", $ns)
	$qualD = $valueTypeNode.SelectSingleNode("v8:DateQualifiers", $ns)
	$shorts = @()
	foreach ($t in $types) { $shorts += (Get-OneTypeShorthand -typeNode $t -qualNumber $qualN -qualString $qualS -qualDate $qualD) }

	foreach ($ts in $typeSets) {
		$txt = $ts.InnerText
		if ($txt -match ':(.+)$') { $shorts += $matches[1] }
		else { $shorts += $txt }
	}
	if ($shorts.Count -eq 1) { return $shorts[0] }
	return ,$shorts
}





function Get-RoleInfo {
	param($roleNode, [string]$loc)
	if (-not $roleNode) { return $null }
	$tokens = @()
	$extras = [ordered]@{}
	$hasComplex = $false

	$pnNode = $roleNode.SelectSingleNode("dcscom:periodNumber", $ns)
	$ptNode = $roleNode.SelectSingleNode("dcscom:periodType", $ns)
	$periodHandled = $false
	if ($pnNode -and $ptNode -and $pnNode.InnerText -eq '1' -and $ptNode.InnerText -eq 'Main') {
		$tokens += '@period'
		$periodHandled = $true
	}
	foreach ($child in $roleNode.ChildNodes) {
		if ($child.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
		if ($child.NamespaceURI -ne $NS_COM) { $hasComplex = $true; continue }

		if ($periodHandled -and ($child.LocalName -eq 'periodNumber' -or $child.LocalName -eq 'periodType')) { continue }
		$txt = $child.InnerText
		if ($txt -eq 'true') {
			$tokens += '@' + $child.LocalName
		} elseif ($txt -eq 'false' -or -not $txt) {

		} else {

			$extras[$child.LocalName] = $txt
		}
	}
	if ($hasComplex) {
		$null = New-Sentinel -kind 'ComplexRole' -loc $loc -detail 'Роль с не-dcscom-атрибутами не сворачивается в DSL'
	}
	return [ordered]@{ tokens = $tokens; extras = $extras }
}



function Render-Role {
	param($tokens, $extras)
	$hasExtras = $extras -and $extras.Count -gt 0
	$hasTokens = $tokens -and $tokens.Count -gt 0
	if (-not $hasExtras -and -not $hasTokens) { return $null }
	if (-not $hasExtras) {

		$plain = @($tokens | ForEach-Object { $_ -replace '^@','' })
		if ($plain.Count -eq 1) { return @{ value = $plain[0]; isString = $true } }
		$withAt = @($plain | ForEach-Object { "@$_" })
		return @{ value = ($withAt -join ' '); isString = $true }
	}

	$allSimple = $true
	foreach ($v in $extras.Values) {
		if ("$v" -notmatch '^[\w\.\-]+$') { $allSimple = $false; break }
	}
	if ($allSimple) {

		$parts = @()
		foreach ($t in $tokens) { $parts += $t }
		foreach ($k in $extras.Keys) { $parts += "$k=$($extras[$k])" }
		return @{ value = ($parts -join ' '); isString = $true }
	}

	$obj = [ordered]@{}
	foreach ($t in $tokens) { $obj[($t -replace '^@','')] = $true }
	foreach ($k in $extras.Keys) { $obj[$k] = $extras[$k] }
	return @{ value = $obj; isString = $false }
}


function Get-RestrictionTokens {
	param($urNode)
	if (-not $urNode) { return @() }
	$tokens = @()
	$map = @{ 'field' = '#noField'; 'condition' = '#noFilter'; 'group' = '#noGroup'; 'order' = '#noOrder' }
	foreach ($key in 'field','condition','group','order') {
		$v = Get-Text $urNode "r:$key"
		if ($v -eq 'true') { $tokens += $map[$key] }
	}
	return $tokens
}


function Get-FontValue {
	param($valNode)


	$f = [ordered]@{ '@type' = 'Font' }
	foreach ($attrName in @('ref','faceName','height','bold','italic','underline','strikeout','kind','scale')) {
		$a = $valNode.Attributes[$attrName]
		if ($null -ne $a) { $f[$attrName] = $a.Value }
	}
	return $f
}

function Get-AppearanceDict {
	param($appNode)
	if (-not $appNode) { return $null }
	$dict = [ordered]@{}
	$items = $appNode.SelectNodes("dcscor:item", $ns)
	foreach ($it in $items) {
		$p = Get-Text $it "dcscor:parameter"
		$valNode = $it.SelectSingleNode("dcscor:value", $ns)
		if (-not $p -or -not $valNode) { continue }

		$valType = Get-LocalXsiType $valNode
		if ($valType -eq 'LocalStringType') {
			$rawVal = Get-MLText $valNode
		} elseif ($valType -eq 'Font') {
			$rawVal = Get-FontValue $valNode
		} else {
			$rawVal = $valNode.InnerText
		}

		$useV = Get-Text $it "dcscor:use"
		if ($useV -eq 'false') {
			$dict[$p] = [ordered]@{ value = $rawVal; use = $false }
		} else {
			$dict[$p] = $rawVal
		}
	}
	return $dict
}


function Read-InputParameters {
	param($parentNode)
	$ip = $parentNode.SelectSingleNode("r:inputParameters", $ns)
	if (-not $ip) { return $null }
	$result = @()
	foreach ($it in $ip.SelectNodes("dcscor:item", $ns)) {
		$entry = [ordered]@{}
		$useText = Get-Text $it "dcscor:use"
		$pName = Get-Text $it "dcscor:parameter"
		$entry['parameter'] = $pName
		if ($useText -eq 'false') { $entry['use'] = $false }
		$val = $it.SelectSingleNode("dcscor:value", $ns)
		if ($val) {
			$vType = Get-LocalXsiType $val
			if ($vType -eq 'ChoiceParameters') {
				$cp = @()
				foreach ($cpItem in $val.SelectNodes("dcscor:item", $ns)) {
					$cpEntry = [ordered]@{ name = Get-Text $cpItem "dcscor:choiceParameter" }
					$values = @()
					foreach ($v in $cpItem.SelectNodes("dcscor:value", $ns)) {
						$vXsi = Get-LocalXsiType $v
						$vTxt = $v.InnerText
						if ($vXsi -eq 'boolean') {
							$values += ($vTxt -eq 'true')
						} elseif ($vXsi -eq 'decimal') {
							if ($vTxt -match '^-?\d+$') { $values += [int]$vTxt }
							else { $values += [double]$vTxt }
						} else {
							$values += $vTxt
						}
					}
					$cpEntry['values'] = $values
					$cp += $cpEntry
				}
				$entry['choiceParameters'] = $cp
			} elseif ($vType -eq 'ChoiceParameterLinks') {
				$cpl = @()
				foreach ($cplItem in $val.SelectNodes("dcscor:item", $ns)) {
					$cplEntry = [ordered]@{
						name = Get-Text $cplItem "dcscor:choiceParameter"
						value = Get-Text $cplItem "dcscor:value"
					}
					$mode = Get-Text $cplItem "dcscor:mode"
					if ($mode) { $cplEntry['mode'] = $mode }
					$cpl += $cplEntry
				}
				$entry['choiceParameterLinks'] = $cpl
			} elseif ($vType -eq 'LocalStringType') {

				$ml = Get-MLText $val
				if ($ml) { $entry['value'] = $ml } else { $entry['value'] = '' }
			} else {

				$txt = $val.InnerText
				if ($vType -eq 'boolean') {
					$entry['value'] = ($txt -eq 'true')
				} elseif ($vType -eq 'decimal') {
					if ($txt -match '^-?\d+$') { $entry['value'] = [int]$txt }
					else { $entry['value'] = [double]$txt }
				} else {
					$entry['value'] = $txt


					$ta = $val.Attributes['xsi:type']
					if ($ta -and $ta.Value -notmatch '^xs:') {
						$prefix = ($ta.Value -split ':', 2)[0]
						$localName = ($ta.Value -split ':', 2)[1]
						$uri = $val.GetNamespaceOfPrefix($prefix)
						if ($uri) {
							$entry['valueType'] = [ordered]@{ uri = $uri; name = $localName }
						}
					}
				}
			}
		}
		$result += $entry
	}
	if ($result.Count -eq 0) { return $null }
	return ,$result
}


function Build-Field {
	param($fieldNode, [string]$loc)

	$inputParameters = Read-InputParameters -parentNode $fieldNode



	$orderExprNodes = $fieldNode.SelectNodes("r:orderExpression", $ns)
	$orderExpression = $null
	$orderExpressionList = @()
	foreach ($oeN in $orderExprNodes) {
		$oeExpr = Get-Text $oeN "dcscom:expression"
		$oeType = Get-Text $oeN "dcscom:orderType"
		$oeAuto = Get-Text $oeN "dcscom:autoOrder"
		$oe = [ordered]@{}
		if ($oeExpr) { $oe['expression'] = $oeExpr }
		if ($oeType) { $oe['orderType'] = $oeType }
		if ($oeAuto -eq 'true') { $oe['autoOrder'] = $true }
		elseif ($oeAuto -eq 'false') { $oe['autoOrder'] = $false }
		$orderExpressionList += ,$oe
	}
	if ($orderExpressionList.Count -eq 1) {
		$orderExpression = $orderExpressionList[0]
	} elseif ($orderExpressionList.Count -gt 1) {
		$orderExpression = $orderExpressionList
	}
	$dataPath = Get-Text $fieldNode "r:dataPath"
	$fieldName = Get-Text $fieldNode "r:field"
	$titleNode = $fieldNode.SelectSingleNode("r:title", $ns)
	$title = Get-MLText $titleNode
	$valueTypeNode = $fieldNode.SelectSingleNode("r:valueType", $ns)
	$typeShort = Get-ValueTypeShorthand $valueTypeNode
	$roleInfo = Get-RoleInfo $fieldNode.SelectSingleNode("r:role", $ns) "$loc/role"
	$roleTokens = if ($roleInfo) { $roleInfo.tokens } else { @() }
	$roleExtras = if ($roleInfo) { $roleInfo.extras } else { [ordered]@{} }
	$roleRendered = Render-Role -tokens $roleTokens -extras $roleExtras
	$restrictTokens = Get-RestrictionTokens $fieldNode.SelectSingleNode("r:useRestriction", $ns)

	$attrRestrictTokens = Get-RestrictionTokens $fieldNode.SelectSingleNode("r:attributeUseRestriction", $ns)
	$appNode = $fieldNode.SelectSingleNode("r:appearance", $ns)
	$appearance = Get-AppearanceDict $appNode
	$presExpr = Get-Text $fieldNode "r:presentationExpression"

	$avNodes = $fieldNode.SelectNodes("r:availableValue", $ns)
	$availableValues = @()
	foreach ($av in $avNodes) {
		$avVN = $av.SelectSingleNode("r:value", $ns)
		$avPN = $av.SelectSingleNode("r:presentation", $ns)
		$avEntry = [ordered]@{}
		if ($avVN) {
			$avType = Get-LocalXsiType $avVN
			$avText = $avVN.InnerText
			if ($avType -eq 'boolean') { $avEntry['value'] = ($avText -eq 'true') }
			elseif ($avType -eq 'decimal') {
				if ($avText -match '^-?\d+$') { $avEntry['value'] = [int]$avText }
				else { $avEntry['value'] = [double]$avText }
			}
			else { $avEntry['value'] = $avText }
		}
		if ($avPN) {
			$avPres = Get-MLText $avPN
			if ($avPres) { $avEntry['presentation'] = $avPres }
		}
		$availableValues += $avEntry
	}


	$roleInString = $roleRendered -and $roleRendered.isString
	$needsObject = $title -or $appearance -or $presExpr -or ($typeShort -is [array]) -or ($roleRendered -and -not $roleInString) -or $orderExpression -or $inputParameters -or ($availableValues.Count -gt 0) -or ($attrRestrictTokens -and $attrRestrictTokens.Count -gt 0)

	if (-not $needsObject) {

		$s = $fieldName
		if ($typeShort) { $s = "$fieldName`: $typeShort" }
		if ($roleInString) {


			$rv = $roleRendered.value
			if ($rv -match '@' -or $rv -match '=' -or $rv -match '\s') {
				$s += ' ' + $rv
			} else {
				$s += " @$rv"
			}
		}
		if ($restrictTokens) { $s += ' ' + ($restrictTokens -join ' ') }

		if (-not ($dataPath -and $dataPath -ne $fieldName)) {
			return $s
		}
	}

	$obj = [ordered]@{ field = $fieldName }
	if ($dataPath -and $dataPath -ne $fieldName) { $obj['dataPath'] = $dataPath }
	if ($title) { $obj['title'] = $title }
	if ($typeShort) { $obj['type'] = $typeShort }
	if ($roleRendered) { $obj['role'] = $roleRendered.value }
	if ($orderExpression) { $obj['orderExpression'] = $orderExpression }
	if ($inputParameters) { $obj['inputParameters'] = $inputParameters }
	if ($restrictTokens) { $obj['restrict'] = ($restrictTokens | ForEach-Object { $_ -replace '^#','' }) }
	if ($attrRestrictTokens -and $attrRestrictTokens.Count -gt 0) {
		$obj['attrRestrict'] = ($attrRestrictTokens | ForEach-Object { $_ -replace '^#','' })
	}
	if ($presExpr) { $obj['presentationExpression'] = $presExpr }
	if ($availableValues.Count -gt 0) { $obj['availableValues'] = $availableValues }
	if ($appearance) { $obj['appearance'] = $appearance }
	return $obj
}


function Build-CalcField {
	param($cfNode, [string]$loc)
	$dataPath = Get-Text $cfNode "r:dataPath"
	$expression = Get-Text $cfNode "r:expression"
	$titleNode = $cfNode.SelectSingleNode("r:title", $ns)
	$title = Get-MLText $titleNode
	$valueTypeNode = $cfNode.SelectSingleNode("r:valueType", $ns)
	$typeShort = Get-ValueTypeShorthand $valueTypeNode
	$restrictTokens = Get-RestrictionTokens $cfNode.SelectSingleNode("r:useRestriction", $ns)
	$appNode = $cfNode.SelectSingleNode("r:appearance", $ns)
	$appearance = Get-AppearanceDict $appNode


	$titleNeedsObject = ($title -is [System.Collections.IDictionary]) -or ($typeShort -is [array])
	$needsObject = $appearance -or $titleNeedsObject

	if (-not $needsObject) {

		$s = $dataPath
		if ($title) { $s += " [$title]" }
		if ($typeShort) { $s += ": $typeShort" }
		if ($expression) { $s += " = $expression" }
		if ($restrictTokens) { $s += ' ' + ($restrictTokens -join ' ') }
		return $s
	}

	$obj = [ordered]@{ name = $dataPath }
	if ($title) { $obj['title'] = $title }
	if ($typeShort) { $obj['type'] = $typeShort }
	if ($expression) { $obj['expression'] = $expression }
	if ($restrictTokens) { $obj['restrict'] = ($restrictTokens | ForEach-Object { $_ -replace '^#','' }) }
	if ($appearance) { $obj['appearance'] = $appearance }
	return $obj
}


function Build-TotalField {
	param($tfNode)
	$dataPath = Get-Text $tfNode "r:dataPath"
	$expression = Get-Text $tfNode "r:expression"
	$groupNodes = $tfNode.SelectNodes("r:group", $ns)
	$hasGroups = $groupNodes -and $groupNodes.Count -gt 0


	if ($hasGroups -or ($expression -match "[`r`n]")) {
		$obj = [ordered]@{ dataPath = $dataPath; expression = $expression }
		if ($hasGroups) {
			$groups = @()
			foreach ($g in $groupNodes) { $groups += $g.InnerText }
			$obj['group'] = $groups
		}
		return $obj
	}


	if ($expression -match '^(\w+)\((\w+)\)$' -and $matches[2] -eq $dataPath) {
		return "$dataPath`: $($matches[1])"
	}

	return "$dataPath`: $expression"
}


function Get-StandardPeriodVariant {
	param($valueNode)
	if (-not $valueNode) { return $null }
	$variant = Get-Text $valueNode "v8:variant"
	if ($variant) { return $variant }
	return $null
}


function Build-Parameter {
	param($pNode, [string]$loc)
	$name = Get-Text $pNode "r:name"
	$titleNode = $pNode.SelectSingleNode("r:title", $ns)
	$title = Get-MLText $titleNode
	$valueTypeNode = $pNode.SelectSingleNode("r:valueType", $ns)
	$typeShort = Get-ValueTypeShorthand $valueTypeNode


	$valueNodes = $pNode.SelectNodes("r:value", $ns)
	$valueDisplay = $null
	$valueIsNil = $false
	if ($valueNodes.Count -gt 1) {

		$valueArr = @()
		foreach ($vn in $valueNodes) {
			$vt = Get-LocalXsiType $vn
			$vTxt = $vn.InnerText
			if ($vt -eq 'boolean') { $valueArr += ($vTxt -eq 'true') }
			elseif ($vt -eq 'decimal') {
				if ($vTxt -match '^-?\d+$') { $valueArr += [int]$vTxt }
				else { $valueArr += [double]$vTxt }
			} else { $valueArr += $vTxt }
		}
		$valueDisplay = $valueArr
	}
	elseif ($valueNodes.Count -eq 1) {
		$valueNode = $valueNodes[0]
		$nil = $valueNode.GetAttribute("nil", $NS_XSI)
		if ($nil -eq 'true') { $valueIsNil = $true }
		else {
			$vType = Get-LocalXsiType $valueNode
			if ($vType -eq 'StandardPeriod') {
				$variant = Get-Text $valueNode "v8:variant"
				$sd = Get-Text $valueNode "v8:startDate"
				$ed = Get-Text $valueNode "v8:endDate"
				$hasExplicitDates = ($sd -and $sd -ne '0001-01-01T00:00:00') -or ($ed -and $ed -ne '0001-01-01T00:00:00')
				if ($hasExplicitDates) {

					$valueDisplay = [ordered]@{ variant = $variant }
					if ($sd) { $valueDisplay['startDate'] = $sd }
					if ($ed) { $valueDisplay['endDate'] = $ed }
				} elseif ($variant -and $variant -ne 'Custom') {
					$valueDisplay = $variant
				}

			} elseif ($vType -eq 'DesignTimeValue') {
				$valueDisplay = $valueNode.InnerText
			} elseif ($vType -eq 'LocalStringType') {
				$valueDisplay = Get-MLText $valueNode
			} else {
				$txt = $valueNode.InnerText
				if ($txt) { $valueDisplay = $txt }
			}
		}
	}

	$valueListAllowed = (Get-Text $pNode "r:valueListAllowed") -eq 'true'
	$availableAsField = Get-Text $pNode "r:availableAsField"
	$denyIncomplete = (Get-Text $pNode "r:denyIncompleteValues") -eq 'true'
	$useAttr = Get-Text $pNode "r:use"
	$useRestriction = (Get-Text $pNode "r:useRestriction") -eq 'true'
	$expression = Get-Text $pNode "r:expression"
	$inputParameters = Read-InputParameters -parentNode $pNode

	$notAField = ($availableAsField -eq 'false')
	$hidden = $notAField -and $useRestriction


	$avNodes = $pNode.SelectNodes("r:availableValue", $ns)
	$availableValues = @()
	foreach ($av in $avNodes) {
		$avValNode = $av.SelectSingleNode("r:value", $ns)
		$avPresNode = $av.SelectSingleNode("r:presentation", $ns)
		$avEntry = [ordered]@{}
		if ($avValNode) {
			$avType = Get-LocalXsiType $avValNode
			$avText = $avValNode.InnerText
			if ($avType -eq 'boolean') { $avEntry['value'] = ($avText -eq 'true') }
			elseif ($avType -eq 'decimal') {
				if ($avText -match '^-?\d+$') { $avEntry['value'] = [int]$avText }
				else { $avEntry['value'] = [double]$avText }
			}
			else { $avEntry['value'] = $avText }
		}
		if ($avPresNode) { $avEntry['presentation'] = Get-MLText $avPresNode }
		$availableValues += $avEntry
	}

	$flags = @()

	$result = [ordered]@{
		name = $name
		title = $title
		typeShort = $typeShort
		valueDisplay = $valueDisplay
		valueIsNil = $valueIsNil
		valueListAllowed = $valueListAllowed
		hidden = $hidden
		notAField = ($notAField -and -not $hidden)
		denyIncomplete = $denyIncomplete
		useAttr = $useAttr
		useRestriction = $useRestriction
		expression = $expression
		availableValues = $availableValues
		inputParameters = $inputParameters
	}
	return $result
}


function Render-Parameter {
	param($p)
	$name = $p.name
	$title = $p.title
	$typeShort = $p.typeShort
	$valueDisplay = $p.valueDisplay
	$valueIsNil = $p.valueIsNil
	$flags = @()
	if ($p.autoDates)          { $flags += '@autoDates' }
	if ($p.valueListAllowed)   { $flags += '@valueList' }
	if ($p.hidden)             { $flags += '@hidden' }

	$titleNeedsObject = ($title -is [System.Collections.IDictionary])
	$typeIsArray = ($typeShort -is [array])
	$valueIsDict = ($valueDisplay -is [System.Collections.IDictionary])



	$needsObject = $false
	if ($p.availableValues -and $p.availableValues.Count -gt 0) { $needsObject = $true }
	if ($p.inputParameters) { $needsObject = $true }
	if ($titleNeedsObject) { $needsObject = $true }
	if ($typeIsArray) { $needsObject = $true }
	if ($valueIsDict) { $needsObject = $true }
	if (-not $p.autoDates) {

		if ($p.denyIncomplete) { $needsObject = $true }
		if ($p.useAttr) { $needsObject = $true }
	}


	if ($p.useRestriction -and -not $p.hidden -and -not $p.autoDates) { $needsObject = $true }
	if ($p.expression) { $needsObject = $true }
	if ($p.notAField) { $needsObject = $true }




	$refTypePattern = '^(Catalog|Document|Enum|ChartOfAccounts|ChartOfCharacteristicTypes|ChartOfCalculationTypes|BusinessProcess|Task|InformationRegister|ExchangePlan|CatalogRef|DocumentRef|EnumRef|ChartOfAccountsRef|ChartOfCharacteristicTypesRef|ChartOfCalculationTypesRef|BusinessProcessRef|TaskRef|InformationRegisterRef|ExchangePlanRef|AnyRef)'
	$typeIsRef = $false
	if ($typeShort -is [string] -and $typeShort -match $refTypePattern) { $typeIsRef = $true }
	$nilNeedsObject = $valueIsNil -and -not $typeIsRef -and $typeShort -and -not ($typeShort -is [array])
	if ($nilNeedsObject) { $needsObject = $true }

	if (-not $needsObject) {
		$s = $name
		if ($title) { $s += " [$title]" }
		if ($typeShort) { $s += ": $typeShort" }
		if (-not $valueIsNil -and $null -ne $valueDisplay -and $valueDisplay -ne '') { $s += " = $valueDisplay" }
		if ($flags) { $s += ' ' + ($flags -join ' ') }
		return $s
	}

	$obj = [ordered]@{ name = $name }
	if ($title) { $obj['title'] = $title }
	if ($typeShort) { $obj['type'] = $typeShort }
	if (-not $valueIsNil -and $null -ne $valueDisplay -and $valueDisplay -ne '') { $obj['value'] = $valueDisplay }
	if ($nilNeedsObject) { $obj['nilValue'] = $true }
	if ($p.useAttr -and -not $p.autoDates) { $obj['use'] = $p.useAttr }
	if ($p.denyIncomplete -and -not $p.autoDates) { $obj['denyIncompleteValues'] = $true }
	if ($p.hidden) { $obj['hidden'] = $true }
	if ($p.notAField) { $obj['availableAsField'] = $false }
	if ($p.valueListAllowed) { $obj['valueListAllowed'] = $true }
	if ($p.autoDates) { $obj['autoDates'] = $true }
	if ($p.expression) { $obj['expression'] = $p.expression }

	if ($p.useRestriction -and -not $p.hidden -and -not $p.autoDates) { $obj['useRestriction'] = $true }
	if ($p.availableValues -and $p.availableValues.Count -gt 0) { $obj['availableValues'] = $p.availableValues }
	if ($p.inputParameters) { $obj['inputParameters'] = $p.inputParameters }
	return $obj
}




$script:builtinPresetNames = @('none','data','header','subheader','total')



$script:builtinPresets = @{
	'none' = @{
		font = $null; fontSize = $null; bold = $false; italic = $false
		hAlign = $null; vAlign = $null; wrap = $false
		bgColor = $null; textColor = $null
		borderColor = $null; borders = $false
	}
	'data' = @{
		font = 'Arial'; fontSize = 10; bold = $false; italic = $false
		hAlign = $null; vAlign = $null; wrap = $false
		bgColor = 'style:ReportGroup1BackColor'; textColor = $null
		borderColor = 'style:ReportLineColor'; borders = $true
	}
	'header' = @{
		font = 'Arial'; fontSize = 10; bold = $false; italic = $false
		hAlign = 'Center'; vAlign = $null; wrap = $true
		bgColor = 'style:ReportHeaderBackColor'; textColor = $null
		borderColor = 'style:ReportLineColor'; borders = $true
	}
	'subheader' = @{
		font = 'Arial'; fontSize = 10; bold = $false; italic = $false
		hAlign = 'Center'; vAlign = $null; wrap = $true
		bgColor = $null; textColor = $null
		borderColor = 'style:ReportLineColor'; borders = $true
	}
	'total' = @{
		font = 'Arial'; fontSize = 10; bold = $false; italic = $false
		hAlign = $null; vAlign = $null; wrap = $false
		bgColor = $null; textColor = $null
		borderColor = 'style:ReportLineColor'; borders = $true
	}
}


$script:effectivePresets = @{}
foreach ($k in $script:builtinPresets.Keys) {
	$copy = @{}
	foreach ($f in $script:builtinPresets[$k].Keys) { $copy[$f] = $script:builtinPresets[$k][$f] }
	$script:effectivePresets[$k] = $copy
}


$script:existingUserPresetsRaw = $null


$script:queryFilesAccumulator = @()
$script:queryFileNamesUsed = @{}




function Maybe-ExternalizeQuery {
	param([string]$queryText, [string]$datasetName)
	if (-not $queryText) { return $queryText }
	if (-not $script:outputDir) { return $queryText }

	$lineCount = ([regex]::Matches($queryText, "`n")).Count + 1
	if ($lineCount -lt 3) { return $queryText }

	$safeDs = ($datasetName -replace '[^\w\-]', '_')
	if (-not $safeDs) { $safeDs = 'query' }
	$prefix = if ($script:outputBasename) { "$($script:outputBasename)-" } else { '' }
	$fileName = "$prefix$safeDs.sql"
	$suffix = 1
	while ($script:queryFileNamesUsed.ContainsKey($fileName)) {
		$suffix++
		$fileName = "$prefix$safeDs`_$suffix.sql"
	}
	$script:queryFileNamesUsed[$fileName] = $true
	$script:queryFilesAccumulator += [ordered]@{ fileName = $fileName; text = $queryText }
	return "@$fileName"
}


function Save-QueryFiles {
	if ($script:queryFilesAccumulator.Count -eq 0) { return }
	if (-not $script:outputDir) { return }
	$enc = New-Object System.Text.UTF8Encoding($false)
	foreach ($qf in $script:queryFilesAccumulator) {
		$path = Join-Path $script:outputDir $qf.fileName
		[System.IO.File]::WriteAllText($path, $qf.text, $enc)
	}
	[Console]::Error.WriteLine("Saved $($script:queryFilesAccumulator.Count) external query file(s)")
}


$script:customStylesAccumulator = [ordered]@{}


$script:customStyleCounter = 0


function Normalize-Color {
	param($valNode)
	if (-not $valNode) { return $null }
	$txt = $valNode.InnerText

	if ($txt -match '^([^:]+):(.+)$') {
		$pfx = $matches[1]
		$name = $matches[2]
		$uri = $valNode.GetNamespaceOfPrefix($pfx)
		switch ($uri) {
			'http://v8.1c.ru/8.1/data/ui/style'          { return 'style:' + $name }
			'http://v8.1c.ru/8.1/data/ui/colors/web'     { return 'web:' + $name }
			'http://v8.1c.ru/8.1/data/ui/colors/windows' { return 'win:' + $name }
		}
	}
	return $txt
}



function Extract-CellPreset {
	param($appNode)
	if (-not $appNode) { return $null }
	$preset = @{
		font = $null; fontSize = $null; bold = $false; italic = $false
		hAlign = $null; vAlign = $null; wrap = $false
		bgColor = $null; textColor = $null
		borderColor = $null; borders = $false
	}
	$hasAnyStyle = $false
	foreach ($it in $appNode.SelectNodes("dcscor:item", $ns)) {
		$pName = Get-Text $it "dcscor:parameter"
		$val = $it.SelectSingleNode("dcscor:value", $ns)
		if (-not $pName) { continue }
		if ($pName -in @('МинимальнаяШирина','МаксимальнаяШирина','МинимальнаяВысота','ОбъединятьПоВертикали','ОбъединятьПоГоризонтали','Расшифровка')) { continue }
		switch ($pName) {
			'Шрифт' {
				if ($val) {
					$preset.font = $val.GetAttribute("faceName")
					$h = $val.GetAttribute("height")
					if ($h) { $preset.fontSize = [int]$h }
					$preset.bold = ($val.GetAttribute("bold") -eq 'true')
					$preset.italic = ($val.GetAttribute("italic") -eq 'true')
					$hasAnyStyle = $true
				}
			}
			'ЦветФона'    { if ($val) { $preset.bgColor = Normalize-Color $val; $hasAnyStyle = $true } }
			'ЦветТекста'  { if ($val) { $preset.textColor = Normalize-Color $val; $hasAnyStyle = $true } }
			'ЦветГраницы' { if ($val) { $preset.borderColor = Normalize-Color $val; $hasAnyStyle = $true } }
			'СтильГраницы' {

				$sidesFound = 0
				foreach ($sub in $it.SelectNodes("dcscor:item", $ns)) {
					$subName = Get-Text $sub "dcscor:parameter"
					if ($subName -match '^СтильГраницы\.(Слева|Сверху|Справа|Снизу)$') { $sidesFound++ }
				}
				if ($sidesFound -gt 0) { $preset.borders = $true; $hasAnyStyle = $true }
			}
			'ГоризонтальноеПоложение' { if ($val) { $preset.hAlign = $val.InnerText; $hasAnyStyle = $true } }
			'ВертикальноеПоложение'   { if ($val) { $preset.vAlign = $val.InnerText; $hasAnyStyle = $true } }
			'Размещение' { if ($val -and $val.InnerText -eq 'Wrap') { $preset.wrap = $true; $hasAnyStyle = $true } }
		}
	}
	if (-not $hasAnyStyle) { return $null }
	return $preset
}


function Compare-Preset {
	param($a, $b)
	foreach ($key in @('font','fontSize','bold','italic','hAlign','vAlign','wrap','bgColor','textColor','borderColor','borders')) {
		if ($a[$key] -ne $b[$key]) { return $false }
	}
	return $true
}


function Match-PresetByShape {
	param($cellPreset)
	if (-not $cellPreset) { return $null }
	foreach ($name in $script:effectivePresets.Keys) {
		if (Compare-Preset $cellPreset $script:effectivePresets[$name]) { return $name }
	}
	return $null
}


function Allocate-CustomStyle {
	param($cellPreset)

	$script:customStyleCounter++
	$name = "custom$($script:customStyleCounter)"
	while ($script:effectivePresets.ContainsKey($name)) {
		$script:customStyleCounter++
		$name = "custom$($script:customStyleCounter)"
	}
	$script:effectivePresets[$name] = $cellPreset
	$script:customStylesAccumulator[$name] = $cellPreset
	return $name
}


function Load-UserStyles {
	param([string]$dirPath)
	if (-not $dirPath) { return }
	$stylesPath = Join-Path $dirPath 'skd-styles.json'
	if (-not (Test-Path $stylesPath)) { return }
	$raw = ConvertFrom-JsonInput (Read-JsonInputFile $stylesPath) $stylesPath
	$script:existingUserPresetsRaw = $raw
	foreach ($prop in $raw.PSObject.Properties) {

		$preset = @{}
		foreach ($k in $script:builtinPresets['data'].Keys) { $preset[$k] = $script:builtinPresets['data'][$k] }
		if ($script:builtinPresets.ContainsKey($prop.Name)) {
			foreach ($k in $script:builtinPresets[$prop.Name].Keys) { $preset[$k] = $script:builtinPresets[$prop.Name][$k] }
		}
		foreach ($up in $prop.Value.PSObject.Properties) {
			$preset[$up.Name] = $up.Value
		}
		$script:effectivePresets[$prop.Name] = $preset
	}
}


function Save-UserStyles {
	param([string]$dirPath)
	if (-not $dirPath) { return }
	if ($script:customStylesAccumulator.Count -eq 0 -and -not $script:existingUserPresetsRaw) { return }
	$stylesPath = Join-Path $dirPath 'skd-styles.json'
	$out = [ordered]@{}

	if ($script:existingUserPresetsRaw) {
		foreach ($prop in $script:existingUserPresetsRaw.PSObject.Properties) {
			$out[$prop.Name] = $prop.Value
		}
	}

	foreach ($name in $script:customStylesAccumulator.Keys) {
		if ($out.Contains($name)) { continue }
		$out[$name] = $script:customStylesAccumulator[$name]
	}
	if ($out.Count -eq 0) { return }
	$json = ConvertTo-CompactJson -obj $out
	$enc = New-Object System.Text.UTF8Encoding($false)
	[System.IO.File]::WriteAllText($stylesPath, $json, $enc)
	[Console]::Error.WriteLine("Saved skd-styles.json (custom styles: $($script:customStylesAccumulator.Count))")
}


function Get-CellPerCellAttrs {
	param($appNode)


	$attrs = @{ width = $null; height = $null; mergeV = $false; mergeH = $false; drilldown = $null; drilldownTarget = $null }
	if (-not $appNode) { return $attrs }
	foreach ($it in $appNode.SelectNodes("dcscor:item", $ns)) {
		$pName = Get-Text $it "dcscor:parameter"
		$val = $it.SelectSingleNode("dcscor:value", $ns)
		if (-not $pName) { continue }
		switch ($pName) {
			'МинимальнаяШирина'        { if ($val) { $attrs.width = $val.InnerText } }
			'МинимальнаяВысота'        { if ($val) { $attrs.height = $val.InnerText } }
			'ОбъединятьПоВертикали'    { if ($val -and $val.InnerText -eq 'true') { $attrs.mergeV = $true } }
			'ОбъединятьПоГоризонтали'  { if ($val -and $val.InnerText -eq 'true') { $attrs.mergeH = $true } }
			'Расшифровка'              {

				if ($val) {
					$paramRef = $val.InnerText
					$attrs.drilldownTarget = $paramRef
					if ($paramRef -match '^Расшифровка_(.+)$') { $attrs.drilldown = $matches[1] }
				}
			}
		}
	}
	return $attrs
}


function Get-CellContent {
	param($cellNode, $perCellAttrs)

	if ($perCellAttrs.mergeV) { return '|' }
	if ($perCellAttrs.mergeH) { return '>' }

	$item = $cellNode.SelectSingleNode("dcsat:item", $ns)
	if (-not $item) { return $null }
	$itemType = Get-LocalXsiType $item
	$valNode = $item.SelectSingleNode("dcsat:value", $ns)
	if (-not $valNode) { return $null }
	$valType = Get-LocalXsiType $valNode

	if ($itemType -eq 'Field' -and $valType -eq 'Parameter') {
		return '{' + $valNode.InnerText + '}'
	}
	if ($valType -eq 'LocalStringType') {
		$text = Get-MLText $valNode
		if ($text -is [System.Collections.IDictionary]) {

			return $text
		}
		return $text
	}

	return $valNode.InnerText
}


function Build-TemplateParameter {
	param($pNode)
	$pType = Get-LocalXsiType $pNode
	$obj = [ordered]@{}
	$obj['name'] = Get-Text $pNode "dcsat:name"
	if ($pType -eq 'ExpressionAreaTemplateParameter') {
		$obj['expression'] = Get-Text $pNode "dcsat:expression"
	} elseif ($pType -eq 'DetailsAreaTemplateParameter') {

		$obj['__details__'] = $true
		$obj['expression'] = Get-Text $pNode "dcsat:expression"
	}
	return $obj
}


function Build-Template {
	param($templateNode, [string]$loc)
	$tmplObj = [ordered]@{ name = Get-Text $templateNode "r:name" }
	$inner = $templateNode.SelectSingleNode("r:template", $ns)
	if (-not $inner) { return $tmplObj }


	$rowNodes = $inner.SelectNodes("dcsat:item[@xsi:type='dcsat:TableRow']", $ns)

	if ($rowNodes.Count -eq 0) {
		$allItems = $inner.SelectNodes("dcsat:item", $ns)
		$rowNodes = @()
		foreach ($n in $allItems) { if ((Get-LocalXsiType $n) -eq 'TableRow') { $rowNodes += $n } }
	}

	$rows = @()
	$widths = $null
	$minHeight = $null
	$cellStyleMap = @{}
	$cellDrilldownMap = @{}
	$hasAnyStyledCell = $false
	$drilldownByParam = @{}

	$rowIdx = 0
	foreach ($rowNode in $rowNodes) {
		$cells = @()
		$cellNodes = $rowNode.SelectNodes("dcsat:tableCell", $ns)
		$colIdx = 0

		$rowWidths = @()
		foreach ($cellNode in $cellNodes) {
			$appNode = $cellNode.SelectSingleNode("dcsat:appearance", $ns)
			$perCell = Get-CellPerCellAttrs $appNode
			$content = Get-CellContent $cellNode $perCell


			if ($appNode -and -not $perCell.mergeV -and -not $perCell.mergeH) {
				$cellPreset = Extract-CellPreset $appNode
				if ($null -ne $cellPreset) {
					$matched = Match-PresetByShape $cellPreset
					if ($null -eq $matched) {
						$matched = Allocate-CustomStyle $cellPreset
					}
					$cellStyleMap["$rowIdx,$colIdx"] = $matched
					$hasAnyStyledCell = $true
				}
			}





			if ($content -match '^\{(.+)\}$' -and $perCell.drilldown) {
				$drilldownByParam[$matches[1]] = $perCell.drilldown
			}
			if ($perCell.drilldownTarget) {
				$cellDrilldownMap["$rowIdx,$colIdx"] = $perCell.drilldownTarget
			}


			if ($rowIdx -eq 0 -and $perCell.width) { $rowWidths += $perCell.width }

			if ($rowIdx -eq 0 -and $colIdx -eq 0 -and $perCell.height) { $minHeight = $perCell.height }

			$cells += $content
			$colIdx++
		}
		if ($rowIdx -eq 0 -and $rowWidths.Count -gt 0) { $widths = $rowWidths }
		$rows += ,$cells
		$rowIdx++
	}


	$templateDefault = $null
	if ($hasAnyStyledCell) {
		$counts = @{}
		foreach ($k in $cellStyleMap.Keys) {
			$name = $cellStyleMap[$k]
			if (-not $counts.ContainsKey($name)) { $counts[$name] = 0 }
			$counts[$name]++
		}
		$maxCount = 0
		foreach ($name in $counts.Keys) {
			if ($counts[$name] -gt $maxCount) {
				$maxCount = $counts[$name]
				$templateDefault = $name
			}
		}
	}


	if ($templateDefault) {
		$rowsOut = @()
		for ($r = 0; $r -lt $rows.Count; $r++) {
			$newRow = @()
			for ($c = 0; $c -lt $rows[$r].Count; $c++) {
				$key = "$r,$c"
				if ($cellStyleMap.ContainsKey($key) -and $cellStyleMap[$key] -ne $templateDefault) {
					$newRow += [ordered]@{ value = $rows[$r][$c]; style = $cellStyleMap[$key] }
				} else {
					$newRow += $rows[$r][$c]
				}
			}
			$rowsOut += ,$newRow
		}
		$rows = $rowsOut
	}


	$paramNodes = $templateNode.SelectNodes("r:parameter", $ns)
	$exprParams = [ordered]@{}
	$detailsByName = [ordered]@{}
	foreach ($pn in $paramNodes) {
		$pType = Get-LocalXsiType $pn
		$pName = Get-Text $pn "dcsat:name"
		if ($pType -eq 'ExpressionAreaTemplateParameter') {
			$exprParams[$pName] = Get-Text $pn "dcsat:expression"
		} elseif ($pType -eq 'DetailsAreaTemplateParameter') {
			$feNode = $pn.SelectSingleNode("dcsat:fieldExpression", $ns)
			$detailsByName[$pName] = @{
				field      = if ($feNode) { Get-Text $feNode "dcsat:field" } else { '' }
				expression = if ($feNode) { Get-Text $feNode "dcsat:expression" } else { '' }
				action     = Get-Text $pn "dcsat:mainAction"
			}
		}
	}




	$foldedDetailNames = @{}
	foreach ($pname in @($drilldownByParam.Keys)) {
		$yVal = $drilldownByParam[$pname]
		$detailName = "Расшифровка_$yVal"
		if ($detailsByName.Contains($detailName)) {
			$d = $detailsByName[$detailName]
			$expectedExpr = "`"$yVal`""
			if ($d.field -eq 'ИмяРесурса' -and $d.expression -eq $expectedExpr -and $d.action -eq 'DrillDown') {
				$foldedDetailNames[$detailName] = $true
			}
		}
	}

	$templateParams = @()
	foreach ($pname in $exprParams.Keys) {
		$entry = [ordered]@{ name = $pname; expression = $exprParams[$pname] }
		if ($drilldownByParam.ContainsKey($pname)) {
			$entry['drilldown'] = $drilldownByParam[$pname]
		}
		$templateParams += $entry
	}

	foreach ($dname in $detailsByName.Keys) {
		if ($foldedDetailNames.ContainsKey($dname)) { continue }
		$d = $detailsByName[$dname]
		$entry = [ordered]@{ name = $dname }
		$ddObj = [ordered]@{ field = $d.field; expression = $d.expression }
		if ($d.action -and $d.action -ne 'DrillDown') { $ddObj['action'] = $d.action }
		$entry['drilldown'] = $ddObj
		$templateParams += $entry
	}




	if ($cellDrilldownMap.Count -gt 0) {
		for ($r = 0; $r -lt $rows.Count; $r++) {
			$newRow = @()
			for ($c = 0; $c -lt $rows[$r].Count; $c++) {
				$cellVal = $rows[$r][$c]
				$key = "$r,$c"
				$target = $cellDrilldownMap[$key]

				$innerVal = $cellVal
				$isWrapped = $false
				if ($cellVal -is [System.Collections.IDictionary] -or $cellVal -is [hashtable]) {
					if ($cellVal.Contains('value')) {
						$innerVal = $cellVal['value']
						$isWrapped = $true
					}
				}
				$needsWrap = $false
				if ($target -and ($innerVal -is [string]) -and ($innerVal -match '^\{(.+)\}$')) {
					$cellParam = $matches[1]

					$expectedShortcut = $null
					if ($drilldownByParam.ContainsKey($cellParam)) {
						$expectedShortcut = "Расшифровка_$($drilldownByParam[$cellParam])"
					}
					if ($target -ne $expectedShortcut) { $needsWrap = $true }
				}
				if ($needsWrap) {
					if ($isWrapped) {
						$cellVal['drilldown'] = $target
						$newRow += $cellVal
					} else {
						$newRow += [ordered]@{ value = $innerVal; drilldown = $target }
					}
				} else {
					$newRow += $cellVal
				}
			}
			$rows[$r] = $newRow
		}
	}


	if ($templateDefault) {
		$tmplObj['style'] = $templateDefault
	} elseif ($rows.Count -gt 0) {

		$tmplObj['style'] = 'none'
	}
	if ($widths)    { $tmplObj['widths']    = $widths }
	if ($minHeight) { $tmplObj['minHeight'] = $minHeight }
	$tmplObj['rows'] = $rows
	if ($templateParams.Count -gt 0) { $tmplObj['parameters'] = $templateParams }

	return $tmplObj
}



$script:filterOpMap = @{
	'Equal'='='; 'NotEqual'='<>'; 'Greater'='>'; 'GreaterOrEqual'='>=';
	'Less'='<'; 'LessOrEqual'='<='; 'InList'='in'; 'NotInList'='notIn';
	'InHierarchy'='inHierarchy'; 'InListByHierarchy'='inListByHierarchy';
	'Contains'='contains'; 'NotContains'='notContains';
	'BeginsWith'='beginsWith'; 'NotBeginsWith'='notBeginsWith';
	'Filled'='filled'; 'NotFilled'='notFilled'
}


function Get-FilterValue {
	param($valNode)
	if (-not $valNode) { return '_' }
	$nil = $valNode.GetAttribute("nil", $NS_XSI)
	if ($nil -eq 'true') { return '_' }
	$vType = Get-LocalXsiType $valNode
	if ($vType -eq 'DesignTimeValue') { return $valNode.InnerText }
	if ($vType -eq 'LocalStringType') { return (Get-MLText $valNode) }
	$txt = $valNode.InnerText
	if (-not $txt) { return '_' }
	return $txt
}




function Get-FilterValueWithType {
	param($valNode)
	if (-not $valNode) { return @{ value = '_'; type = $null } }
	$rawType = $valNode.GetAttribute("type", $NS_XSI)
	$nil = $valNode.GetAttribute("nil", $NS_XSI)
	if ($nil -eq 'true') { return @{ value = '_'; type = $null } }
	$vType = Get-LocalXsiType $valNode
	if ($vType -eq 'LocalStringType') {
		return @{ value = (Get-MLText $valNode); type = $rawType }
	}
	$txt = $valNode.InnerText
	if (-not $txt) { return @{ value = '_'; type = $rawType } }

	if ($vType -eq 'boolean') { return @{ value = ($txt -eq 'true'); type = $rawType } }
	if ($vType -eq 'decimal') {
		if ($txt -match '^-?\d+$') { return @{ value = [int]$txt; type = $rawType } }
		return @{ value = [double]$txt; type = $rawType }
	}
	return @{ value = $txt; type = $rawType }
}


function Build-FilterItem {
	param($itemNode, [string]$loc)
	$xtype = Get-LocalXsiType $itemNode
	if ($xtype -eq 'FilterItemGroup') {
		$gt = Get-Text $itemNode "dcsset:groupType"
		$groupName = switch ($gt) { 'OrGroup' { 'Or' } 'NotGroup' { 'Not' } default { 'And' } }
		$items = @()
		foreach ($c in $itemNode.SelectNodes("dcsset:item", $ns)) {
			$items += (Build-FilterItem -itemNode $c -loc "$loc/item")
		}
		$gObj = [ordered]@{ group = $groupName; items = $items }
		$gPresNode = $itemNode.SelectSingleNode("dcsset:presentation", $ns)
		if ($gPresNode) {
			$gPres = Get-MLText $gPresNode
			if (-not $gPres) { $gPres = $gPresNode.InnerText }
			if ($gPres) { $gObj['presentation'] = $gPres }
		}

		$gVMNode = $itemNode.SelectSingleNode("dcsset:viewMode", $ns)
		if ($gVMNode) { $gObj['viewMode'] = $gVMNode.InnerText }
		$gUSID = Get-Text $itemNode "dcsset:userSettingID"
		if ($gUSID) { $gObj['userSettingID'] = 'auto' }
		$gUSPN = $itemNode.SelectSingleNode("dcsset:userSettingPresentation", $ns)
		if ($gUSPN) {
			$gUSP = Get-MLText $gUSPN
			if ($gUSP) { $gObj['userSettingPresentation'] = $gUSP }
		}
		return $gObj
	}
	if ($xtype -ne 'FilterItemComparison') {
		return (New-Sentinel -kind "FilterItemType:$xtype" -loc $loc -detail 'Неизвестный тип фильтра')
	}
	$leftNode = $itemNode.SelectSingleNode("dcsset:left", $ns)
	$field = if ($leftNode) { $leftNode.InnerText } else { $null }
	$ct = Get-Text $itemNode "dcsset:comparisonType"
	$op = $script:filterOpMap[$ct]
	if (-not $op) { $op = $ct }


	$rightNodes = @($itemNode.SelectNodes("dcsset:right", $ns))
	$value = $null
	$valueIsArrayFlag = $false
	$valueTypeAttr = $null
	if ($rightNodes.Count -eq 1) {
		$rn = $rightNodes[0]
		if ((Get-LocalXsiType $rn) -eq 'ValueListType') {

			$value = @()
			$valueIsArrayFlag = $true
		} else {
			$vt = Get-FilterValueWithType $rn
			$value = $vt.value



			$autoDetectsDTV = ($vt.type -eq 'dcscor:DesignTimeValue') -and `
				("$($vt.value)" -match '^(Перечисление|Справочник|ПланСчетов|Документ|ПланВидовХарактеристик|ПланВидовРасчета|БизнесПроцесс|Задача|РегистрСведений|ПланОбмена|Catalog|Enum|Document|ChartOfAccounts|ChartOfCharacteristicTypes|ChartOfCalculationTypes|BusinessProcess|Task|InformationRegister|ExchangePlan)\.')
			if ($vt.type -and $vt.type -notmatch '^xs:' -and -not $autoDetectsDTV) {
				$valueTypeAttr = $vt.type
			}
		}
	} elseif ($rightNodes.Count -gt 1) {

		$arr = @()
		$rawTypes = @()
		foreach ($rn in $rightNodes) {
			$arr += (Get-FilterValue $rn)
			$rawTypes += $rn.GetAttribute("type", $NS_XSI)
		}
		$value = $arr
		$valueIsArrayFlag = $true




		$uniqTypes = @($rawTypes | Sort-Object -Unique)
		if ($uniqTypes.Count -eq 1 -and $uniqTypes[0]) {
			$autoDetectsDTV = ($uniqTypes[0] -eq 'dcscor:DesignTimeValue') -and `
				($arr.Count -gt 0) -and `
				(@($arr | Where-Object { "$_" -notmatch '^(Перечисление|Справочник|ПланСчетов|Документ|ПланВидовХарактеристик|ПланВидовРасчета|БизнесПроцесс|Задача|РегистрСведений|ПланОбмена|Catalog|Enum|Document|ChartOfAccounts|ChartOfCharacteristicTypes|ChartOfCalculationTypes|BusinessProcess|Task|InformationRegister|ExchangePlan)\.' }).Count -eq 0)
			if (-not $autoDetectsDTV) {
				$valueTypeAttr = $uniqTypes[0]
			}
		}
	}

	$use = Get-Text $itemNode "dcsset:use"
	$userId = Get-Text $itemNode "dcsset:userSettingID"

	$vmNode = $itemNode.SelectSingleNode("dcsset:viewMode", $ns)
	$viewMode = if ($vmNode) { $vmNode.InnerText } else { $null }
	$userPresNode = $itemNode.SelectSingleNode("dcsset:userSettingPresentation", $ns)

	$fiPresNode = $itemNode.SelectSingleNode("dcsset:presentation", $ns)
	$fiPres = $null
	if ($fiPresNode) {
		$fiPres = Get-MLText $fiPresNode
		if (-not $fiPres) { $fiPres = $fiPresNode.InnerText }
	}

	$flags = @()
	if ($use -eq 'false') { $flags += '@off' }
	if ($userId) { $flags += '@user' }
	if ($viewMode -eq 'QuickAccess') { $flags += '@quickAccess' }
	elseif ($viewMode -eq 'Inaccessible') { $flags += '@inaccessible' }



	elseif ($viewMode -eq 'Normal') { $flags += '@normal' }


	$noValueOps = @('filled','notFilled')






	if ($userPresNode -or $valueIsArrayFlag -or $valueTypeAttr -or $fiPres) {
		$obj = [ordered]@{ field = $field; op = $op }
		if ($op -notin $noValueOps -and $null -ne $value) {
			if ($valueIsArrayFlag) {

				$arrAsList = New-Object System.Collections.ArrayList
				foreach ($vv in @($value)) { [void]$arrAsList.Add($vv) }
				$obj['value'] = $arrAsList
			} else {
				$obj['value'] = $value
			}
		}
		if ($valueTypeAttr) { $obj['valueType'] = $valueTypeAttr }
		if ($use -eq 'false') { $obj['use'] = $false }
		if ($userId) { $obj['userSettingID'] = 'auto' }
		if ($fiPres) { $obj['presentation'] = $fiPres }
		if ($viewMode) { $obj['viewMode'] = $viewMode }
		if ($userPresNode) { $obj['userSettingPresentation'] = Get-MLText $userPresNode }
		return $obj
	}


	$s = $field
	if ($op -in $noValueOps) {
		$s += " $op"
	} else {
		$vDisplay = '_'
		if ($null -ne $value) {
			if ($value -is [bool]) { $vDisplay = if ($value) { 'true' } else { 'false' } }
			elseif ("$value" -ne '') { $vDisplay = "$value" }
		}
		$s += " $op $vDisplay"
	}
	if ($flags) { $s += ' ' + ($flags -join ' ') }
	return $s
}



function Build-SelectionItem {
	param($item, [string]$loc)
	$xt = Get-LocalXsiType $item

	if (-not $xt) {
		$fName = Get-Text $item "dcsset:field"
		if ($fName) { return $fName }

		$fieldEl = $item.SelectSingleNode("dcsset:field", $ns)
		if ($fieldEl) { return 'Auto' }
	}
	switch ($xt) {
		'SelectedItemAuto' {

			$useV = Get-Text $item "dcsset:use"
			if ($useV -eq 'false') {
				return [ordered]@{ auto = $true; use = $false }
			}
			return 'Auto'
		}
		'SelectedItemField' {
			$fName = Get-Text $item "dcsset:field"
			$titleNode = $item.SelectSingleNode("dcsset:lwsTitle", $ns)
			$title = Get-MLText $titleNode
			$vmN = $item.SelectSingleNode("dcsset:viewMode", $ns)
			$useV = Get-Text $item "dcsset:use"
			$useFalse = ($useV -eq 'false')
			if ($title -or $vmN -or $useFalse) {
				$obj = [ordered]@{ field = $fName }
				if ($useFalse) { $obj['use'] = $false }
				if ($title) { $obj['title'] = $title }
				if ($vmN) { $obj['viewMode'] = $vmN.InnerText }
				return $obj
			}
			return $fName
		}
		'SelectedItemFolder' {
			$titleNode = $item.SelectSingleNode("dcsset:lwsTitle", $ns)
			$folderTitle = Get-MLText $titleNode
			$inner = @()
			foreach ($sub in $item.SelectNodes("dcsset:item", $ns)) {
				$inner += (Build-SelectionItem -item $sub -loc "$loc/folder")
			}
			$entry = [ordered]@{ folder = $folderTitle; items = $inner }

			$folderField = Get-Text $item "dcsset:field"
			if ($folderField) { $entry['field'] = $folderField }
			$plN = $item.SelectSingleNode("dcsset:placement", $ns)
			if ($plN -and $plN.InnerText -and $plN.InnerText -ne 'Auto') {
				$entry['placement'] = $plN.InnerText
			}
			return $entry
		}
		default {
			return (New-Sentinel -kind "SelectionItem:$xt" -loc $loc -detail 'Неизвестный тип элемента selection')
		}
	}
}


function Build-Selection {
	param($selNode, [string]$loc)
	if (-not $selNode) { return @() }
	$out = @()
	foreach ($it in $selNode.SelectNodes("dcsset:item", $ns)) {
		$out += (Build-SelectionItem -item $it -loc $loc)
	}
	return ,$out
}


function Build-Order {
	param($ordNode, [string]$loc)
	if (-not $ordNode) { return @() }
	$out = @()
	foreach ($it in $ordNode.SelectNodes("dcsset:item", $ns)) {
		$xt = Get-LocalXsiType $it
		switch ($xt) {
			'OrderItemAuto'  { $out += 'Auto' }
			'OrderItemField' {
				$fn = Get-Text $it "dcsset:field"
				$ot = Get-Text $it "dcsset:orderType"
				$vmN = $it.SelectSingleNode("dcsset:viewMode", $ns)
				$useV = Get-Text $it "dcsset:use"
				$useFalse = ($useV -eq 'false')
				if ($vmN -or $useFalse) {
					$obj = [ordered]@{ field = $fn }
					if ($useFalse) { $obj['use'] = $false }
					if ($ot -eq 'Desc') { $obj['direction'] = 'desc' }
					if ($vmN) { $obj['viewMode'] = $vmN.InnerText }
					$out += $obj
				} else {
					if ($ot -eq 'Desc') { $out += "$fn desc" } else { $out += $fn }
				}
			}
			default { $out += (New-Sentinel -kind "OrderItem:$xt" -loc $loc -detail 'Неизвестный тип сортировки') }
		}
	}
	return ,$out
}


function Get-LineValue {
	param($valNode)
	$obj = [ordered]@{ '@type' = 'Line' }
	$w = $valNode.GetAttribute("width")
	$g = $valNode.GetAttribute("gap")
	if ($w -ne '') { $obj['width'] = if ($w -match '^-?\d+$') { [int]$w } else { $w } }
	if ($g -ne '') { $obj['gap']  = ($g -eq 'true') }
	$styleNode = $valNode.SelectSingleNode("v8ui:style", $ns)
	if ($styleNode) { $obj['style'] = $styleNode.InnerText }
	return $obj
}



function Read-AppearanceValueNode {
	param($valNode)
	if (-not $valNode) { return $null }
	$vt = Get-LocalXsiType $valNode
	if ($vt -eq 'LocalStringType') { return (Get-MLText $valNode) }
	if ($vt -eq 'Font') { return (Get-FontValue $valNode) }
	if ($vt -eq 'Line') { return (Get-LineValue $valNode) }
	return $valNode.InnerText
}






function Get-SettingsAppearance {
	param($appNode)
	if (-not $appNode) { return $null }
	$dict = [ordered]@{}
	foreach ($it in $appNode.SelectNodes("dcscor:item", $ns)) {
		$pName = Get-Text $it "dcscor:parameter"
		$val = $it.SelectSingleNode("dcscor:value", $ns)
		if (-not $pName -or -not $val) { continue }
		$rawVal = Read-AppearanceValueNode $val
		$useV = Get-Text $it "dcscor:use"

		$nestedItems = [ordered]@{}
		foreach ($sub in $it.SelectNodes("dcscor:item", $ns)) {
			$subName = Get-Text $sub "dcscor:parameter"
			$subVal = $sub.SelectSingleNode("dcscor:value", $ns)
			if (-not $subName) { continue }
			$subRaw = Read-AppearanceValueNode $subVal
			$subUse = Get-Text $sub "dcscor:use"
			$subEntry = [ordered]@{ value = $subRaw }
			if ($subUse -eq 'false') { $subEntry['use'] = $false }
			$nestedItems[$subName] = $subEntry
		}

		$valIsLine = ($rawVal -is [System.Collections.IDictionary]) -and $rawVal.Contains('@type') -and ($rawVal['@type'] -eq 'Line')
		if ($valIsLine) {

			if ($useV -eq 'false') { $rawVal['use'] = $false }
			if ($nestedItems.Count -gt 0) { $rawVal['items'] = $nestedItems }
			$dict[$pName] = $rawVal
		} elseif (($useV -eq 'false') -or ($nestedItems.Count -gt 0)) {
			$wrap = [ordered]@{ value = $rawVal }
			if ($useV -eq 'false') { $wrap['use'] = $false }
			if ($nestedItems.Count -gt 0) { $wrap['items'] = $nestedItems }
			$dict[$pName] = $wrap
		} else {
			$dict[$pName] = $rawVal
		}
	}
	return $dict
}


function Build-ConditionalAppearance {
	param($caNode, [string]$loc)
	if (-not $caNode) { return @() }
	$out = @()
	$i = 0
	foreach ($it in $caNode.SelectNodes("dcsset:item", $ns)) {
		$entry = [ordered]@{}

		$scopeNode = $it.SelectSingleNode("dcsset:scope", $ns)
		if ($scopeNode -and $scopeNode.HasChildNodes) {
			$null = Add-Warning -kind 'SilentDrop:scope' -loc "$loc/$i/scope" -detail "conditionalAppearance item имеет scope — не воспроизводится в DSL"
		}
		$selNode = $it.SelectSingleNode("dcsset:selection", $ns)
		if ($selNode -and $selNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
			$entry['selection'] = Build-Selection -selNode $selNode -loc "$loc/$i/selection"
		}
		$filterNode = $it.SelectSingleNode("dcsset:filter", $ns)
		if ($filterNode -and $filterNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
			$f = @()
			foreach ($fc in $filterNode.SelectNodes("dcsset:item", $ns)) {
				$f += (Build-FilterItem -itemNode $fc -loc "$loc/$i/filter")
			}
			$entry['filter'] = $f
		}
		$appNode = $it.SelectSingleNode("dcsset:appearance", $ns)
		$ap = Get-SettingsAppearance $appNode
		if ($ap -and $ap.Count -gt 0) { $entry['appearance'] = $ap }
		$presNode = $it.SelectSingleNode("dcsset:presentation", $ns)
		if ($presNode) {
			$pres = Get-MLText $presNode
			if (-not $pres) { $pres = $presNode.InnerText }
			if ($pres) { $entry['presentation'] = $pres }
		}
		$vmN = $it.SelectSingleNode("dcsset:viewMode", $ns)
		if ($vmN) { $entry['viewMode'] = $vmN.InnerText }
		$usid = Get-Text $it "dcsset:userSettingID"
		if ($usid) { $entry['userSettingID'] = 'auto' }
		$uspN = $it.SelectSingleNode("dcsset:userSettingPresentation", $ns)
		if ($uspN) {
			$usp = Get-MLText $uspN
			if ($usp) { $entry['userSettingPresentation'] = $usp }
		}

		$useV = Get-Text $it "dcsset:use"
		if ($useV -eq 'false') { $entry['use'] = $false }



		$useInDontUse = @()
		foreach ($ch in $it.ChildNodes) {
			if ($ch.NodeType -ne 'Element' -or $ch.NamespaceURI -ne 'http://v8.1c.ru/8.1/data-composition-system/settings') { continue }
			if ($ch.LocalName -match '^useIn(.+)$' -and $ch.InnerText -eq 'DontUse') {

				$shortName = ($matches[1]).Substring(0, 1).ToLower() + ($matches[1]).Substring(1)
				$useInDontUse += $shortName
			}
		}
		if ($useInDontUse.Count -gt 0) { $entry['useInDontUse'] = $useInDontUse }
		$out += $entry
		$i++
	}
	return ,$out
}




$script:outputParamTypesKnown = @{
	'Заголовок'                              = 'mltext'
	'ВыводитьЗаголовок'                      = 'dcsset:DataCompositionTextOutputType'
	'ВыводитьПараметрыДанных'                = 'dcsset:DataCompositionTextOutputType'
	'ВыводитьОтбор'                          = 'dcsset:DataCompositionTextOutputType'
	'МакетОформления'                        = 'xs:string'
	'РасположениеПолейГруппировки'           = 'dcsset:DataCompositionGroupFieldsPlacement'
	'РасположениеРеквизитов'                 = 'dcsset:DataCompositionAttributesPlacement'
	'ГоризонтальноеРасположениеОбщихИтогов'  = 'dcscor:DataCompositionTotalPlacement'
	'ВертикальноеРасположениеОбщихИтогов'    = 'dcscor:DataCompositionTotalPlacement'
	'РасположениеОбщихИтогов'                = 'dcscor:DataCompositionTotalPlacement'
	'РасположениеИтогов'                     = 'dcscor:DataCompositionTotalPlacement'
	'РасположениеГруппировки'                = 'dcsset:DataCompositionFieldGroupPlacement'
	'РасположениеРесурсов'                   = 'dcsset:DataCompositionResourcesPlacement'
	'ТипМакета'                              = 'dcsset:DataCompositionGroupTemplateType'
}

function Build-OutputParameters {
	param($opNode)
	if (-not $opNode) { return $null }
	$d = [ordered]@{}
	foreach ($it in $opNode.SelectNodes("dcscor:item", $ns)) {
		$pName = Get-Text $it "dcscor:parameter"
		$val = $it.SelectSingleNode("dcscor:value", $ns)
		if (-not $pName -or -not $val) { continue }
		$vType = Get-LocalXsiType $val

		$fullType = $null
		$ta = $val.Attributes['xsi:type']
		if ($ta) { $fullType = $ta.Value }
		if ($vType -eq 'LocalStringType') { $rawVal = Get-MLText $val }
		elseif ($vType -eq 'Font') { $rawVal = Get-FontValue $val }
		else { $rawVal = $val.InnerText }

		$nestedItems = [ordered]@{}
		foreach ($sub in $it.SelectNodes("dcscor:item", $ns)) {
			$subName = Get-Text $sub "dcscor:parameter"
			$subVal = $sub.SelectSingleNode("dcscor:value", $ns)
			if (-not $subName -or -not $subVal) { continue }
			$subType = Get-LocalXsiType $subVal
			$subFull = $null
			$subTA = $subVal.Attributes['xsi:type']
			if ($subTA) { $subFull = $subTA.Value }
			if ($subType -eq 'LocalStringType') { $subRaw = Get-MLText $subVal }
			elseif ($subType -eq 'Font') { $subRaw = Get-FontValue $subVal }
			else { $subRaw = $subVal.InnerText }


			$subTypeField = $subFull
			if ($subFull -and $subFull -match '^([^:]+):(.+)$') {
				$pfx = $matches[1]; $localName = $matches[2]
				$uri = $subVal.GetNamespaceOfPrefix($pfx)
				if ($uri -and $uri -notin @(
					'http://www.w3.org/2001/XMLSchema',
					'http://www.w3.org/2001/XMLSchema-instance',
					'http://v8.1c.ru/8.1/data-composition-system/schema',
					'http://v8.1c.ru/8.1/data-composition-system/settings',
					'http://v8.1c.ru/8.1/data-composition-system/core',
					'http://v8.1c.ru/8.1/data-composition-system/common',
					'http://v8.1c.ru/8.1/data/core',
					'http://v8.1c.ru/8.1/data/ui'
				)) {
					$subTypeField = [ordered]@{ uri = $uri; name = $localName }
				}
			}
			$entry = [ordered]@{ value = $subRaw; valueType = $subTypeField }
			$subUse = Get-Text $sub "dcscor:use"
			if ($subUse -eq 'false') { $entry['use'] = $false }
			$nestedItems[$subName] = $entry
		}

		$useV = Get-Text $it "dcscor:use"
		$vmN = $it.SelectSingleNode("dcsset:viewMode", $ns)
		$usidV = Get-Text $it "dcsset:userSettingID"
		$uspN = $it.SelectSingleNode("dcsset:userSettingPresentation", $ns)





		$typeAutoDetected = $false
		if ($script:outputParamTypesKnown.ContainsKey($pName)) {
			$mapType = $script:outputParamTypesKnown[$pName]

			if ($mapType -eq 'mltext' -and $vType -eq 'LocalStringType') { $typeAutoDetected = $true }
			elseif ($fullType -eq $mapType) { $typeAutoDetected = $true }
		}
		$typeIsCustom = $fullType -and ($fullType -notmatch '^xs:') -and ($vType -ne 'LocalStringType') -and ($vType -ne 'Font') -and -not $typeAutoDetected
		$hasExtras = ($useV -eq 'false') -or $vmN -or $usidV -or $uspN -or ($nestedItems.Count -gt 0) -or $typeIsCustom
		if ($hasExtras) {
			$wrap = [ordered]@{ value = $rawVal }
			if ($fullType -and -not (($vType -eq 'LocalStringType') -or ($vType -eq 'Font')) -and -not $typeAutoDetected) {
				$wrap['valueType'] = $fullType
			}
			if ($useV -eq 'false') { $wrap['use'] = $false }
			if ($nestedItems.Count -gt 0) { $wrap['items'] = $nestedItems }
			if ($vmN) { $wrap['viewMode'] = $vmN.InnerText }
			if ($usidV) { $wrap['userSettingID'] = 'auto' }
			if ($uspN) { $wrap['userSettingPresentation'] = Get-MLText $uspN }
			$d[$pName] = $wrap
		} else {
			$d[$pName] = $rawVal
		}
	}
	return $d
}



function Build-DataParameters {
	param($dpNode, $topParams)
	if (-not $dpNode) { return $null }
	$items = $dpNode.SelectNodes("dcscor:item", $ns)
	if ($items.Count -eq 0) { return $null }

	$visibleTop = @{}
	foreach ($tp in $topParams) {
		if (-not $tp.hidden -and -not $script:autoDatesCompanions.ContainsKey($tp.name)) {
			$visibleTop[$tp.name] = $tp
		}
	}
	$canAuto = $true
	$presentNames = @{}
	$entries = @()
	foreach ($it in $items) {
		$pn = Get-Text $it "dcscor:parameter"
		$presentNames[$pn] = $true
		$usid = Get-Text $it "dcsset:userSettingID"
		if (-not $usid) { $canAuto = $false }

		$valNode = $it.SelectSingleNode("dcscor:value", $ns)

		$use = Get-Text $it "dcscor:use"
		if ($use -eq 'false') { $canAuto = $false }

		$vmN = $it.SelectSingleNode("dcsset:viewMode", $ns)
		$uspN = $it.SelectSingleNode("dcsset:userSettingPresentation", $ns)
		if ($vmN -or $uspN) { $canAuto = $false }
		$tp = $visibleTop[$pn]
		$flags = @()
		if ($usid) { $flags += '@user' }
		if ($use -eq 'false') { $flags += '@off' }
		$vt = Get-LocalXsiType $valNode
		$vDisplay = $null
		$stdPeriodObj = $null
		if ($vt -eq 'StandardPeriod') {


			$variant = Get-Text $valNode "v8:variant"
			$sd = Get-Text $valNode "v8:startDate"
			$ed = Get-Text $valNode "v8:endDate"
			$hasExplicitDates = ($sd -and $sd -ne '0001-01-01T00:00:00') -or ($ed -and $ed -ne '0001-01-01T00:00:00')
			if ($hasExplicitDates) {
				$stdPeriodObj = [ordered]@{ variant = $variant }
				if ($sd) { $stdPeriodObj['startDate'] = $sd }
				if ($ed) { $stdPeriodObj['endDate'] = $ed }
				$canAuto = $false
			} elseif ($variant) {
				$vDisplay = $variant
				if ($vmN -or $uspN) {
					$stdPeriodObj = [ordered]@{ variant = $variant }
				}
			}
		} elseif ($vt -eq 'StandardBeginningDate') {

			$variant = Get-Text $valNode "v8:variant"
			$d = Get-Text $valNode "v8:date"
			$hasExplicitDate = $d -and $d -ne '0001-01-01T00:00:00'
			if ($hasExplicitDate) {
				$stdPeriodObj = [ordered]@{ variant = $variant; date = $d }
				$canAuto = $false
			} elseif ($variant) {
				$stdPeriodObj = [ordered]@{ variant = $variant }
				$canAuto = $false
			}
		} elseif ($vt -eq 'DesignTimeValue') {
			$vDisplay = $valNode.InnerText
		} elseif ($vt -eq 'LocalStringType') {
			$vDisplay = Get-MLText $valNode
		} else {
			if ($valNode) { $vDisplay = $valNode.InnerText }
		}

		if ($tp -and $tp.valueDisplay -ne $vDisplay) { $canAuto = $false }
		if (-not $tp) { $canAuto = $false }




		$isEmptyStringPlaceholder = ($vt -eq 'string') -and (-not $valNode.InnerText) -and ($use -eq 'false')
		if ($isEmptyStringPlaceholder) { $canAuto = $false }

		if ($stdPeriodObj -or $vmN -or $uspN -or $isEmptyStringPlaceholder) {
			$obj = [ordered]@{ parameter = $pn }
			if ($stdPeriodObj) {
				$obj['value'] = $stdPeriodObj

			} elseif ($isEmptyStringPlaceholder) {
				$obj['value'] = ''
				$obj['valueType'] = 'xs:string'
			} elseif ($null -ne $vDisplay -and $vDisplay -ne '') {

				if ($vt -eq 'boolean') { $obj['value'] = ($vDisplay -eq 'true') }
				elseif ($vt -eq 'decimal') {
					if ($vDisplay -match '^-?\d+$') { $obj['value'] = [int]$vDisplay }
					else { $obj['value'] = [double]$vDisplay }
				}
				else { $obj['value'] = $vDisplay }

				$ta = $valNode.Attributes['xsi:type']
				if ($ta) { $obj['valueType'] = $ta.Value }
			}
			if ($use -eq 'false') { $obj['use'] = $false }
			if ($usid) { $obj['userSettingID'] = 'auto' }
			if ($vmN) { $obj['viewMode'] = $vmN.InnerText }
			if ($uspN) {
				$uspV = Get-MLText $uspN
				if ($uspV) { $obj['userSettingPresentation'] = $uspV }
			}
			$entries += $obj
		} else {

			$s = $pn
			if ($null -ne $vDisplay -and $vDisplay -ne '') { $s += " = $vDisplay" }
			if ($flags) { $s += ' ' + ($flags -join ' ') }
			$entries += $s
		}
	}

	foreach ($vn in $visibleTop.Keys) { if (-not $presentNames.ContainsKey($vn)) { $canAuto = $false } }
	if ($canAuto) { return 'auto' }
	return ,$entries
}



function Get-GroupFields {
	param($parentNode, [string]$loc)
	$gFields = @()
	$gi = $parentNode.SelectSingleNode("dcsset:groupItems", $ns)
	if (-not $gi) { return ,$gFields }
	foreach ($gItem in $gi.SelectNodes("dcsset:item", $ns)) {
		$gxt = Get-LocalXsiType $gItem
		if ($gxt -eq 'GroupItemAuto') {
			$gFields += 'Auto'
		} elseif ($gxt -eq 'GroupItemField') {
			$gf = Get-Text $gItem "dcsset:field"
			$pat = Get-Text $gItem "dcsset:periodAdditionType"
			$gt = Get-Text $gItem "dcsset:groupType"


			$pabN = $gItem.SelectSingleNode("dcsset:periodAdditionBegin", $ns)
			$paeN = $gItem.SelectSingleNode("dcsset:periodAdditionEnd", $ns)
			$pab = $null; $pae = $null
			if ($pabN) {
				$pt = Get-LocalXsiType $pabN
				$pv = $pabN.InnerText
				if ($pt -eq 'Field' -or ($pv -and $pv -ne '0001-01-01T00:00:00')) { $pab = $pv }
			}
			if ($paeN) {
				$pt = Get-LocalXsiType $paeN
				$pv = $paeN.InnerText
				if ($pt -eq 'Field' -or ($pv -and $pv -ne '0001-01-01T00:00:00')) { $pae = $pv }
			}
			$isDefault = (-not $pat -or $pat -eq 'None') -and (-not $gt -or $gt -eq 'Items') -and (-not $pab) -and (-not $pae)
			if ($isDefault) {
				$gFields += $gf
			} else {
				$obj = [ordered]@{ field = $gf }
				if ($gt -and $gt -ne 'Items') { $obj['groupType'] = $gt }
				if ($pat -and $pat -ne 'None') { $obj['periodAdditionType'] = $pat }
				if ($pab) { $obj['periodAdditionBegin'] = $pab }
				if ($pae) { $obj['periodAdditionEnd'] = $pae }
				$gFields += $obj
			}
		} else {
			$gFields += (New-Sentinel -kind "GroupItem:$gxt" -loc "$loc/groupItems" -detail 'Тип элемента группировки не покрыт')
		}
	}
	return ,$gFields
}



function Build-TableAxisBlock {
	param($node, [string]$loc, [bool]$includeName = $false)
	$entry = [ordered]@{}

	$nm = Get-Text $node "dcsset:name"
	if ($nm) { $entry['name'] = $nm }
	$gf = Get-GroupFields -parentNode $node -loc $loc
	if ($gf.Count -gt 0) { $entry['groupFields'] = $gf }

	$fNode = $node.SelectSingleNode("dcsset:filter", $ns)
	if ($fNode -and $fNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
		$fa = @()
		foreach ($fc in $fNode.SelectNodes("dcsset:item", $ns)) { $fa += (Build-FilterItem -itemNode $fc -loc "$loc/filter") }
		$entry['filter'] = $fa
	}




	$ordNode = $node.SelectSingleNode("dcsset:order", $ns)
	if ($ordNode) {
		$ordItems = Build-Order -ordNode $ordNode -loc "$loc/order"
		if ($ordItems.Count -gt 0) { $entry['order'] = $ordItems } else { $entry['order'] = @() }
	} else { $entry['order'] = @() }
	$selNode = $node.SelectSingleNode("dcsset:selection", $ns)
	if ($selNode) {
		$selItems = Build-Selection -selNode $selNode -loc "$loc/selection"
		if ($selItems.Count -gt 0) { $entry['selection'] = $selItems } else { $entry['selection'] = @() }
	} else { $entry['selection'] = @() }

	$caN = $node.SelectSingleNode("dcsset:conditionalAppearance", $ns)
	if ($caN) {
		$ca = Build-ConditionalAppearance -caNode $caN -loc "$loc/ca"
		if ($ca.Count -gt 0) { $entry['conditionalAppearance'] = $ca }
	}

	$opNode = $node.SelectSingleNode("dcsset:outputParameters", $ns)
	$op = Build-OutputParameters -opNode $opNode
	if ($op -and $op.Count -gt 0) { $entry['outputParameters'] = $op }

	$children = Build-Structure -node $node -loc "$loc/children"
	if ($children.Count -gt 0) { $entry['children'] = $children }


	$avmNode = $node.SelectSingleNode("dcsset:viewMode", $ns)
	if ($avmNode) { $entry['viewMode'] = $avmNode.InnerText }
	$ausid = Get-Text $node "dcsset:userSettingID"
	if ($ausid) { $entry['userSettingID'] = 'auto' }
	$ausPresNode = $node.SelectSingleNode("dcsset:userSettingPresentation", $ns)
	if ($ausPresNode) {
		$ausPres = Get-MLText $ausPresNode
		if ($ausPres) { $entry['userSettingPresentation'] = $ausPres }
	}

	$aivmNode = $node.SelectSingleNode("dcsset:itemsViewMode", $ns)
	if ($aivmNode) { $entry['itemsViewMode'] = $aivmNode.InnerText }
	return $entry
}



function Build-Structure {
	param($node, [string]$loc)
	if (-not $node) { return @() }
	$items = @()
	$idx = 0
	foreach ($it in $node.SelectNodes("dcsset:item", $ns)) {
		$xt = Get-LocalXsiType $it
		if ($xt -eq 'StructureItemTable') {
			$entry = [ordered]@{ type = 'table' }
			$nm = Get-Text $it "dcsset:name"
			if ($nm) { $entry['name'] = $nm }
			$cols = @()
			foreach ($cn in $it.SelectNodes("dcsset:column", $ns)) {
				$cols += (Build-TableAxisBlock -node $cn -loc "$loc/$idx/column")
			}
			if ($cols.Count -gt 0) { $entry['columns'] = $cols }
			$rows = @()
			foreach ($rn in $it.SelectNodes("dcsset:row", $ns)) {
				$rows += (Build-TableAxisBlock -node $rn -loc "$loc/$idx/row" -includeName $true)
			}
			if ($rows.Count -gt 0) { $entry['rows'] = $rows }


			$tSelN = $it.SelectSingleNode("dcsset:selection", $ns)
			if ($tSelN) {
				$tSelI = Build-Selection -selNode $tSelN -loc "$loc/$idx/selection"
				if ($tSelI.Count -gt 0) { $entry['selection'] = $tSelI }
			}
			$tOpN = $it.SelectSingleNode("dcsset:outputParameters", $ns)
			$tOp = Build-OutputParameters -opNode $tOpN
			if ($tOp -and $tOp.Count -gt 0) { $entry['outputParameters'] = $tOp }
			$tCaN = $it.SelectSingleNode("dcsset:conditionalAppearance", $ns)
			if ($tCaN) {
				$tCa = Build-ConditionalAppearance -caNode $tCaN -loc "$loc/$idx/ca"
				if ($tCa.Count -gt 0) { $entry['conditionalAppearance'] = $tCa }
			}

			$tUse = Get-Text $it "dcsset:use"
			if ($tUse -eq 'false') { $entry['use'] = $false }

			foreach ($ch in $it.ChildNodes) {
				if ($ch.NodeType -ne 'Element' -or $ch.NamespaceURI -ne 'http://v8.1c.ru/8.1/data-composition-system/settings') { continue }
				if ($ch.LocalName -eq 'viewMode' -and -not $entry.Contains('viewMode')) { $entry['viewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'userSettingID' -and -not $entry.Contains('userSettingID')) { $entry['userSettingID'] = 'auto' }
				elseif ($ch.LocalName -eq 'userSettingPresentation' -and -not $entry.Contains('userSettingPresentation')) {
					$uspV = Get-MLText $ch
					if ($uspV) { $entry['userSettingPresentation'] = $uspV }
				}
				elseif ($ch.LocalName -eq 'itemsViewMode' -and -not $entry.Contains('itemsViewMode')) { $entry['itemsViewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'columnsViewMode' -and -not $entry.Contains('columnsViewMode')) { $entry['columnsViewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'rowsViewMode' -and -not $entry.Contains('rowsViewMode')) { $entry['rowsViewMode'] = $ch.InnerText }
			}
			$items += $entry
			$idx++
			continue
		}
		if ($xt -eq 'StructureItemNestedObject') {
			$entry = [ordered]@{ type = 'nestedObject' }
			$objID = Get-Text $it "dcsset:objectID"
			if ($objID) { $entry['objectID'] = $objID }
			$settingsNode = $it.SelectSingleNode("dcsset:settings", $ns)
			if ($settingsNode) {
				$nestedSettings = [ordered]@{}
				$selNode = $settingsNode.SelectSingleNode("dcsset:selection", $ns)
				$selI = Build-Selection -selNode $selNode -loc "$loc/$idx/nested/selection"
				if ($selI.Count -gt 0) { $nestedSettings['selection'] = $selI }
				$fNode = $settingsNode.SelectSingleNode("dcsset:filter", $ns)
				if ($fNode -and $fNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
					$fa = @()
					foreach ($fc in $fNode.SelectNodes("dcsset:item", $ns)) { $fa += (Build-FilterItem -itemNode $fc -loc "$loc/$idx/nested/filter") }
					$nestedSettings['filter'] = $fa
				}
				$oNode = $settingsNode.SelectSingleNode("dcsset:order", $ns)
				$oI = Build-Order -ordNode $oNode -loc "$loc/$idx/nested/order"
				if ($oI.Count -gt 0) { $nestedSettings['order'] = $oI }
				$caNode = $settingsNode.SelectSingleNode("dcsset:conditionalAppearance", $ns)
				if ($caNode) {
					$ca = Build-ConditionalAppearance -caNode $caNode -loc "$loc/$idx/nested/ca"
					if ($ca.Count -gt 0) { $nestedSettings['conditionalAppearance'] = $ca }
				}
				$opNode = $settingsNode.SelectSingleNode("dcsset:outputParameters", $ns)
				$op = Build-OutputParameters -opNode $opNode
				if ($op -and $op.Count -gt 0) { $nestedSettings['outputParameters'] = $op }
				$entry['settings'] = $nestedSettings
			}
			$items += $entry
			$idx++
			continue
		}
		if ($xt -eq 'StructureItemChart') {
			$entry = [ordered]@{ type = 'chart' }
			$nm = Get-Text $it "dcsset:name"
			if ($nm) { $entry['name'] = $nm }


			$pnList = $it.SelectNodes("dcsset:point", $ns)
			if ($pnList.Count -eq 1) {
				$entry['points'] = Build-TableAxisBlock -node $pnList[0] -loc "$loc/$idx/point"
			} elseif ($pnList.Count -gt 1) {
				$pArr = @()
				$pi = 0
				foreach ($p in $pnList) { $pArr += (Build-TableAxisBlock -node $p -loc "$loc/$idx/point[$pi]"); $pi++ }
				$entry['points'] = $pArr
			}
			$snList = $it.SelectNodes("dcsset:series", $ns)
			if ($snList.Count -eq 1) {
				$entry['series'] = Build-TableAxisBlock -node $snList[0] -loc "$loc/$idx/series"
			} elseif ($snList.Count -gt 1) {
				$sArr = @()
				$si = 0
				foreach ($s in $snList) { $sArr += (Build-TableAxisBlock -node $s -loc "$loc/$idx/series[$si]"); $si++ }
				$entry['series'] = $sArr
			}



			$selN = $it.SelectSingleNode("dcsset:selection", $ns)
			if ($selN) {
				$selI = Build-Selection -selNode $selN -loc "$loc/$idx/selection"
				if ($selI.Count -gt 0) { $entry['selection'] = $selI } else { $entry['selection'] = @() }
			} else { $entry['selection'] = @() }
			$opN = $it.SelectSingleNode("dcsset:outputParameters", $ns)
			$op = Build-OutputParameters -opNode $opN
			if ($op -and $op.Count -gt 0) { $entry['outputParameters'] = $op }

			$chUse = Get-Text $it "dcsset:use"
			if ($chUse -eq 'false') { $entry['use'] = $false }

			foreach ($ch in $it.ChildNodes) {
				if ($ch.NodeType -ne 'Element' -or $ch.NamespaceURI -ne 'http://v8.1c.ru/8.1/data-composition-system/settings') { continue }
				if ($ch.LocalName -eq 'viewMode' -and -not $entry.Contains('viewMode')) { $entry['viewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'userSettingID' -and -not $entry.Contains('userSettingID')) { $entry['userSettingID'] = 'auto' }
				elseif ($ch.LocalName -eq 'userSettingPresentation' -and -not $entry.Contains('userSettingPresentation')) {
					$uspV = Get-MLText $ch
					if ($uspV) { $entry['userSettingPresentation'] = $uspV }
				}
				elseif ($ch.LocalName -eq 'itemsViewMode' -and -not $entry.Contains('itemsViewMode')) { $entry['itemsViewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'pointsViewMode' -and -not $entry.Contains('pointsViewMode')) { $entry['pointsViewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'seriesViewMode' -and -not $entry.Contains('seriesViewMode')) { $entry['seriesViewMode'] = $ch.InnerText }
			}
			$items += $entry
			$idx++
			continue
		}


		if ($xt -and $xt -ne 'StructureItemGroup') {
			$items += (New-Sentinel -kind "StructureItem:$xt" -loc $loc -detail 'Тип структуры пока не покрыт')
			$idx++
			continue
		}
		$entry = [ordered]@{}

		$gUse = Get-Text $it "dcsset:use"
		if ($gUse -eq 'false') { $entry['use'] = $false }

		$nm = Get-Text $it "dcsset:name"
		if ($nm) { $entry['name'] = $nm }

		$gFields = Get-GroupFields -parentNode $it -loc $loc
		if ($gFields.Count -gt 0) { $entry['groupFields'] = $gFields }





		$selNode = $it.SelectSingleNode("dcsset:selection", $ns)
		if ($selNode) {
			$selItems = Build-Selection -selNode $selNode -loc "$loc/selection"
			if ($selItems.Count -gt 0) { $entry['selection'] = $selItems } else { $entry['selection'] = @() }
		} else { $entry['selection'] = @() }
		$ordNode = $it.SelectSingleNode("dcsset:order", $ns)
		if ($ordNode) {
			$ordItems = Build-Order -ordNode $ordNode -loc "$loc/order"
			if ($ordItems.Count -gt 0) { $entry['order'] = $ordItems } else { $entry['order'] = @() }
		} else { $entry['order'] = @() }
		if ($ordNode) {

			foreach ($ch in $ordNode.ChildNodes) {
				if ($ch.NodeType -ne 'Element' -or $ch.NamespaceURI -ne 'http://v8.1c.ru/8.1/data-composition-system/settings') { continue }
				if ($ch.LocalName -eq 'viewMode') { $entry['orderViewMode'] = $ch.InnerText }
				elseif ($ch.LocalName -eq 'userSettingID') { $entry['orderUserSettingID'] = 'auto' }
			}
		}

		$filterNode = $it.SelectSingleNode("dcsset:filter", $ns)
		if ($filterNode -and $filterNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
			$f = @()
			foreach ($fc in $filterNode.SelectNodes("dcsset:item", $ns)) { $f += (Build-FilterItem -itemNode $fc -loc "$loc/filter") }
			$entry['filter'] = $f
		}

		$caNode = $it.SelectSingleNode("dcsset:conditionalAppearance", $ns)
		if ($caNode) {
			$ca = Build-ConditionalAppearance -caNode $caNode -loc "$loc/ca"
			if ($ca.Count -gt 0) { $entry['conditionalAppearance'] = $ca }
		}

		$opNode = $it.SelectSingleNode("dcsset:outputParameters", $ns)
		$op = Build-OutputParameters -opNode $opNode
		if ($op -and $op.Count -gt 0) { $entry['outputParameters'] = $op }


		$children = Build-Structure -node $it -loc "$loc/children"
		if ($children.Count -gt 0) { $entry['children'] = $children }




		$gvm = $null; $givm = $null; $gusid = $null; $guspNode = $null
		foreach ($ch in $it.ChildNodes) {
			if ($ch.NodeType -ne 'Element' -or $ch.NamespaceURI -ne 'http://v8.1c.ru/8.1/data-composition-system/settings') { continue }
			if ($ch.LocalName -eq 'viewMode' -and $null -eq $gvm) { $gvm = $ch.InnerText }
			elseif ($ch.LocalName -eq 'itemsViewMode' -and $null -eq $givm) { $givm = $ch.InnerText }
			elseif ($ch.LocalName -eq 'userSettingID' -and $null -eq $gusid) { $gusid = $ch.InnerText }
			elseif ($ch.LocalName -eq 'userSettingPresentation' -and $null -eq $guspNode) { $guspNode = $ch }
		}


		if ($null -ne $gvm) { $entry['viewMode'] = $gvm }
		if ($null -ne $givm) { $entry['itemsViewMode'] = $givm }
		if ($gusid) { $entry['userSettingID'] = 'auto' }
		if ($guspNode) {
			$gusp = Get-MLText $guspNode
			if ($gusp) { $entry['userSettingPresentation'] = $gusp }
		}

		$items += $entry
		$idx++
	}
	return ,$items
}






function Is-AutoOnly($val) {
	if ($null -eq $val) { return $false }
	$arr = @($val)
	if ($arr.Count -ne 1) { return $false }
	return ($arr[0] -is [string]) -and ($arr[0] -eq 'Auto')
}





function Try-StructureShorthand {
	param($items)
	if ($items.Count -ne 1) { return $null }
	$parts = @()
	$cur = $items[0]
	while ($null -ne $cur) {

		if ($cur.Contains('type') -and $cur['type'] -ne 'group') { return $null }
		if ($cur.Contains('name')) { return $null }
		if ($cur.Contains('selection') -and -not (Is-AutoOnly $cur['selection'])) { return $null }
		if ($cur.Contains('order') -and -not (Is-AutoOnly $cur['order'])) { return $null }
		if ($cur.Contains('filter')) { return $null }
		if ($cur.Contains('viewMode')) { return $null }
		if ($cur.Contains('itemsViewMode')) { return $null }
		if ($cur.Contains('userSettingID')) { return $null }
		if ($cur.Contains('userSettingPresentation')) { return $null }
		if ($cur.Contains('use')) { return $null }
		if ($cur.Contains('conditionalAppearance')) { return $null }
		if ($cur.Contains('outputParameters')) { return $null }
		$gfs = $cur['groupFields']
		if ($null -eq $gfs -or $gfs.Count -eq 0) {

			$parts += 'details'
			break
		}
		if ($gfs.Count -ne 1) { return $null }

		if ($gfs[0] -isnot [string]) { return $null }
		$parts += $gfs[0]
		$children = $cur['children']
		if ($null -eq $children -or $children.Count -eq 0) { break }
		if ($children.Count -ne 1) { return $null }
		$cur = $children[0]
	}
	return ($parts -join ' > ')
}




$script:outputDir = $null
$script:outputBasename = $null
if ($OutputPath) {
	if (-not [System.IO.Path]::IsPathRooted($OutputPath)) {
		$OutputPath = Join-Path (Get-Location).Path $OutputPath
	}
	$script:outputDir = [System.IO.Path]::GetDirectoryName($OutputPath)
	$script:outputBasename = [System.IO.Path]::GetFileNameWithoutExtension($OutputPath)
	Load-UserStyles -dirPath $script:outputDir
}

$dataSources = @()
$dsourceNodes = $root.SelectNodes("r:dataSource", $ns)
foreach ($dsn in $dsourceNodes) {
	$nm = Get-Text $dsn "r:name"
	$tp = Get-Text $dsn "r:dataSourceType"
	$dataSources += [ordered]@{ name = $nm; type = $tp }
}

$emitDataSources = $true
if ($dataSources.Count -eq 1 -and $dataSources[0].name -eq 'ИсточникДанных1' -and $dataSources[0].type -eq 'Local') {
	$emitDataSources = $false
}



function Build-DataSet {
	param($dsNode, [string]$loc)
	$xsiType = Get-LocalXsiType $dsNode
	$name = Get-Text $dsNode "r:name"
	$ds = [ordered]@{ name = $name }

	switch ($xsiType) {
		'DataSetQuery' {
			$queryText = Get-Text $dsNode "r:query"
			$ds['query'] = Maybe-ExternalizeQuery -queryText $queryText -datasetName $name
		}
		'DataSetObject' {
			$ds['objectName'] = Get-Text $dsNode "r:objectName"
		}
		'DataSetUnion' {
			$nested = @()
			$ni = 0


			$innerNodes = @($dsNode.SelectNodes("r:item", $ns)) + @($dsNode.SelectNodes("r:dataSet", $ns))
			foreach ($nNode in $innerNodes) {
				$nested += (Build-DataSet -dsNode $nNode -loc "$loc/items[$ni]")
				$ni++
			}
			$ds['items'] = $nested
		}
		default {
			$ds['__unsupported__'] = (New-Sentinel -kind "DataSetType:$xsiType" -loc $loc -detail "Неизвестный тип набора данных")['__unsupported__']
		}
	}


	$fieldNodes = $dsNode.SelectNodes("r:field", $ns)
	if ($fieldNodes.Count -gt 0) {
		$fields = @()
		$fi = 0
		foreach ($fn in $fieldNodes) {
			$fxsi = Get-LocalXsiType $fn
			if ($fxsi -eq 'DataSetFieldField') {
				$fields += (Build-Field -fieldNode $fn -loc "$loc/field[$fi]")
			} elseif ($fxsi -eq 'DataSetFieldFolder') {

				$folderObj = [ordered]@{
					field = (Get-Text $fn "r:dataPath")
					folder = $true
				}
				$titleNode = $fn.SelectSingleNode("r:title", $ns)
				$title = Get-MLText $titleNode
				if ($title) { $folderObj['title'] = $title }
				$fields += $folderObj
			} else {
				$fields += (New-Sentinel -kind "FieldType:$fxsi" -loc "$loc/field[$fi]" -detail 'Тип поля не DataSetFieldField/Folder')
			}
			$fi++
		}
		$ds['fields'] = $fields
	}


	if ($xsiType -ne 'DataSetUnion') {
		$dsSrc = Get-Text $dsNode "r:dataSource"
		if ($emitDataSources -and $dsSrc) { $ds['dataSource'] = $dsSrc }
	}

	return $ds
}

$dataSets = @()
$dsNodes = $root.SelectNodes("r:dataSet", $ns)
$dsi = 0
foreach ($dsNode in $dsNodes) {
	$dataSets += (Build-DataSet -dsNode $dsNode -loc "dataSet[$dsi]")
	$dsi++
}



$dataSetLinks = @()
$dslNodes = $root.SelectNodes("r:dataSetLink", $ns)
foreach ($dslNode in $dslNodes) {
	$link = [ordered]@{}
	$link['sourceDataSet']         = Get-Text $dslNode.SelectSingleNode("r:sourceDataSet", $ns)
	$link['destinationDataSet']    = Get-Text $dslNode.SelectSingleNode("r:destinationDataSet", $ns)
	$link['sourceExpression']      = Get-Text $dslNode.SelectSingleNode("r:sourceExpression", $ns)
	$link['destinationExpression'] = Get-Text $dslNode.SelectSingleNode("r:destinationExpression", $ns)
	$pNode = $dslNode.SelectSingleNode("r:parameter", $ns)
	if ($pNode) { $link['parameter'] = Get-Text $pNode }
	$plaNode = $dslNode.SelectSingleNode("r:parameterListAllowed", $ns)
	if ($plaNode -and ((Get-Text $plaNode) -eq 'true')) { $link['parameterListAllowed'] = $true }
	$seNode = $dslNode.SelectSingleNode("r:startExpression", $ns)
	if ($seNode) { $link['startExpression'] = Get-Text $seNode }
	$lceNode = $dslNode.SelectSingleNode("r:linkConditionExpression", $ns)
	if ($lceNode) { $link['linkConditionExpression'] = Get-Text $lceNode }
	$dataSetLinks += $link
}



$calculatedFields = @()
$cfNodes = $root.SelectNodes("r:calculatedField", $ns)
$ci = 0
foreach ($cf in $cfNodes) {
	$calculatedFields += (Build-CalcField -cfNode $cf -loc "calculatedField[$ci]")
	$ci++
}



$totalFields = @()
$tfNodes = $root.SelectNodes("r:totalField", $ns)
foreach ($tf in $tfNodes) { $totalFields += (Build-TotalField -tfNode $tf) }



$script:autoDatesCompanions = @{}

$paramsRaw = @()
$pi = 0
$pNodes = $root.SelectNodes("r:parameter", $ns)
foreach ($p in $pNodes) {
	$paramsRaw += (Build-Parameter -pNode $p -loc "parameter[$pi]")
	$pi++
}




$paramByName = @{}
foreach ($p in $paramsRaw) { $paramByName[$p.name] = $p }

$removedNames = @{}
$script:autoDatesCompanions = @{}
foreach ($p in $paramsRaw) {
	if ($p.typeShort -ne 'StandardPeriod') { continue }
	$parentName = $p.name
	$startExpr = '&' + $parentName + '.ДатаНачала'
	$endExpr   = '&' + $parentName + '.ДатаОкончания'
	$startMatch = $null
	$endMatch = $null
	foreach ($q in $paramsRaw) {
		if ($q.name -eq $parentName) { continue }
		if ($q.expression -eq $startExpr) { $startMatch = $q.name }
		elseif ($q.expression -eq $endExpr) { $endMatch = $q.name }
	}







	$beginP = if ($startMatch) { $paramByName[$startMatch] } else { $null }
	$endP   = if ($endMatch)   { $paramByName[$endMatch]   } else { $null }
	$hasNotAField = ($beginP -and $beginP.notAField) -or ($endP -and $endP.notAField)
	if ($startMatch -eq 'НачалоПериода' -and $endMatch -eq 'КонецПериода' -and -not $hasNotAField) {
		$p['autoDates'] = $true
		$removedNames[$startMatch] = $true
		$removedNames[$endMatch] = $true
		$script:autoDatesCompanions[$startMatch] = $true
		$script:autoDatesCompanions[$endMatch]   = $true
	}
}

$parameters = @()
foreach ($p in $paramsRaw) {
	if ($removedNames.ContainsKey($p.name)) { continue }
	$parameters += (Render-Parameter -p $p)
}



$out = [ordered]@{}
if ($emitDataSources) { $out['dataSources'] = $dataSources }
$out['dataSets'] = $dataSets
if ($dataSetLinks.Count -gt 0) { $out['dataSetLinks'] = $dataSetLinks }
if ($calculatedFields.Count -gt 0) { $out['calculatedFields'] = $calculatedFields }
if ($totalFields.Count -gt 0)      { $out['totalFields'] = $totalFields }
if ($parameters.Count -gt 0)       { $out['parameters'] = $parameters }



$templates = @()
$tNodes = $root.SelectNodes("r:template", $ns)
$ti = 0
foreach ($tn in $tNodes) {
	$templates += (Build-Template -templateNode $tn -loc "template[$ti]")
	$ti++
}
if ($templates.Count -gt 0) { $out['templates'] = $templates }




$fieldTemplates = @()
foreach ($ftn in $root.SelectNodes("r:fieldTemplate", $ns)) {
	$ftField = Get-Text $ftn "r:field"
	$ftTempl = Get-Text $ftn "r:template"
	$fieldTemplates += [ordered]@{ field = $ftField; template = $ftTempl }
}
if ($fieldTemplates.Count -gt 0) { $out['fieldTemplates'] = $fieldTemplates }



$groupTemplates = @()

foreach ($ght in $root.SelectNodes("r:groupHeaderTemplate", $ns)) {
	$entry = [ordered]@{}
	$gn = Get-Text $ght "r:groupName"
	$gf = Get-Text $ght "r:groupField"
	if ($gn) { $entry['groupName'] = $gn }
	if ($gf) { $entry['groupField'] = $gf }
	$entry['templateType'] = 'GroupHeader'
	$entry['template'] = Get-Text $ght "r:template"
	$groupTemplates += $entry
}

foreach ($gt in $root.SelectNodes("r:groupTemplate", $ns)) {
	$entry = [ordered]@{}
	$gn = Get-Text $gt "r:groupName"
	$gf = Get-Text $gt "r:groupField"
	if ($gn) { $entry['groupName'] = $gn }
	if ($gf) { $entry['groupField'] = $gf }
	$entry['templateType'] = Get-Text $gt "r:templateType"
	$entry['template'] = Get-Text $gt "r:template"
	$groupTemplates += $entry
}
if ($groupTemplates.Count -gt 0) { $out['groupTemplates'] = $groupTemplates }



$settingsVariants = @()
$svNodes = $root.SelectNodes("r:settingsVariant", $ns)
$vi = 0
foreach ($sv in $svNodes) {
	$vname = Get-Text $sv "dcsset:name"
	$presNode = $sv.SelectSingleNode("dcsset:presentation", $ns)
	$presentation = Get-MLText $presNode

	$settingsNode = $sv.SelectSingleNode("dcsset:settings", $ns)
	$settings = [ordered]@{}


	function Get-BlockVM($node) {
		if (-not $node) { return $null }
		foreach ($child in $node.ChildNodes) {
			if ($child.NodeType -eq 'Element' -and $child.LocalName -eq 'viewMode' -and $child.NamespaceURI -eq 'http://v8.1c.ru/8.1/data-composition-system/settings') {
				return $child.InnerText
			}
		}
		return $null
	}


	function Get-BlockUSID($node) {
		if (-not $node) { return $null }
		foreach ($child in $node.ChildNodes) {
			if ($child.NodeType -eq 'Element' -and $child.LocalName -eq 'userSettingID' -and $child.NamespaceURI -eq 'http://v8.1c.ru/8.1/data-composition-system/settings') {
				return $child.InnerText
			}
		}
		return $null
	}


	$ufNode = $settingsNode.SelectSingleNode("dcsset:userFields", $ns)
	if ($ufNode) {
		$ufList = @()
		$ufi = 0
		foreach ($ufItem in $ufNode.SelectNodes("dcsset:item", $ns)) {
			$uxt = Get-LocalXsiType $ufItem
			$entry = [ordered]@{}
			$dp = Get-Text $ufItem "dcsset:dataPath"
			if ($dp) { $entry['dataPath'] = $dp }
			$titleN = $ufItem.SelectSingleNode("dcsset:lwsTitle", $ns)
			$titleV = Get-MLText $titleN
			if ($titleV) { $entry['title'] = $titleV }
			if ($uxt -eq 'UserFieldExpression') {
				$dExN = $ufItem.SelectSingleNode("dcsset:detailExpression", $ns)
				$dEpN = $ufItem.SelectSingleNode("dcsset:detailExpressionPresentation", $ns)
				$tExN = $ufItem.SelectSingleNode("dcsset:totalExpression", $ns)
				$tEpN = $ufItem.SelectSingleNode("dcsset:totalExpressionPresentation", $ns)
				if ($dExN -or $dEpN) {
					$d = [ordered]@{}
					if ($dExN) { $d['expression'] = $dExN.InnerText }
					if ($dEpN) { $d['presentation'] = $dEpN.InnerText }
					$entry['detail'] = $d
				}
				if ($tExN -or $tEpN) {
					$t = [ordered]@{}
					if ($tExN) { $t['expression'] = $tExN.InnerText }
					if ($tEpN) { $t['presentation'] = $tEpN.InnerText }
					$entry['total'] = $t
				}
			} elseif ($uxt -eq 'UserFieldCase') {
				$casesNode = $ufItem.SelectSingleNode("dcsset:cases", $ns)
				$casesArr = @()
				if ($casesNode) {
					foreach ($caseItem in $casesNode.SelectNodes("dcsset:item", $ns)) {
						$ce = [ordered]@{}
						$cfNode = $caseItem.SelectSingleNode("dcsset:filter", $ns)
						if ($cfNode -and $cfNode.SelectNodes("dcsset:item", $ns).Count -gt 0) {
							$cfa = @()
							foreach ($cfi in $cfNode.SelectNodes("dcsset:item", $ns)) { $cfa += (Build-FilterItem -itemNode $cfi -loc "variant[$vi]/userField/case/filter") }
							$ce['filter'] = $cfa
						}
						$cvNode = $caseItem.SelectSingleNode("dcsset:value", $ns)
						if ($cvNode) {
							$cvType = Get-LocalXsiType $cvNode
							$cvText = $cvNode.InnerText
							if ($cvType -eq 'boolean') { $ce['value'] = ($cvText -eq 'true') }
							elseif ($cvType -eq 'decimal') {
								if ($cvText -match '^-?\d+$') { $ce['value'] = [int]$cvText }
								else { $ce['value'] = [double]$cvText }
							}
							else { $ce['value'] = $cvText }
						}
						$cpNode = $caseItem.SelectSingleNode("dcsset:lwsPresentationValue", $ns)
						$cpV = Get-MLText $cpNode
						if ($cpV) { $ce['presentation'] = $cpV }
						$casesArr += $ce
					}
				}
				$entry['cases'] = $casesArr
			} else {
				$entry['__unsupported__'] = (New-Sentinel -kind "UserField:$uxt" -loc "variant[$vi]/userField[$ufi]" -detail 'Неизвестный тип пользовательского поля')['__unsupported__']
			}
			$ufList += $entry
			$ufi++
		}
		if ($ufList.Count -gt 0) { $settings['userFields'] = $ufList }
	}


	$selTop = $settingsNode.SelectSingleNode("dcsset:selection", $ns)
	$selItems = Build-Selection -selNode $selTop -loc "variant[$vi]/selection"



	if ($selItems.Count -gt 0) { $settings['selection'] = $selItems } else { $settings['selection'] = @() }

	$svm = Get-BlockVM $selTop
	if ($null -ne $svm) { $settings['selectionViewMode'] = $svm }
	$susid = Get-BlockUSID $selTop
	if ($susid) { $settings['selectionUserSettingID'] = 'auto' }


	$fTop = $settingsNode.SelectSingleNode("dcsset:filter", $ns)
	if ($fTop -and $fTop.SelectNodes("dcsset:item", $ns).Count -gt 0) {
		$fa = @()
		foreach ($fc in $fTop.SelectNodes("dcsset:item", $ns)) { $fa += (Build-FilterItem -itemNode $fc -loc "variant[$vi]/filter") }
		$settings['filter'] = $fa
	}
	$fvm = Get-BlockVM $fTop
	if ($null -ne $fvm) { $settings['filterViewMode'] = $fvm }
	$fusid = Get-BlockUSID $fTop
	if ($fusid) { $settings['filterUserSettingID'] = 'auto' }


	$ordTop = $settingsNode.SelectSingleNode("dcsset:order", $ns)
	$ordItems = Build-Order -ordNode $ordTop -loc "variant[$vi]/order"
	if ($ordItems.Count -gt 0) { $settings['order'] = $ordItems }
	$ovm = Get-BlockVM $ordTop
	if ($null -ne $ovm) { $settings['orderViewMode'] = $ovm }
	$ousid = Get-BlockUSID $ordTop
	if ($ousid) { $settings['orderUserSettingID'] = 'auto' }


	$caTop = $settingsNode.SelectSingleNode("dcsset:conditionalAppearance", $ns)
	if ($caTop) {
		$ca = Build-ConditionalAppearance -caNode $caTop -loc "variant[$vi]/ca"
		if ($ca.Count -gt 0) { $settings['conditionalAppearance'] = $ca }
	}
	$cavm = Get-BlockVM $caTop
	if ($null -ne $cavm) { $settings['conditionalAppearanceViewMode'] = $cavm }
	$causid = Get-BlockUSID $caTop
	if ($causid) { $settings['conditionalAppearanceUserSettingID'] = 'auto' }


	$opTop = $settingsNode.SelectSingleNode("dcsset:outputParameters", $ns)
	$op = Build-OutputParameters -opNode $opTop
	if ($op -and $op.Count -gt 0) { $settings['outputParameters'] = $op }


	$dpTop = $settingsNode.SelectSingleNode("dcsset:dataParameters", $ns)
	$dp = Build-DataParameters -dpNode $dpTop -topParams $paramsRaw
	if ($null -ne $dp) { $settings['dataParameters'] = $dp }


	$structItems = Build-Structure -node $settingsNode -loc "variant[$vi]/structure"
	if ($structItems.Count -gt 0) {
		$short = Try-StructureShorthand $structItems
		if ($short) { $settings['structure'] = $short }
		else        { $settings['structure'] = $structItems }
	} else { $settings['structure'] = @() }


	$sivmNode = $settingsNode.SelectSingleNode("dcsset:itemsViewMode", $ns)
	if ($sivmNode) { $settings['itemsViewMode'] = $sivmNode.InnerText }


	$apNode = $settingsNode.SelectSingleNode("dcsset:additionalProperties", $ns)
	if ($apNode) {
		$apDict = [ordered]@{}
		foreach ($prop in $apNode.SelectNodes("v8:Property", $ns)) {
			$pName = $prop.GetAttribute("name")
			$valEl = $prop.SelectSingleNode("v8:Value", $ns)
			if ($pName -and $valEl) { $apDict[$pName] = $valEl.InnerText }
		}
		if ($apDict.Count -gt 0) { $settings['additionalProperties'] = $apDict }
	}

	$entry = [ordered]@{ name = $vname }
	if ($presentation -and $presentation -ne $vname) { $entry['title'] = $presentation }
	$entry['settings'] = $settings
	$settingsVariants += $entry
	$vi++
}
if ($settingsVariants.Count -gt 0) { $out['settingsVariants'] = $settingsVariants }



$json = ConvertTo-CompactJson -obj $out

if ($OutputPath) {
	$enc = New-Object System.Text.UTF8Encoding($false)
	[System.IO.File]::WriteAllText($OutputPath, $json, $enc)
	Save-UserStyles -dirPath $script:outputDir
	Save-QueryFiles

	if ($script:warnings.Count -gt 0) {
		$wPath = [System.IO.Path]::ChangeExtension($OutputPath, $null).TrimEnd('.') + '.warnings.md'
		$sb = New-Object System.Text.StringBuilder
		[void]$sb.AppendLine("# skd-decompile warnings")
		[void]$sb.AppendLine("")
		[void]$sb.AppendLine("Source: $TemplatePath")
		[void]$sb.AppendLine("")
		foreach ($w in $script:warnings) {
			$wId = $w.id; $wKind = $w.kind; $wLoc = $w.loc; $wDetail = $w.detail
			[void]$sb.AppendLine("- **$wId** ($wKind) at $wLoc — $wDetail")
		}
		[System.IO.File]::WriteAllText($wPath, $sb.ToString(), $enc)
		Write-Host "Warnings: $wPath ($($script:warnings.Count) issue(s))" -ForegroundColor Yellow
	}

	[Console]::Error.WriteLine("Decompiled: dataSets=$($dataSets.Count), calc=$($calculatedFields.Count), totals=$($totalFields.Count), params=$($parameters.Count), templates=$($templates.Count), groupTemplates=$($groupTemplates.Count), variants=$($settingsVariants.Count), warnings=$($script:warnings.Count)")
} else {
	Write-Output $json
	if ($script:warnings.Count -gt 0) {
		[Console]::Error.WriteLine("Warnings ($($script:warnings.Count)):")
		foreach ($w in $script:warnings) {
			[Console]::Error.WriteLine("  $($w.id) [$($w.kind)] $($w.loc): $($w.detail)")
		}
	}
}
