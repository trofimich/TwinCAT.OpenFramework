<#
.SYNOPSIS
    Adds a Folder, Method, or Property in-place to an existing TwinCAT .TcPOU (FB/PROGRAM) or .TcIO file.
.DESCRIPTION
    Performs targeted text insertion without re-serializing XML, preserving UTF-8 BOM, CRLF line endings,
    existing GUIDs, CDATA blocks, and formatting of untouched nodes.
    Validates everything in memory before touching disk; exits 1 on error without modifying the target file.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory = $true)]
    [string]$Path,

    [Parameter(Mandatory = $true)]
    [ValidateSet('Folder', 'Method', 'Property')]
    [string]$MemberKind,

    [string]$Name = '',
    [string]$FolderPath = '',

    [ValidateSet('', 'PUBLIC', 'PRIVATE', 'PROTECTED', 'INTERNAL')]
    [string]$AccessModifier = '',

    [switch]$Abstract,
    [switch]$Final,
    [switch]$AllowRootNonPublic,
    [switch]$RequireExistingFolder,

    [string[]]$Attributes = @(),

    [string]$Summary = '',
    [string]$Description = '',
    [object]$Params = $null,
    [ValidateSet('Auto', 'DocGen', 'Plain')]
    [string]$CommentStyle = 'Auto',

    # Method parameters
    [string]$ReturnType = '',
    [string]$VarDeclaration = '',
    [string]$Declaration = '',
    [string]$Implementation = '',

    # Property parameters
    [string]$ValueType = '',
    [ValidateSet('Get', 'Set', 'GetSet')]
    [string]$Accessors = 'Get',
    [switch]$OmitMonitoringAttribute,
    [string]$GetDeclaration = '',
    [string]$GetImplementation = '',
    [string]$SetDeclaration = '',
    [string]$SetImplementation = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$crlf = "`r`n"
$iecIdentifierRegex = '^[A-Za-z_][A-Za-z0-9_]*$'

function Write-Utf8Bytes {
    param(
        [string]$FilePath,
        [string]$Text,
        [bool]$IncludeBom
    )
    $enc = New-Object System.Text.UTF8Encoding($IncludeBom)
    $bodyBytes = $enc.GetBytes($Text)
    if ($IncludeBom) {
        $preamble = $enc.GetPreamble()
        $allBytes = New-Object byte[] ($preamble.Length + $bodyBytes.Length)
        [System.Buffer]::BlockCopy($preamble, 0, $allBytes, 0, $preamble.Length)
        [System.Buffer]::BlockCopy($bodyBytes, 0, $allBytes, $preamble.Length, $bodyBytes.Length)
        [System.IO.File]::WriteAllBytes($FilePath, $allBytes)
    } else {
        [System.IO.File]::WriteAllBytes($FilePath, $bodyBytes)
    }
}

function Fail {
    param([string]$Message)
    [Console]::Error.WriteLine("ERROR: $Message")
    exit 1
}

function Resolve-AbsolutePath {
    param([string]$InputPath)
    if ([System.IO.Path]::IsPathRooted($InputPath)) {
        return [System.IO.Path]::GetFullPath($InputPath)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location).ProviderPath $InputPath))
}

function Normalize-CrLf {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return (($Text -replace "`r`n", "`n") -replace "`r", "`n") -replace "`n", "`r`n"
}

function New-BracedGuid {
    param([System.Collections.Generic.HashSet[string]]$UsedGuids)
    do {
        $g = [guid]::NewGuid().ToString('d').ToLowerInvariant()
    } while ($UsedGuids.Contains($g))
    [void]$UsedGuids.Add($g)
    return "{$g}"
}

function Test-NoCdataEnd {
    param([string]$Text, [string]$Label)
    if (-not [string]::IsNullOrEmpty($Text) -and $Text.Contains(']]>')) {
        Fail "$Label contains forbidden CDATA terminator ']]>'."
    }
}

function Validate-CodeLines {
    param(
        [string]$Text,
        [string]$Label,
        [bool]$CheckDocGenEntities
    )
    if ([string]::IsNullOrEmpty($Text)) { return }
    $lines = $Text -split "`r?`n"
    $inDocGenBlock = $false

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $lineNo = $i + 1
        $len = $line.Length

        if ($len -gt 140) {
            Fail "${Label}:${lineNo}: Line length $len exceeds hard limit 140."
        } elseif ($len -gt 120) {
            Write-Warning "${Label}:${lineNo}: Line length $len exceeds 120 (allowed up to 140 only when wrapping hurts readability)."
        }

        if ($CheckDocGenEntities) {
            $trimmed = $line.TrimStart()
            $isSingleLineDocGen = $trimmed.StartsWith('//!')
            if ($trimmed.Contains('(*!')) { $inDocGenBlock = $true }

            if ($inDocGenBlock -or $isSingleLineDocGen) {
                if ($line -match '&(lt|gt|amp|quot|apos);') {
                    Fail "${Label}:${lineNo}: Prohibited XML entity '$($Matches[0])' in DocGen (TE1030 renders entities literally)."
                }
            }

            if ($inDocGenBlock -and $trimmed.Contains('*)')) { $inDocGenBlock = $false }
        }
    }
}

function Strip-StCommentsAndAttributes {
    param([string]$DeclText)
    if ([string]::IsNullOrEmpty($DeclText)) { return '' }
    $noBlock = [regex]::Replace($DeclText, '(?s)\(\*.*?\*\)', '')
    $noLine = [regex]::Replace($noBlock, '(?m)//.*$', '')
    $noAttr = [regex]::Replace($noLine, '(?m)^\s*\{[^\r\n]*\}\s*$', '')
    return $noAttr.Trim()
}

function Normalize-FolderPath {
    param([string]$RawPath)
    if ([string]::IsNullOrWhiteSpace($RawPath)) { return '' }
    $norm = ($RawPath -replace '/', '\').Trim().Trim('\')
    if ([string]::IsNullOrEmpty($norm)) { return '' }

    $segments = $norm -split '\\'
    foreach ($seg in $segments) {
        if ([string]::IsNullOrWhiteSpace($seg)) {
            Fail "Folder path '$RawPath' contains an empty segment."
        }
        if ($seg -ne $seg.Trim()) {
            Fail "Folder path segment '$seg' must not have leading or trailing whitespace."
        }
        if ($seg -match '[<>&"]') {
            Fail "Folder path segment '$seg' contains XML-reserved characters."
        }
        if ($seg -match '(?i)^Overridden ') {
            Fail "Folder '$norm' uses 'Overridden '; project rule requires exact spelling 'Overriden methods' / 'Overriden members'."
        }
    }
    return ($segments -join '\')
}

function Parse-ParamEntries {
    param([object]$RawParams)
    $list = New-Object System.Collections.Generic.List[object]
    if ($null -eq $RawParams) { return @() }

    if ($RawParams -is [System.Collections.IDictionary]) {
        foreach ($key in $RawParams.Keys) {
            $pName = ([string]$key).Trim()
            $pDesc = (Normalize-CrLf ([string]$RawParams[$key])).Trim()
            if ($pName -notmatch $iecIdentifierRegex) {
                Fail "Invalid parameter name '$pName' in -Params."
            }
            if ([string]::IsNullOrWhiteSpace($pDesc)) {
                Fail "Empty description for parameter '$pName' in -Params."
            }
            $list.Add([PSCustomObject]@{ Name = $pName; Description = $pDesc })
        }
        return $list.ToArray()
    }

    $items = if ($RawParams -is [string]) {
        @((Normalize-CrLf $RawParams) -split "`r`n")
    } else {
        $expanded = New-Object System.Collections.Generic.List[string]
        foreach ($r in @($RawParams)) {
            if ($null -eq $r) { continue }
            foreach ($line in ((Normalize-CrLf ([string]$r)) -split "`r`n")) {
                $expanded.Add($line)
            }
        }
        $expanded.ToArray()
    }
    foreach ($item in $items) {
        $entry = ([string]$item).Trim()
        if ([string]::IsNullOrEmpty($entry)) { continue }
        $sepIdx = $entry.IndexOf('=')
        if ($sepIdx -lt 0) {
            $sepIdx = $entry.IndexOf(':')
        }
        if ($sepIdx -le 0) {
            Fail "Invalid -Params entry '$entry'. Expected 'paramName=description' or a hashtable/ordered dictionary."
        }
        $pName = $entry.Substring(0, $sepIdx).Trim()
        $pDesc = (Normalize-CrLf $entry.Substring($sepIdx + 1)).Trim()
        if ($pName -notmatch $iecIdentifierRegex) {
            Fail "Invalid parameter name '$pName' in -Params."
        }
        if ([string]::IsNullOrWhiteSpace($pDesc)) {
            Fail "Empty description for parameter '$pName' in -Params."
        }
        $list.Add([PSCustomObject]@{ Name = $pName; Description = $pDesc })
    }
    return $list.ToArray()
}

function Resolve-EffectiveCommentStyle {
    param(
        [string]$RequestedStyle,
        [string]$MemberAccess,
        [bool]$EnclosingInternal,
        [string]$FullPath
    )
    if ($RequestedStyle -ne 'Auto') {
        return $RequestedStyle
    }
    if ($EnclosingInternal -or $MemberAccess -in @('PRIVATE', 'INTERNAL')) {
        return 'Plain'
    }
    $normPath = $FullPath -replace '/', '\'
    if ($normPath -match '(^|\\)[^\\]*\.(Tests|Samples|HowTo)(\\|$)') {
        return 'Plain'
    }
    return 'DocGen'
}

function Build-MemberCommentLines {
    param(
        [string]$SummaryText,
        [string]$DescriptionText,
        [object[]]$ParamEntries,
        [string]$Style
    )
    $hasSummary = -not [string]::IsNullOrWhiteSpace($SummaryText)
    $hasDescription = -not [string]::IsNullOrWhiteSpace($DescriptionText)
    $hasParams = @($ParamEntries).Count -gt 0

    if (-not $hasSummary -and -not $hasDescription -and -not $hasParams) {
        return @()
    }

    $normSummary = (Normalize-CrLf $SummaryText).Trim()
    $normDescription = (Normalize-CrLf $DescriptionText).Trim()
    $out = New-Object System.Collections.Generic.List[string]

    if ($Style -eq 'DocGen') {
        if ($hasDescription -and -not $hasSummary) {
            Fail 'DocGen comment requires -Summary when -Description is provided.'
        }
        if ($hasSummary) {
            $out.Add('(*!')
            if ($normSummary.Contains("`n") -or ($normSummary.Length + 19) -gt 120) {
                $out.Add('<summary>')
                $out.Add($normSummary)
                $out.Add('</summary>')
            } else {
                $out.Add("<summary>$normSummary</summary>")
            }
            if ($hasDescription) {
                $out.Add('<description>')
                $out.Add($normDescription)
                $out.Add('</description>')
            }
            $out.Add('*)')
        }
        foreach ($p in $ParamEntries) {
            $singleLine = "//! <param name=`"$($p.Name)`">$($p.Description)</param>"
            if (-not $p.Description.Contains("`n") -and $singleLine.Length -le 120) {
                $out.Add($singleLine)
            } else {
                $out.Add("//! <param name=`"$($p.Name)`">")
                foreach ($dLine in ($p.Description -split "`r?`n")) {
                    $out.Add("//! $dLine")
                }
                $out.Add('//! </param>')
            }
        }
        return $out.ToArray()
    }

    # Plain ST comment
    if ($hasSummary -and -not $hasDescription -and -not $hasParams -and -not $normSummary.Contains("`n") -and ($normSummary.Length + 6) -le 120) {
        $out.Add("(* $normSummary *)")
        return $out.ToArray()
    }

    $out.Add('(*')
    $wroteSection = $false
    if ($hasSummary) {
        $out.Add($normSummary)
        $wroteSection = $true
    }
    if ($hasDescription) {
        if ($wroteSection) { $out.Add('') }
        $out.Add($normDescription)
        $wroteSection = $true
    }
    if ($hasParams) {
        if ($wroteSection) { $out.Add('') }
        foreach ($p in $ParamEntries) {
            $out.Add("$($p.Name) - $($p.Description)")
        }
    }
    $out.Add('*)')
    return $out.ToArray()
}

function Build-NestedFolderXml {
    param(
        [string[]]$Segments,
        [string]$BaseIndent,
        [System.Collections.Generic.HashSet[string]]$UsedGuids
    )
    $lines = New-Object System.Collections.Generic.List[string]
    $count = $Segments.Count
    for ($i = 0; $i -lt $count; $i++) {
        $indent = $BaseIndent + ('  ' * $i)
        $seg = $Segments[$i]
        $fId = New-BracedGuid -UsedGuids $UsedGuids
        if ($i -eq ($count - 1)) {
            $lines.Add("${indent}<Folder Name=`"$seg`" Id=`"$fId`" />")
        } else {
            $lines.Add("${indent}<Folder Name=`"$seg`" Id=`"$fId`">")
        }
    }
    for ($i = $count - 2; $i -ge 0; $i--) {
        $indent = $BaseIndent + ('  ' * $i)
        $lines.Add("${indent}</Folder>")
    }
    return ($lines -join $crlf)
}

function Ensure-FolderChainInText {
    param(
        [string]$XmlText,
        [string]$NormalizedFolder,
        [bool]$IsPou,
        [hashtable]$FolderIdMap,
        [System.Collections.Generic.HashSet[string]]$UsedGuids
    )
    if ([string]::IsNullOrEmpty($NormalizedFolder)) {
        return [PSCustomObject]@{ Text = $XmlText; Changed = $false }
    }
    if ($FolderIdMap.ContainsKey($NormalizedFolder)) {
        return [PSCustomObject]@{ Text = $XmlText; Changed = $false }
    }

    $segments = $NormalizedFolder -split '\\'
    $deepestIdx = -1
    $deepestPath = ''
    $accum = ''
    for ($i = 0; $i -lt $segments.Count; $i++) {
        $accum = if ($i -eq 0) { $segments[$i] } else { "$accum\$($segments[$i])" }
        if ($FolderIdMap.ContainsKey($accum)) {
            $deepestIdx = $i
            $deepestPath = $accum
        } else {
            break
        }
    }

    $remaining = @($segments[($deepestIdx + 1)..($segments.Count - 1)])

    if ($deepestIdx -lt 0) {
        $newFolderXml = Build-NestedFolderXml -Segments $remaining -BaseIndent '    ' -UsedGuids $UsedGuids
        $anchorTag = if ($IsPou) { '</Implementation>' } else { '</Declaration>' }
        $anchorIdx = $XmlText.IndexOf($anchorTag, [System.StringComparison]::Ordinal)
        if ($anchorIdx -lt 0) {
            Fail "Could not locate '$anchorTag' in target file to insert <Folder>."
        }
        $afterAnchor = $anchorIdx + $anchorTag.Length
        $lineEnd = $XmlText.IndexOf("`n", $afterAnchor)
        if ($lineEnd -lt 0) {
            $insertAt = $afterAnchor
            $updated = $XmlText.Insert($insertAt, $crlf + $newFolderXml)
        } else {
            $insertAt = $lineEnd + 1
            $updated = $XmlText.Insert($insertAt, $newFolderXml + $crlf)
        }
        return [PSCustomObject]@{ Text = $updated; Changed = $true }
    }

    $parentId = [string]$FolderIdMap[$deepestPath]
    $escapedId = [regex]::Escape($parentId)
    $parentRegex = [regex]"(?m)^([ \t]*)<Folder\b[^>]*\bId=`"$escapedId`"[^>]*?(\s*/)?\s*>"
    $m = $parentRegex.Match($XmlText)
    if (-not $m.Success) {
        Fail "Could not locate existing parent <Folder> with Id='$parentId' for expansion."
    }

    $parentIndent = $m.Groups[1].Value
    $isSelfClosing = $m.Groups[2].Success
    $childXml = Build-NestedFolderXml -Segments $remaining -BaseIndent ($parentIndent + '  ') -UsedGuids $UsedGuids

    if ($isSelfClosing) {
        $tagText = $m.Value
        $openTag = [regex]::Replace($tagText, '\s*/>\s*$', '>')
        $replacement = "${openTag}${crlf}${childXml}${crlf}${parentIndent}</Folder>"
        $updated = $XmlText.Substring(0, $m.Index) + $replacement + $XmlText.Substring($m.Index + $m.Length)
    } else {
        $insertAt = $m.Index + $m.Length
        $updated = $XmlText.Insert($insertAt, $crlf + $childXml)
    }
    return [PSCustomObject]@{ Text = $updated; Changed = $true }
}

# --- 1. Load and inspect target file ---

$fullPath = Resolve-AbsolutePath -InputPath $Path
if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
    Fail "Target file not found: $fullPath"
}

$ext = [System.IO.Path]::GetExtension($fullPath)
$isPou = $ext.Equals('.TcPOU', [System.StringComparison]::OrdinalIgnoreCase)
$isItf = $ext.Equals('.TcIO', [System.StringComparison]::OrdinalIgnoreCase)
if (-not $isPou -and -not $isItf) {
    Fail "Add-TwinCatMember.ps1 only supports .TcPOU and .TcIO files (got '$ext')."
}

$rawBytes = [System.IO.File]::ReadAllBytes($fullPath)
$rawText = [System.Text.Encoding]::UTF8.GetString($rawBytes)
if ($rawText.Length -gt 0 -and [int]$rawText[0] -eq 0xFEFF) {
    $rawText = $rawText.Substring(1)
}
$xmlText = Normalize-CrLf $rawText

$xmlDoc = New-Object System.Xml.XmlDocument
$xmlDoc.PreserveWhitespace = $true
try {
    $xmlDoc.LoadXml($xmlText)
} catch {
    Fail "Target file is not valid XML ($fullPath): $($_.Exception.Message)"
}

if ($null -eq $xmlDoc.DocumentElement -or $xmlDoc.DocumentElement.LocalName -ne 'TcPlcObject') {
    Fail "Target file root element must be <TcPlcObject>: $fullPath"
}

$containerNode = if ($isPou) {
    $xmlDoc.SelectSingleNode('/TcPlcObject/POU')
} else {
    $xmlDoc.SelectSingleNode('/TcPlcObject/Itf')
}
if ($null -eq $containerNode) {
    $expectedTag = if ($isPou) { '<POU>' } else { '<Itf>' }
    Fail "Expected $expectedTag element inside <TcPlcObject>: $fullPath"
}

$topDeclNode = $containerNode.SelectSingleNode('Declaration')
$topDeclClean = if ($null -ne $topDeclNode) { Strip-StCommentsAndAttributes $topDeclNode.InnerText } else { '' }

if ($isPou) {
    if ($topDeclClean -match '^(?i)FUNCTION\b(?!_BLOCK)') {
        Fail "Target .TcPOU is a FUNCTION; methods, properties, and member folders are only valid on FUNCTION_BLOCK or PROGRAM."
    }
}

$enclosingInternal = ($topDeclClean -match '^(?i)(FUNCTION_BLOCK|PROGRAM|INTERFACE)\s+INTERNAL\b')

# Collect existing GUIDs, members, and folders
$usedGuids = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
foreach ($idNode in $xmlDoc.SelectNodes('//*[@Id and local-name()!="LineId"]')) {
    $normG = $idNode.GetAttribute('Id').Trim('{', '}').ToLowerInvariant()
    if (-not [string]::IsNullOrEmpty($normG)) {
        [void]$usedGuids.Add($normG)
    }
}

$existingMembers = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
foreach ($mNode in $containerNode.SelectNodes('Method[@Name] | Property[@Name]')) {
    [void]$existingMembers.Add($mNode.GetAttribute('Name'))
}

$folderIdMap = @{}
$folderCiMap = @{}
foreach ($fNode in $containerNode.SelectNodes('.//Folder[@Name]')) {
    $segs = New-Object System.Collections.Generic.List[string]
    $cur = $fNode
    while ($null -ne $cur -and $cur.NodeType -eq [System.Xml.XmlNodeType]::Element -and $cur.LocalName -eq 'Folder') {
        $segs.Insert(0, $cur.GetAttribute('Name'))
        $cur = $cur.ParentNode
    }
    $fp = $segs -join '\'
    $folderIdMap[$fp] = $fNode.GetAttribute('Id')
    $folderCiMap[$fp.ToLowerInvariant()] = $fp
}

# --- 2. Validate parameters ---

$normalizedFolder = Normalize-FolderPath -RawPath $FolderPath
if (-not [string]::IsNullOrEmpty($normalizedFolder)) {
    $prefixAccum = ''
    foreach ($seg in ($normalizedFolder -split '\\')) {
        $prefixAccum = if ([string]::IsNullOrEmpty($prefixAccum)) { $seg } else { "$prefixAccum\$seg" }
        $lowerPrefix = $prefixAccum.ToLowerInvariant()
        if ($folderCiMap.ContainsKey($lowerPrefix) -and ($folderCiMap[$lowerPrefix] -cne $prefixAccum)) {
            Fail "Folder '$normalizedFolder' conflicts in casing on prefix '$prefixAccum' with existing folder '$($folderCiMap[$lowerPrefix])'."
        }
    }
}

foreach ($attr in $Attributes) {
    $t = $attr.Trim()
    if (-not ($t.StartsWith('{') -and $t.EndsWith('}'))) {
        Fail "Invalid attribute syntax '$attr'. Expected '{attribute ...}'."
    }
}

Test-NoCdataEnd -Text $Summary -Label '-Summary'
Test-NoCdataEnd -Text $Description -Label '-Description'
Test-NoCdataEnd -Text $VarDeclaration -Label '-VarDeclaration'
Test-NoCdataEnd -Text $Declaration -Label '-Declaration'
Test-NoCdataEnd -Text $Implementation -Label '-Implementation'
Test-NoCdataEnd -Text $GetDeclaration -Label '-GetDeclaration'
Test-NoCdataEnd -Text $GetImplementation -Label '-GetImplementation'
Test-NoCdataEnd -Text $SetDeclaration -Label '-SetDeclaration'
Test-NoCdataEnd -Text $SetImplementation -Label '-SetImplementation'

if ($MemberKind -eq 'Folder') {
    if ([string]::IsNullOrEmpty($normalizedFolder)) {
        Fail '-FolderPath is required when -MemberKind is Folder.'
    }
    if (-not [string]::IsNullOrWhiteSpace($Name) -or -not [string]::IsNullOrWhiteSpace($AccessModifier) `
        -or $Abstract -or $Final -or -not [string]::IsNullOrWhiteSpace($ReturnType) `
        -or -not [string]::IsNullOrWhiteSpace($ValueType) -or -not [string]::IsNullOrWhiteSpace($Declaration) `
        -or -not [string]::IsNullOrWhiteSpace($Implementation)) {
        Fail 'Member-specific parameters (-Name, -AccessModifier, -Abstract, -Final, -ReturnType, -ValueType, -Declaration, -Implementation) are not valid for -MemberKind Folder.'
    }

    $folderResult = Ensure-FolderChainInText -XmlText $xmlText -NormalizedFolder $normalizedFolder `
        -IsPou $isPou -FolderIdMap $folderIdMap -UsedGuids $usedGuids

    $verifyDoc = New-Object System.Xml.XmlDocument
    $verifyDoc.PreserveWhitespace = $true
    try {
        $verifyDoc.LoadXml($folderResult.Text)
    } catch {
        Fail "Updated XML validation failed after adding folder: $($_.Exception.Message)"
    }

    if ($folderResult.Changed) {
        Write-Utf8Bytes -FilePath $fullPath -Text $folderResult.Text -IncludeBom $true
        Write-Output "Added folder '$normalizedFolder' to $fullPath"
    } else {
        Write-Output "Folder '$normalizedFolder' already exists in $fullPath"
    }
    exit 0
}

# Method or Property validations
if ([string]::IsNullOrWhiteSpace($Name)) {
    Fail "-Name is required when -MemberKind is $MemberKind."
}
if ($Name -notmatch $iecIdentifierRegex) {
    Fail "Member name '$Name' is not a valid IEC 61131-3 identifier."
}
if ($existingMembers.Contains($Name)) {
    Fail "Duplicate member '$Name' already exists in $fullPath (IEC identifiers are case-insensitive)."
}
if ($Abstract -and $Final) {
    Fail '-Abstract and -Final cannot be combined.'
}
if ($isItf) {
    if (-not [string]::IsNullOrWhiteSpace($AccessModifier)) {
        Fail "-AccessModifier is not allowed on interface (.TcIO) members."
    }
    if ($Abstract -or $Final) {
        Fail '-Abstract and -Final are not allowed on interface (.TcIO) members.'
    }
}
if ($isPou -and $AccessModifier -in @('PRIVATE', 'PROTECTED', 'INTERNAL')) {
    if ([string]::IsNullOrEmpty($normalizedFolder) -and (-not $AllowRootNonPublic)) {
        Fail "Non-public ($AccessModifier) member '$Name' on .TcPOU requires -FolderPath (e.g. 'Overriden methods', 'Methods to override', 'Service methods', or '... members'), unless -AllowRootNonPublic is explicitly set."
    }
}
if ($RequireExistingFolder -and -not [string]::IsNullOrEmpty($normalizedFolder) -and (-not $folderIdMap.ContainsKey($normalizedFolder))) {
    Fail "Folder '$normalizedFolder' does not exist in $fullPath and -RequireExistingFolder was specified."
}

$paramEntries = @(Parse-ParamEntries -RawParams $Params)
if ($MemberKind -eq 'Property' -and $paramEntries.Count -gt 0) {
    Fail '-Params is only valid for -MemberKind Method.'
}

$effectiveCommentStyle = Resolve-EffectiveCommentStyle -RequestedStyle $CommentStyle `
    -MemberAccess $AccessModifier -EnclosingInternal $enclosingInternal -FullPath $fullPath

# --- 3. Build Member XML ---

$updatedText = $xmlText
if (-not [string]::IsNullOrEmpty($normalizedFolder)) {
    $folderRes = Ensure-FolderChainInText -XmlText $updatedText -NormalizedFolder $normalizedFolder `
        -IsPou $isPou -FolderIdMap $folderIdMap -UsedGuids $usedGuids
    $updatedText = $folderRes.Text
}

$folderAttr = if (-not [string]::IsNullOrEmpty($normalizedFolder)) {
    " FolderPath=`"$normalizedFolder\`""
} else {
    ''
}

$memberId = New-BracedGuid -UsedGuids $usedGuids
$memberXml = ''

if ($MemberKind -eq 'Method') {
    if (-not [string]::IsNullOrWhiteSpace($ValueType) -or $OmitMonitoringAttribute `
        -or -not [string]::IsNullOrWhiteSpace($GetDeclaration) -or -not [string]::IsNullOrWhiteSpace($GetImplementation) `
        -or -not [string]::IsNullOrWhiteSpace($SetDeclaration) -or -not [string]::IsNullOrWhiteSpace($SetImplementation)) {
        Fail 'Property-specific parameters (-ValueType, -OmitMonitoringAttribute, -Get*, -Set*) are not valid for -MemberKind Method.'
    }
    if ($isItf -and -not [string]::IsNullOrWhiteSpace($Implementation)) {
        Fail 'Interface (.TcIO) methods must not have an <Implementation> body.'
    }
    if ($Abstract -and -not [string]::IsNullOrWhiteSpace($Implementation)) {
        Fail 'Abstract methods must not have an <Implementation> body.'
    }

    $methodDecl = ''
    if (-not [string]::IsNullOrWhiteSpace($Declaration)) {
        if (-not [string]::IsNullOrWhiteSpace($ReturnType) -or -not [string]::IsNullOrWhiteSpace($VarDeclaration)) {
            Fail '-Declaration cannot be combined with -ReturnType or -VarDeclaration.'
        }
        $methodDecl = (Normalize-CrLf $Declaration).Trim("`r", "`n")
    } else {
        $declLines = New-Object System.Collections.Generic.List[string]
        foreach ($cl in (Build-MemberCommentLines -SummaryText $Summary -DescriptionText $Description `
                -ParamEntries $paramEntries -Style $effectiveCommentStyle)) {
            $declLines.Add($cl)
        }
        foreach ($attr in $Attributes) {
            $declLines.Add($attr.Trim())
        }

        $sig = 'METHOD'
        if (-not [string]::IsNullOrWhiteSpace($AccessModifier)) { $sig += " $AccessModifier" }
        if ($Abstract) { $sig += ' ABSTRACT' }
        if ($Final) { $sig += ' FINAL' }
        $sig += " $Name"
        if (-not [string]::IsNullOrWhiteSpace($ReturnType)) { $sig += " : $($ReturnType.Trim())" }
        $declLines.Add($sig)

        $normVarDecl = (Normalize-CrLf $VarDeclaration).Trim("`r", "`n")
        if (-not [string]::IsNullOrEmpty($normVarDecl)) {
            $declLines.Add($normVarDecl)
        }
        $methodDecl = $declLines -join $crlf
    }

    $normImpl = (Normalize-CrLf $Implementation).Trim("`r", "`n")
    Validate-CodeLines -Text $methodDecl -Label "Declaration(Method:$Name)" -CheckDocGenEntities $true
    if ($isPou) {
        Validate-CodeLines -Text $normImpl -Label "ST(Method:$Name)" -CheckDocGenEntities $false
    }

    if ($isItf) {
        $memberXml = @(
            "    <Method Name=`"$Name`" Id=`"$memberId`"$folderAttr>",
            "      <Declaration><![CDATA[$methodDecl]]></Declaration>",
            '    </Method>'
        ) -join $crlf
    } else {
        $memberXml = @(
            "    <Method Name=`"$Name`" Id=`"$memberId`"$folderAttr>",
            "      <Declaration><![CDATA[$methodDecl]]></Declaration>",
            '      <Implementation>',
            "        <ST><![CDATA[$normImpl]]></ST>",
            '      </Implementation>',
            '    </Method>'
        ) -join $crlf
    }
} else {
    # Property
    if (-not [string]::IsNullOrWhiteSpace($ReturnType) -or -not [string]::IsNullOrWhiteSpace($VarDeclaration) `
        -or -not [string]::IsNullOrWhiteSpace($Implementation)) {
        Fail 'Method-specific parameters (-ReturnType, -VarDeclaration, -Implementation) are not valid for -MemberKind Property.'
    }
    if ($isItf) {
        if (-not [string]::IsNullOrWhiteSpace($GetDeclaration) -or -not [string]::IsNullOrWhiteSpace($GetImplementation) `
            -or -not [string]::IsNullOrWhiteSpace($SetDeclaration) -or -not [string]::IsNullOrWhiteSpace($SetImplementation)) {
            Fail 'Interface (.TcIO) property <Get>/<Set> accessors must be strictly bodyless with empty <Declaration>.'
        }
    }
    if ($Abstract -and (-not [string]::IsNullOrWhiteSpace($GetImplementation) -or -not [string]::IsNullOrWhiteSpace($SetImplementation))) {
        Fail 'Abstract property accessors must not have an <Implementation> body.'
    }
    if ($Accessors -eq 'Get' -and (-not [string]::IsNullOrWhiteSpace($SetDeclaration) -or -not [string]::IsNullOrWhiteSpace($SetImplementation))) {
        Fail '-SetDeclaration and -SetImplementation cannot be used when -Accessors is Get.'
    }
    if ($Accessors -eq 'Set' -and (-not [string]::IsNullOrWhiteSpace($GetDeclaration) -or -not [string]::IsNullOrWhiteSpace($GetImplementation))) {
        Fail '-GetDeclaration and -GetImplementation cannot be used when -Accessors is Set.'
    }

    $propDecl = ''
    if (-not [string]::IsNullOrWhiteSpace($Declaration)) {
        if (-not [string]::IsNullOrWhiteSpace($ValueType)) {
            Fail '-Declaration cannot be combined with -ValueType.'
        }
        $propDecl = (Normalize-CrLf $Declaration).Trim("`r", "`n")
    } else {
        if ([string]::IsNullOrWhiteSpace($ValueType)) {
            Fail '-ValueType is required for -MemberKind Property unless -Declaration is provided.'
        }
        $declLines = New-Object System.Collections.Generic.List[string]
        foreach ($cl in (Build-MemberCommentLines -SummaryText $Summary -DescriptionText $Description `
                -ParamEntries @() -Style $effectiveCommentStyle)) {
            $declLines.Add($cl)
        }
        $attrSet = New-Object System.Collections.Generic.List[string]
        if (-not $OmitMonitoringAttribute) {
            $attrSet.Add("{attribute 'monitoring' := 'call'}")
        }
        foreach ($attr in $Attributes) {
            $t = $attr.Trim()
            if (-not $attrSet.Contains($t)) { $attrSet.Add($t) }
        }
        foreach ($a in $attrSet) {
            $declLines.Add($a)
        }

        $sig = 'PROPERTY'
        if (-not [string]::IsNullOrWhiteSpace($AccessModifier)) { $sig += " $AccessModifier" }
        if ($Abstract) { $sig += ' ABSTRACT' }
        if ($Final) { $sig += ' FINAL' }
        $sig += " $Name : $($ValueType.Trim())"
        $declLines.Add($sig)
        $propDecl = $declLines -join $crlf
    }

    Validate-CodeLines -Text $propDecl -Label "Declaration(Property:$Name)" -CheckDocGenEntities $true

    $propLines = New-Object System.Collections.Generic.List[string]
    $propLines.Add("    <Property Name=`"$Name`" Id=`"$memberId`"$folderAttr>")
    $propLines.Add("      <Declaration><![CDATA[$propDecl]]></Declaration>")

    $includeGet = ($Accessors -eq 'Get' -or $Accessors -eq 'GetSet')
    $includeSet = ($Accessors -eq 'Set' -or $Accessors -eq 'GetSet')

    if ($includeGet) {
        $getId = New-BracedGuid -UsedGuids $usedGuids
        if ($isItf) {
            $propLines.Add("      <Get Name=`"Get`" Id=`"$getId`">")
            $propLines.Add('        <Declaration><![CDATA[]]></Declaration>')
            $propLines.Add('      </Get>')
        } else {
            $normGetDecl = (Normalize-CrLf $GetDeclaration).Trim("`r", "`n")
            $normGetImpl = (Normalize-CrLf $GetImplementation).Trim("`r", "`n")
            Validate-CodeLines -Text $normGetDecl -Label "Declaration(Property:$Name.Get)" -CheckDocGenEntities $true
            Validate-CodeLines -Text $normGetImpl -Label "ST(Property:$Name.Get)" -CheckDocGenEntities $false
            $propLines.Add("      <Get Name=`"Get`" Id=`"$getId`">")
            $propLines.Add("        <Declaration><![CDATA[$normGetDecl]]></Declaration>")
            $propLines.Add('        <Implementation>')
            $propLines.Add("          <ST><![CDATA[$normGetImpl]]></ST>")
            $propLines.Add('        </Implementation>')
            $propLines.Add('      </Get>')
        }
    }

    if ($includeSet) {
        $setId = New-BracedGuid -UsedGuids $usedGuids
        if ($isItf) {
            $propLines.Add("      <Set Name=`"Set`" Id=`"$setId`">")
            $propLines.Add('        <Declaration><![CDATA[]]></Declaration>')
            $propLines.Add('      </Set>')
        } else {
            $normSetDecl = (Normalize-CrLf $SetDeclaration).Trim("`r", "`n")
            $normSetImpl = (Normalize-CrLf $SetImplementation).Trim("`r", "`n")
            Validate-CodeLines -Text $normSetDecl -Label "Declaration(Property:$Name.Set)" -CheckDocGenEntities $true
            Validate-CodeLines -Text $normSetImpl -Label "ST(Property:$Name.Set)" -CheckDocGenEntities $false
            $propLines.Add("      <Set Name=`"Set`" Id=`"$setId`">")
            $propLines.Add("        <Declaration><![CDATA[$normSetDecl]]></Declaration>")
            $propLines.Add('        <Implementation>')
            $propLines.Add("          <ST><![CDATA[$normSetImpl]]></ST>")
            $propLines.Add('        </Implementation>')
            $propLines.Add('      </Set>')
        }
    }

    $propLines.Add('    </Property>')
    $memberXml = $propLines -join $crlf
}

# --- 4. Insert member right before </POU> or </Itf> and validate XML in memory ---

$closingTag = if ($isPou) { '</POU>' } else { '</Itf>' }
$closingIdx = $updatedText.LastIndexOf($closingTag, [System.StringComparison]::Ordinal)
if ($closingIdx -lt 0) {
    Fail "Could not locate closing tag '$closingTag' in $fullPath."
}
$lineStartIdx = $updatedText.LastIndexOf("`n", $closingIdx)
$insertAt = if ($lineStartIdx -ge 0) { $lineStartIdx + 1 } else { $closingIdx }
$finalXmlText = $updatedText.Insert($insertAt, $memberXml + $crlf)

$finalDoc = New-Object System.Xml.XmlDocument
$finalDoc.PreserveWhitespace = $true
try {
    $finalDoc.LoadXml($finalXmlText)
} catch {
    Fail "Updated XML validation failed: $($_.Exception.Message)"
}

# Verify GUID uniqueness across the resulting document
$seenGuids = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
foreach ($idNode in $finalDoc.SelectNodes('//*[@Id and local-name()!="LineId"]')) {
    $g = $idNode.GetAttribute('Id').Trim('{', '}').ToLowerInvariant()
    if (-not $seenGuids.Add($g)) {
        Fail "Duplicate GUID '{$g}' detected in resulting XML."
    }
}

# --- 5. Write UTF-8 with BOM + CRLF ---

Write-Utf8Bytes -FilePath $fullPath -Text $finalXmlText -IncludeBom $true

Write-Output "Added $MemberKind '$Name' to $fullPath"
exit 0
