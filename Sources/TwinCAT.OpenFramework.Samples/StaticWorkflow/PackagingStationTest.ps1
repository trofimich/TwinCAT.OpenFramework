# Run with Windows PowerShell 5.1 and the TwinCAT ADS .NET Framework 4.x assembly.
# Samples must already be running at Ready with the standard 10 ms PLC task on an isolated target.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $AdsAssembly,

    [string] $AmsNetId,

    [int] $Port = 866
)

$ErrorActionPreference = 'Stop'
Add-Type -LiteralPath $AdsAssembly
$client = New-Object TwinCAT.Ads.TcAdsClient
$handles = @{}
$stationOwned = $false
$originalMode = $false
$cleanupError = $null
$scenario = 'Connect to Samples'

function Get-Handle([string] $Name) {
    if (!$handles.ContainsKey($Name)) {
        $handles[$Name] = $client.CreateVariableHandle("MAIN.PackagingStation.$Name")
    }

    return [int] $handles[$Name]
}

function Read-Text([string] $Name, [int] $Length = 80) {
    return $client.ReadAny((Get-Handle $Name), [string], [int[]] @($Length))
}

function Read-Bool([string] $Name) {
    return $client.ReadAny((Get-Handle $Name), [bool])
}

function Write-Bool([string] $Name, [bool] $Value) {
    $client.WriteAny((Get-Handle $Name), $Value)
}

function Send-Command([string] $Name) {
    Write-Bool $Name (!(Read-Bool $Name))
}

function Assert-Value([string] $Name, [object] $Expected, [object] $Actual) {
    if ($Actual -cne $Expected) {
        throw "$scenario - $Name expected '$Expected', got '$Actual'."
    }
}

function Wait-Observation([string] $Name, [string] $Expected, [int] $TimeoutMs = 12000) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        $actual = Read-Text $Name
        if ($actual -ceq $Expected) {
            return
        }

        Start-Sleep -Milliseconds 25
    } while ($watch.ElapsedMilliseconds -lt $TimeoutMs)

    throw "$scenario - $Name did not reach '$Expected'. Last value '$actual'. Diagnostic '$(Read-Text DiagnosticMessage 255)'."
}

function Assert-Box([string] $Barcode, [string] $Result, [string] $Details, [bool] $Printed, [bool] $Rejected) {
    Assert-Value BarcodeResult $Barcode (Read-Text BarcodeResult)
    Assert-Value BoxResult $Result (Read-Text BoxResult)
    Assert-Value BoxDetails $Details (Read-Text BoxDetails)
    Assert-Value LabelPrinted $Printed (Read-Bool LabelPrinted)
    Assert-Value BoxRejected $Rejected (Read-Bool BoxRejected)
    Assert-Value DiagnosticMessage '' (Read-Text DiagnosticMessage 255)
}

function Read-Offset([string] $Name) {
    return $client.ReadAny((Get-Handle $Name), [int16])
}

function Assert-Position([int] $X, [int] $Y) {
    Assert-Value BoxOffsetX $X (Read-Offset BoxOffsetX)
    Assert-Value BoxOffsetY $Y (Read-Offset BoxOffsetY)
}

function Wait-PositionRange([int] $MinX, [int] $MaxX, [int] $MinY, [int] $MaxY, [int] $TimeoutMs) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        $x = Read-Offset BoxOffsetX
        $y = Read-Offset BoxOffsetY
        if ($x -ge $MinX -and $x -le $MaxX -and $y -ge $MinY -and $y -le $MaxY) {
            return $x
        }
        Start-Sleep -Milliseconds 25
    } while ($watch.ElapsedMilliseconds -lt $TimeoutMs)

    throw "$scenario - Expected carton in X $MinX..$MaxX, Y $MinY..$MaxY. Last position ($x, $y)."
}

function Wait-Lamp([string] $Name, [int] $TimeoutMs) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        if (Read-Bool $Name) {
            return
        }
        Start-Sleep -Milliseconds 25
    } while ($watch.ElapsedMilliseconds -lt $TimeoutMs)
    throw "$scenario - $Name did not turn on."
}

function Assert-Ready {
    Wait-Observation WorkflowStatus Ready 2000
    Assert-Position 0 0
    Assert-Value PrintingRunning $false (Read-Bool PrintingRunning)
    Assert-Value DivertingRunning $false (Read-Bool DivertingRunning)
    Assert-Value StartAllowed $true (Read-Bool StartAllowed)
    Assert-Value WeighingStatus 'Ready' (Read-Text WeighingStatus)
    Assert-Value ScannerStatus 'Ready' (Read-Text ScannerStatus)
    Assert-Value WeightText '-' (Read-Text WeightText)
    Assert-Box '-' '-' '-' $false $false
}

function Reset-Station {
    Assert-Value ResetAllowed $true (Read-Bool ResetAllowed)
    Send-Command ResetRequest
    Assert-Ready
}

function Start-Box([bool] $Unreadable, [switch] $PauseDuringFeed) {
    Write-Bool UnreadableMode $Unreadable
    Send-Command StartOrResumeRequest
    Wait-Observation WorkflowStatus Running 1500

    # Disjoint ranges prove the carton passes through multiple intermediate positions.
    $null = Wait-PositionRange 24 68 0 0 1000
    Assert-Value ScannerStatus 'Ready' (Read-Text ScannerStatus)
    Assert-Value WeighingStatus 'Ready' (Read-Text WeighingStatus)
    $movingX = Wait-PositionRange 86 130 0 0 1200

    if ($PauseDuringFeed) {
        Send-Command SuspendRequest
        Wait-Observation WorkflowStatus Suspended 2000
        $pausedX = Read-Offset BoxOffsetX
        if ($pausedX -lt $movingX -or $pausedX -ge 210) {
            throw "$scenario - Feed paused outside its moving segment at X $pausedX."
        }
        Start-Sleep -Milliseconds 2200
        Assert-Position $pausedX 0
        Assert-Value ScannerStatus 'Ready' (Read-Text ScannerStatus)

        Send-Command StartOrResumeRequest
        Wait-Observation WorkflowStatus Running 1000
        if ((Read-Offset BoxOffsetX) -lt $pausedX) {
            throw "$scenario - Feed resumed behind the paused position X $pausedX."
        }
        $null = Wait-PositionRange ($pausedX + 1) 200 0 0 1600
    }

    Wait-Observation ScannerStatus Running 3500
    Assert-Position 210 0
    Assert-Value WeighingStatus 'Running' (Read-Text WeighingStatus)
    Assert-Value WeightText '-' (Read-Text WeightText)
    Assert-Box '-' '-' '-' $false $false
}

function Assert-WeightBeforeScan {
    Wait-Observation WeightText '1250 g' 4000
    Assert-Value WorkflowStatus 'Running' (Read-Text WorkflowStatus)
    Assert-Value WeighingStatus 'Completed' (Read-Text WeighingStatus)
    Assert-Value ScannerStatus 'Running' (Read-Text ScannerStatus)
    Assert-Value WeighingRunning $false (Read-Bool WeighingRunning)
    Assert-Value ScannerRunning $true (Read-Bool ScannerRunning)
    Assert-Box '-' '-' '-' $false $false
}

try {
    if ($AmsNetId) {
        $client.Connect($AmsNetId, $Port)
    } else {
        $client.Connect($Port)
    }

    Assert-Ready
    $originalMode = Read-Bool UnreadableMode
    $stationOwned = $true

    $scenario = 'Readable barcode with pauses during feed, scan and printing'
    Start-Box $false -PauseDuringFeed
    Assert-WeightBeforeScan
    # Leave enough active scan time before suspension to distinguish resume from a full restart.
    Start-Sleep -Milliseconds 1400
    Assert-Value SuspendAllowed $true (Read-Bool SuspendAllowed)
    Send-Command SuspendRequest
    Wait-Observation WorkflowStatus Suspended 2000
    Assert-Value ScannerStatus 'Suspended' (Read-Text ScannerStatus)
    Write-Bool UnreadableMode $true
    Wait-Observation ModeName 'Unreadable barcode' 2000

    # A pause longer than the entire scanner delay must still leave both results unpublished.
    $pause = [Diagnostics.Stopwatch]::StartNew()
    do {
        Assert-Position 210 0
        Assert-Value WorkflowStatus 'Suspended' (Read-Text WorkflowStatus)
        Assert-Value WeightText '1250 g' (Read-Text WeightText)
        Assert-Box '-' '-' '-' $false $false
        Start-Sleep -Milliseconds 100
    } while ($pause.ElapsedMilliseconds -lt 8500)

    Assert-Value StartAllowed $true (Read-Bool StartAllowed)
    $scanResume = [Diagnostics.Stopwatch]::StartNew()
    Send-Command StartOrResumeRequest
    Wait-Observation ScannerStatus Completed 7000
    if ($scanResume.ElapsedMilliseconds -lt 1000 -or $scanResume.ElapsedMilliseconds -gt 7000) {
        throw "$scenario - Scanner did not finish within the expected 1 to 7 s after resuming."
    }

    Wait-Lamp PrintingRunning 1000
    $null = Wait-PositionRange 245 285 0 0 900
    $null = Wait-PositionRange 310 310 (-42) (-10) 900
    $null = Wait-PositionRange 410 410 (-52) (-52) 900
    Assert-Value DivertingRunning $false (Read-Bool DivertingRunning)
    Assert-Value BoxResult '-' (Read-Text BoxResult)
    Send-Command SuspendRequest
    Wait-Observation WorkflowStatus Suspended 2000
    Start-Sleep -Milliseconds 2200
    Assert-Position 410 (-52)
    Assert-Value PrintingRunning $false (Read-Bool PrintingRunning)
    Assert-Value LabelPrinted $false (Read-Bool LabelPrinted)
    Send-Command StartOrResumeRequest
    $null = Wait-PositionRange 470 585 (-52) (-52) 1800
    Wait-Observation WorkflowStatus Completed 3500
    Assert-Position 620 (-52)
    Assert-Value PrintingRunning $false (Read-Bool PrintingRunning)
    Assert-Box 'PKG-4026' 'Label printed' 'PKG-4026 / 1250 g' $true $false
    Reset-Station

    $scenario = 'Resume partially completed weighing'
    Start-Box $false
    # The scale needs 120 active calls. At 10 ms per call, let most of them run before suspending.
    Start-Sleep -Milliseconds 750
    Assert-Value SuspendAllowed $true (Read-Bool SuspendAllowed)
    Send-Command SuspendRequest
    Wait-Observation WorkflowStatus Suspended 2000
    Assert-Value WeighingStatus 'Suspended' (Read-Text WeighingStatus)
    Assert-Value ScannerStatus 'Suspended' (Read-Text ScannerStatus)
    Assert-Value WeightText '-' (Read-Text WeightText)
    Start-Sleep -Milliseconds 1350
    Assert-Value WeighingStatus 'Suspended' (Read-Text WeighingStatus)
    Assert-Value WeightText '-' (Read-Text WeightText)
    Assert-Box '-' '-' '-' $false $false

    Assert-Value StartAllowed $true (Read-Bool StartAllowed)
    $weighingResume = [Diagnostics.Stopwatch]::StartNew()
    Send-Command StartOrResumeRequest
    Wait-Observation WeightText '1250 g' 950
    if ($weighingResume.ElapsedMilliseconds -lt 100 -or $weighingResume.ElapsedMilliseconds -gt 950) {
        throw "$scenario - Weighing did not finish within the expected 100 to 950 ms after resuming."
    }

    Assert-WeightBeforeScan

    $scenario = 'Cancel while the scanner is running'
    Assert-Value CancelAllowed $true (Read-Bool CancelAllowed)
    Send-Command CancelRequest
    Wait-Observation WorkflowStatus Cancelled 2000
    Assert-Value ScannerStatus 'Cancelled' (Read-Text ScannerStatus)
    Assert-Box '-' '-' '-' $false $false
    Reset-Station

    $scenario = 'Cancel freezes the carton during feed'
    Send-Command StartOrResumeRequest
    $movingX = Wait-PositionRange 30 80 0 0 1200
    Send-Command CancelRequest
    Wait-Observation WorkflowStatus Cancelled 2000
    $cancelledX = Read-Offset BoxOffsetX
    if ($cancelledX -lt $movingX -or $cancelledX -ge 210) {
        throw "$scenario - Expected the carton to stay on the infeed conveyor after cancel."
    }
    Start-Sleep -Milliseconds 300
    Assert-Position $cancelledX 0
    Reset-Station

    $scenario = 'Unreadable barcode after cancel and reset'
    Start-Box $true
    Assert-WeightBeforeScan
    Wait-Lamp DivertingRunning 10000
    Assert-Value PrintingRunning $false (Read-Bool PrintingRunning)
    Assert-Value BoxResult '-' (Read-Text BoxResult)
    $null = Wait-PositionRange 245 285 0 0 900
    $null = Wait-PositionRange 310 310 10 42 1000
    $null = Wait-PositionRange 470 585 52 52 1000
    Wait-Observation WorkflowStatus Completed 3500
    Assert-Position 620 52
    Assert-Value DivertingRunning $false (Read-Bool DivertingRunning)
    Assert-Value ScannerStatus 'Completed' (Read-Text ScannerStatus)
    Assert-Box 'Unreadable barcode' 'Rejected' 'Unreadable barcode' $false $true
}
finally {
    if ($stationOwned) {
        try {
            if (Read-Bool CancelAllowed) {
                Send-Command CancelRequest
            }

            $cleanup = [Diagnostics.Stopwatch]::StartNew()
            while ((Read-Text WorkflowStatus) -cne 'Ready' -and !(Read-Bool ResetAllowed)) {
                if ($cleanup.ElapsedMilliseconds -ge 2000) {
                    throw 'Station did not reach a state that can be reset.'
                }

                Start-Sleep -Milliseconds 25
            }

            if (Read-Bool ResetAllowed) {
                $scenario = 'Cleanup'
                Reset-Station
            }

            Write-Bool UnreadableMode $originalMode
        }
        catch {
            $cleanupError = $_
            Write-Warning "Packaging Station fixture cleanup failed. $cleanupError"
        }
    }

    try {
        foreach ($handle in $handles.Values) {
            try {
                $client.DeleteVariableHandle($handle)
            }
            catch {
                if (!$cleanupError) {
                    $cleanupError = $_
                }

                Write-Warning "Could not release ADS handle $handle. $_"
            }
        }
    }
    finally {
        $client.Dispose()
    }
}

if ($cleanupError) {
    throw $cleanupError
}

Write-Output 'Packaging Station integration test passed.'
