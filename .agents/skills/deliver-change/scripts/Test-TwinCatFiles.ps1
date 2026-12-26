<#
.SYNOPSIS
    Read-only static checker for TwinCAT 3.1 Build 4026 source and project files in OpenFramework.
.DESCRIPTION
    Verifies UTF-8 BOM (on .Tc* files), CRLF line endings, XML well-formedness, GUID format and uniqueness,
    nested member folder declarations (including 'Overriden ...' spelling and trailing '\'), ST/DocGen line lengths
    (120 warning / 140 error) and prohibited XML entity escaping in DocGen, plus .plcproj <Compile> registration.
    Never modifies any file. Exits 0 on PASS, 1 on FAIL.
#>
[CmdletBinding()]
param(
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

    if (-not $isTcSource) { continue }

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
