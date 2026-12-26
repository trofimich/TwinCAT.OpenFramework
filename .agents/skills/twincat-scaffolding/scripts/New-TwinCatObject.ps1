<#
.SYNOPSIS
    Generates a TwinCAT 3.1 Build 4026 source file (.TcPOU, .TcIO, .TcDUT, .TcGVL) and registers it in .plcproj.
.DESCRIPTION
    Creates deterministic OpenFramework-compliant TwinCAT XML files with UTF-8 BOM, CRLF line endings,
    unique lowercase braced GUIDs, SPDX MIT headers, optional DocGen or plain comments, tab-indented ST,
    and in-place .plcproj registration preserving existing BOM state and library references.
    Validates everything in memory before touching disk; exits 1 on error without modifying any file.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Parameter(Mandatory = $true)]
    [string]$Path,

    [Parameter(Mandatory = $true)]
    [ValidateSet('FunctionBlock', 'Program', 'Function', 'Interface', 'Enum', 'Struct', 'Union', 'Alias', 'Gvl')]
    [string]$ObjectKind,

    [string]$Name = '',

    [ValidateSet('', 'INTERNAL')]
    [string]$AccessModifier = '',

    [switch]$Abstract,
    [switch]$Final,

    [string[]]$Extends = @(),
    [switch]$NoExtends,
    [string[]]$Implements = @(),

    [string]$ReturnType = '',
    [string]$TargetType = '',
    [string]$UnderlyingType = '',

    [switch]$BitFlags,
    [switch]$AllowDuplicateValues,
    [string[]]$Values = @(),

    [string[]]$Fields = @(),
    [string]$Body = '',
    [string]$VarDeclaration = '',
    [string]$Implementation = '',

    [string[]]$Attributes = @(),
    [switch]$NoAssign,
    [switch]$EnableDynamicCreation,
    [string]$PackMode = '',
    [switch]$Hide,

    [switch]$OmitClassNameField,
    [switch]$IncludeObjectMetadataProperties,
    [switch]$OmitProgramMetadata,

    [switch]$Constant,
    [switch]$ParameterList,
    [switch]$LinkAlways,

    [ValidateRange(1970, 9999)]
    [int]$CopyrightYear = 2026,
    [switch]$NoLicense,

    [string]$Summary = '',
    [string]$Description = '',
    [ValidateSet('Auto', 'DocGen', 'Plain')]
    [string]$CommentStyle = 'Auto',

    [switch]$SkipProjectRegistration,
    [string]$ProjectPath = '',
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$crlf = "`r`n"
$copyrightSymbol = [string][char]0x00A9
$iecIdentifierRegex = '^[A-Za-z_][A-Za-z0-9_]*$'
$qualifiedTypeRegex = '^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*(<[^>]+>)?$'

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

function Expand-TokenList {
    param(
        [string[]]$Items,
        [bool]$SplitCommas
    )
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($item in $Items) {
        if ([string]::IsNullOrWhiteSpace($item)) { continue }
        $lines = (Normalize-CrLf $item) -split "`r`n"
        foreach ($line in $lines) {
            if (-not $SplitCommas) {
                $t = $line.Trim()
                if (-not [string]::IsNullOrEmpty($t)) { $out.Add($t) }
                continue
            }
            $depth = 0
            $buf = New-Object System.Text.StringBuilder
            for ($i = 0; $i -lt $line.Length; $i++) {
                $ch = $line[$i]
                if ($ch -eq '<') { $depth++ }
                elseif ($ch -eq '>' -and $depth -gt 0) { $depth-- }
                if ($ch -eq ',' -and $depth -eq 0) {
                    $tok = $buf.ToString().Trim()
                    if (-not [string]::IsNullOrEmpty($tok)) { $out.Add($tok) }
                    [void]$buf.Clear()
                } else {
                    [void]$buf.Append($ch)
                }
            }
            $last = $buf.ToString().Trim()
            if (-not [string]::IsNullOrEmpty($last)) { $out.Add($last) }
        }
    }
    return $out.ToArray()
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

function Resolve-EffectiveCommentStyle {
    param(
        [string]$RequestedStyle,
        [string]$AccessMod,
        [string]$FullPath
    )
    if ($RequestedStyle -ne 'Auto') {
        return $RequestedStyle
    }
    if ($AccessMod -eq 'INTERNAL') {
        return 'Plain'
    }
    $normPath = $FullPath -replace '/', '\'
    if ($normPath -match '(^|\\)[^\\]*\.(Tests|Samples|HowTo)(\\|$)') {
        return 'Plain'
    }
    return 'DocGen'
}

function Build-CommentBlock {
    param(
        [string]$SummaryText,
        [string]$DescriptionText,
        [string]$Style
    )
    $hasSummary = -not [string]::IsNullOrWhiteSpace($SummaryText)
    $hasDescription = -not [string]::IsNullOrWhiteSpace($DescriptionText)
    if (-not $hasSummary -and -not $hasDescription) {
        return ''
    }

    $normSummary = (Normalize-CrLf $SummaryText).Trim()
    $normDescription = (Normalize-CrLf $DescriptionText).Trim()

    if ($Style -eq 'DocGen') {
        if (-not $hasSummary) {
            Fail 'DocGen comment requires -Summary when -Description is provided.'
        }
        $parts = New-Object System.Collections.Generic.List[string]
        $parts.Add('(*!')
        if ($normSummary.Contains("`n") -or ($normSummary.Length + 19) -gt 120) {
            $parts.Add('<summary>')
            $parts.Add($normSummary)
            $parts.Add('</summary>')
        } else {
            $parts.Add("<summary>$normSummary</summary>")
        }
        if ($hasDescription) {
            $parts.Add('<description>')
            $parts.Add($normDescription)
            $parts.Add('</description>')
        }
        $parts.Add('*)')
        return ($parts -join $crlf)
    }

    # Plain ST comment
    if ($hasSummary -and -not $hasDescription -and -not $normSummary.Contains("`n") -and ($normSummary.Length + 6) -le 120) {
        return "(* $normSummary *)"
    }
    $plainParts = New-Object System.Collections.Generic.List[string]
    $plainParts.Add('(*')
    if ($hasSummary) {
        $plainParts.Add($normSummary)
    }
    if ($hasSummary -and $hasDescription) {
        $plainParts.Add('')
    }
    if ($hasDescription) {
        $plainParts.Add($normDescription)
    }
    $plainParts.Add('*)')
    return ($plainParts -join $crlf)
}

function Format-IndentedLines {
    param(
        [string[]]$Items,
        [bool]$EnsureSemicolon
    )
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($item in $Items) {
        $trimmed = (Normalize-CrLf $item).Trim()
        if ([string]::IsNullOrEmpty($trimmed)) { continue }
        $subLines = $trimmed -split "`r`n"
        for ($i = 0; $i -lt $subLines.Count; $i++) {
            $line = $subLines[$i].Trim()
            if ([string]::IsNullOrEmpty($line)) { continue }
            if ($EnsureSemicolon -and $i -eq ($subLines.Count - 1)) {
                if (-not $line.EndsWith(';') -and -not $line.StartsWith('{') -and -not $line.StartsWith('//') -and -not $line.StartsWith('(*')) {
                    $line = "${line};"
                }
            }
            $out.Add("`t$line")
        }
    }
    return $out.ToArray()
}

function Format-RawBodyLines {
    param([string]$RawBody)
    $norm = (Normalize-CrLf $RawBody).Trim("`r", "`n")
    if ([string]::IsNullOrWhiteSpace($norm)) { return @() }
    $lines = $norm -split "`r`n"
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            $out.Add('')
        } elseif ($line.StartsWith("`t")) {
            $out.Add($line)
        } else {
            $out.Add("`t$($line.TrimStart(' '))")
        }
    }
    return $out.ToArray()
}

function Build-PropertyXml {
    param(
        [string]$PropName,
        [string]$PropType,
        [string]$GetBody,
        [string]$SummaryText,
        [string]$EffectiveCommentStyle,
        [System.Collections.Generic.HashSet[string]]$UsedGuids
    )
    $propId = New-BracedGuid -UsedGuids $UsedGuids
    $getId = New-BracedGuid -UsedGuids $UsedGuids

    $declParts = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($SummaryText)) {
        $declParts.Add((Build-CommentBlock -SummaryText $SummaryText -DescriptionText '' -Style $EffectiveCommentStyle))
    }
    $declParts.Add("{attribute 'monitoring' := 'call'}")
    $declParts.Add("PROPERTY $PropName : $PropType")
    $propDecl = $declParts -join $crlf

    Validate-CodeLines -Text $propDecl -Label "Declaration(Property:$PropName)" -CheckDocGenEntities $true
    Validate-CodeLines -Text $GetBody -Label "ST(Property:$PropName.Get)" -CheckDocGenEntities $false

    return @(
        "    <Property Name=`"$PropName`" Id=`"$propId`">",
        "      <Declaration><![CDATA[$propDecl]]></Declaration>",
        "      <Get Name=`"Get`" Id=`"$getId`">",
        '        <Declaration><![CDATA[]]></Declaration>',
        '        <Implementation>',
        "          <ST><![CDATA[$GetBody]]></ST>",
        '        </Implementation>',
        '      </Get>',
        '    </Property>'
    ) -join $crlf
}

function Find-NearestPlcProj {
    param([string]$StartDir)
    $dir = $StartDir
    while (-not [string]::IsNullOrEmpty($dir)) {
        if (Test-Path -LiteralPath $dir) {
            $found = @(Get-ChildItem -LiteralPath $dir -Filter '*.plcproj' -File -ErrorAction SilentlyContinue)
            if ($found.Count -eq 1) {
                return $found[0].FullName
            } elseif ($found.Count -gt 1) {
                Fail "Multiple .plcproj files found in '$dir'. Pass -ProjectPath explicitly."
            }
        }
        $parent = [System.IO.Path]::GetDirectoryName($dir)
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    return $null
}

function Prepare-PlcProjUpdate {
    param(
        [string]$PlcProjFullPath,
        [string]$TargetFullPath,
        [bool]$AddLinkAlways
    )
    if (-not (Test-Path -LiteralPath $PlcProjFullPath -PathType Leaf)) {
        Fail "Project file not found: $PlcProjFullPath"
    }
    $projDir = [System.IO.Path]::GetDirectoryName($PlcProjFullPath)
    $projDirWithSep = $projDir.TrimEnd('\', '/') + '\'
    if (-not $TargetFullPath.StartsWith($projDirWithSep, [System.StringComparison]::OrdinalIgnoreCase)) {
        Fail "Target file '$TargetFullPath' is outside project directory '$projDir'."
    }
    $relToProj = ($TargetFullPath.Substring($projDirWithSep.Length)) -replace '/', '\'

    $rawBytes = [System.IO.File]::ReadAllBytes($PlcProjFullPath)
    $hadBom = ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF)
    $projText = [System.Text.Encoding]::UTF8.GetString($rawBytes)
    if ($projText.Length -gt 0 -and [int]$projText[0] -eq 0xFEFF) {
        $projText = $projText.Substring(1)
    }
    $projText = Normalize-CrLf $projText

    $projDoc = New-Object System.Xml.XmlDocument
    $projDoc.PreserveWhitespace = $true
    try {
        $projDoc.LoadXml($projText)
    } catch {
        Fail "Existing .plcproj is not valid XML ($PlcProjFullPath): $($_.Exception.Message)"
    }

    $existingCompiles = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($cNode in $projDoc.SelectNodes('//*[local-name()="Compile" and @Include]')) {
        [void]$existingCompiles.Add(($cNode.GetAttribute('Include') -replace '/', '\'))
    }

    $existingFolders = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($fNode in $projDoc.SelectNodes('//*[local-name()="Folder" and @Include]')) {
        [void]$existingFolders.Add(($fNode.GetAttribute('Include') -replace '/', '\').TrimEnd('\'))
    }

    $missingFolders = New-Object System.Collections.Generic.List[string]
    $relDir = [System.IO.Path]::GetDirectoryName($relToProj)
    if (-not [string]::IsNullOrEmpty($relDir)) {
        $segments = $relDir -split '\\'
        $accum = ''
        foreach ($seg in $segments) {
            if ([string]::IsNullOrEmpty($seg)) { continue }
            $accum = if ([string]::IsNullOrEmpty($accum)) { $seg } else { "$accum\$seg" }
            if (-not $existingFolders.Contains($accum)) {
                $missingFolders.Add($accum)
                [void]$existingFolders.Add($accum)
            }
        }
    }

    $needCompile = -not $existingCompiles.Contains($relToProj)
    if (-not $needCompile -and $missingFolders.Count -eq 0) {
        return [PSCustomObject]@{
            Path = $PlcProjFullPath
            Changed = $false
            HadBom = $hadBom
            Content = $projText
        }
    }

    $updatedText = $projText

    if ($needCompile) {
        $compileLines = New-Object System.Collections.Generic.List[string]
        $compileLines.Add("    <Compile Include=`"$relToProj`">")
        $compileLines.Add('      <SubType>Code</SubType>')
        if ($AddLinkAlways) {
            $compileLines.Add('      <LinkAlways>true</LinkAlways>')
        }
        $compileLines.Add('    </Compile>')
        $compileBlock = $compileLines -join $crlf

        $compileGroupRegex = [regex]'(?s)<ItemGroup>(?:(?!</ItemGroup>).)*?<Compile\b.*?</ItemGroup>'
        $compileMatches = $compileGroupRegex.Matches($updatedText)
        if ($compileMatches.Count -gt 0) {
            $m = $compileMatches[$compileMatches.Count - 1]
            $closingIdx = $updatedText.LastIndexOf('</ItemGroup>', $m.Index + $m.Length - 1, $m.Length)
            $lineStartIdx = $updatedText.LastIndexOf("`n", $closingIdx)
            $insertAt = if ($lineStartIdx -ge 0) { $lineStartIdx + 1 } else { $closingIdx }
            $updatedText = $updatedText.Insert($insertAt, $compileBlock + $crlf)
        } else {
            $newGroup = "  <ItemGroup>${crlf}${compileBlock}${crlf}  </ItemGroup>${crlf}"
            $anchorIdx = $updatedText.IndexOf('  <ProjectExtensions>')
            if ($anchorIdx -lt 0) { $anchorIdx = $updatedText.LastIndexOf('</Project>') }
            if ($anchorIdx -lt 0) { Fail "Cannot find insertion anchor in .plcproj: $PlcProjFullPath" }
            $updatedText = $updatedText.Insert($anchorIdx, $newGroup)
        }
    }

    if ($missingFolders.Count -gt 0) {
        $folderLines = New-Object System.Collections.Generic.List[string]
        foreach ($mf in $missingFolders) {
            $folderLines.Add("    <Folder Include=`"$mf`" />")
        }
        $folderBlock = $folderLines -join $crlf

        $folderGroupRegex = [regex]'(?s)<ItemGroup>(?:(?!</ItemGroup>).)*?<Folder\b.*?</ItemGroup>'
        $folderMatches = $folderGroupRegex.Matches($updatedText)
        if ($folderMatches.Count -gt 0) {
            $m = $folderMatches[$folderMatches.Count - 1]
            $closingIdx = $updatedText.LastIndexOf('</ItemGroup>', $m.Index + $m.Length - 1, $m.Length)
            $lineStartIdx = $updatedText.LastIndexOf("`n", $closingIdx)
            $insertAt = if ($lineStartIdx -ge 0) { $lineStartIdx + 1 } else { $closingIdx }
            $updatedText = $updatedText.Insert($insertAt, $folderBlock + $crlf)
        } else {
            $newGroup = "  <ItemGroup>${crlf}${folderBlock}${crlf}  </ItemGroup>${crlf}"
            $anchorIdx = $updatedText.IndexOf('  <ProjectExtensions>')
            if ($anchorIdx -lt 0) { $anchorIdx = $updatedText.LastIndexOf('</Project>') }
            if ($anchorIdx -lt 0) { Fail "Cannot find insertion anchor in .plcproj: $PlcProjFullPath" }
            $updatedText = $updatedText.Insert($anchorIdx, $newGroup)
        }
    }

    # Validate updated .plcproj XML in memory before writing anything
    $verifyDoc = New-Object System.Xml.XmlDocument
    $verifyDoc.PreserveWhitespace = $true
    try {
        $verifyDoc.LoadXml($updatedText)
    } catch {
        Fail "Updated .plcproj XML validation failed ($PlcProjFullPath): $($_.Exception.Message)"
    }

    return [PSCustomObject]@{
        Path = $PlcProjFullPath
        Changed = $true
        HadBom = $hadBom
        Content = $updatedText
    }
}

# --- 1. Validate path, extension, and object name ---

$Extends = @(Expand-TokenList -Items $Extends -SplitCommas $true)
$Implements = @(Expand-TokenList -Items $Implements -SplitCommas $true)
$Values = @(Expand-TokenList -Items $Values -SplitCommas $true)
$Fields = @(Expand-TokenList -Items $Fields -SplitCommas $false)
$Attributes = @(Expand-TokenList -Items $Attributes -SplitCommas $false)

$fullPath = Resolve-AbsolutePath -InputPath $Path
$fileExt = [System.IO.Path]::GetExtension($fullPath)
$fileStem = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)

$expectedExtMap = @{
    'FunctionBlock' = '.TcPOU'
    'Program'       = '.TcPOU'
    'Function'      = '.TcPOU'
    'Interface'     = '.TcIO'
    'Enum'          = '.TcDUT'
    'Struct'        = '.TcDUT'
    'Union'         = '.TcDUT'
    'Alias'         = '.TcDUT'
    'Gvl'           = '.TcGVL'
}
$expectedExt = $expectedExtMap[$ObjectKind]
if (-not $fileExt.Equals($expectedExt, [System.StringComparison]::OrdinalIgnoreCase)) {
    Fail "Extension '$fileExt' does not match -ObjectKind '$ObjectKind' (expected '$expectedExt')."
}

if ([string]::IsNullOrWhiteSpace($Name)) {
    $objectName = $fileStem
} else {
    if ($Name -cne $fileStem) {
        Fail "-Name '$Name' must match the file stem '$fileStem'."
    }
    $objectName = $Name
}

if ($objectName -notmatch $iecIdentifierRegex) {
    Fail "Object name '$objectName' is not a valid IEC 61131-3 identifier."
}

if ((Test-Path -LiteralPath $fullPath) -and (-not $Force)) {
    Fail "Target file already exists: $fullPath (use -Force to overwrite)."
}

# --- 2. Validate kind-specific parameter combinations ---

if ($Abstract -and $Final) {
    Fail '-Abstract and -Final cannot be combined.'
}
if (($Abstract -or $Final) -and $ObjectKind -ne 'FunctionBlock') {
    Fail '-Abstract and -Final are only valid for FunctionBlock.'
}
if ($AccessModifier -eq 'INTERNAL' -and $ObjectKind -eq 'Gvl') {
    Fail '-AccessModifier INTERNAL is not supported for Gvl.'
}
if ($NoExtends -and $ObjectKind -ne 'Interface') {
    Fail '-NoExtends is only valid for Interface.'
}
if ($NoExtends -and @($Extends).Count -gt 0) {
    Fail '-NoExtends cannot be combined with -Extends.'
}
if (@($Extends).Count -gt 0) {
    if ($ObjectKind -notin @('FunctionBlock', 'Interface', 'Struct')) {
        Fail "-Extends is not supported for $ObjectKind."
    }
    if ($ObjectKind -in @('FunctionBlock', 'Struct') -and @($Extends).Count -gt 1) {
        Fail "$ObjectKind supports at most one base type in -Extends."
    }
    foreach ($extName in $Extends) {
        if ([string]::IsNullOrWhiteSpace($extName) -or ($extName.Trim() -notmatch $qualifiedTypeRegex)) {
            Fail "Invalid base type identifier in -Extends: '$extName'."
        }
    }
}
if (@($Implements).Count -gt 0) {
    if ($ObjectKind -ne 'FunctionBlock') {
        Fail '-Implements is only valid for FunctionBlock.'
    }
    foreach ($implName in $Implements) {
        if ([string]::IsNullOrWhiteSpace($implName) -or ($implName.Trim() -notmatch $qualifiedTypeRegex)) {
            Fail "Invalid interface identifier in -Implements: '$implName'."
        }
    }
}
if (-not [string]::IsNullOrWhiteSpace($ReturnType) -and $ObjectKind -ne 'Function') {
    Fail '-ReturnType is only valid for Function.'
}
if ($ObjectKind -eq 'Alias' -and [string]::IsNullOrWhiteSpace($TargetType)) {
    Fail '-TargetType is required when -ObjectKind is Alias.'
}
if (-not [string]::IsNullOrWhiteSpace($TargetType) -and $ObjectKind -ne 'Alias') {
    Fail '-TargetType is only valid for Alias.'
}
if (-not [string]::IsNullOrWhiteSpace($UnderlyingType) -and $ObjectKind -ne 'Enum') {
    Fail '-UnderlyingType is only valid for Enum.'
}
if (($BitFlags -or $AllowDuplicateValues -or @($Values).Count -gt 0) -and $ObjectKind -ne 'Enum') {
    Fail '-BitFlags, -AllowDuplicateValues, and -Values are only valid for Enum.'
}
if (@($Fields).Count -gt 0 -and $ObjectKind -notin @('Struct', 'Union', 'Gvl')) {
    Fail '-Fields is only valid for Struct, Union, or Gvl.'
}
if (-not [string]::IsNullOrWhiteSpace($Body) -and $ObjectKind -notin @('Struct', 'Union', 'Gvl')) {
    Fail '-Body is only valid for Struct, Union, or Gvl.'
}
if (@($Fields).Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($Body)) {
    Fail '-Fields and -Body cannot be combined.'
}
if (-not [string]::IsNullOrWhiteSpace($VarDeclaration) -and $ObjectKind -notin @('FunctionBlock', 'Program', 'Function')) {
    Fail '-VarDeclaration is only valid for FunctionBlock, Program, or Function.'
}
if (-not [string]::IsNullOrWhiteSpace($Implementation) -and $ObjectKind -notin @('FunctionBlock', 'Program', 'Function')) {
    Fail '-Implementation is only valid for FunctionBlock, Program, or Function.'
}
if ($NoAssign -and $ObjectKind -ne 'FunctionBlock') {
    Fail '-NoAssign is only valid for FunctionBlock.'
}
if ($EnableDynamicCreation -and $ObjectKind -notin @('FunctionBlock', 'Struct')) {
    Fail '-EnableDynamicCreation is only valid for FunctionBlock or Struct.'
}
if (-not [string]::IsNullOrWhiteSpace($PackMode)) {
    if ($ObjectKind -notin @('Struct', 'Union')) {
        Fail '-PackMode is only valid for Struct or Union.'
    }
    if ($PackMode -notin @('0', '1', '2', '4', '8')) {
        Fail "-PackMode must be one of 0, 1, 2, 4, 8 (got '$PackMode')."
    }
}
if (($OmitClassNameField -or $IncludeObjectMetadataProperties) -and $ObjectKind -ne 'FunctionBlock') {
    Fail '-OmitClassNameField and -IncludeObjectMetadataProperties are only valid for FunctionBlock.'
}
if ($IncludeObjectMetadataProperties -and ($Abstract -or $OmitClassNameField)) {
    Fail '-IncludeObjectMetadataProperties requires a concrete FunctionBlock with _ClassName (cannot combine with -Abstract or -OmitClassNameField).'
}
if ($OmitProgramMetadata -and $ObjectKind -ne 'Program') {
    Fail '-OmitProgramMetadata is only valid for Program.'
}
if (($Constant -or $ParameterList) -and $ObjectKind -ne 'Gvl') {
    Fail '-Constant and -ParameterList are only valid for Gvl.'
}
if ($LinkAlways -and $ObjectKind -ne 'Gvl') {
    Fail '-LinkAlways is only valid for Gvl.'
}

foreach ($attr in $Attributes) {
    $t = $attr.Trim()
    if (-not ($t.StartsWith('{') -and $t.EndsWith('}'))) {
        Fail "Invalid attribute syntax '$attr'. Expected '{attribute ...}'."
    }
}

Test-NoCdataEnd -Text $Summary -Label '-Summary'
Test-NoCdataEnd -Text $Description -Label '-Description'
Test-NoCdataEnd -Text $Body -Label '-Body'
Test-NoCdataEnd -Text $VarDeclaration -Label '-VarDeclaration'
Test-NoCdataEnd -Text $Implementation -Label '-Implementation'

# --- 3. Build header (SPDX -> blank line -> comment -> blank line -> attributes -> declaration) ---

$effectiveCommentStyle = Resolve-EffectiveCommentStyle -RequestedStyle $CommentStyle -AccessMod $AccessModifier -FullPath $fullPath

$headerBlocks = New-Object System.Collections.Generic.List[string]
if (-not $NoLicense) {
    $licenseBlock = @(
        '(*',
        "SPDX-FileCopyrightText: $copyrightSymbol $CopyrightYear Oleksandr Tiutyk <trofimich@gmail.com>",
        'SPDX-License-Identifier: MIT',
        'License: https://opensource.org/license/mit',
        '*)'
    ) -join $crlf
    $headerBlocks.Add($licenseBlock)
}

$commentBlock = Build-CommentBlock -SummaryText $Summary -DescriptionText $Description -Style $effectiveCommentStyle
if (-not [string]::IsNullOrEmpty($commentBlock)) {
    $headerBlocks.Add($commentBlock)
}

$attrList = New-Object System.Collections.Generic.List[string]
function Add-UniqueAttr {
    param([string]$AttrText)
    $trimmed = $AttrText.Trim()
    if ([string]::IsNullOrEmpty($trimmed)) { return }
    if (-not $attrList.Contains($trimmed)) {
        $attrList.Add($trimmed)
    }
}

switch ($ObjectKind) {
    'FunctionBlock' {
        Add-UniqueAttr "{attribute 'no_explicit_call' := 'do not call this function block directly'}"
        if ($EnableDynamicCreation) { Add-UniqueAttr "{attribute 'enable_dynamic_creation'}" }
        if ($NoAssign) { Add-UniqueAttr "{attribute 'no_assign'}" }
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Program' {
        Add-UniqueAttr "{attribute 'no_explicit_call' := 'do not call this function block directly'}"
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Function' {
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Interface' {
        if ($AccessModifier -eq 'INTERNAL' -or $Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Enum' {
        Add-UniqueAttr "{attribute 'qualified_only'}"
        if (-not $BitFlags -and -not $AllowDuplicateValues) {
            Add-UniqueAttr "{attribute 'strict'}"
            Add-UniqueAttr "{attribute 'to_string'}"
        }
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Struct' {
        if ($EnableDynamicCreation) { Add-UniqueAttr "{attribute 'enable_dynamic_creation'}" }
        if (-not [string]::IsNullOrWhiteSpace($PackMode)) { Add-UniqueAttr "{attribute 'pack_mode' := '$PackMode'}" }
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Union' {
        if (-not [string]::IsNullOrWhiteSpace($PackMode)) { Add-UniqueAttr "{attribute 'pack_mode' := '$PackMode'}" }
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Alias' {
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
    'Gvl' {
        Add-UniqueAttr "{attribute 'qualified_only'}"
        if ($Hide) { Add-UniqueAttr "{attribute 'hide'}" }
    }
}

foreach ($extraAttr in $Attributes) {
    Add-UniqueAttr $extraAttr
}

# --- 4. Build type declaration and XML ---

$usedGuids = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
$rootObjId = New-BracedGuid -UsedGuids $usedGuids

$declBodyLines = New-Object System.Collections.Generic.List[string]
foreach ($a in $attrList) {
    $declBodyLines.Add($a)
}

$extraChildXml = New-Object System.Collections.Generic.List[string]
$normImpl = (Normalize-CrLf $Implementation).Trim("`r", "`n")
$normVarDecl = (Normalize-CrLf $VarDeclaration).Trim("`r", "`n")

switch ($ObjectKind) {
    'FunctionBlock' {
        $sig = 'FUNCTION_BLOCK'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        if ($Abstract) { $sig += ' ABSTRACT' }
        if ($Final) { $sig += ' FINAL' }
        $sig += " $objectName"
        if (@($Extends).Count -eq 1) {
            $sig += " EXTENDS $($Extends[0].Trim())"
        }
        if (@($Implements).Count -gt 0) {
            $implJoined = (@($Implements | ForEach-Object { $_.Trim() })) -join ', '
            if (($sig.Length + 12 + $implJoined.Length) -gt 120 -and @($Implements).Count -gt 1) {
                $declBodyLines.Add("$sig IMPLEMENTS")
                for ($i = 0; $i -lt $Implements.Count; $i++) {
                    $suffix = if ($i -lt ($Implements.Count - 1)) { ',' } else { '' }
                    $declBodyLines.Add("`t$($Implements[$i].Trim())$suffix")
                }
            } else {
                $declBodyLines.Add("$sig IMPLEMENTS $implJoined")
            }
        } else {
            $declBodyLines.Add($sig)
        }

        if (-not $Abstract -and -not $OmitClassNameField) {
            $declBodyLines.Add('VAR_STAT')
            $declBodyLines.Add("`t{attribute 'hide'}")
            $declBodyLines.Add("`t_ClassName : STRING := __POUNAME();")
            $declBodyLines.Add('END_VAR')
        }

        if (-not [string]::IsNullOrEmpty($normVarDecl)) {
            $declBodyLines.Add($normVarDecl)
        } else {
            $declBodyLines.Add('VAR')
            $declBodyLines.Add('END_VAR')
        }

        if ($IncludeObjectMetadataProperties) {
            $extraChildXml.Add((Build-PropertyXml -PropName 'ClassName' -PropType 'REFERENCE TO STRING' `
                -GetBody 'ClassName REF= _ClassName;' -SummaryText 'Provides the class name of this function block.' `
                -EffectiveCommentStyle $effectiveCommentStyle -UsedGuids $usedGuids))
            $extraChildXml.Add((Build-PropertyXml -PropName 'NamespaceName' -PropType 'REFERENCE TO STRING' `
                -GetBody 'NamespaceName REF= CurrentNamespace.Name;' -SummaryText 'Provides the library namespace used in diagnostics.' `
                -EffectiveCommentStyle $effectiveCommentStyle -UsedGuids $usedGuids))
            $extraChildXml.Add((Build-PropertyXml -PropName 'SelfSize' -PropType 'ULINT' `
                -GetBody 'SelfSize := XSIZEOF(THIS^);' -SummaryText 'Reports the byte size of this concrete instance.' `
                -EffectiveCommentStyle $effectiveCommentStyle -UsedGuids $usedGuids))
        }
    }

    'Program' {
        $sig = 'PROGRAM'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName"
        $declBodyLines.Add($sig)

        $includeProgMeta = (-not $OmitProgramMetadata) -and (-not $objectName.Equals('CurrentNamespace', [System.StringComparison]::OrdinalIgnoreCase))

        if (-not [string]::IsNullOrEmpty($normVarDecl)) {
            $declBodyLines.Add($normVarDecl)
        }

        if ($includeProgMeta) {
            $declBodyLines.Add('VAR')
            $declBodyLines.Add("`t{attribute 'hide'}")
            $declBodyLines.Add("`t_ClassName : STRING := __POUNAME();")
            $declBodyLines.Add('END_VAR')

            $extraChildXml.Add((Build-PropertyXml -PropName 'ClassName' -PropType 'REFERENCE TO STRING' `
                -GetBody 'ClassName REF= _ClassName;' -SummaryText 'Gets the class name of the program.' `
                -EffectiveCommentStyle $effectiveCommentStyle -UsedGuids $usedGuids))
            $extraChildXml.Add((Build-PropertyXml -PropName 'NamespaceName' -PropType 'REFERENCE TO STRING' `
                -GetBody 'NamespaceName REF= CurrentNamespace.Name;' -SummaryText 'Gets the namespace of the program.' `
                -EffectiveCommentStyle $effectiveCommentStyle -UsedGuids $usedGuids))
        } elseif ([string]::IsNullOrEmpty($normVarDecl)) {
            $declBodyLines.Add('VAR')
            $declBodyLines.Add('END_VAR')
        }
    }

    'Function' {
        $sig = 'FUNCTION'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName"
        if (-not [string]::IsNullOrWhiteSpace($ReturnType)) {
            $sig += " : $($ReturnType.Trim())"
        }
        $declBodyLines.Add($sig)

        if (-not [string]::IsNullOrEmpty($normVarDecl)) {
            $declBodyLines.Add($normVarDecl)
        } else {
            $declBodyLines.Add('VAR_INPUT')
            $declBodyLines.Add('END_VAR')
            $declBodyLines.Add('VAR')
            $declBodyLines.Add('END_VAR')
        }
    }

    'Interface' {
        $sig = 'INTERFACE'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName"

        $effectiveExtends = @()
        if (-not $NoExtends) {
            if (@($Extends).Count -gt 0) {
                $effectiveExtends = @($Extends | ForEach-Object { $_.Trim() })
            } else {
                $effectiveExtends = @('IObject')
            }
        }

        if ($effectiveExtends.Count -eq 0) {
            $declBodyLines.Add($sig)
        } elseif ($effectiveExtends.Count -eq 1) {
            $declBodyLines.Add("$sig EXTENDS $($effectiveExtends[0])")
        } else {
            $declBodyLines.Add("$sig EXTENDS")
            for ($i = 0; $i -lt $effectiveExtends.Count; $i++) {
                $suffix = if ($i -lt ($effectiveExtends.Count - 1)) { ',' } else { '' }
                $declBodyLines.Add("`t$($effectiveExtends[$i])$suffix")
            }
        }
    }

    'Enum' {
        $sig = 'TYPE'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName :"
        $declBodyLines.Add($sig)
        $declBodyLines.Add('(')

        $cleanValues = New-Object System.Collections.Generic.List[string]
        foreach ($v in $Values) {
            $tv = $v.Trim().TrimEnd(',')
            if (-not [string]::IsNullOrEmpty($tv)) {
                $cleanValues.Add($tv)
            }
        }
        for ($i = 0; $i -lt $cleanValues.Count; $i++) {
            $suffix = if ($i -lt ($cleanValues.Count - 1)) { ',' } else { '' }
            $declBodyLines.Add("`t$($cleanValues[$i])$suffix")
        }

        $closing = ')'
        if (-not [string]::IsNullOrWhiteSpace($UnderlyingType)) {
            $closing += " $($UnderlyingType.Trim())"
        }
        $closing += ';'
        $declBodyLines.Add($closing)
        $declBodyLines.Add('END_TYPE')
    }

    'Struct' {
        $sig = 'TYPE'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName"
        if (@($Extends).Count -eq 1) {
            $sig += " EXTENDS $($Extends[0].Trim())"
        }
        $sig += ' :'
        $declBodyLines.Add($sig)
        $declBodyLines.Add('STRUCT')

        if (@($Fields).Count -gt 0) {
            foreach ($fl in (Format-IndentedLines -Items $Fields -EnsureSemicolon $true)) {
                $declBodyLines.Add($fl)
            }
        } elseif (-not [string]::IsNullOrWhiteSpace($Body)) {
            foreach ($bl in (Format-RawBodyLines -RawBody $Body)) {
                $declBodyLines.Add($bl)
            }
        }

        $declBodyLines.Add('END_STRUCT')
        $declBodyLines.Add('END_TYPE')
    }

    'Union' {
        $sig = 'TYPE'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName :"
        $declBodyLines.Add($sig)
        $declBodyLines.Add('UNION')

        if (@($Fields).Count -gt 0) {
            foreach ($fl in (Format-IndentedLines -Items $Fields -EnsureSemicolon $true)) {
                $declBodyLines.Add($fl)
            }
        } elseif (-not [string]::IsNullOrWhiteSpace($Body)) {
            foreach ($bl in (Format-RawBodyLines -RawBody $Body)) {
                $declBodyLines.Add($bl)
            }
        }

        $declBodyLines.Add('END_UNION')
        $declBodyLines.Add('END_TYPE')
    }

    'Alias' {
        $sig = 'TYPE'
        if ($AccessModifier -eq 'INTERNAL') { $sig += ' INTERNAL' }
        $sig += " $objectName : $($TargetType.Trim()); END_TYPE"
        $declBodyLines.Add($sig)
    }

    'Gvl' {
        if ($Constant -or $ParameterList) {
            $declBodyLines.Add('VAR_GLOBAL CONSTANT')
        } else {
            $declBodyLines.Add('VAR_GLOBAL')
        }

        if (@($Fields).Count -gt 0) {
            foreach ($fl in (Format-IndentedLines -Items $Fields -EnsureSemicolon $true)) {
                $declBodyLines.Add($fl)
            }
        } elseif (-not [string]::IsNullOrWhiteSpace($Body)) {
            foreach ($bl in (Format-RawBodyLines -RawBody $Body)) {
                $declBodyLines.Add($bl)
            }
        }

        $declBodyLines.Add('END_VAR')
    }
}

$declBodyText = $declBodyLines -join $crlf
$headerBlocks.Add($declBodyText)
$fullDeclaration = $headerBlocks -join ($crlf + $crlf)

Test-NoCdataEnd -Text $fullDeclaration -Label 'Declaration'
Validate-CodeLines -Text $fullDeclaration -Label "Declaration(${ObjectKind}:${objectName})" -CheckDocGenEntities $true
if ($ObjectKind -in @('FunctionBlock', 'Program', 'Function')) {
    Validate-CodeLines -Text $normImpl -Label "ST(${ObjectKind}:${objectName})" -CheckDocGenEntities $false
}

$xmlLines = New-Object System.Collections.Generic.List[string]
$xmlLines.Add('<?xml version="1.0" encoding="utf-8"?>')
$xmlLines.Add('<TcPlcObject Version="1.1.0.1">')

switch ($ObjectKind) {
    { $_ -in @('FunctionBlock', 'Program', 'Function') } {
        $xmlLines.Add("  <POU Name=`"$objectName`" Id=`"$rootObjId`" SpecialFunc=`"None`">")
        $xmlLines.Add("    <Declaration><![CDATA[$fullDeclaration]]></Declaration>")
        $xmlLines.Add('    <Implementation>')
        $xmlLines.Add("      <ST><![CDATA[$normImpl]]></ST>")
        $xmlLines.Add('    </Implementation>')
        foreach ($child in $extraChildXml) {
            $xmlLines.Add($child)
        }
        $xmlLines.Add('  </POU>')
    }
    'Interface' {
        $xmlLines.Add("  <Itf Name=`"$objectName`" Id=`"$rootObjId`">")
        $xmlLines.Add("    <Declaration><![CDATA[$fullDeclaration]]></Declaration>")
        $xmlLines.Add('  </Itf>')
    }
    { $_ -in @('Enum', 'Struct', 'Union', 'Alias') } {
        $xmlLines.Add("  <DUT Name=`"$objectName`" Id=`"$rootObjId`">")
        $xmlLines.Add("    <Declaration><![CDATA[$fullDeclaration]]></Declaration>")
        $xmlLines.Add('  </DUT>')
    }
    'Gvl' {
        $paramAttr = if ($ParameterList) { ' ParameterList="True"' } else { '' }
        $xmlLines.Add("  <GVL Name=`"$objectName`" Id=`"$rootObjId`"$paramAttr>")
        $xmlLines.Add("    <Declaration><![CDATA[$fullDeclaration]]></Declaration>")
        $xmlLines.Add('  </GVL>')
    }
}

$xmlLines.Add('</TcPlcObject>')
$finalXmlText = Normalize-CrLf ($xmlLines -join $crlf)

# --- 5. Validate generated XML in memory ---

$xmlCheck = New-Object System.Xml.XmlDocument
$xmlCheck.PreserveWhitespace = $true
try {
    $xmlCheck.LoadXml($finalXmlText)
} catch {
    Fail "Generated XML is invalid: $($_.Exception.Message)"
}

# --- 6. Prepare .plcproj update in memory before any disk write ---

$projUpdate = $null
if (-not $SkipProjectRegistration) {
    $resolvedProjPath = ''
    if (-not [string]::IsNullOrWhiteSpace($ProjectPath)) {
        $resolvedProjPath = Resolve-AbsolutePath -InputPath $ProjectPath
    } else {
        $foundProj = Find-NearestPlcProj -StartDir ([System.IO.Path]::GetDirectoryName($fullPath))
        if ([string]::IsNullOrEmpty($foundProj)) {
            Fail "No parent .plcproj found for '$fullPath'. Pass -ProjectPath or -SkipProjectRegistration."
        }
        $resolvedProjPath = $foundProj
    }
    $projUpdate = Prepare-PlcProjUpdate -PlcProjFullPath $resolvedProjPath -TargetFullPath $fullPath -AddLinkAlways ([bool]$LinkAlways)
}

# --- 7. Write files to disk (UTF-8 BOM + CRLF for .Tc*; preserve BOM + CRLF for .plcproj) ---

$targetDir = [System.IO.Path]::GetDirectoryName($fullPath)
if (-not [string]::IsNullOrEmpty($targetDir) -and -not (Test-Path -LiteralPath $targetDir)) {
    [void][System.IO.Directory]::CreateDirectory($targetDir)
}

Write-Utf8Bytes -FilePath $fullPath -Text $finalXmlText -IncludeBom $true

if ($null -ne $projUpdate -and $projUpdate.Changed) {
    Write-Utf8Bytes -FilePath $projUpdate.Path -Text $projUpdate.Content -IncludeBom $projUpdate.HadBom
}

Write-Output "Created $ObjectKind '$objectName' at $fullPath"
if ($null -ne $projUpdate) {
    if ($projUpdate.Changed) {
        Write-Output "Registered in $($projUpdate.Path)"
    } else {
        Write-Output "Already registered in $($projUpdate.Path)"
    }
}
exit 0
