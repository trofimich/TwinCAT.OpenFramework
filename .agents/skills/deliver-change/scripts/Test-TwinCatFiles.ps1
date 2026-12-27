<#
.SYNOPSIS
    Read-only static checker for TwinCAT 3.1 Build 4026 source and project files in OpenFramework.
.DESCRIPTION
    Verifies UTF-8 BOM (on .Tc* files), CRLF line endings, XML well-formedness, GUID format and uniqueness,
    nested member folder declarations (including 'Overriden ...' spelling and trailing '\'), ST/DocGen line lengths
    (120 warning / 140 error) and prohibited XML entity escaping in DocGen, .plcproj <Compile> registration, and
    .plcproj library-reference integrity against HEAD (blocking unauthorized changes to PlaceholderReference,
    PlaceholderResolution, LibraryReference, ProjectReference, and library identity properties).
    Never modifies any file. Exits 0 on PASS, 1 on FAIL.
#>
[CmdletBinding()]
param(
    [switch]$AllowLibraryReferenceChanges,

    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [object[]]$Paths
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$tcExtensions = @('.TcPOU', '.TcDUT', '.TcIO', '.TcGVL', '.TcGTLO', '.TcIPO', '.TcTTO', '.TcVIS', '.TcVMO')
$allExtensions = $tcExtensions + @('.plcproj')
$excludedDirNames = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
foreach ($d in @('.git', '.vs', '.Zeugwerk', '_Boot', '_CompileInfo', '_Config', '_Libraries', '_ModuleInstall', 'CompiledLibraries', 'Audit', 'bin', 'obj')) {
    [void]$excludedDirNames.Add($d)
}

$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Test-IsExcludedPath {
    param([string]$FullPath)
    $rel = Get-RelativeRepoPath -FullPath $FullPath
    foreach ($segment in ($rel -split '[\\/]')) {
        if ($excludedDirNames.Contains($segment)) {
            return $true
        }
    }
    return $false
}

function Add-CandidatePath {
    param(
        [string]$CandidatePath,
        [System.Collections.Generic.HashSet[string]]$TargetSet
    )
    $item = Get-Item -LiteralPath $CandidatePath -Force
    if ($item.PSIsContainer) {
        if (Test-IsExcludedPath -FullPath $item.FullName) { return }
        Get-ChildItem -LiteralPath $item.FullName -Recurse -File | Where-Object {
            ($allExtensions -contains $_.Extension) -and (-not (Test-IsExcludedPath -FullPath $_.FullName))
        } | ForEach-Object { [void]$TargetSet.Add($_.FullName) }
    } elseif (($allExtensions -contains $item.Extension) -and (-not (Test-IsExcludedPath -FullPath $item.FullName))) {
        [void]$TargetSet.Add($item.FullName)
    }
}

function Expand-InputArguments {
    param([object[]]$RawArgs)
    $flat = New-Object System.Collections.Generic.List[string]
    if (-not $RawArgs) { return @() }
    foreach ($arg in $RawArgs) {
        if ($null -eq $arg) { continue }
        if (($arg -is [System.Collections.IEnumerable]) -and -not ($arg -is [string])) {
            foreach ($sub in $arg) {
                if ($null -ne $sub -and -not [string]::IsNullOrWhiteSpace([string]$sub)) {
                    $flat.Add([string]$sub)
                }
            }
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$arg)) {
            $flat.Add([string]$arg)
        }
    }
    return @($flat)
}

function Get-RelativeRepoPath {
    param([string]$FullPath)
    if ($FullPath.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $FullPath.Substring($repoRoot.Length).TrimStart('\', '/')
    }
    return $FullPath
}

function Resolve-TargetFiles {
    param([object[]]$InputPaths)

    $flatPaths = @(Expand-InputArguments -RawArgs $InputPaths)
    $resolved = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)

    if ($flatPaths.Count -gt 0) {
        foreach ($p in $flatPaths) {
            $candidate = if ([System.IO.Path]::IsPathRooted($p)) { $p } else { Join-Path $repoRoot $p }
            if (-not (Test-Path -LiteralPath $candidate)) {
                $errors.Add("Path not found: $p")
                continue
            }
            Add-CandidatePath -CandidatePath (Resolve-Path -LiteralPath $candidate).Path -TargetSet $resolved
        }
    } else {
        Push-Location $repoRoot
        try {
            $statusLines = @(git --no-optional-locks status --porcelain -uall 2>$null)
        } finally {
            Pop-Location
        }
        foreach ($line in $statusLines) {
            if ([string]::IsNullOrWhiteSpace($line) -or $line.Length -lt 4) { continue }
            $relPath = $line.Substring(3).Trim()
            if ($relPath -match ' -> ') {
                $relPath = ($relPath -split ' -> ')[-1].Trim()
            }
            $relPath = $relPath.Trim('"')
            $fullPath = Join-Path $repoRoot $relPath
            if (Test-Path -LiteralPath $fullPath) {
                Add-CandidatePath -CandidatePath (Resolve-Path -LiteralPath $fullPath).Path -TargetSet $resolved
            }
        }
    }

    return @($resolved | Sort-Object)
}

function Test-CodeLines {
    param(
        [string]$RelPath,
        [string]$SectionLabel,
        [string]$Text,
        [bool]$CheckDocGenEntities
    )

    if ([string]::IsNullOrEmpty($Text)) { return }
    if ($Text -match "\{attribute\s+'TcGenerated'\}") { return }
    $lines = $Text -split "`r?`n"
    $inDocGenBlock = $false

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $lineNo = $i + 1
        $len = $line.Length

        if ($len -gt 140) {
            $errors.Add("${RelPath} [${SectionLabel}:${lineNo}]: Line length $len exceeds hard limit 140.")
        } elseif ($len -gt 120) {
            $warnings.Add("${RelPath} [${SectionLabel}:${lineNo}]: Line length $len exceeds 120 (allowed up to 140 only when wrapping hurts readability).")
        }

        if ($CheckDocGenEntities) {
            $trimmed = $line.TrimStart()
            $isSingleLineDocGen = $trimmed.StartsWith('//!')
            if ($trimmed.Contains('(*!')) { $inDocGenBlock = $true }

            if ($inDocGenBlock -or $isSingleLineDocGen) {
                if ($line -match '&(lt|gt|amp|quot|apos);') {
                    $errors.Add("${RelPath} [${SectionLabel}:${lineNo}]: Prohibited XML entity '$($Matches[0])' in DocGen (TE1030 renders entities literally).")
                }
            }

            if ($inDocGenBlock -and $trimmed.Contains('*)')) { $inDocGenBlock = $false }
        }
    }
}

function Get-GitHeadFileText {
    param([string]$RelPath)

    $gitPath = $RelPath -replace '\\', '/'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = "--no-optional-locks show `"HEAD:$gitPath`""
    $psi.WorkingDirectory = $repoRoot
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
        $stdout = $proc.StandardOutput.ReadToEnd()
        $null = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) {
            return $null
        }
        if ($stdout.Length -gt 0 -and [int]$stdout[0] -eq 0xFEFF) {
            $stdout = $stdout.Substring(1)
        }
        return $stdout
    } catch {
        return $null
    } finally {
        $proc.Dispose()
    }
}

function Convert-LibraryNodeToCanonicalString {
    param([System.Xml.XmlElement]$Element)

    $attrs = New-Object System.Collections.Generic.List[string]
    foreach ($attr in $Element.Attributes) {
        if ($attr.Name -eq 'xmlns' -or $attr.Name.StartsWith('xmlns:')) { continue }
        $attrs.Add("$($attr.Name)=$($attr.Value)")
    }
    $attrs.Sort([System.StringComparer]::Ordinal)

    $children = New-Object System.Collections.Generic.List[string]
    foreach ($child in $Element.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) {
            $children.Add("$($child.LocalName)=$($child.InnerText)")
        }
    }
    $children.Sort([System.StringComparer]::Ordinal)

    return "$($Element.LocalName)[$($attrs -join ';')]{{$($children -join ';')}}"
}

function Get-PlcProjLibrarySnapshot {
    param([System.Xml.XmlDocument]$XmlDoc)

    $refTypes = @('PlaceholderReference', 'PlaceholderResolution', 'LibraryReference', 'ProjectReference')
    $refMap = @{}
    foreach ($refType in $refTypes) {
        foreach ($node in $XmlDoc.SelectNodes("//*[local-name()='$refType']")) {
            $inc = $node.GetAttribute('Include')
            $key = "${refType}|${inc}"
            $canonical = Convert-LibraryNodeToCanonicalString -Element $node
            if ($refMap.ContainsKey($key)) {
                $refMap[$key] = "$($refMap[$key])||$canonical"
            } else {
                $refMap[$key] = $canonical
            }
        }
    }

    $propNames = @(
        'LibraryReferences',
        'VirtualLibrary',
        'Placeholder',
        'DefaultNamespace',
        'LanguageModelAttributeForLibrary',
        'Title',
        'Company',
        'ProjectVersion'
    )
    $propMap = @{}
    foreach ($propName in $propNames) {
        $nodes = @($XmlDoc.SelectNodes("/*[local-name()='Project']/*[local-name()='PropertyGroup']/*[local-name()='$propName']"))
        if ($nodes.Count -gt 0) {
            $propMap[$propName] = ($nodes | ForEach-Object { $_.InnerText }) -join '||'
        }
    }

    return [PSCustomObject]@{
        References = $refMap
        Properties = $propMap
    }
}

function Test-PlcProjLibraryIntegrity {
    param(
        [string]$RelPath,
        [System.Xml.XmlDocument]$CurrentXml
    )

    # 1. Static check: OpenFramework Referenced Libraries must keep '[...]' brackets in Resolution / DefaultResolution
    $bracketedResolutions = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($resNode in $CurrentXml.SelectNodes("//*[local-name()='PlaceholderResolution']")) {
        $inc = $resNode.GetAttribute('Include')
        $valNode = $resNode.SelectSingleNode("*[local-name()='Resolution']")
        $valText = if ($valNode) { $valNode.InnerText.Trim() } else { '' }
        if ($valText.StartsWith('[')) {
            [void]$bracketedResolutions.Add($inc)
        } elseif ($inc -match '^TwinCAT[_ ]Open[_ ]Framework') {
            $errors.Add("${RelPath}: Library <PlaceholderResolution Include=""$inc""> is missing '[...]' brackets in <Resolution> ('$valText').")
        }
    }

    foreach ($refNode in $CurrentXml.SelectNodes("//*[local-name()='PlaceholderReference']")) {
        $inc = $refNode.GetAttribute('Include')
        if ($inc -match '^TwinCAT_OpenFramework_') {
            $defNode = $refNode.SelectSingleNode("*[local-name()='DefaultResolution']")
            $defText = if ($defNode) { $defNode.InnerText.Trim() } else { '' }
            if (-not [string]::IsNullOrEmpty($defText) -and -not $defText.StartsWith('[') -and -not $bracketedResolutions.Contains($inc)) {
                $errors.Add("${RelPath}: Referenced library <PlaceholderReference Include=""$inc""> is missing '[...]' brackets in <DefaultResolution> ('$defText'), which converts a Referenced Library into a regular library.")
            }
        }
    }

    # 2. Diff check against HEAD: block unauthorized changes to library references or library identity metadata
    $headText = Get-GitHeadFileText -RelPath $RelPath
    if ([string]::IsNullOrEmpty($headText)) { return }

    $headXml = New-Object System.Xml.XmlDocument
    $headXml.PreserveWhitespace = $true
    try {
        $headXml.LoadXml($headText)
    } catch {
        return
    }

    $headSnap = Get-PlcProjLibrarySnapshot -XmlDoc $headXml
    $currSnap = Get-PlcProjLibrarySnapshot -XmlDoc $CurrentXml

    $allRefKeys = @($headSnap.References.Keys + $currSnap.References.Keys | Sort-Object -Unique)
    foreach ($key in $allRefKeys) {
        $inHead = $headSnap.References.ContainsKey($key)
        $inCurr = $currSnap.References.ContainsKey($key)
        $parts = $key -split '\|', 2
        $kind = $parts[0]
        $inc = if ($parts.Count -gt 1) { $parts[1] } else { '' }

        if ($inHead -and -not $inCurr) {
            $errors.Add("${RelPath}: Library reference <$kind Include=""$inc""> was removed (do not modify library sections in .plcproj without explicit owner authorization).")
        } elseif (-not $inHead -and $inCurr) {
            $errors.Add("${RelPath}: Library reference <$kind Include=""$inc""> was added (do not modify library sections in .plcproj without explicit owner authorization).")
        } elseif ($headSnap.References[$key] -cne $currSnap.References[$key]) {
            $errors.Add("${RelPath}: Library reference <$kind Include=""$inc""> was modified (do not modify library sections in .plcproj without explicit owner authorization).")
        }
    }

    $allPropKeys = @($headSnap.Properties.Keys + $currSnap.Properties.Keys | Sort-Object -Unique)
    foreach ($propName in $allPropKeys) {
        $inHead = $headSnap.Properties.ContainsKey($propName)
        $inCurr = $currSnap.Properties.ContainsKey($propName)
        if ($inHead -and -not $inCurr) {
            $errors.Add("${RelPath}: Library property <$propName> was removed from <PropertyGroup>.")
        } elseif (-not $inHead -and $inCurr) {
            $errors.Add("${RelPath}: Library property <$propName> was added to <PropertyGroup>.")
        } elseif ($headSnap.Properties[$propName] -cne $currSnap.Properties[$propName]) {
            $errors.Add("${RelPath}: Library property <$propName> was modified ('$($headSnap.Properties[$propName])' -> '$($currSnap.Properties[$propName])').")
        }
    }
}

$targetFiles = @(Resolve-TargetFiles -InputPaths $Paths)

if ($targetFiles.Count -eq 0 -and $errors.Count -eq 0) {
    Write-Output 'No modified or specified TwinCAT files (.Tc*, .plcproj) to check.'
    Write-Output 'RESULT: PASS (0 files)'
    exit 0
}

$globalGuids = @{}
$plcprojXmlCache = @{}
$guidRegex = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'

foreach ($file in $targetFiles) {
    $rel = Get-RelativeRepoPath -FullPath $file
    $ext = [System.IO.Path]::GetExtension($file)
    $isTcSource = $tcExtensions -contains $ext
    $bytes = [System.IO.File]::ReadAllBytes($file)

    # 1. UTF-8 BOM check on TwinCAT source objects (.Tc*)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    if ($isTcSource -and -not $hasBom) {
        $errors.Add("${rel}: Missing UTF-8 BOM (EF BB BF).")
    }

    # 2. Strict CRLF check
    $bareLfCount = 0
    $bareCrCount = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 0x0A) {
            if ($i -eq 0 -or $bytes[$i - 1] -ne 0x0D) { $bareLfCount++ }
        } elseif ($bytes[$i] -eq 0x0D) {
            if ($i + 1 -ge $bytes.Length -or $bytes[$i + 1] -ne 0x0A) { $bareCrCount++ }
        }
    }
    if ($bareLfCount -gt 0 -or $bareCrCount -gt 0) {
        $errors.Add("${rel}: Non-CRLF line endings detected (LF-only: $bareLfCount, CR-only: $bareCrCount).")
    }

    # 3. Well-formed XML check
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    if ($text.Length -gt 0 -and [int]$text[0] -eq 0xFEFF) {
        $text = $text.Substring(1)
    }

    $xml = New-Object System.Xml.XmlDocument
    $xml.PreserveWhitespace = $true
    try {
        $xml.LoadXml($text)
    } catch {
        $errors.Add("${rel}: Invalid XML - $($_.Exception.Message)")
        if (-not $isTcSource) {
            $plcprojXmlCache[$file] = $null
        }
        continue
    }

    if (-not $isTcSource) {
        if (-not $AllowLibraryReferenceChanges) {
            Test-PlcProjLibraryIntegrity -RelPath $rel -CurrentXml $xml
        }
        continue
    }

    if (-not $text.StartsWith('<?xml version="1.0" encoding="utf-8"?>')) {
        $warnings.Add("${rel}: Does not start with standard '<?xml version=""1.0"" encoding=""utf-8""?>' header.")
    }
    if ($null -eq $xml.DocumentElement -or $xml.DocumentElement.LocalName -ne 'TcPlcObject') {
        $errors.Add("${rel}: Root element must be <TcPlcObject>.")
        continue
    }

    # 4. GUID validity and uniqueness (excluding <LineId Id="2" Count="0" /> inside <LineIds>)
    $idNodes = $xml.SelectNodes('//*[@Id and local-name()!="LineId"]')
    foreach ($node in $idNodes) {
        $rawId = $node.GetAttribute('Id')
        $trimmedGuid = $rawId.Trim('{', '}')
        if (-not ($rawId.StartsWith('{') -and $rawId.EndsWith('}') -and ($trimmedGuid -match $guidRegex))) {
            $errors.Add("${rel}: Malformed Id GUID '$rawId' on <$($node.LocalName)>.")
            continue
        }
        $normGuid = $trimmedGuid.ToLowerInvariant()
        if ($normGuid -eq '00000000-0000-0000-0000-000000000000') {
            $errors.Add("${rel}: Empty zero GUID on <$($node.LocalName)>.")
            continue
        }
        $ownerLoc = "${rel} (<$($node.LocalName) Name='$($node.GetAttribute('Name'))'>)"
        if ($globalGuids.ContainsKey($normGuid)) {
            $errors.Add("${rel}: Duplicate GUID '{$normGuid}' shared between $($globalGuids[$normGuid]) and $ownerLoc.")
        } else {
            $globalGuids[$normGuid] = $ownerLoc
        }
    }

    # 5. Nested Folder declarations & FolderPath consistency
    $declaredFolders = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::Ordinal)
    foreach ($folderNode in $xml.SelectNodes('//Folder[@Name]')) {
        $segments = New-Object System.Collections.Generic.List[string]
        $cur = $folderNode
        while ($null -ne $cur -and $cur.NodeType -eq [System.Xml.XmlNodeType]::Element -and $cur.LocalName -eq 'Folder') {
            $segName = $cur.GetAttribute('Name')
            if (-not [string]::IsNullOrEmpty($segName)) {
                $segments.Insert(0, $segName)
            }
            $cur = $cur.ParentNode
        }
        $fullFolderPath = ($segments -join '\')
        [void]$declaredFolders.Add($fullFolderPath)
        if ($fullFolderPath -match '(^|\\)Overridden ') {
            $errors.Add("${rel}: Folder '$fullFolderPath' uses 'Overridden'; project rule requires exact spelling 'Overriden methods' / 'Overriden members'.")
        }
    }

    foreach ($memberNode in $xml.SelectNodes('//*[@FolderPath]')) {
        $fp = $memberNode.GetAttribute('FolderPath')
        if ([string]::IsNullOrEmpty($fp)) { continue }
        $mName = $memberNode.GetAttribute('Name')
        if (-not $fp.EndsWith('\')) {
            $errors.Add("${rel}: Member '$mName' FolderPath '$fp' is missing required trailing '\'.")
        }
        $trimmedFp = $fp.TrimEnd('\')
        if (-not $declaredFolders.Contains($trimmedFp)) {
            $errors.Add("${rel}: Member '$mName' references undeclared folder '$trimmedFp'.")
        }
    }

    # 6. Line length & DocGen entity check on Declarations and ST Implementations
    $declIndex = 0
    foreach ($declNode in $xml.SelectNodes('//Declaration')) {
        $declIndex++
        $parentName = if ($declNode.ParentNode) { "$($declNode.ParentNode.LocalName):$($declNode.ParentNode.GetAttribute('Name'))" } else { "Decl#$declIndex" }
        Test-CodeLines -RelPath $rel -SectionLabel "Declaration($parentName)" -Text $declNode.InnerText -CheckDocGenEntities $true
    }
    $stIndex = 0
    foreach ($stNode in $xml.SelectNodes('//Implementation/ST')) {
        $stIndex++
        $ownerNode = if ($stNode.ParentNode -and $stNode.ParentNode.ParentNode) { $stNode.ParentNode.ParentNode } else { $null }
        $ownerName = if ($ownerNode) { "$($ownerNode.LocalName):$($ownerNode.GetAttribute('Name'))" } else { "ST#$stIndex" }
        Test-CodeLines -RelPath $rel -SectionLabel "ST($ownerName)" -Text $stNode.InnerText -CheckDocGenEntities $false
    }

    # 7. .plcproj <Compile Include="..."> registration check
    $dir = [System.IO.Path]::GetDirectoryName($file)
    $plcprojPath = $null
    while ($dir -and $dir.StartsWith($repoRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        $foundProj = @(Get-ChildItem -LiteralPath $dir -Filter '*.plcproj' -File -ErrorAction SilentlyContinue)
        if ($foundProj.Count -gt 0) {
            $plcprojPath = $foundProj[0].FullName
            break
        }
        $dir = [System.IO.Path]::GetDirectoryName($dir)
    }

    if ($plcprojPath) {
        if (-not $plcprojXmlCache.ContainsKey($plcprojPath)) {
            $projDoc = New-Object System.Xml.XmlDocument
            try {
                $projDoc.Load($plcprojPath)
                $compileSet = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
                foreach ($cNode in $projDoc.SelectNodes('//*[local-name()="Compile" and @Include]')) {
                    [void]$compileSet.Add(($cNode.GetAttribute('Include') -replace '/', '\'))
                }
                $plcprojXmlCache[$plcprojPath] = $compileSet
            } catch {
                $projRel = Get-RelativeRepoPath -FullPath $plcprojPath
                if (-not ($targetFiles -contains $plcprojPath)) {
                    $errors.Add("${projRel}: Invalid XML - $($_.Exception.Message)")
                }
                $plcprojXmlCache[$plcprojPath] = $null
            }
        }
        $cachedSet = $plcprojXmlCache[$plcprojPath]
        if ($null -ne $cachedSet) {
            $projDir = [System.IO.Path]::GetDirectoryName($plcprojPath)
            $relToProj = $file.Substring($projDir.Length).TrimStart('\', '/') -replace '/', '\'
            if (-not $cachedSet.Contains($relToProj)) {
                $projRel = Get-RelativeRepoPath -FullPath $plcprojPath
                $errors.Add("${rel}: Not registered in ${projRel} (<Compile Include=""$relToProj""> missing).")
            }
        }
    }
}

Write-Output "Checked $($targetFiles.Count) TwinCAT/project file(s)."

if ($warnings.Count -gt 0) {
    Write-Output "WARNINGS ($($warnings.Count)):"
    foreach ($w in $warnings) {
        Write-Output "  [WARN] $w"
    }
}

if ($errors.Count -gt 0) {
    Write-Output "ERRORS ($($errors.Count)):"
    foreach ($e in $errors) {
        Write-Output "  [FAIL] $e"
    }
    Write-Output 'RESULT: FAIL'
    exit 1
}

Write-Output 'RESULT: PASS'
exit 0
