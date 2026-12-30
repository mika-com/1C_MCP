[CmdletBinding(PositionalBinding=$false)]
param(
	[Parameter(Mandatory)]
	[Alias('Path')]
	[string]$ObjectPath,

	[string]$OutputPath
)

try {
	$utf8 = New-Object System.Text.UTF8Encoding $false
	[Console]::InputEncoding = $utf8
	[Console]::OutputEncoding = $utf8
	$OutputEncoding = $utf8
} catch {}

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

if (-not (Test-Path -LiteralPath $ObjectPath)) {
	[Console]::Error.WriteLine("meta-decompile: файл не найден: $ObjectPath"); exit 2
}


function ConvertTo-CompactJson {
	param($node, [int]$depth = 0)
	$pad = "  " * $depth
	$pad1 = "  " * ($depth + 1)
	if ($null -eq $node) { return "null" }
	if ($node -is [bool]) { return $(if ($node) { "true" } else { "false" }) }
	if ($node -is [int] -or $node -is [long] -or $node -is [double]) { return "$node" }
	if ($node -is [System.Collections.IDictionary]) {
		if ($node.Count -eq 0) { return "{}" }
		$items = @()
		foreach ($k in $node.Keys) {
			$items += "$pad1$(Quote-Json ([string]$k)): $(ConvertTo-CompactJson $node[$k] ($depth + 1))"
		}
		return "{`n" + ($items -join ",`n") + "`n$pad}"
	}
	if ($node -is [System.Collections.IList]) {
		if ($node.Count -eq 0) { return "[]" }

		$allScalar = $true
		foreach ($e in $node) { if ($e -is [System.Collections.IDictionary] -or $e -is [System.Collections.IList]) { $allScalar = $false; break } }
		if ($allScalar) {
			$items = @(); foreach ($e in $node) { $items += (ConvertTo-CompactJson $e ($depth + 1)) }
			return "[" + ($items -join ", ") + "]"
		}
		$items = @(); foreach ($e in $node) { $items += "$pad1$(ConvertTo-CompactJson $e ($depth + 1))" }
		return "[`n" + ($items -join ",`n") + "`n$pad]"
	}
	return Quote-Json ([string]$node)
}
function Quote-Json {
	param([string]$s)
	$sb = New-Object System.Text.StringBuilder
	[void]$sb.Append('"')
	foreach ($ch in $s.ToCharArray()) {
		switch ($ch) {
			'"'  { [void]$sb.Append('\"') }
			'\'  { [void]$sb.Append('\\') }
			"`n" { [void]$sb.Append('\n') }
			"`r" { [void]$sb.Append('\r') }
			"`t" { [void]$sb.Append('\t') }
			default {
				if ([int]$ch -lt 32) { [void]$sb.Append(('\u{0:x4}' -f [int]$ch)) }
				else { [void]$sb.Append($ch) }
			}
		}
	}
	[void]$sb.Append('"')
	return $sb.ToString()
}


$doc = New-Object System.Xml.XmlDocument
$doc.PreserveWhitespace = $true
$doc.Load((Resolve-Path -LiteralPath $ObjectPath).Path)
$nsm = New-Object System.Xml.XmlNamespaceManager($doc.NameTable)
$nsm.AddNamespace('md',  'http://v8.1c.ru/8.3/MDClasses')
$nsm.AddNamespace('v8',  'http://v8.1c.ru/8.1/data/core')
$nsm.AddNamespace('xr',  'http://v8.1c.ru/8.3/xcf/readable')
$nsm.AddNamespace('xsi', 'http://www.w3.org/2001/XMLSchema-instance')
$nsm.AddNamespace('app', 'http://v8.1c.ru/8.2/managed-application/core')

$rootEl = $doc.DocumentElement
if ($rootEl.LocalName -ne 'MetaDataObject') {
	[Console]::Error.WriteLine("meta-decompile: ожидался root <MetaDataObject>, получен <$($rootEl.LocalName)>"); exit 3
}

$objNode = $null
foreach ($c in $rootEl.ChildNodes) { if ($c.NodeType -eq 'Element') { $objNode = $c; break } }
if (-not $objNode) { [Console]::Error.WriteLine("meta-decompile: пустой MetaDataObject"); exit 3 }
$objType = $objNode.LocalName

if ($objType -notin @('Catalog', 'ExchangePlan', 'ChartOfCharacteristicTypes', 'ChartOfAccounts', 'ChartOfCalculationTypes', 'Document', 'InformationRegister', 'AccumulationRegister', 'AccountingRegister', 'CalculationRegister', 'BusinessProcess', 'Task', 'Enum', 'Report', 'DataProcessor', 'Constant', 'DefinedType', 'FunctionalOption', 'DocumentJournal', 'Sequence', 'FilterCriterion', 'DocumentNumerator', 'SettingsStorage', 'CommonModule', 'EventSubscription', 'ScheduledJob', 'CommonForm', 'SessionParameter', 'CommonCommand', 'CommandGroup', 'CommonAttribute', 'FunctionalOptionsParameter', 'WSReference', 'CommonPicture', 'CommonTemplate', 'HTTPService', 'WebService', 'ExternalDataSource')) {
	[Console]::Error.WriteLine("meta-decompile: тип '$objType' пока не поддержан (…, CommonPicture, CommonTemplate)"); exit 3
}

$props = $objNode.SelectSingleNode('md:Properties', $nsm)
function P { param([string]$tag) $n = $props.SelectSingleNode("md:$tag", $nsm); if ($n) { return $n.InnerText } else { return $null } }


function Get-MLru {
	param($node)
	if (-not $node) { return $null }
	$it = $node.SelectSingleNode("v8:item[v8:lang='ru']/v8:content", $nsm)
	if ($it) { return $it.InnerText }
	return $null
}


function Get-MLValue {
	param($node)
	if (-not $node) { return $null }
	$items = @($node.SelectNodes('v8:item', $nsm))
	if ($items.Count -eq 0) { return $null }
	if ($items.Count -eq 1) {
		$lang = $items[0].SelectSingleNode('v8:lang', $nsm).InnerText
		$content = $items[0].SelectSingleNode('v8:content', $nsm).InnerText

		if ($lang -eq 'ru') { if ($content -eq '') { return $null } else { return $content } }
	}
	$o = [ordered]@{}
	foreach ($it in $items) {
		$l = $it.SelectSingleNode('v8:lang', $nsm).InnerText
		$c = $it.SelectSingleNode('v8:content', $nsm).InnerText
		$o[$l] = $c
	}
	return $o
}


function Split-CamelWords {
	param([string]$name)
	if (-not $name) { return $name }
	$result = [regex]::Replace($name, '([а-яё])([А-ЯЁ])', '$1 $2')
	$result = [regex]::Replace($result, '([a-z])([A-Z])', '$1 $2')


	if ($result.Length -gt 1) {
		$chars = $result.ToCharArray()
		$n = $chars.Length
		$keep = New-Object 'bool[]' $n
		$i = 0
		while ($i -lt $n) {
			if ([char]::IsUpper($chars[$i])) {
				$j = $i
				while ($j -lt $n -and [char]::IsUpper($chars[$j])) { $j++ }
				$afterBoundary = ($j -eq $n) -or (-not [char]::IsLetter($chars[$j]))
				if (($j - $i) -ge 2 -and $afterBoundary) { for ($k = $i; $k -lt $j; $k++) { $keep[$k] = $true } }
				$i = $j
			} else { $i++ }
		}
		$sb = New-Object System.Text.StringBuilder
		for ($idx = 0; $idx -lt $n; $idx++) {
			$c = $chars[$idx]
			if ($idx -eq 0 -or $keep[$idx]) { [void]$sb.Append($c) }
			elseif ([char]::IsUpper($c)) { [void]$sb.Append([char]::ToLower($c)) }
			else { [void]$sb.Append($c) }
		}
		$result = $sb.ToString()
	}
	return $result
}

$objName = P 'Name'


function Strip-NsPrefix { param([string]$s) if ($s -match ':') { return ($s -split ':', 2)[1] } else { return $s } }
function Get-TypeShorthand {
	param($typeNode)
	if (-not $typeNode) { return "" }
	$parts = @()
	$children = @($typeNode.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
	for ($i = 0; $i -lt $children.Count; $i++) {
		$c = $children[$i]
		$ln = $c.LocalName
		if ($ln -eq 'Type') {
			$raw = $c.InnerText.Trim()
			$next = if ($i + 1 -lt $children.Count) { $children[$i+1] } else { $null }
			switch -regex ($raw) {
				'(^|:)boolean$'    { $parts += 'Boolean'; break }
				'(^|:)string$'     {
					$len = '10'; $al = ''
					$sq = if ($next -and $next.LocalName -eq 'StringQualifiers') { $next } else { $typeNode.SelectSingleNode('v8:StringQualifiers', $nsm) }
					if ($sq) {
						$l = $sq.SelectSingleNode('v8:Length', $nsm); if ($l) { $len = $l.InnerText }
						$aln = $sq.SelectSingleNode('v8:AllowedLength', $nsm); if ($aln -and $aln.InnerText -eq 'Fixed') { $al = ',fixed' }
					}
					$parts += "String($len$al)"; break
				}
				'(^|:)decimal$'    {
					$d = '10'; $f = '0'; $sign = ''
					$nq = if ($next -and $next.LocalName -eq 'NumberQualifiers') { $next } else { $typeNode.SelectSingleNode('v8:NumberQualifiers', $nsm) }
					if ($nq) {
						$dn = $nq.SelectSingleNode('v8:Digits', $nsm); if ($dn) { $d = $dn.InnerText }
						$fn = $nq.SelectSingleNode('v8:FractionDigits', $nsm); if ($fn) { $f = $fn.InnerText }
						$sn = $nq.SelectSingleNode('v8:AllowedSign', $nsm); if ($sn -and $sn.InnerText -eq 'Nonnegative') { $sign = ',nonneg' }
					}
					$parts += "Number($d,$f$sign)"; break
				}
				'(^|:)dateTime$'   {
					$fr = 'DateTime'
					$dq = if ($next -and $next.LocalName -eq 'DateQualifiers') { $next } else { $typeNode.SelectSingleNode('v8:DateQualifiers', $nsm) }
					if ($dq) { $dn = $dq.SelectSingleNode('v8:DateFractions', $nsm); if ($dn) { $fr = $dn.InnerText } }
					$parts += $fr; break
				}
				'(^|:)base64Binary$' {



					$bq = $typeNode.SelectSingleNode('v8:BinaryDataQualifiers', $nsm)
					if ($bq) {
						$blen = $bq.SelectSingleNode('v8:Length', $nsm)
						$bal = $bq.SelectSingleNode('v8:AllowedLength', $nsm)
						$blenVal = if ($blen) { $blen.InnerText.Trim() } else { "" }
						$balVal = if ($bal) { $bal.InnerText.Trim() } else { "" }


						if ($balVal -eq 'Variable' -and $blenVal) { $parts += "BinaryData($blenVal)" }
						elseif ($blenVal -and $blenVal -ne '4294967292') { $parts += "BinaryData($blenVal,fixed)" }
						else { $parts += 'BinaryData' }
					} else { $parts += 'BinaryData(0)' }
					break
				}
				default            { $parts += (Strip-NsPrefix $raw) }
			}
		} elseif ($ln -eq 'TypeSet') {
			$parts += (Strip-NsPrefix $c.InnerText.Trim())
		}
	}
	return ($parts -join ' + ')
}



function Convert-ChScalarNode {
	param($vN)


	if ($vN.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -eq 'true') { return $null }
	$xt = $vN.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
	$txt = $vN.InnerText
	if ($xt -match 'boolean$') { return ($txt -eq 'true') }
	if ($xt -match 'decimal$') {
		if ($txt -match '^-?\d+$') { return [int]$txt }
		return [double]::Parse($txt, [System.Globalization.CultureInfo]::InvariantCulture)
	}


	if ($xt -match 'DesignTimeRef$' -and $txt -eq '') { return [ordered]@{ emptyRef = $true } }
	return $txt
}

function Get-ChoiceParamValue {
	param($valNode)
	$xt = $valNode.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
	if ($xt -match 'FixedArray$') {
		$arr = [System.Collections.ArrayList]@()
		foreach ($sub in @($valNode.SelectNodes('v8:Value', $nsm))) { [void]$arr.Add((Convert-ChScalarNode $sub)) }
		return ,$arr
	}
	return Convert-ChScalarNode $valNode
}


function Parse-ChoiceParameterLinks {
	param($parent, [string]$tag)
	$node = $parent.SelectSingleNode($tag, $nsm)
	if (-not $node) { return $null }
	$links = @($node.SelectNodes('xr:Link', $nsm))
	if ($links.Count -eq 0) { return $null }
	$arr = [System.Collections.ArrayList]@()
	foreach ($lk in $links) {
		$lName = $lk.SelectSingleNode('xr:Name', $nsm).InnerText
		$lDp = $lk.SelectSingleNode('xr:DataPath', $nsm).InnerText
		$vcN = $lk.SelectSingleNode('xr:ValueChange', $nsm); $vcv = if ($vcN) { $vcN.InnerText } else { 'Clear' }
		if ($vcv -eq 'Clear') { [void]$arr.Add("$lName=$lDp") }
		else { [void]$arr.Add([ordered]@{ name = $lName; dataPath = $lDp; valueChange = $vcv }) }
	}
	return $arr
}

function Parse-ChoiceParameters {
	param($parent, [string]$tag)
	$node = $parent.SelectSingleNode($tag, $nsm)
	if (-not $node) { return $null }
	$items = @($node.SelectNodes('app:item', $nsm))
	if ($items.Count -eq 0) { return $null }
	$arr = [System.Collections.ArrayList]@()
	foreach ($it in $items) {
		$pName = $it.GetAttribute('name')
		$valN = $it.SelectSingleNode('app:value', $nsm)
		$nilAttr = if ($valN) { $valN.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') } else { '' }
		if (-not $valN -or $nilAttr -eq 'true') { [void]$arr.Add([ordered]@{ name = $pName }) }
		else { $o = [ordered]@{ name = $pName }; $o['value'] = Get-ChoiceParamValue $valN; [void]$arr.Add($o) }
	}
	return $arr
}



function Attr-ToDsl {
	param($attrNode)
	$ap = $attrNode.SelectSingleNode('md:Properties', $nsm)
	$nm = ($ap.SelectSingleNode('md:Name', $nsm)).InnerText


	$edsNids = $ap.SelectSingleNode('md:NameInDataSource', $nsm)
	$edsRo = $ap.SelectSingleNode('md:ReadOnly', $nsm)
	$edsNull = $ap.SelectSingleNode('md:AllowNull', $nsm)
	$ts = Get-TypeShorthand ($ap.SelectSingleNode('md:Type', $nsm))
	$flags = @()
	$fc = $ap.SelectSingleNode('md:FillChecking', $nsm); if ($fc -and $fc.InnerText -eq 'ShowError') { $flags += 'req' }
	$ix = $ap.SelectSingleNode('md:Indexing', $nsm)
	if ($ix) { if ($ix.InnerText -eq 'Index') { $flags += 'index' } elseif ($ix.InnerText -eq 'IndexWithAdditionalOrder') { $flags += 'indexAdditional' } }
	$ml = $ap.SelectSingleNode('md:MultiLine', $nsm); if ($ml -and $ml.InnerText -eq 'true') { $flags += 'multiline' }
	if ($edsRo -and $edsRo.InnerText -eq 'true') { $flags += 'readonly' }
	if ($edsNull -and $edsNull.InnerText -eq 'true') { $flags += 'nullable' }


	$synNode = $ap.SelectSingleNode('md:Synonym', $nsm)
	$synVal = Get-MLValue $synNode
	$synCustom = $false


	$synEmpty = ($synNode -and $null -eq $synVal)
	if ($synVal -is [string]) { if ($synVal -cne (Split-CamelWords $nm)) { $synCustom = $true } }
	elseif ($null -ne $synVal) { $synCustom = $true }
	$ttVal = Get-MLValue ($ap.SelectSingleNode('md:ToolTip', $nsm))



	$en = { param($tag) $n = $ap.SelectSingleNode("md:$tag", $nsm); if ($n) { $n.InnerText } else { $null } }
	$extra = [ordered]@{}
	$v = & $en 'Comment'; if ($v) { $extra['comment'] = $v }
	$v = & $en 'FullTextSearch'; if ($v -and $v -ne 'Use') { $extra['fullTextSearch'] = $v }
	$v = & $en 'FillFromFillingValue'; if ($v -eq 'true') { $extra['fillFromFillingValue'] = $true }
	$v = & $en 'CreateOnInput'; if ($v -and $v -ne 'Auto') { $extra['createOnInput'] = $v }
	$v = & $en 'QuickChoice'; if ($v -and $v -ne 'Auto') { $extra['quickChoice'] = $v }
	$v = & $en 'DataHistory'; if ($v -and $v -ne 'Use') { $extra['dataHistory'] = $v }
	$v = & $en 'Use'; if ($v -and $v -ne 'ForItem') { $extra['use'] = $v }
	$v = & $en 'PasswordMode'; if ($v -eq 'true') { $extra['passwordMode'] = $true }
	$v = & $en 'Mask'; if ($v) { $extra['mask'] = $v }
	$v = & $en 'ChoiceHistoryOnInput'; if ($v -and $v -ne 'Auto') { $extra['choiceHistoryOnInput'] = $v }
	$v = & $en 'FillChecking'; if ($v -eq 'ShowWarning') { $extra['fillChecking'] = 'ShowWarning' }
	$v = & $en 'ExtendedEdit'; if ($v -eq 'true') { $extra['extendedEdit'] = $true }
	$v = & $en 'MarkNegatives'; if ($v -eq 'true') { $extra['markNegatives'] = $true }
	$v = & $en 'ChoiceFoldersAndItems'; if ($v -and $v -ne 'Items') { $extra['choiceFoldersAndItems'] = $v }
	$v = & $en 'ChoiceForm'; if ($v) { $extra['choiceForm'] = $v }

	$v = & $en 'Master'; if ($v -eq 'true') { $extra['master'] = $true }
	$v = & $en 'MainFilter'; if ($v -eq 'true') { $extra['mainFilter'] = $true }
	$v = & $en 'DenyIncompleteValues'; if ($v -eq 'true') { $extra['denyIncompleteValues'] = $true }
	$v = & $en 'UseInTotals'; if ($v -eq 'false') { $extra['useInTotals'] = $false }


	$v = & $en 'TypeReductionMode'; if ($v -and $v -ne 'TransformValues') { $extra['typeReductionMode'] = $v }
	$v = & $en 'BaseDimension'; if ($v -eq 'true') { $extra['baseDimension'] = $true }
	$v = & $en 'ScheduleLink'; if ($v) { $extra['scheduleLink'] = $v }
	$v = & $en 'Balance'; if ($v -eq 'true') { $extra['balance'] = $true }
	$v = & $en 'AccountingFlag'; if ($v) { $extra['accountingFlag'] = $v }
	$v = & $en 'ExtDimensionAccountingFlag'; if ($v) { $extra['extDimensionAccountingFlag'] = $v }
	$v = & $en 'AddressingDimension'; if ($v) { $extra['addressingDimension'] = $v }

	foreach ($mm in @('MinValue','MaxValue')) {
		$mn = $ap.SelectSingleNode("md:$mm", $nsm)
		if (-not $mn) { continue }
		if ($mn.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -eq 'true') { continue }
		$key = if ($mm -eq 'MinValue') { 'minValue' } else { 'maxValue' }
		$xt = $mn.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
		$txt = $mn.InnerText
		if ($xt -match 'decimal|int|double|float') {
			if ($txt -match '^-?\d+$') { $extra[$key] = [long]$txt } else { $extra[$key] = [double]$txt }
		} else { $extra[$key] = $txt }
	}
	$fmtV = Get-MLValue ($ap.SelectSingleNode('md:Format', $nsm)); if ($null -ne $fmtV) { $extra['format'] = $fmtV }
	$efmtV = Get-MLValue ($ap.SelectSingleNode('md:EditFormat', $nsm)); if ($null -ne $efmtV) { $extra['editFormat'] = $efmtV }




	$fvNode = $ap.SelectSingleNode('md:FillValue', $nsm)
	if ($fvNode) {
		$fcat = 'Other'
		if ($ts -match '\+') { $fcat = 'Other' }
		elseif ($ts -match '^Boolean') { $fcat = 'Boolean' }
		elseif ($ts -match '^String') { $fcat = 'String' }
		elseif ($ts -match '^Number') { $fcat = 'Number' }
		elseif ($ts -match '^(Date|DateTime)') { $fcat = 'Date' }
		$nilAttr = $fvNode.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance')
		$xsiT = $fvNode.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
		$fvText = $fvNode.InnerText
		if ($nilAttr -eq 'true') {
			if ($fcat -eq 'String' -or $fcat -eq 'Number') { $extra['fillValue'] = $null }

		} elseif ($xsiT -match 'boolean$') {
			$extra['fillValue'] = ($fvText -eq 'true')
		} elseif ($xsiT -match 'decimal$') {


			if (-not ($fcat -eq 'Number' -and ($fvText -eq '0' -or $fvText -eq ''))) {
				$extra['fillValue'] = if ($fvText -match '^-?\d+$') { [long]$fvText } else { [double]$fvText }
			}
		} elseif ($xsiT -match 'string$') {
			if (-not ($fcat -eq 'String' -and $fvText -eq '')) { $extra['fillValue'] = $fvText }
		} elseif ($xsiT -match 'dateTime$') {
			$extra['fillValue'] = $fvText
		} elseif ($xsiT -match 'DesignTimeRef$') {

			if ($fvText -eq '') { $extra['fillValue'] = [ordered]@{ emptyRef = $true } } else { $extra['fillValue'] = $fvText }
		}
	}


	$lbtNode = $ap.SelectSingleNode('md:LinkByType', $nsm)
	if ($lbtNode) {
		$dpN = $lbtNode.SelectSingleNode('xr:DataPath', $nsm)
		if ($dpN -and $dpN.InnerText) {
			$liN = $lbtNode.SelectSingleNode('xr:LinkItem', $nsm)
			$li = if ($liN -and $liN.InnerText) { [int]$liN.InnerText } else { 0 }
			if ($li -eq 0) { $extra['linkByType'] = $dpN.InnerText }
			else { $extra['linkByType'] = [ordered]@{ dataPath = $dpN.InnerText; linkItem = $li } }
		}
	}

	$cplArr = Parse-ChoiceParameterLinks $ap 'md:ChoiceParameterLinks'; if ($null -ne $cplArr) { $extra['choiceParameterLinks'] = $cplArr }
	$cpArr = Parse-ChoiceParameters $ap 'md:ChoiceParameters'; if ($null -ne $cpArr) { $extra['choiceParameters'] = $cpArr }



	$typeEmpty = ($ts -eq '')
	if ($edsNids -and $edsNids.InnerText -and $edsNids.InnerText -cne $nm) { $extra['nameInDataSource'] = $edsNids.InnerText }
	if ($synCustom -or $synEmpty -or ($null -ne $ttVal) -or $extra.Count -gt 0 -or $typeEmpty) {
		$o = [ordered]@{ name = $nm }
		if ($ts) { $o['type'] = $ts } elseif ($typeEmpty) { $o['type'] = '' }
		if ($synCustom) { $o['synonym'] = $synVal }
		elseif ($synEmpty) { $o['synonym'] = '' }
		if ($null -ne $ttVal) { $o['tooltip'] = $ttVal }
		foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] }
		if ($flags.Count -gt 0) { $o['flags'] = [System.Collections.ArrayList]@($flags) }
		return $o
	}
	$head = if ($ts) { "${nm}: $ts" } else { $nm }
	if ($flags.Count -gt 0) { return "$head | " + ($flags -join ', ') }
	return $head
}


$dsl = [ordered]@{ type = $objType; name = $objName }



$synNodeObj = $props.SelectSingleNode('md:Synonym', $nsm)
$synVal = Get-MLValue $synNodeObj
if ($synVal -is [string]) { if ($synVal -cne (Split-CamelWords $objName)) { $dsl['synonym'] = $synVal } }
elseif ($null -ne $synVal) { $dsl['synonym'] = $synVal }
elseif ($synNodeObj) { $dsl['synonym'] = '' }
$cmt = P 'Comment'; if ($cmt) { $dsl['comment'] = $cmt }


function Add-BoolProp { param([string]$key, [string]$tag, [bool]$default) $v = P $tag; if ($null -ne $v) { $b = ($v -eq 'true'); if ($b -ne $default) { $dsl[$key] = $b } } }


function Add-EnumProp { param([string]$key, [string]$tag, [string]$default) $v = P $tag; if ($null -ne $v -and $v -ne '' -and $v -cne $default) { $dsl[$key] = $v } }
function Add-IntProp  { param([string]$key, [string]$tag, [int]$default) $v = P $tag; if ($null -ne $v -and $v -ne '') { $iv = [int]$v; if ($iv -ne $default) { $dsl[$key] = $iv } } }

Add-BoolProp 'hierarchical'   'Hierarchical'   $false
Add-EnumProp 'hierarchyType'  'HierarchyType'  'HierarchyFoldersAndItems'
Add-BoolProp 'limitLevelCount' 'LimitLevelCount' $false
Add-IntProp  'levelCount'     'LevelCount'     2
Add-BoolProp 'foldersOnTop'   'FoldersOnTop'   $true

$ownersNode = $props.SelectSingleNode('md:Owners', $nsm)
if ($ownersNode) {
	$items = @($ownersNode.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
	if ($items.Count -gt 0) { $dsl['owners'] = [System.Collections.ArrayList]@($items | ForEach-Object { if ($_ -match '^Catalog\.') { ($_ -split '\.', 2)[1] } else { $_ } }) }
}
Add-EnumProp 'subordinationUse' 'SubordinationUse' 'ToItems'

$descrLenDef  = switch ($objType) { 'ExchangePlan' { 150 } 'ChartOfCharacteristicTypes' { 100 } 'ChartOfCalculationTypes' { 100 } default { 25 } }
$codeLenDef   = if ($objType -eq 'ChartOfCalculationTypes') { 5 } else { 9 }
$createInpDef = if ($objType -in @('Catalog', 'Document')) { 'Use' } else { 'DontUse' }
$dataLockDef  = 'Managed'
$codeSeriesDef = switch ($objType) { 'ChartOfCharacteristicTypes' { 'WholeCharacteristicKind' } 'ChartOfAccounts' { 'WholeChartOfAccounts' } default { 'WholeCatalog' } }
$checkUniqueDef = ($objType -in @('ChartOfCharacteristicTypes', 'ChartOfAccounts', 'Document', 'DocumentNumerator'))
$defPresDef = if ($objType -eq 'ChartOfAccounts') { 'AsCode' } else { 'AsDescription' }
Add-IntProp  'codeLength'        'CodeLength'        $codeLenDef
Add-IntProp  'descriptionLength' 'DescriptionLength' $descrLenDef
Add-EnumProp 'codeType'          'CodeType'          'String'
Add-EnumProp 'codeAllowedLength' 'CodeAllowedLength' 'Variable'
Add-BoolProp 'autonumbering'     'Autonumbering'     $true
Add-BoolProp 'checkUnique'       'CheckUnique'       $checkUniqueDef
Add-EnumProp 'codeSeries'        'CodeSeries'        $codeSeriesDef
Add-EnumProp 'defaultPresentation' 'DefaultPresentation' $defPresDef
if ($objType -ne 'Constant') { Add-BoolProp 'quickChoice' 'QuickChoice' $(if ($objType -eq 'Enum') { $true } else { $false }) }
Add-EnumProp 'choiceMode'        'ChoiceMode'        'BothWays'
Add-EnumProp 'dataLockControlMode' 'DataLockControlMode' $dataLockDef
Add-EnumProp 'fullTextSearch'    'FullTextSearch'    'Use'
Add-BoolProp 'useStandardCommands' 'UseStandardCommands' $(if ($objType -in @('Enum', 'CommonForm')) { $false } else { $true })
Add-EnumProp 'createOnInput'     'CreateOnInput'     $createInpDef
Add-EnumProp 'editType'          'EditType'          'InDialog'
Add-BoolProp 'includeHelpInContents' 'IncludeHelpInContents' $false
Add-EnumProp 'choiceHistoryOnInput' 'ChoiceHistoryOnInput' 'Auto'
Add-EnumProp 'predefinedDataUpdate' 'PredefinedDataUpdate' 'Auto'
Add-EnumProp 'searchStringModeOnInputByString' 'SearchStringModeOnInputByString' 'Begin'
Add-EnumProp 'fullTextSearchOnInputByString' 'FullTextSearchOnInputByString' 'DontUse'

if ($objType -eq 'ExchangePlan') {
	Add-BoolProp 'distributedInfoBase' 'DistributedInfoBase' $false
	Add-BoolProp 'includeConfigurationExtensions' 'IncludeConfigurationExtensions' $false
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}

if ($objType -eq 'ChartOfCharacteristicTypes') {
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
	$cev = P 'CharacteristicExtValues'; if ($cev) { $dsl['characteristicExtValues'] = $cev }

	$vtNode = $props.SelectSingleNode('md:Type', $nsm)
	if ($vtNode) {
		$vtStr = Get-TypeShorthand $vtNode
		if ($vtStr -and $vtStr -ne 'Boolean + String(100) + Number(15,2) + DateTime') { $dsl['valueType'] = $vtStr }
	}
}

if ($objType -eq 'ChartOfAccounts') {
	$edt = P 'ExtDimensionTypes'; if ($edt) { $dsl['extDimensionTypes'] = $edt }

	Add-IntProp  'maxExtDimensionCount' 'MaxExtDimensionCount' $(if ($edt) { 3 } else { 0 })
	$cm = P 'CodeMask'; if ($cm) { $dsl['codeMask'] = $cm }
	Add-BoolProp 'autoOrderByCode' 'AutoOrderByCode' $true
	Add-IntProp  'orderLength' 'OrderLength' 9
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}

if ($objType -eq 'ChartOfCalculationTypes') {
	Add-EnumProp 'dependenceOnCalculationTypes' 'DependenceOnCalculationTypes' 'DontUse'
	Add-BoolProp 'actionPeriodUse' 'ActionPeriodUse' $false

	$bctNode = $props.SelectSingleNode('md:BaseCalculationTypes', $nsm)
	if ($bctNode) {
		$bctItems = @($bctNode.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
		if ($bctItems.Count -gt 0) { $dsl['baseCalculationTypes'] = [System.Collections.ArrayList]@($bctItems) }
	}
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}

if ($objType -eq 'Document') {
	$numRef = P 'Numerator'; if ($numRef) { $dsl['numerator'] = $numRef }
	Add-EnumProp 'numberType'          'NumberType'          'String'
	Add-IntProp  'numberLength'        'NumberLength'        11
	Add-EnumProp 'numberAllowedLength' 'NumberAllowedLength' 'Variable'
	Add-EnumProp 'numberPeriodicity'   'NumberPeriodicity'   'Year'

	Add-EnumProp 'posting'                      'Posting'                      'Allow'
	Add-EnumProp 'realTimePosting'              'RealTimePosting'              'Deny'
	Add-EnumProp 'registerRecordsDeletion'      'RegisterRecordsDeletion'      'AutoDelete'
	Add-EnumProp 'registerRecordsWritingOnPost' 'RegisterRecordsWritingOnPost' 'WriteSelected'
	Add-EnumProp 'sequenceFilling'              'SequenceFilling'              'AutoFill'
	Add-BoolProp 'postInPrivilegedMode'         'PostInPrivilegedMode'         $true
	Add-BoolProp 'unpostInPrivilegedMode'       'UnpostInPrivilegedMode'       $true

	$rrNode = $props.SelectSingleNode('md:RegisterRecords', $nsm)
	if ($rrNode) {
		$rrItems = @($rrNode.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
		if ($rrItems.Count -gt 0) { $dsl['registerRecords'] = [System.Collections.ArrayList]@($rrItems) }
	}
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}

if ($objType -eq 'InformationRegister') {
	Add-EnumProp 'periodicity'       'InformationRegisterPeriodicity' 'Nonperiodical'
	Add-EnumProp 'writeMode'         'WriteMode'                      'Independent'
	Add-BoolProp 'mainFilterOnPeriod' 'MainFilterOnPeriod'            $false
	Add-BoolProp 'enableTotalsSliceFirst' 'EnableTotalsSliceFirst'    $false
	Add-BoolProp 'enableTotalsSliceLast'  'EnableTotalsSliceLast'     $false
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}

if ($objType -eq 'AccumulationRegister') {
	Add-EnumProp 'registerType' 'RegisterType' 'Balance'
	Add-BoolProp 'enableTotalsSplitting' 'EnableTotalsSplitting' $true
}

if ($objType -eq 'AccountingRegister') {
	$coa = P 'ChartOfAccounts'; if ($coa) { $dsl['chartOfAccounts'] = $coa }
	Add-BoolProp 'correspondence' 'Correspondence' $false
	Add-IntProp  'periodAdjustmentLength' 'PeriodAdjustmentLength' 0
	Add-BoolProp 'enableTotalsSplitting' 'EnableTotalsSplitting' $true
}

if ($objType -eq 'CalculationRegister') {
	$cct = P 'ChartOfCalculationTypes'; if ($cct) { $dsl['chartOfCalculationTypes'] = $cct }
	Add-EnumProp 'periodicity' 'Periodicity' 'Month'
	Add-BoolProp 'actionPeriod' 'ActionPeriod' $false
	Add-BoolProp 'basePeriod' 'BasePeriod' $false
	$sch = P 'Schedule'; if ($sch) { $dsl['schedule'] = $sch }
	$schv = P 'ScheduleValue'; if ($schv) { $dsl['scheduleValue'] = $schv }
	$schd = P 'ScheduleDate'; if ($schd) { $dsl['scheduleDate'] = $schd }
}

if ($objType -eq 'BusinessProcess') {
	Add-EnumProp 'numberType'          'NumberType'          'String'
	Add-IntProp  'numberLength'        'NumberLength'        11
	Add-EnumProp 'numberAllowedLength' 'NumberAllowedLength' 'Variable'
	Add-EnumProp 'numberPeriodicity'   'NumberPeriodicity'   'Nonperiodical'

	Add-BoolProp 'checkUnique'   'CheckUnique'   $true
	Add-BoolProp 'autonumbering' 'Autonumbering' $true
	$tsk = P 'Task'; if ($tsk) { $dsl['task'] = $tsk }
	Add-BoolProp 'createTaskInPrivilegedMode' 'CreateTaskInPrivilegedMode' $true
}

if ($objType -eq 'Task') {
	Add-EnumProp 'numberType'          'NumberType'          'String'
	Add-IntProp  'numberLength'        'NumberLength'        14
	Add-EnumProp 'numberAllowedLength' 'NumberAllowedLength' 'Variable'
	Add-BoolProp 'checkUnique'   'CheckUnique'   $true
	Add-BoolProp 'autonumbering' 'Autonumbering' $true
	$tnap = P 'TaskNumberAutoPrefix'; if ($tnap -and $tnap -ne 'BusinessProcessNumber') { $dsl['taskNumberAutoPrefix'] = $tnap }
	Add-IntProp  'descriptionLength'   'DescriptionLength'   150
	$addr = P 'Addressing'; if ($addr) { $dsl['addressing'] = $addr }
	$maa = P 'MainAddressingAttribute'; if ($maa) { $dsl['mainAddressingAttribute'] = $maa }
	$cp = P 'CurrentPerformer'; if ($cp) { $dsl['currentPerformer'] = $cp }
	Add-EnumProp 'defaultPresentation' 'DefaultPresentation' 'AsDescription'
}

if ($objType -eq 'Report') {
	$dfm = P 'DefaultForm'; if ($dfm) { $dsl['defaultForm'] = $dfm }
	$afm = P 'AuxiliaryForm'; if ($afm) { $dsl['auxiliaryForm'] = $afm }
	$mdcs = P 'MainDataCompositionSchema'; if ($mdcs) { $dsl['mainDataCompositionSchema'] = $mdcs }
	$dsf = P 'DefaultSettingsForm'; if ($dsf) { $dsl['defaultSettingsForm'] = $dsf }
	$asf = P 'AuxiliarySettingsForm'; if ($asf) { $dsl['auxiliarySettingsForm'] = $asf }
	$dvf = P 'DefaultVariantForm'; if ($dvf) { $dsl['defaultVariantForm'] = $dvf }
	$vs = P 'VariantsStorage'; if ($vs) { $dsl['variantsStorage'] = $vs }
	$ss = P 'SettingsStorage'; if ($ss) { $dsl['settingsStorage'] = $ss }
	$ep = Get-MLValue ($props.SelectSingleNode('md:ExtendedPresentation', $nsm)); if ($null -ne $ep) { $dsl['extendedPresentation'] = $ep }
}

if ($objType -eq 'DataProcessor') {
	$dfm = P 'DefaultForm'; if ($dfm) { $dsl['defaultForm'] = $dfm }
	$afm = P 'AuxiliaryForm'; if ($afm) { $dsl['auxiliaryForm'] = $afm }
	$ep = Get-MLValue ($props.SelectSingleNode('md:ExtendedPresentation', $nsm)); if ($null -ne $ep) { $dsl['extendedPresentation'] = $ep }
}

if ($objType -eq 'DefinedType') {
	$vt = Get-TypeShorthand ($props.SelectSingleNode('md:Type', $nsm))
	if ($vt) { $dsl['valueType'] = $vt }
}

if ($objType -eq 'FunctionalOption') {
	$loc = P 'Location'; if ($loc) { $dsl['location'] = $loc }
	Add-BoolProp 'privilegedGetMode' 'PrivilegedGetMode' $true
	$contentNode = $props.SelectSingleNode('md:Content', $nsm)
	if ($contentNode) {
		$items = @($contentNode.SelectNodes('xr:Object', $nsm) | ForEach-Object { $_.InnerText })
		if ($items.Count -gt 0) { $dsl['content'] = [System.Collections.ArrayList]@($items) }
	}
}

if ($objType -eq 'DocumentJournal') {
	$dfm = P 'DefaultForm'; if ($dfm) { $dsl['defaultForm'] = $dfm }
	$afm = P 'AuxiliaryForm'; if ($afm) { $dsl['auxiliaryForm'] = $afm }
	$rdNode = $props.SelectSingleNode('md:RegisteredDocuments', $nsm)
	if ($rdNode) {
		$rdItems = @($rdNode.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
		if ($rdItems.Count -gt 0) { $dsl['registeredDocuments'] = [System.Collections.ArrayList]@($rdItems) }
	}
}

if ($objType -eq 'Sequence') {
	Add-EnumProp 'moveBoundaryOnPosting' 'MoveBoundaryOnPosting' 'DontMove'
	foreach ($ll in @(@('Documents','documents'), @('RegisterRecords','registerRecords'))) {
		$ln = $props.SelectSingleNode("md:$($ll[0])", $nsm)
		if ($ln) {
			$items = @($ln.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
			if ($items.Count -gt 0) { $dsl[$ll[1]] = [System.Collections.ArrayList]@($items) }
		}
	}

}

if ($objType -eq 'FilterCriterion') {
	$vt = Get-TypeShorthand ($props.SelectSingleNode('md:Type', $nsm)); if ($vt) { $dsl['valueType'] = $vt }
	$cn = $props.SelectSingleNode('md:Content', $nsm)
	if ($cn) {
		$items = @($cn.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
		if ($items.Count -gt 0) { $dsl['content'] = [System.Collections.ArrayList]@($items) }
	}
	$dfm = P 'DefaultForm'; if ($dfm) { $dsl['defaultForm'] = $dfm }
	$afm = P 'AuxiliaryForm'; if ($afm) { $dsl['auxiliaryForm'] = $afm }
}

if ($objType -eq 'DocumentNumerator') {
	Add-EnumProp 'numberType'          'NumberType'          'String'
	Add-IntProp  'numberLength'        'NumberLength'        11
	Add-EnumProp 'numberAllowedLength' 'NumberAllowedLength' 'Variable'
	Add-EnumProp 'numberPeriodicity'   'NumberPeriodicity'   'Year'

}

if ($objType -eq 'SettingsStorage') {
	foreach ($fp in @(@('DefaultSaveForm','defaultSaveForm'), @('DefaultLoadForm','defaultLoadForm'), @('AuxiliarySaveForm','auxiliarySaveForm'), @('AuxiliaryLoadForm','auxiliaryLoadForm'))) {
		$fv = P $fp[0]; if ($fv) { $dsl[$fp[1]] = $fv }
	}
}

if ($objType -eq 'CommonModule') {
	Add-BoolProp 'global'                   'Global'                   $false
	Add-BoolProp 'clientManagedApplication' 'ClientManagedApplication' $false
	Add-BoolProp 'server'                   'Server'                   $false
	Add-BoolProp 'externalConnection'       'ExternalConnection'       $false
	Add-BoolProp 'clientOrdinaryApplication' 'ClientOrdinaryApplication' $false
	Add-BoolProp 'serverCall'               'ServerCall'               $false
	Add-BoolProp 'privileged'               'Privileged'               $false
	Add-EnumProp 'returnValuesReuse'        'ReturnValuesReuse'        'DontUse'
}

if ($objType -eq 'EventSubscription') {
	$srcNode = $props.SelectSingleNode('md:Source', $nsm)
	if ($srcNode) {

		$srcTypes = @($srcNode.SelectNodes('v8:Type|v8:TypeSet', $nsm) | ForEach-Object { Strip-NsPrefix $_.InnerText.Trim() })
		if ($srcTypes.Count -gt 0) { $dsl['source'] = [System.Collections.ArrayList]@($srcTypes) }
	}
	Add-EnumProp 'event' 'Event' 'BeforeWrite'
	$h = P 'Handler'; if ($h) { $dsl['handler'] = $h }
}

if ($objType -eq 'CommonForm') {
	Add-EnumProp 'formType' 'FormType' 'Managed'

	$upNode = $props.SelectSingleNode('md:UsePurposes', $nsm)
	if ($upNode) {
		$ups = @($upNode.SelectNodes('v8:Value', $nsm) | ForEach-Object { $_.InnerText })
		$def2 = @('PlatformApplication', 'MobilePlatformApplication')
		$same = ($ups.Count -eq $def2.Count); if ($same) { for ($k=0; $k -lt $ups.Count; $k++) { if ($ups[$k] -cne $def2[$k]) { $same=$false; break } } }
		if (-not $same -and $ups.Count -gt 0) { $dsl['usePurposes'] = [System.Collections.ArrayList]@($ups) }
	}
	$ep = Get-MLValue ($props.SelectSingleNode('md:ExtendedPresentation', $nsm)); if ($null -ne $ep) { $dsl['extendedPresentation'] = $ep }
}

if ($objType -eq 'SessionParameter') {
	$vt = Get-TypeShorthand ($props.SelectSingleNode('md:Type', $nsm)); if ($vt) { $dsl['valueType'] = $vt }
}

if ($objType -eq 'FunctionalOptionsParameter') {
	$un = $props.SelectSingleNode('md:Use', $nsm)
	if ($un) { $items = @($un.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText }); if ($items.Count -gt 0) { $dsl['use'] = [System.Collections.ArrayList]@($items) } }
}

if ($objType -eq 'WSReference') {
	$url = P 'LocationURL'; if ($url) { $dsl['locationURL'] = $url }
}

if ($objType -eq 'CommonPicture') {
	Add-BoolProp 'availabilityForChoice'     'AvailabilityForChoice'     $false
	Add-BoolProp 'availabilityForAppearance' 'AvailabilityForAppearance' $false
}

if ($objType -eq 'CommonTemplate') {
	Add-EnumProp 'templateType' 'TemplateType' 'SpreadsheetDocument'
}

function Get-PictureToDsl { param($propsNode, $tgt)
	$refN = $propsNode.SelectSingleNode('md:Picture/xr:Ref', $nsm)
	$absN = $propsNode.SelectSingleNode('md:Picture/xr:Abs', $nsm)
	if ($refN -or $absN) {
		$psrc = if ($refN) { $refN.InnerText } else { "abs:$($absN.InnerText)" }
		$ltN = $propsNode.SelectSingleNode('md:Picture/xr:LoadTransparent', $nsm)
		$ltFalse = ($ltN -and $ltN.InnerText -eq 'false')
		$tpxN = $propsNode.SelectSingleNode('md:Picture/xr:TransparentPixel', $nsm)
		if ($tpxN) {
			$po = [ordered]@{ src = $psrc }; if ($ltFalse) { $po['loadTransparent'] = $false }
			$po['transparentPixel'] = [ordered]@{ x = [int]$tpxN.GetAttribute('x'); y = [int]$tpxN.GetAttribute('y') }
			$tgt['picture'] = $po
		} else { $tgt['picture'] = $psrc; if ($ltFalse) { $tgt['loadTransparent'] = $false } }
	}
}

if ($objType -eq 'CommandGroup') {
	Add-EnumProp 'representation' 'Representation' 'Auto'
	$tt = Get-MLValue ($props.SelectSingleNode('md:ToolTip', $nsm)); if ($null -ne $tt) { $dsl['tooltip'] = $tt }
	Get-PictureToDsl $props $dsl
	Add-EnumProp 'category' 'Category' 'NavigationPanel'
}

if ($objType -eq 'CommonCommand') {
	$grp = P 'Group'; if ($grp) { $dsl['group'] = $grp }
	Add-EnumProp 'representation' 'Representation' 'Auto'
	$tt = Get-MLValue ($props.SelectSingleNode('md:ToolTip', $nsm)); if ($null -ne $tt) { $dsl['tooltip'] = $tt }
	Get-PictureToDsl $props $dsl
	$sc = P 'Shortcut'; if ($sc) { $dsl['shortcut'] = $sc }
	$cpt = Get-TypeShorthand ($props.SelectSingleNode('md:CommandParameterType', $nsm)); if ($cpt) { $dsl['commandParameterType'] = $cpt }
	Add-EnumProp 'parameterUseMode' 'ParameterUseMode' 'Single'
	Add-BoolProp 'modifiesData' 'ModifiesData' $false
	Add-EnumProp 'onMainServerUnavalableBehavior' 'OnMainServerUnavalableBehavior' 'Auto'
}


function Get-XDTOTypeValue {
	param($node)
	if (-not $node) { return $null }
	$txt = $node.InnerText
	if ($txt -match '^([\w.-]+):(.+)$') {
		$prefix = $Matches[1]; $local = $Matches[2]
		$uri = $node.GetNamespaceOfPrefix($prefix)

		if ($uri -and $prefix -notin @('xs','xsi','v8','xr')) { return "{$uri}$local" }
	}
	return $txt
}

if ($objType -eq 'WebService') {
	$ns = P 'Namespace'; if ($ns) { $dsl['namespace'] = $ns }
	$pkgNodes = @($props.SelectNodes('md:XDTOPackages/xr:Item/xr:Value', $nsm))
	if ($pkgNodes.Count -gt 0) {
		$pkgs = [System.Collections.ArrayList]@()
		foreach ($pn in $pkgNodes) { [void]$pkgs.Add($pn.InnerText) }
		$dsl['xdtoPackages'] = $pkgs
	}
	$dfn = P 'DescriptorFileName'
	if ($dfn -and $dfn -cne "$objName.1cws") { $dsl['descriptorFileName'] = $dfn }
	Add-EnumProp 'reuseSessions' 'ReuseSessions' 'DontUse'
	Add-IntProp  'sessionMaxAge' 'SessionMaxAge' 20
}


if ($objType -eq 'HTTPService') {


	$ru = P 'RootURL'; if ($ru -and $ru -cne $objName.ToLower()) { $dsl['rootURL'] = $ru }
	Add-EnumProp 'reuseSessions' 'ReuseSessions' 'DontUse'
	Add-IntProp  'sessionMaxAge' 'SessionMaxAge' 20
}

if ($objType -eq 'CommonAttribute') {
	$vt = Get-TypeShorthand ($props.SelectSingleNode('md:Type', $nsm)); if ($vt -and $vt -ne 'String(0)') { $dsl['valueType'] = $vt }
	Add-BoolProp 'passwordMode' 'PasswordMode' $false
	foreach ($mlp in @(@('Format','format'), @('EditFormat','editFormat'), @('ToolTip','tooltip'))) {
		$mv = Get-MLValue ($props.SelectSingleNode("md:$($mlp[0])", $nsm)); if ($null -ne $mv) { $dsl[$mlp[1]] = $mv }
	}
	Add-BoolProp 'markNegatives' 'MarkNegatives' $false
	$msk = P 'Mask'; if ($msk) { $dsl['mask'] = $msk }
	Add-BoolProp 'multiLine' 'MultiLine' $false
	Add-BoolProp 'extendedEdit' 'ExtendedEdit' $false
	foreach ($mm in @(@('MinValue','minValue'), @('MaxValue','maxValue'))) {
		$mn = $props.SelectSingleNode("md:$($mm[0])", $nsm)
		if ($mn -and $mn.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -ne 'true') {
			$mxt = $mn.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
			if ($mxt -match 'decimal$') { $dsl[$mm[1]] = if ($mn.InnerText -match '^-?\d+$') { [long]$mn.InnerText } else { [double]$mn.InnerText } } else { $dsl[$mm[1]] = $mn.InnerText }
		}
	}
	Add-BoolProp 'fillFromFillingValue' 'FillFromFillingValue' $false


	$catVt = if ($vt) { $vt } else { 'String(0)' }
	$fvN = $props.SelectSingleNode('md:FillValue', $nsm)
	if ($fvN) {
		$fvNil = ($fvN.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -eq 'true')
		if ($fvNil) {
			if ($catVt -match '^(String|Number)') { $dsl['fillValue'] = [ordered]@{ nil = $true } }
		} else {
			$fvXt = $fvN.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
			if ($fvXt -match 'DesignTimeRef$' -and $fvN.InnerText -eq '') { $dsl['fillValue'] = [ordered]@{ emptyRef = $true } }
			elseif ($fvXt -match 'decimal$') { if ($fvN.InnerText -ne '0') { $dsl['fillValue'] = if ($fvN.InnerText -match '^-?\d+$') { [long]$fvN.InnerText } else { [double]$fvN.InnerText } } }
			elseif (-not [string]::IsNullOrEmpty($fvN.InnerText)) { $dsl['fillValue'] = $fvN.InnerText }
		}
	}
	Add-EnumProp 'fillChecking' 'FillChecking' 'DontCheck'
	Add-EnumProp 'choiceFoldersAndItems' 'ChoiceFoldersAndItems' 'Items'
	$cpl = Parse-ChoiceParameterLinks $props 'md:ChoiceParameterLinks'; if ($null -ne $cpl) { $dsl['choiceParameterLinks'] = $cpl }
	$cp = Parse-ChoiceParameters $props 'md:ChoiceParameters'; if ($null -ne $cp) { $dsl['choiceParameters'] = $cp }
	Add-EnumProp 'quickChoice' 'QuickChoice' 'Auto'
	Add-EnumProp 'createOnInput' 'CreateOnInput' 'Auto'
	$cf = P 'ChoiceForm'; if ($cf) { $dsl['choiceForm'] = $cf }
	Add-EnumProp 'choiceHistoryOnInput' 'ChoiceHistoryOnInput' 'Auto'

	$cn = $props.SelectSingleNode('md:Content', $nsm)
	if ($cn) {
		$cArr = [System.Collections.ArrayList]@()
		foreach ($it in @($cn.SelectNodes('xr:Item', $nsm))) {
			$mdN = $it.SelectSingleNode('xr:Metadata', $nsm); $mdv = if ($mdN) { $mdN.InnerText } else { '' }
			$useN = $it.SelectSingleNode('xr:Use', $nsm); $usev = if ($useN) { $useN.InnerText } else { 'Use' }
			$csN = $it.SelectSingleNode('xr:ConditionalSeparation', $nsm); $csv = if ($csN) { $csN.InnerText } else { '' }
			if ($usev -eq 'Use' -and -not $csv) { [void]$cArr.Add($mdv) }
			else { $io = [ordered]@{ metadata = $mdv }; if ($usev -ne 'Use') { $io['use'] = $usev }; if ($csv) { $io['conditionalSeparation'] = $csv }; [void]$cArr.Add($io) }
		}
		if ($cArr.Count -gt 0) { $dsl['content'] = $cArr }
	}
	Add-EnumProp 'autoUse' 'AutoUse' 'DontUse'
	Add-EnumProp 'dataSeparation' 'DataSeparation' 'DontUse'
	Add-EnumProp 'separatedDataUse' 'SeparatedDataUse' 'Independently'
	$dsv = P 'DataSeparationValue'; if ($dsv) { $dsl['dataSeparationValue'] = $dsv }
	$dsu = P 'DataSeparationUse'; if ($dsu) { $dsl['dataSeparationUse'] = $dsu }
	$cs2 = P 'ConditionalSeparation'; if ($cs2) { $dsl['conditionalSeparation'] = $cs2 }
	Add-EnumProp 'usersSeparation' 'UsersSeparation' 'DontUse'
	Add-EnumProp 'authenticationSeparation' 'AuthenticationSeparation' 'DontUse'
	Add-EnumProp 'configurationExtensionsSeparation' 'ConfigurationExtensionsSeparation' 'DontUse'
	Add-EnumProp 'indexing' 'Indexing' 'DontIndex'
	Add-EnumProp 'dataHistory' 'DataHistory' 'Use'

}

if ($objType -eq 'ScheduledJob') {
	$mn = P 'MethodName'; if ($mn) { $dsl['methodName'] = $mn }
	$descr = P 'Description'; if ($descr) { $dsl['description'] = $descr }
	$k = P 'Key'; if ($k) { $dsl['key'] = $k }
	Add-BoolProp 'use'        'Use'        $false
	Add-BoolProp 'predefined' 'Predefined' $false
	Add-IntProp  'restartCountOnFailure'    'RestartCountOnFailure'    3
	Add-IntProp  'restartIntervalOnFailure' 'RestartIntervalOnFailure' 10
}

if ($objType -eq 'Constant') {
	$vt = Get-TypeShorthand ($props.SelectSingleNode('md:Type', $nsm))
	if ($vt) { $dsl['valueType'] = $vt } else { $dsl['valueType'] = '' }
	$dfm = P 'DefaultForm'; if ($dfm) { $dsl['defaultForm'] = $dfm }
	$ep = Get-MLValue ($props.SelectSingleNode('md:ExtendedPresentation', $nsm)); if ($null -ne $ep) { $dsl['extendedPresentation'] = $ep }
	Add-BoolProp 'passwordMode' 'PasswordMode' $false
	$fmt = Get-MLValue ($props.SelectSingleNode('md:Format', $nsm)); if ($null -ne $fmt) { $dsl['format'] = $fmt }
	$efmt = Get-MLValue ($props.SelectSingleNode('md:EditFormat', $nsm)); if ($null -ne $efmt) { $dsl['editFormat'] = $efmt }
	$tt = Get-MLValue ($props.SelectSingleNode('md:ToolTip', $nsm)); if ($null -ne $tt) { $dsl['tooltip'] = $tt }
	Add-BoolProp 'markNegatives' 'MarkNegatives' $false
	$msk = P 'Mask'; if ($msk) { $dsl['mask'] = $msk }
	Add-BoolProp 'multiLine' 'MultiLine' $false
	Add-BoolProp 'extendedEdit' 'ExtendedEdit' $false

	foreach ($mm in @(@('MinValue','minValue'), @('MaxValue','maxValue'))) {
		$mn = $props.SelectSingleNode("md:$($mm[0])", $nsm)
		if ($mn -and $mn.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -ne 'true') {
			$mxt = $mn.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
			if ($mxt -match 'decimal$') { $dsl[$mm[1]] = if ($mn.InnerText -match '^-?\d+$') { [long]$mn.InnerText } else { [double]$mn.InnerText } }
			else { $dsl[$mm[1]] = $mn.InnerText }
		}
	}
	Add-EnumProp 'fillChecking' 'FillChecking' 'DontCheck'
	Add-EnumProp 'choiceFoldersAndItems' 'ChoiceFoldersAndItems' 'Items'
	$cpl = Parse-ChoiceParameterLinks $props 'md:ChoiceParameterLinks'; if ($null -ne $cpl) { $dsl['choiceParameterLinks'] = $cpl }
	$cp = Parse-ChoiceParameters $props 'md:ChoiceParameters'; if ($null -ne $cp) { $dsl['choiceParameters'] = $cp }
	Add-EnumProp 'quickChoice' 'QuickChoice' 'Auto'
	$cf = P 'ChoiceForm'; if ($cf) { $dsl['choiceForm'] = $cf }
	$lbtNode = $props.SelectSingleNode('md:LinkByType', $nsm)
	if ($lbtNode) {
		$dpN = $lbtNode.SelectSingleNode('md:DataPath', $nsm)
		if ($dpN -and $dpN.InnerText) {
			$liN = $lbtNode.SelectSingleNode('md:LinkItem', $nsm)
			$li = if ($liN -and $liN.InnerText) { [int]$liN.InnerText } else { 0 }
			$dsl['linkByType'] = if ($li -eq 0) { $dpN.InnerText } else { [ordered]@{ dataPath = $dpN.InnerText; linkItem = $li } }
		}
	}
	Add-EnumProp 'dataHistory' 'DataHistory' 'DontUse'
	Add-BoolProp 'updateDataHistoryImmediatelyAfterWrite' 'UpdateDataHistoryImmediatelyAfterWrite' $false
	Add-BoolProp 'executeAfterWriteDataHistoryVersionProcessing' 'ExecuteAfterWriteDataHistoryVersionProcessing' $false
}



function Short-Field { param([string]$full) if ($full -match '\.(StandardAttribute|Attribute)\.(.+)$') { return "$($Matches[1]).$($Matches[2])" } return $full }


$ibNode = $props.SelectSingleNode('md:InputByString', $nsm)
if ($ibNode) {
	$ibActual = @($ibNode.SelectNodes('xr:Field', $nsm) | ForEach-Object { $_.InnerText })
	$clv = P 'CodeLength'; $dlv = P 'DescriptionLength'
	$cl = if ($clv -and $clv -ne '') { [int]$clv } else { 9 }
	$dl = if ($dlv -and $dlv -ne '') { [int]$dlv } else { 25 }
	$ibDef = @()
	if ($dl -gt 0) { $ibDef += "StandardAttribute.Description" }
	if ($cl -gt 0) { $ibDef += "StandardAttribute.Code" }
	$ibShort = @($ibActual | ForEach-Object { Short-Field $_ })
	$same = ($ibShort.Count -eq $ibDef.Count)
	if ($same) { for ($k = 0; $k -lt $ibShort.Count; $k++) { if ($ibShort[$k] -cne $ibDef[$k]) { $same = $false; break } } }
	if (-not $same) { $dsl['inputByString'] = [System.Collections.ArrayList]@($ibShort) }
}


$boNode = $props.SelectSingleNode('md:BasedOn', $nsm)
if ($boNode) {
	$boItems = @($boNode.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
	if ($boItems.Count -gt 0) { $dsl['basedOn'] = [System.Collections.ArrayList]@($boItems) }
}


$dlfNode = $props.SelectSingleNode('md:DataLockFields', $nsm)
if ($dlfNode) {
	$dlfFields = @($dlfNode.SelectNodes('xr:Field', $nsm) | ForEach-Object { Short-Field $_.InnerText })
	if ($dlfFields.Count -gt 0) { $dsl['dataLockFields'] = [System.Collections.ArrayList]@($dlfFields) }
}


function Add-FormRef { param([string]$key, [string]$tag) $v = P $tag; if ($v) { $dsl[$key] = $v } }
Add-FormRef 'defaultObjectForm'         'DefaultObjectForm'
Add-FormRef 'defaultFolderForm'         'DefaultFolderForm'
Add-FormRef 'defaultListForm'           'DefaultListForm'
Add-FormRef 'defaultChoiceForm'         'DefaultChoiceForm'
Add-FormRef 'defaultFolderChoiceForm'   'DefaultFolderChoiceForm'
Add-FormRef 'auxiliaryObjectForm'       'AuxiliaryObjectForm'
Add-FormRef 'auxiliaryFolderForm'       'AuxiliaryFolderForm'
Add-FormRef 'auxiliaryListForm'         'AuxiliaryListForm'
Add-FormRef 'auxiliaryChoiceForm'       'AuxiliaryChoiceForm'
Add-FormRef 'auxiliaryFolderChoiceForm' 'AuxiliaryFolderChoiceForm'
Add-FormRef 'defaultRecordForm'         'DefaultRecordForm'
Add-FormRef 'auxiliaryRecordForm'       'AuxiliaryRecordForm'


foreach ($pp in @(
	@('ObjectPresentation','objectPresentation'), @('ExtendedObjectPresentation','extendedObjectPresentation'),
	@('RecordPresentation','recordPresentation'), @('ExtendedRecordPresentation','extendedRecordPresentation'),
	@('ListPresentation','listPresentation'), @('ExtendedListPresentation','extendedListPresentation'),
	@('Explanation','explanation'))) {
	$pv = Get-MLValue ($props.SelectSingleNode("md:$($pp[0])", $nsm))
	if ($null -ne $pv) { $dsl[$pp[1]] = $pv }
}


function Shorten-CharField { param([string]$full, [string]$from)
	if ($full.StartsWith("$from.")) {
		$rest = $full.Substring($from.Length + 1)
		if ($rest -match '^StandardAttribute\.(Ref|Parent|Owner)$') { return $Matches[1] }
		if ($rest -match '^Attribute\.(.+)$') { return $Matches[1] }
		return $rest
	}
	return $full
}
$charsNode = $props.SelectSingleNode('md:Characteristics', $nsm)
if ($charsNode) {
	$chList = @($charsNode.SelectNodes('xr:Characteristic', $nsm))
	if ($chList.Count -gt 0) {
		$chArr = [System.Collections.ArrayList]@()
		foreach ($ch in $chList) {
			$ct = $ch.SelectSingleNode('xr:CharacteristicTypes', $nsm)
			$cv = $ch.SelectSingleNode('xr:CharacteristicValues', $nsm)
			$tFrom = $ct.GetAttribute('from'); $vFrom = $cv.GetAttribute('from')
			$gt = { param($n, $node) $x = $node.SelectSingleNode("xr:$n", $nsm); if ($x) { $x.InnerText } else { "" } }
			$giv = { param($n, $node) $x = $node.SelectSingleNode("xr:$n", $nsm); if ($x -and $x.InnerText -ne '') { [int]$x.InnerText } else { -1 } }
			$tfvNode = $ct.SelectSingleNode('xr:TypesFilterValue', $nsm)
			$tfvNil = if ($tfvNode) { $tfvNode.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') } else { '' }
			$types = [ordered]@{
				from = $tFrom
				key = Shorten-CharField (& $gt 'KeyField' $ct) $tFrom
				filterField = Shorten-CharField (& $gt 'TypesFilterField' $ct) $tFrom
				filterValue = if ($tfvNil -eq 'true') { $null } else { Convert-ChScalarNode $tfvNode }
			}


			$dpfN = $ct.SelectSingleNode('xr:DataPathField', $nsm)
			$dpfT = if ($dpfN) { $dpfN.InnerText } else { '' }
			if ($dpfT -ne '' -and $dpfT -cne '-1') {
				$types['dataPathField'] = if ($dpfT -match '^-?\d+$') { [int]$dpfT } else { Shorten-CharField $dpfT $tFrom }
			}
			$mvu = & $giv 'MultipleValuesUseField' $ct; if ($mvu -ne -1) { $types['multipleValuesUseField'] = $mvu }
			$values = [ordered]@{
				from = $vFrom
				object = Shorten-CharField (& $gt 'ObjectField' $cv) $vFrom
				type = Shorten-CharField (& $gt 'TypeField' $cv) $vFrom
				value = Shorten-CharField (& $gt 'ValueField' $cv) $vFrom
			}
			$mvk = & $giv 'MultipleValuesKeyField' $cv; if ($mvk -ne -1) { $values['multipleValuesKeyField'] = $mvk }
			$mvo = & $giv 'MultipleValuesOrderField' $cv; if ($mvo -ne -1) { $values['multipleValuesOrderField'] = $mvo }
			[void]$chArr.Add([ordered]@{ types = $types; values = $values })
		}
		$dsl['characteristics'] = $chArr
	}
}





$stdProfileByType = @{
	'Catalog' = @{
		'Owner'       = @{ fillChecking = 'ShowError'; fillFromFillingValue = $true }
		'Parent'      = @{ fillFromFillingValue = $true }
		'Description'  = @{ fillChecking = 'ShowError' }
	}
	'ExchangePlan' = @{
		'Description' = @{ fillChecking = 'ShowError' }
		'Code'        = @{ fillChecking = 'ShowError' }
	}
	'ChartOfCharacteristicTypes' = @{
		'Description' = @{ fillChecking = 'ShowError' }
		'Parent'      = @{ fillFromFillingValue = $true }
	}
	'ChartOfAccounts' = @{
		'Description' = @{ fillChecking = 'ShowError' }
		'Code'        = @{ fillChecking = 'ShowError' }
		'Parent'      = @{ fillFromFillingValue = $true }
	}
	'ChartOfCalculationTypes' = @{
		'Description' = @{ fillChecking = 'ShowError' }
	}
	'Document' = @{
		'Date' = @{ fillChecking = 'ShowError' }
	}
}
$catStdProfile = if ($stdProfileByType.ContainsKey($objType)) { $stdProfileByType[$objType] } else { @{} }


$stdFixedByType = @{
	'Catalog'      = @('PredefinedDataName','Predefined','Ref','DeletionMark','IsFolder','Owner','Parent','Description','Code')
	'ExchangePlan' = @('Ref','DeletionMark','Code','Description','ThisNode','SentNo','ReceivedNo')
	'ChartOfCharacteristicTypes' = @('PredefinedDataName','Predefined','Ref','DeletionMark','Description','Code','Parent','ValueType')
	'ChartOfAccounts' = @('PredefinedDataName','Order','OffBalance','Type','Description','Code','Parent','Predefined','DeletionMark','Ref')
	'ChartOfCalculationTypes' = @('PredefinedDataName','Predefined','Ref','DeletionMark','ActionPeriodIsBasic','Description','Code')
	'Document' = @('Ref','DeletionMark','Date','Number','Posted')
	'Enum' = @('Order','Ref')
	'DocumentJournal' = @('Type','Ref','Date','Posted','DeletionMark','Number')
}
$stdFixed = if ($stdFixedByType.ContainsKey($objType)) { $stdFixedByType[$objType] } else { @() }


$stdConditionalTypes = @('Catalog', 'ExchangePlan', 'ChartOfCharacteristicTypes', 'ChartOfAccounts', 'ChartOfCalculationTypes', 'Document')
$saNode = $props.SelectSingleNode('md:StandardAttributes', $nsm)
if ($saNode) {
	$saMap = [ordered]@{}
	foreach ($sa in @($saNode.SelectNodes('xr:StandardAttribute', $nsm))) {
		$an = $sa.GetAttribute('name')
		$prof = if ($catStdProfile.ContainsKey($an)) { $catStdProfile[$an] } else { @{} }
		$ov = [ordered]@{}

		$fcN = $sa.SelectSingleNode('xr:FillChecking', $nsm); $fc = if ($fcN) { $fcN.InnerText } else { 'DontCheck' }
		$profFc = if ($prof.ContainsKey('fillChecking')) { $prof['fillChecking'] } else { 'DontCheck' }
		if ($fc -ne $profFc) { $ov['fillChecking'] = $fc }

		$ffvN = $sa.SelectSingleNode('xr:FillFromFillingValue', $nsm); $ffv = ($ffvN -and $ffvN.InnerText -eq 'true')
		$profFfv = ($prof['fillFromFillingValue'] -eq $true)
		if ($ffv -ne $profFfv) { $ov['fillFromFillingValue'] = $ffv }

		$syn = Get-MLValue ($sa.SelectSingleNode('xr:Synonym', $nsm))
		if ($null -ne $syn) { $ov['synonym'] = $syn }
		$tt = Get-MLValue ($sa.SelectSingleNode('xr:ToolTip', $nsm))
		if ($null -ne $tt) { $ov['tooltip'] = $tt }

		$ftsN = $sa.SelectSingleNode('xr:FullTextSearch', $nsm); if ($ftsN -and $ftsN.InnerText -ne 'Use') { $ov['fullTextSearch'] = $ftsN.InnerText }
		$dhN = $sa.SelectSingleNode('xr:DataHistory', $nsm); if ($dhN -and $dhN.InnerText -ne 'Use') { $ov['dataHistory'] = $dhN.InnerText }

		$fvN = $sa.SelectSingleNode('xr:FillValue', $nsm)
		if ($fvN -and $fvN.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -ne 'true') {
			$fvXt = $fvN.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
			if ($fvXt -match 'DesignTimeRef$' -and $fvN.InnerText -eq '') { $ov['fillValue'] = [ordered]@{ emptyRef = $true } }
			elseif ($fvXt -match 'TypeDescription$' -and $fvN.InnerText -eq '') { $ov['fillValue'] = [ordered]@{ typeDescription = $true } }
			else { $ov['fillValue'] = Convert-ChScalarNode $fvN }
		}
		$saCmt = $sa.SelectSingleNode('xr:Comment', $nsm); if ($saCmt -and $saCmt.InnerText) { $ov['comment'] = $saCmt.InnerText }
		$saMsk = $sa.SelectSingleNode('xr:Mask', $nsm); if ($saMsk -and $saMsk.InnerText) { $ov['mask'] = $saMsk.InnerText }
			$saFmt = Get-MLValue ($sa.SelectSingleNode('xr:Format', $nsm)); if ($null -ne $saFmt) { $ov['format'] = $saFmt }
			$saEfmt = Get-MLValue ($sa.SelectSingleNode('xr:EditFormat', $nsm)); if ($null -ne $saEfmt) { $ov['editFormat'] = $saEfmt }
		$saCf = $sa.SelectSingleNode('xr:ChoiceForm', $nsm); if ($saCf -and $saCf.InnerText) { $ov['choiceForm'] = $saCf.InnerText }
		$saCpl = Parse-ChoiceParameterLinks $sa 'xr:ChoiceParameterLinks'; if ($null -ne $saCpl) { $ov['choiceParameterLinks'] = $saCpl }
		$saCp = Parse-ChoiceParameters $sa 'xr:ChoiceParameters'; if ($null -ne $saCp) { $ov['choiceParameters'] = $saCp }

		$saLbt = $sa.SelectSingleNode('xr:LinkByType', $nsm)
		if ($saLbt) {
			$saLbtDp = $saLbt.SelectSingleNode('xr:DataPath', $nsm)
			if ($saLbtDp -and $saLbtDp.InnerText) {
				$saLbtLi = $saLbt.SelectSingleNode('xr:LinkItem', $nsm)
				$li = if ($saLbtLi -and $saLbtLi.InnerText) { [int]$saLbtLi.InnerText } else { 0 }
				$ov['linkByType'] = [ordered]@{ dataPath = $saLbtDp.InnerText; linkItem = $li }
			}
		}


		$saTrmN = $sa.SelectSingleNode('xr:TypeReductionMode', $nsm)
		if ($saTrmN -and $saTrmN.InnerText) {
			$saTrmDef = if ($an -ceq 'Owner') { 'Deny' } else { 'TransformValues' }
			if ($saTrmN.InnerText -ne $saTrmDef) { $ov['TypeReductionMode'] = $saTrmN.InnerText }
		}

		if ($ov.Count -gt 0 -or ($stdFixed -notcontains $an)) { $saMap[$an] = $ov }
	}

	if ($saMap.Count -gt 0 -or ($stdConditionalTypes -contains $objType)) { $dsl['standardAttributes'] = $saMap }
} elseif ($objType -in @('InformationRegister', 'AccumulationRegister', 'AccountingRegister', 'CalculationRegister', 'BusinessProcess', 'Task', 'Enum', 'DocumentJournal')) {


	$dsl['standardAttributes'] = ''
}


$childObjs = $objNode.SelectSingleNode('md:ChildObjects', $nsm)
if ($childObjs) {


	$opNodes = @($childObjs.SelectNodes('md:Operation', $nsm))
	if ($opNodes.Count -gt 0) {
		$ops = [ordered]@{}
		foreach ($op in $opNodes) {
			$op_p = $op.SelectSingleNode('md:Properties', $nsm)
			$opName = ($op_p.SelectSingleNode('md:Name', $nsm)).InnerText
			$o = [ordered]@{}
			$rt = Get-XDTOTypeValue ($op_p.SelectSingleNode('md:XDTOReturningValueType', $nsm))
			if ($rt -and $rt -cne 'xs:string') { $o['returnType'] = $rt }
			$nil = $op_p.SelectSingleNode('md:Nillable', $nsm)
			if ($nil -and $nil.InnerText -eq 'true') { $o['nillable'] = $true }
			$tr = $op_p.SelectSingleNode('md:Transactioned', $nsm)
			if ($tr -and $tr.InnerText -eq 'true') { $o['transactioned'] = $true }
			$pn = $op_p.SelectSingleNode('md:ProcedureName', $nsm)
			if ($pn -and $pn.InnerText -cne $opName) { $o['procedureName'] = $pn.InnerText }
			$dl = $op_p.SelectSingleNode('md:DataLockControlMode', $nsm)
			if ($dl -and $dl.InnerText -cne 'Managed') { $o['dataLockControlMode'] = $dl.InnerText }
			$osyn = Get-MLValue ($op_p.SelectSingleNode('md:Synonym', $nsm))
			if ($null -ne $osyn -and "$osyn" -cne (Split-CamelWords $opName)) { $o['synonym'] = $osyn }
			$ocmt = $op_p.SelectSingleNode('md:Comment', $nsm)
			if ($ocmt -and $ocmt.InnerText) { $o['comment'] = $ocmt.InnerText }

			$parNodes = @($op.SelectNodes('md:ChildObjects/md:Parameter', $nsm))
			if ($parNodes.Count -gt 0) {
				$pars = [ordered]@{}
				foreach ($par in $parNodes) {
					$pp = $par.SelectSingleNode('md:Properties', $nsm)
					$parName = ($pp.SelectSingleNode('md:Name', $nsm)).InnerText
					$po = [ordered]@{}
					$pt = Get-XDTOTypeValue ($pp.SelectSingleNode('md:XDTOValueType', $nsm))
					if ($pt) { $po['type'] = $pt }
					$pnil = $pp.SelectSingleNode('md:Nillable', $nsm)
					if ($pnil -and $pnil.InnerText -eq 'false') { $po['nillable'] = $false }
					$pdir = $pp.SelectSingleNode('md:TransferDirection', $nsm)
					if ($pdir -and $pdir.InnerText -cne 'In') { $po['direction'] = $pdir.InnerText }
					$psyn = Get-MLValue ($pp.SelectSingleNode('md:Synonym', $nsm))
					if ($null -ne $psyn -and "$psyn" -cne (Split-CamelWords $parName)) { $po['synonym'] = $psyn }
					$pcmt = $pp.SelectSingleNode('md:Comment', $nsm)
					if ($pcmt -and $pcmt.InnerText) { $po['comment'] = $pcmt.InnerText }

					if ($po.Count -eq 1 -and $po.Contains('type')) { $pars[$parName] = $po['type'] } else { $pars[$parName] = $po }
				}
				$o['parameters'] = $pars
			}
			if ($o.Count -eq 1 -and $o.Contains('returnType')) { $ops[$opName] = $o['returnType'] } else { $ops[$opName] = $o }
		}
		$dsl['operations'] = $ops
	}


	$tmplNodes = @($childObjs.SelectNodes('md:URLTemplate', $nsm))
	if ($tmplNodes.Count -gt 0) {
		$tmpls = [ordered]@{}
		foreach ($t in $tmplNodes) {
			$tp = $t.SelectSingleNode('md:Properties', $nsm)
			$tName = ($tp.SelectSingleNode('md:Name', $nsm)).InnerText
			$tObj = [ordered]@{}
			$tTemplate = $tp.SelectSingleNode('md:Template', $nsm)
			if ($tTemplate) { $tObj['template'] = $tTemplate.InnerText }
			$tSyn = Get-MLValue ($tp.SelectSingleNode('md:Synonym', $nsm))


			if ($null -ne $tSyn -and "$tSyn" -cne (Split-CamelWords $tName)) { $tObj['synonym'] = $tSyn }
			$tCmt = $tp.SelectSingleNode('md:Comment', $nsm)
			if ($tCmt -and $tCmt.InnerText) { $tObj['comment'] = $tCmt.InnerText }

			$mNodes = @($t.SelectNodes('md:ChildObjects/md:Method', $nsm))
			if ($mNodes.Count -gt 0) {
				$methods = [ordered]@{}
				foreach ($m in $mNodes) {
					$mp = $m.SelectSingleNode('md:Properties', $nsm)
					$mName = ($mp.SelectSingleNode('md:Name', $nsm)).InnerText
					$mHttp = $mp.SelectSingleNode('md:HTTPMethod', $nsm)
					$mHandler = $mp.SelectSingleNode('md:Handler', $nsm)
					$mSyn = Get-MLValue ($mp.SelectSingleNode('md:Synonym', $nsm))
					$mCmt = $mp.SelectSingleNode('md:Comment', $nsm)
					$httpVal = if ($mHttp) { $mHttp.InnerText } else { 'GET' }
					$handlerVal = if ($mHandler) { $mHandler.InnerText } else { '' }
					$synDefault = ($null -eq $mSyn) -or ("$mSyn" -ceq (Split-CamelWords $mName))
					$cmtEmpty = (-not $mCmt) -or (-not $mCmt.InnerText)
					if ($handlerVal -ceq "$tName$mName" -and $synDefault -and $cmtEmpty) {
						$methods[$mName] = $httpVal
					} else {
						$mo = [ordered]@{ httpMethod = $httpVal }
						if ($handlerVal) { $mo['handler'] = $handlerVal }
						if (-not $synDefault) { $mo['synonym'] = $mSyn }
						if (-not $cmtEmpty) { $mo['comment'] = $mCmt.InnerText }
						$methods[$mName] = $mo
					}
				}
				$tObj['methods'] = $methods
			}
			$tmpls[$tName] = $tObj
		}
		$dsl['urlTemplates'] = $tmpls
	}
	$attrs = @($childObjs.SelectNodes('md:Attribute', $nsm))
	if ($attrs.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $attrs) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['attributes'] = $arr
	}


	$evNodes = @($childObjs.SelectNodes('md:EnumValue', $nsm))
	if ($evNodes.Count -gt 0) {
		$evArr = [System.Collections.ArrayList]@()
		foreach ($ev in $evNodes) {
			$evp = $ev.SelectSingleNode('md:Properties', $nsm)
			$evName = ($evp.SelectSingleNode('md:Name', $nsm)).InnerText
			$evSynNode = $evp.SelectSingleNode('md:Synonym', $nsm)
			$evSyn = Get-MLValue $evSynNode
			$evCmtN = $evp.SelectSingleNode('md:Comment', $nsm); $evCmt = if ($evCmtN) { $evCmtN.InnerText } else { '' }


			$evSynVal = $null
			if ($evSyn -is [string]) { if ($evSyn -cne (Split-CamelWords $evName)) { $evSynVal = $evSyn } }
			elseif ($null -ne $evSyn) { $evSynVal = $evSyn }
			elseif ($evSynNode) { $evSynVal = '' }
			if (($null -ne $evSynVal) -or $evCmt) {
				$o = [ordered]@{ name = $evName }
				if ($null -ne $evSynVal) { $o['synonym'] = $evSynVal }
				if ($evCmt) { $o['comment'] = $evCmt }
				[void]$evArr.Add($o)
			} else {
				[void]$evArr.Add($evName)
			}
		}
		$dsl['values'] = $evArr
	}


	$colNodes = @($childObjs.SelectNodes('md:Column', $nsm))
	if ($colNodes.Count -gt 0) {
		$colArr = [System.Collections.ArrayList]@()
		foreach ($col in $colNodes) {
			$cp = $col.SelectSingleNode('md:Properties', $nsm)
			$cName = ($cp.SelectSingleNode('md:Name', $nsm)).InnerText
			$o = [ordered]@{ name = $cName }
			$cSynNode = $cp.SelectSingleNode('md:Synonym', $nsm)
			$cSyn = Get-MLValue $cSynNode
			if ($cSyn -is [string]) { if ($cSyn -cne (Split-CamelWords $cName)) { $o['synonym'] = $cSyn } }
			elseif ($null -ne $cSyn) { $o['synonym'] = $cSyn }
			elseif ($cSynNode) { $o['synonym'] = '' }
			$cCmtN = $cp.SelectSingleNode('md:Comment', $nsm); if ($cCmtN -and $cCmtN.InnerText) { $o['comment'] = $cCmtN.InnerText }
			$cIdxN = $cp.SelectSingleNode('md:Indexing', $nsm); if ($cIdxN -and $cIdxN.InnerText -ne 'DontIndex') { $o['indexing'] = $cIdxN.InnerText }
			$cRefNode = $cp.SelectSingleNode('md:References', $nsm)
			$refs = [System.Collections.ArrayList]@()
			if ($cRefNode) { foreach ($it in @($cRefNode.SelectNodes('xr:Item', $nsm))) { [void]$refs.Add($it.InnerText) } }
			$o['references'] = $refs
			[void]$colArr.Add($o)
		}
		$dsl['columns'] = $colArr
	}


	$acctFlagNodes = @($childObjs.SelectNodes('md:AccountingFlag', $nsm))
	if ($acctFlagNodes.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $acctFlagNodes) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['accountingFlags'] = $arr
	}
	$extDimFlagNodes = @($childObjs.SelectNodes('md:ExtDimensionAccountingFlag', $nsm))
	if ($extDimFlagNodes.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $extDimFlagNodes) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['extDimensionAccountingFlags'] = $arr
	}


	$dimNodes = @($childObjs.SelectNodes('md:Dimension', $nsm))
	if ($dimNodes.Count -gt 0 -and $objType -eq 'Sequence') {
		$arr = [System.Collections.ArrayList]@()
		foreach ($dn in $dimNodes) {
			$dp = $dn.SelectSingleNode('md:Properties', $nsm)
			$dName = ($dp.SelectSingleNode('md:Name', $nsm)).InnerText
			$o = [ordered]@{ name = $dName }
			$dSyn = Get-MLValue ($dp.SelectSingleNode('md:Synonym', $nsm))
			if ($dSyn -is [string]) { if ($dSyn -cne (Split-CamelWords $dName)) { $o['synonym'] = $dSyn } }
			elseif ($null -ne $dSyn) { $o['synonym'] = $dSyn }
			$dCmtN = $dp.SelectSingleNode('md:Comment', $nsm); if ($dCmtN -and $dCmtN.InnerText) { $o['comment'] = $dCmtN.InnerText }
			$dt = Get-TypeShorthand ($dp.SelectSingleNode('md:Type', $nsm)); if ($dt) { $o['type'] = $dt }
			foreach ($mp in @(@('DocumentMap','documentMap'), @('RegisterRecordsMap','registerRecordsMap'))) {
				$mn = $dp.SelectSingleNode("md:$($mp[0])", $nsm)
				if ($mn) {
					$mItems = @($mn.SelectNodes('xr:Item', $nsm) | ForEach-Object { $_.InnerText })
					if ($mItems.Count -gt 0) { $o[$mp[1]] = [System.Collections.ArrayList]@($mItems) }
				}
			}
			[void]$arr.Add($o)
		}
		$dsl['dimensions'] = $arr
	} elseif ($dimNodes.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $dimNodes) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['dimensions'] = $arr
	}
	$resNodes = @($childObjs.SelectNodes('md:Resource', $nsm))
	if ($resNodes.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $resNodes) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['resources'] = $arr
	}

	$addrNodes = @($childObjs.SelectNodes('md:AddressingAttribute', $nsm))
	if ($addrNodes.Count -gt 0) {
		$arr = [System.Collections.ArrayList]@()
		foreach ($a in $addrNodes) { [void]$arr.Add((Attr-ToDsl $a)) }
		$dsl['addressingAttributes'] = $arr
	}
	$tsNodes = @($childObjs.SelectNodes('md:TabularSection', $nsm))
	if ($tsNodes.Count -gt 0) {
		$tsMap = [ordered]@{}
		foreach ($ts in $tsNodes) {
			$tsp = $ts.SelectSingleNode('md:Properties', $nsm)
			$tsName = ($tsp.SelectSingleNode('md:Name', $nsm)).InnerText
			$tco = $ts.SelectSingleNode('md:ChildObjects', $nsm)
			$cols = [System.Collections.ArrayList]@()
			if ($tco) { foreach ($ca in @($tco.SelectNodes('md:Attribute', $nsm))) { [void]$cols.Add((Attr-ToDsl $ca)) } }

			$tsSyn = Get-MLValue ($tsp.SelectSingleNode('md:Synonym', $nsm))
			$tsSynCustom = $false
			if ($tsSyn -is [string]) { if ($tsSyn -cne (Split-CamelWords $tsName)) { $tsSynCustom = $true } }
			elseif ($null -ne $tsSyn) { $tsSynCustom = $true }
			$tsTt = Get-MLValue ($tsp.SelectSingleNode('md:ToolTip', $nsm))
			$tsCmtN = $tsp.SelectSingleNode('md:Comment', $nsm); $tsCmt = if ($tsCmtN) { $tsCmtN.InnerText } else { '' }

			$tsFcN = $tsp.SelectSingleNode('md:FillChecking', $nsm); $tsFc = if ($tsFcN -and $tsFcN.InnerText -ne 'DontCheck') { $tsFcN.InnerText } else { '' }

				$tsUseN = $tsp.SelectSingleNode('md:Use', $nsm); $tsUse = if ($tsUseN -and $tsUseN.InnerText -ne 'ForItem') { $tsUseN.InnerText } else { '' }



			$lnObj = [ordered]@{}
			$saTsNode = $tsp.SelectSingleNode('md:StandardAttributes', $nsm)
			$hasBlock = ($saTsNode -and @($saTsNode.SelectNodes('xr:StandardAttribute', $nsm)).Count -gt 0)
			$lnNode = if ($hasBlock) { $saTsNode.SelectSingleNode("xr:StandardAttribute[@name='LineNumber']", $nsm) } else { $null }
			if ($lnNode) {
				$lnSyn = Get-MLValue ($lnNode.SelectSingleNode('xr:Synonym', $nsm)); if ($null -ne $lnSyn) { $lnObj['synonym'] = $lnSyn }
				$lnCmtN = $lnNode.SelectSingleNode('xr:Comment', $nsm); if ($lnCmtN -and $lnCmtN.InnerText) { $lnObj['comment'] = $lnCmtN.InnerText }
				$lnFtsN = $lnNode.SelectSingleNode('xr:FullTextSearch', $nsm); if ($lnFtsN -and $lnFtsN.InnerText -ne 'Use') { $lnObj['fullTextSearch'] = $lnFtsN.InnerText }
				$lnTt = Get-MLValue ($lnNode.SelectSingleNode('xr:ToolTip', $nsm)); if ($null -ne $lnTt) { $lnObj['tooltip'] = $lnTt }
				$lnFmt = Get-MLValue ($lnNode.SelectSingleNode('xr:Format', $nsm)); if ($null -ne $lnFmt) { $lnObj['format'] = $lnFmt }
				$lnEfmt = Get-MLValue ($lnNode.SelectSingleNode('xr:EditFormat', $nsm)); if ($null -ne $lnEfmt) { $lnObj['editFormat'] = $lnEfmt }
				$lnChiN = $lnNode.SelectSingleNode('xr:ChoiceHistoryOnInput', $nsm); if ($lnChiN -and $lnChiN.InnerText -ne 'Auto') { $lnObj['choiceHistoryOnInput'] = $lnChiN.InnerText }

				$lnFvN = $lnNode.SelectSingleNode('xr:FillValue', $nsm)
				if ($lnFvN -and $lnFvN.GetAttribute('nil', 'http://www.w3.org/2001/XMLSchema-instance') -ne 'true') {
					$lnFvT = $lnFvN.GetAttribute('type', 'http://www.w3.org/2001/XMLSchema-instance')
					if ($lnFvT -match 'decimal$') { $lnObj['fillValue'] = if ($lnFvN.InnerText -match '^-?\d+$') { [long]$lnFvN.InnerText } else { [double]$lnFvN.InnerText } }
				}
			}




			$tsLnlN = $tsp.SelectSingleNode('md:LineNumberLength', $nsm)
			$tsLnl = if ($tsLnlN -and $tsLnlN.InnerText) { [int]$tsLnlN.InnerText } else { $null }
			if ($tsSynCustom -or ($null -ne $tsTt) -or $tsCmt -or $tsFc -or $tsUse -or $lnObj.Count -gt 0 -or (-not $hasBlock) -or ($null -ne $tsLnl)) {
				$to = [ordered]@{}
				if ($tsSynCustom) { $to['synonym'] = $tsSyn }
				if ($null -ne $tsTt) { $to['tooltip'] = $tsTt }
				if ($tsCmt) { $to['comment'] = $tsCmt }
				if ($tsFc) { $to['fillChecking'] = $tsFc }
				if ($tsUse) { $to['use'] = $tsUse }
				if ($null -ne $tsLnl) { $to['lineNumberLength'] = $tsLnl }
				if (-not $hasBlock) { $to['lineNumber'] = '' } elseif ($lnObj.Count -gt 0) { $to['lineNumber'] = $lnObj }
				$to['attributes'] = $cols
				$tsMap[$tsName] = $to
			} else {
				$tsMap[$tsName] = $cols
			}
		}
		$dsl['tabularSections'] = $tsMap
	}


	$cmdNodes = @($childObjs.SelectNodes('md:Command', $nsm))
	if ($cmdNodes.Count -gt 0) {
		$cmdMap = [ordered]@{}
		foreach ($cm in $cmdNodes) {
			$cp = $cm.SelectSingleNode('md:Properties', $nsm)
			$cn = ($cp.SelectSingleNode('md:Name', $nsm)).InnerText
			$o = [ordered]@{}
			$syn = Get-MLValue ($cp.SelectSingleNode('md:Synonym', $nsm))
			if ($syn -is [string]) { if ($syn -cne (Split-CamelWords $cn)) { $o['synonym'] = $syn } }
			elseif ($null -ne $syn) { $o['synonym'] = $syn }
			$cmtN = $cp.SelectSingleNode('md:Comment', $nsm); if ($cmtN -and $cmtN.InnerText) { $o['comment'] = $cmtN.InnerText }
			$grpN = $cp.SelectSingleNode('md:Group', $nsm); if ($grpN -and $grpN.InnerText) { $o['group'] = $grpN.InnerText }
			$cpt = Get-TypeShorthand ($cp.SelectSingleNode('md:CommandParameterType', $nsm)); if ($cpt) { $o['commandParameterType'] = $cpt }
			$pumN = $cp.SelectSingleNode('md:ParameterUseMode', $nsm); if ($pumN -and $pumN.InnerText -ne 'Single') { $o['parameterUseMode'] = $pumN.InnerText }
			$mdN = $cp.SelectSingleNode('md:ModifiesData', $nsm); if ($mdN -and $mdN.InnerText -eq 'true') { $o['modifiesData'] = $true }
			$repN = $cp.SelectSingleNode('md:Representation', $nsm); if ($repN -and $repN.InnerText -ne 'Auto') { $o['representation'] = $repN.InnerText }
			$ctt = Get-MLValue ($cp.SelectSingleNode('md:ToolTip', $nsm)); if ($null -ne $ctt) { $o['tooltip'] = $ctt }


			$refN = $cp.SelectSingleNode('md:Picture/xr:Ref', $nsm)
			$absN = $cp.SelectSingleNode('md:Picture/xr:Abs', $nsm)
			if ($refN -or $absN) {
				$psrc = if ($refN) { $refN.InnerText } else { "abs:$($absN.InnerText)" }
				$ltN = $cp.SelectSingleNode('md:Picture/xr:LoadTransparent', $nsm)
				$ltFalse = ($ltN -and $ltN.InnerText -eq 'false')
				$tpxN = $cp.SelectSingleNode('md:Picture/xr:TransparentPixel', $nsm)
				if ($tpxN) {
					$po = [ordered]@{ src = $psrc }
					if ($ltFalse) { $po['loadTransparent'] = $false }
					$po['transparentPixel'] = [ordered]@{ x = [int]$tpxN.GetAttribute('x'); y = [int]$tpxN.GetAttribute('y') }
					$o['picture'] = $po
				} else {
					$o['picture'] = $psrc
					if ($ltFalse) { $o['loadTransparent'] = $false }
				}
			}
			$scN = $cp.SelectSingleNode('md:Shortcut', $nsm); if ($scN -and $scN.InnerText) { $o['shortcut'] = $scN.InnerText }
			$osuN = $cp.SelectSingleNode('md:OnMainServerUnavalableBehavior', $nsm); if ($osuN -and $osuN.InnerText -ne 'Auto') { $o['onMainServerUnavalableBehavior'] = $osuN.InnerText }
			$cmdMap[$cn] = $o
		}
		$dsl['commands'] = $cmdMap
	}
}




$objDir = Split-Path -Parent (Resolve-Path -LiteralPath $ObjectPath).Path
$predefPath = Join-Path (Join-Path (Join-Path $objDir $objName) 'Ext') 'Predefined.xml'
if (Test-Path -LiteralPath $predefPath) {
	$pdoc = New-Object System.Xml.XmlDocument
	$pdoc.Load($predefPath)
	function PredefItem-ToDsl {
		param($itemEl)
		$name = ($itemEl.SelectSingleNode("*[local-name()='Name']")).InnerText
		$codeEl = $itemEl.SelectSingleNode("*[local-name()='Code']")
		$code = if ($codeEl -and $codeEl.InnerText) { $codeEl.InnerText } else { '' }
		$descEl = $itemEl.SelectSingleNode("*[local-name()='Description']")
		$desc = if ($descEl) { $descEl.InnerText } else { '' }
		$folderEl = $itemEl.SelectSingleNode("*[local-name()='IsFolder']")
		$isFolder = ($folderEl -and $folderEl.InnerText -eq 'true')
		$childContainer = $itemEl.SelectSingleNode("*[local-name()='ChildItems']")


		$kids = @(if ($childContainer) { $childContainer.SelectNodes("*[local-name()='Item']") } else { @() })


		$typeEl = $itemEl.SelectSingleNode("*[local-name()='Type']")
		$typeStr = if ($typeEl) { Get-TypeShorthand $typeEl } else { $null }
		$auto = Split-CamelWords $name







		$ambiguous = ($code -match '[):]') -or ($name -match '[\s:\[\]()]') -or ($desc -match '[\[\]]')
		if (-not $isFolder -and $kids.Count -eq 0 -and ($null -eq $typeStr -or $typeStr -ne '') -and -not $ambiguous) {
			$s = if ($code) { "($code) $name" } else { $name }
			if ($desc -eq '') { $s = "$s []" }
			elseif ($desc -cne $auto) { $s = "$s [$desc]" }
			if ($typeStr) { $s = "${s}: $typeStr" }
			return $s
		}

		$o = [ordered]@{ name = $name }
		if ($code) { $o['code'] = $code }
		if ($desc -eq '') { $o['description'] = '' }
		elseif ($desc -cne $auto) { $o['description'] = $desc }
		if ($null -ne $typeStr) { $o['type'] = $typeStr }
		if ($isFolder) { $o['isFolder'] = $true }
		if ($kids.Count -gt 0) {
			$sub = [System.Collections.ArrayList]@()
			foreach ($k in $kids) { [void]$sub.Add((PredefItem-ToDsl $k)) }
			$o['childItems'] = $sub
		}
		return $o
	}


		function PredefAccount-ToDsl {
			param($itemEl)
			$name = ($itemEl.SelectSingleNode("*[local-name()='Name']")).InnerText
			$codeEl = $itemEl.SelectSingleNode("*[local-name()='Code']")
			$code = if ($codeEl -and $codeEl.InnerText) { $codeEl.InnerText } else { '' }
			$descEl = $itemEl.SelectSingleNode("*[local-name()='Description']")
			$desc = if ($descEl) { $descEl.InnerText } else { '' }
			$atEl = $itemEl.SelectSingleNode("*[local-name()='AccountType']")
			$acctType = if ($atEl) { $atEl.InnerText } else { 'ActivePassive' }
			$offEl = $itemEl.SelectSingleNode("*[local-name()='OffBalance']")
			$off = ($offEl -and $offEl.InnerText -eq 'true')
			$ordEl = $itemEl.SelectSingleNode("*[local-name()='Order']")
			$order = if ($ordEl) { $ordEl.InnerText } else { '' }
			$auto = Split-CamelWords $name

			$trueFlags = @()
			foreach ($fl in @($itemEl.SelectNodes("*[local-name()='AccountingFlags']/*[local-name()='Flag']"))) {
				if ($fl.InnerText -eq 'true') { $r = $fl.GetAttribute('ref'); $trueFlags += ($r -split '\.')[-1] }
			}



			$edtPfx = if ($dsl['extDimensionTypes']) { "$($dsl['extDimensionTypes'])." } else { $null }
			$subconto = [System.Collections.ArrayList]@()
			foreach ($edt in @($itemEl.SelectNodes("*[local-name()='ExtDimensionTypes']/*[local-name()='ExtDimensionType']"))) {
				$scT = $edt.GetAttribute('name')
				if ($edtPfx -and $scT.StartsWith($edtPfx)) { $scT = $scT.Substring($edtPfx.Length) }
				$tEl = $edt.SelectSingleNode("*[local-name()='Turnover']")
				$scFlagsOut = @()
				if ($tEl -and $tEl.InnerText -eq 'true') { $scFlagsOut += 'Turnover' }
				foreach ($fl in @($edt.SelectNodes("*[local-name()='AccountingFlags']/*[local-name()='Flag']"))) {
					if ($fl.InnerText -eq 'true') { $r = $fl.GetAttribute('ref'); $scFlagsOut += ($r -split '\.')[-1] }
				}
				if ($scFlagsOut.Count -gt 0) { [void]$subconto.Add("$scT | " + ($scFlagsOut -join ', ')) }
				else { [void]$subconto.Add($scT) }
			}
			$childContainer = $itemEl.SelectSingleNode("*[local-name()='ChildItems']")
			$kids = @(if ($childContainer) { $childContainer.SelectNodes("*[local-name()='Item']") } else { @() })

			$o = [ordered]@{ name = $name }
			if ($code) { $o['code'] = $code }


			if ($desc -cne $auto) { $o['description'] = $desc }
			$o['accountType'] = $acctType
			if ($off) { $o['offBalance'] = $true }
			$o['order'] = $order
			if ($trueFlags.Count -gt 0) { $o['flags'] = [System.Collections.ArrayList]@($trueFlags) }
			if ($subconto.Count -gt 0) { $o['subconto'] = $subconto }
			if ($kids.Count -gt 0) {
				$sub = [System.Collections.ArrayList]@()
				foreach ($k in $kids) { [void]$sub.Add((PredefAccount-ToDsl $k)) }
				$o['childItems'] = $sub
			}
			return $o
		}



		function PredefCalcType-ToDsl {
			param($itemEl)
			$name = ($itemEl.SelectSingleNode("*[local-name()='Name']")).InnerText
			$codeEl = $itemEl.SelectSingleNode("*[local-name()='Code']"); $code = if ($codeEl -and $codeEl.InnerText) { $codeEl.InnerText } else { '' }
			$descEl = $itemEl.SelectSingleNode("*[local-name()='Description']"); $desc = if ($descEl) { $descEl.InnerText } else { '' }
			$apibEl = $itemEl.SelectSingleNode("*[local-name()='ActionPeriodIsBase']"); $apib = ($apibEl -and $apibEl.InnerText -eq 'true')
			$auto = Split-CamelWords $name
			if (-not $apib) {
				$s = if ($code) { "($code) $name" } else { $name }
				if ($desc -eq '') { $s = "$s []" } elseif ($desc -cne $auto) { $s = "$s [$desc]" }
				return $s
			}
			$o = [ordered]@{ name = $name }
			if ($code) { $o['code'] = $code }
			if ($desc -cne $auto) { $o['description'] = $desc }
			$o['actionPeriodIsBase'] = $true
			return $o
		}

	$rootItems = [System.Collections.ArrayList]@()
	if ($objType -eq 'ChartOfAccounts') {
		foreach ($it in @($pdoc.DocumentElement.SelectNodes("*[local-name()='Item']"))) { [void]$rootItems.Add((PredefAccount-ToDsl $it)) }
	} elseif ($objType -eq 'ChartOfCalculationTypes') {
		foreach ($it in @($pdoc.DocumentElement.SelectNodes("*[local-name()='Item']"))) { [void]$rootItems.Add((PredefCalcType-ToDsl $it)) }
	} else {
		foreach ($it in @($pdoc.DocumentElement.SelectNodes("*[local-name()='Item']"))) { [void]$rootItems.Add((PredefItem-ToDsl $it)) }
	}
	if ($rootItems.Count -gt 0) { $dsl['predefined'] = $rootItems }
}




if ($objType -eq 'ExchangePlan') {
	$contentPath = Join-Path (Join-Path (Join-Path $objDir $objName) 'Ext') 'Content.xml'
	if (Test-Path -LiteralPath $contentPath) {
		$cdoc = New-Object System.Xml.XmlDocument
		$cdoc.Load($contentPath)
		$contentItems = [System.Collections.ArrayList]@()
		foreach ($it in @($cdoc.DocumentElement.SelectNodes("*[local-name()='Item']"))) {
			$mdEl = $it.SelectSingleNode("*[local-name()='Metadata']")
			if (-not $mdEl -or -not $mdEl.InnerText) { continue }
			$ref = $mdEl.InnerText
			$arEl = $it.SelectSingleNode("*[local-name()='AutoRecord']")
			$ar = if ($arEl) { $arEl.InnerText } else { 'Deny' }
			if ($ar -eq 'Allow') { [void]$contentItems.Add("${ref}: autoRecord") } else { [void]$contentItems.Add($ref) }
		}
		if ($contentItems.Count -gt 0) { $dsl['content'] = $contentItems }
	}
}


if ($objType -eq 'ExternalDataSource') {
	$dlcmVal = P 'DataLockControlMode'
	if ($dlcmVal -and $dlcmVal -cne 'Automatic') { $dsl['dataLockControlMode'] = $dlcmVal }


	function Short-FieldRef { param([string]$ref) if ($ref) { return ($ref -split '\.')[-1] } else { return $null } }
	function Field-RefList { param($parent, [string]$tag)
		$out = [System.Collections.ArrayList]@()
		foreach ($f in @($parent.SelectNodes("md:$tag/xr:Field", $nsm))) { [void]$out.Add((Short-FieldRef $f.InnerText)) }


		return ,$out
	}

	$srcDir = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $ObjectPath).Path) $objName
	$childObjsEds = $objNode.SelectSingleNode('md:ChildObjects', $nsm)
	if ($childObjsEds) {
		$tablesMap = [ordered]@{}
		foreach ($tNode in @($childObjsEds.SelectNodes('md:Table', $nsm))) {
			$tblName = $tNode.InnerText.Trim()
			$tblPath = Join-Path (Join-Path $srcDir 'Tables') "$tblName.xml"
			if (-not (Test-Path -LiteralPath $tblPath)) {
				[Console]::Error.WriteLine("meta-decompile: файл таблицы не найден: $tblPath")
				continue
			}
			$tdoc = New-Object System.Xml.XmlDocument
			$tdoc.PreserveWhitespace = $true
			$tdoc.Load($tblPath)
			$tObjNode = $null
			foreach ($c in $tdoc.DocumentElement.ChildNodes) { if ($c.NodeType -eq 'Element') { $tObjNode = $c; break } }
			$tp = $tObjNode.SelectSingleNode('md:Properties', $nsm)
			function TP { param([string]$tag) $n = $tp.SelectSingleNode("md:$tag", $nsm); if ($n) { return $n.InnerText } else { return $null } }

			$tbl = [ordered]@{}
			$tSynNode = $tp.SelectSingleNode('md:Synonym', $nsm)
			$tSyn = Get-MLValue $tSynNode
			if ($tSyn -is [string]) { if ($tSyn -cne (Split-CamelWords $tblName)) { $tbl['synonym'] = $tSyn } }
			elseif ($null -ne $tSyn) { $tbl['synonym'] = $tSyn }

			elseif ($tSynNode) { $tbl['synonym'] = '' }
			$tCmt = TP 'Comment'; if ($tCmt) { $tbl['comment'] = $tCmt }
			$tType = TP 'TableType'; if ($tType -and $tType -cne 'Table') { $tbl['tableType'] = $tType }
			$nids = TP 'NameInDataSource'; if ($nids -and $nids -cne $tblName) { $tbl['nameInDataSource'] = $nids }
			$expr = TP 'ExpressionInDataSource'; if ($expr) { $tbl['expressionInDataSource'] = $expr }
			$tdt = TP 'TableDataType'; if ($tdt -and $tdt -cne 'NonobjectData') { $tbl['tableDataType'] = $tdt }
			$keys = Field-RefList $tp 'KeyFields'; if ($keys.Count -gt 0) { $tbl['keyFields'] = $keys }
			foreach ($pair in @(@('PresentationField','presentationField'), @('ParentField','parentField'), @('DataVersionField','dataVersionField'))) {
				$v = Short-FieldRef (TP $pair[0]); if ($v) { $tbl[$pair[1]] = $v }
			}
			$ibs = Field-RefList $tp 'InputByString'

			$ibsAuto = if ($tbl['presentationField']) { @($tbl['presentationField']) } else { @() }
			if (($ibs -join ',') -cne ($ibsAuto -join ',')) { $tbl['inputByString'] = $ibs }
			$dlf = Field-RefList $tp 'DataLockFields'; if ($dlf.Count -gt 0) { $tbl['dataLockFields'] = $dlf }
			if ((TP 'ReadOnly') -eq 'true') { $tbl['readOnly'] = $true }
			$til = TP 'TransactionsIsolationLevel'; if ($til -and $til -cne 'Auto') { $tbl['transactionsIsolationLevel'] = $til }
			$tdlcm = TP 'DataLockControlMode'; if ($tdlcm -and $tdlcm -cne 'Automatic') { $tbl['dataLockControlMode'] = $tdlcm }
			if ((TP 'UseStandardCommands') -eq 'false') { $tbl['useStandardCommands'] = $false }
			if ((TP 'QuickChoice') -eq 'true') { $tbl['quickChoice'] = $true }
			$tet = TP 'EditType'; if ($tet -and $tet -cne 'InDialog') { $tbl['editType'] = $tet }


			foreach ($fp in @(@('DefaultObjectForm','defaultObjectForm'), @('DefaultRecordForm','defaultRecordForm'),
			                  @('DefaultListForm','defaultListForm'), @('DefaultChoiceForm','defaultChoiceForm'))) {
				$fv = TP $fp[0]; if ($fv) { $tbl[$fp[1]] = $fv }
			}
			$basedOn = [System.Collections.ArrayList]@()
			foreach ($it in @($tp.SelectNodes('md:BasedOn/xr:Item', $nsm))) { [void]$basedOn.Add($it.InnerText) }
			if ($basedOn.Count -gt 0) { $tbl['basedOn'] = $basedOn }

			$fieldsArr = [System.Collections.ArrayList]@()
			$tChild = $tObjNode.SelectSingleNode('md:ChildObjects', $nsm)
			if ($tChild) {
				foreach ($f in @($tChild.SelectNodes('md:Field', $nsm))) { [void]$fieldsArr.Add((Attr-ToDsl $f)) }
			}

			if ($tbl.Count -eq 0) { $tablesMap[$tblName] = $fieldsArr }
			else { $tbl['fields'] = $fieldsArr; $tablesMap[$tblName] = $tbl }
		}
		if ($tablesMap.Count -gt 0) { $dsl['tables'] = $tablesMap }

		$fnMap = [ordered]@{}
		foreach ($fnNode in @($childObjsEds.SelectNodes('md:Function', $nsm))) {
			$fp = $fnNode.SelectSingleNode('md:Properties', $nsm)
			$fnName = ($fp.SelectSingleNode('md:Name', $nsm)).InnerText
			$fnExprNode = $fp.SelectSingleNode('md:ExpressionInDataSource', $nsm)
			$fnExpr = if ($fnExprNode) { $fnExprNode.InnerText } else { '' }
			$fnRetNode = $fp.SelectSingleNode('md:ReturnValue', $nsm)
			$fnReturns = Get-TypeShorthand ($fp.SelectSingleNode('md:Type', $nsm))
			$fnSyn = Get-MLValue ($fp.SelectSingleNode('md:Synonym', $nsm))
			$fnCmtNode = $fp.SelectSingleNode('md:Comment', $nsm)
			$fnCmt = if ($fnCmtNode) { $fnCmtNode.InnerText } else { '' }
			$fnNoValue = ($fnRetNode -and $fnRetNode.InnerText -eq 'false')
			$synCustomFn = ($fnSyn -isnot [string]) -and ($null -ne $fnSyn)
			if ($fnSyn -is [string]) { $synCustomFn = ($fnSyn -cne (Split-CamelWords $fnName)) -and ($fnSyn -ne '') }


			if (-not $fnNoValue -and -not $fnCmt -and -not $synCustomFn -and ($fnReturns -cne 'String(10)')) {
				$fo = [ordered]@{ expression = $fnExpr; returns = $fnReturns }
				$fnMap[$fnName] = $fo
			} elseif (-not $fnNoValue -and -not $fnCmt -and -not $synCustomFn) {

				$fnMap[$fnName] = $fnExpr
			} else {
				$fo = [ordered]@{ expression = $fnExpr }
				if ($fnNoValue) { $fo['returnValue'] = $false } elseif ($fnReturns) { $fo['returns'] = $fnReturns }
				if ($synCustomFn) { $fo['synonym'] = $fnSyn }
				if ($fnCmt) { $fo['comment'] = $fnCmt }
				$fnMap[$fnName] = $fo
			}
		}
		if ($fnMap.Count -gt 0) { $dsl['functions'] = $fnMap }
	}
}


$json = ConvertTo-CompactJson $dsl 0
if ($OutputPath) {
	[System.IO.File]::WriteAllText($OutputPath, $json, (New-Object System.Text.UTF8Encoding($false)))
} else {
	[Console]::Out.WriteLine($json)
}
