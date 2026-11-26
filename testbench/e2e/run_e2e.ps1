<#
.SYNOPSIS
    PowerShell 5.1 E2E Test Suite Runner for Topic 7 FIFO IP.
.DESCRIPTION
    Compiles and executes opaque-box SystemVerilog E2E test tiers (Tier 1-5)
    using Icarus Verilog 12.0 (-g2012 -Wall) + vvp + optional Quartus altera_mf.v.
#>
[CmdletBinding()]
param(
    [int[]]$Tier = @(1, 2, 3, 4, 5),
    [switch]$Wave,
    [string]$RtlDir = "rtl",
    [string]$FpgaIpDir = "fpga/ip",
    [string]$LogDir = "testbench/logs",
    [string]$WaveDir = "testbench/waves",
    [int]$Seed = 20261125,
    [switch]$CompileOnly,
    [string[]]$Define = @(),
    [string]$AlteraMfPath = "C:\altera_lite\24.1std\quartus\eda\sim_lib\altera_mf.v"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$E2eDir = $PSScriptRoot
$RepoRoot = (Resolve-Path (Join-Path $E2eDir "..\..")).Path

function Resolve-RepoPath {
    param([string]$PathValue)
    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return $PathValue
    }
    return (Join-Path $RepoRoot $PathValue)
}

$RtlPath = Resolve-RepoPath $RtlDir
$FpgaIpPath = Resolve-RepoPath $FpgaIpDir
$LogPath = Resolve-RepoPath $LogDir
$WavePath = Resolve-RepoPath $WaveDir

if (-not (Test-Path $RtlPath)) {
    Write-Error "RTL directory not found: $RtlPath"
    exit 1
}

Get-Command iverilog -ErrorAction Stop | Out-Null
if (-not $CompileOnly) {
    Get-Command vvp -ErrorAction Stop | Out-Null
}

New-Item -ItemType Directory -Force -Path $LogPath | Out-Null
if ($Wave) {
    New-Item -ItemType Directory -Force -Path $WavePath | Out-Null
}

$TestRegistry = @(
    @{ Tier = 1; Name = "tier1_feature_e2e";     File = "tier1_feature_e2e.sv";     TopModule = "tier1_feature_e2e" },
    @{ Tier = 2; Name = "tier2_boundary_e2e";    File = "tier2_boundary_e2e.sv";    TopModule = "tier2_boundary_e2e" },
    @{ Tier = 3; Name = "tier3_pairwise_e2e";    File = "tier3_pairwise_e2e.sv";    TopModule = "tier3_pairwise_e2e" },
    @{ Tier = 4; Name = "tier4_workload_e2e";    File = "tier4_workload_e2e.sv";    TopModule = "tier4_workload_e2e" },
    @{ Tier = 5; Name = "tier5_adversarial_e2e"; File = "tier5_adversarial_e2e.sv"; TopModule = "tier5_adversarial_e2e" }
)

$SelectedTests = @($TestRegistry | Where-Object { $Tier -contains $_.Tier })
if ($SelectedTests.Count -eq 0) {
    Write-Error "No E2E tests matched -Tier $($Tier -join ',')"
    exit 1
}

$Results = @()
$AnyFailed = $false

foreach ($t in $SelectedTests) {
    $TestFilePath = Join-Path $E2eDir $t.File
    $VvpFilePath  = Join-Path $LogPath "$($t.Name).vvp"
    $LogFilePath  = Join-Path $LogPath "$($t.Name).log"
    $VcdFilePath  = Join-Path $WavePath "$($t.Name).vcd"

    if (-not (Test-Path $TestFilePath)) {
        Write-Host "[FAIL] Missing test file: $TestFilePath" -ForegroundColor Red
        $AnyFailed = $true
        $Results += [PSCustomObject]@{
            Tier     = $t.Tier
            Test     = $t.Name
            Status   = "MISSING"
            Warnings = "-"
            LogPath  = $LogFilePath
            WavePath = "-"
        }
        continue
    }

    $IvArgs = @(
        "-g2012", "-Wall",
        "-s", $t.TopModule,
        "-I", $E2eDir,
        "-Y", ".sv",
        "-Y", ".v",
        "-y", $RtlPath
    )
    if (Test-Path $FpgaIpPath) {
        $IvArgs += @("-y", $FpgaIpPath)
    }
    if ($AlteraMfPath -and (Test-Path $AlteraMfPath)) {
        $IvArgs += @("-l", $AlteraMfPath)
    }
    foreach ($d in $Define) {
        if ($d) {
            $IvArgs += @("-D", $d)
        }
    }
    $IvArgs += @("-o", $VvpFilePath, $TestFilePath)

    Write-Host "=== Compiling Tier $($t.Tier): $($t.Name) ===" -ForegroundColor Cyan

    $PrevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $CompRaw = & iverilog @IvArgs 2>&1
    $CompExit = $LASTEXITCODE
    $ErrorActionPreference = $PrevEap

    $CompLines = @($CompRaw | ForEach-Object { $_.ToString() })
    $WarnCount = @($CompLines | Where-Object { $_ -match '\bwarning:' }).Count

    $LogLines = New-Object System.Collections.Generic.List[string]
    $LogLines.Add("=== COMPILE COMMAND: iverilog $($IvArgs -join ' ') ===")
    foreach ($line in $CompLines) {
        $LogLines.Add($line)
    }
    $LogLines.Add("=== COMPILE EXIT: $CompExit (Warnings: $WarnCount) ===")

    if ($CompExit -ne 0) {
        $LogLines | Set-Content -Path $LogFilePath -Encoding UTF8
        Write-Host "[FAIL] Compile failed for $($t.Name) (exit=$CompExit, warnings=$WarnCount)" -ForegroundColor Red
        foreach ($line in $CompLines) { Write-Host "  $line" }
        $AnyFailed = $true
        $Results += [PSCustomObject]@{
            Tier     = $t.Tier
            Test     = $t.Name
            Status   = "COMPILE_FAIL"
            Warnings = $WarnCount
            LogPath  = $LogFilePath
            WavePath = "-"
        }
        continue
    }

    if ($CompileOnly) {
        $LogLines | Set-Content -Path $LogFilePath -Encoding UTF8
        if (Test-Path $VvpFilePath) {
            Remove-Item -Force $VvpFilePath
        }
        if ($WarnCount -eq 0) {
            $StatusStr = "COMPILED_OK"
            Write-Host "[PASS] Compiled $($t.Name) (exit=0, warnings=$WarnCount)" -ForegroundColor Green
        } else {
            $StatusStr = "COMPILED_WARN"
            $AnyFailed = $true
            Write-Host "[FAIL] Compiled $($t.Name) with warnings (exit=0, warnings=$WarnCount)" -ForegroundColor Red
        }
        $Results += [PSCustomObject]@{
            Tier     = $t.Tier
            Test     = $t.Name
            Status   = $StatusStr
            Warnings = $WarnCount
            LogPath  = $LogFilePath
            WavePath = "-"
        }
        continue
    }

    $VvpArgs = @($VvpFilePath, "+SEED=$Seed")
    if ($Wave) {
        $VvpArgs += @("+WAVE", "+WAVEFILE=$VcdFilePath")
    }

    Write-Host "=== Running Tier $($t.Tier): $($t.Name) (Seed=$Seed) ===" -ForegroundColor Cyan

    $PrevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $SimRaw = & vvp @VvpArgs 2>&1
    $SimExit = $LASTEXITCODE
    $ErrorActionPreference = $PrevEap

    $SimLines = @($SimRaw | ForEach-Object { $_.ToString() })
    $SimText = $SimLines -join "`n"

    $LogLines.Add("=== SIM COMMAND: vvp $($VvpArgs -join ' ') ===")
    foreach ($line in $SimLines) {
        $LogLines.Add($line)
    }
    $LogLines.Add("=== SIM EXIT: $SimExit ===")
    $LogLines | Set-Content -Path $LogFilePath -Encoding UTF8

    if (Test-Path $VvpFilePath) {
        Remove-Item -Force $VvpFilePath
    }

    $WaveOk = (-not $Wave) -or ((Test-Path $VcdFilePath) -and ((Get-Item $VcdFilePath).Length -gt 0))
    $Passed = ($CompExit -eq 0) -and ($WarnCount -eq 0) -and ($SimExit -eq 0) -and ($SimText -match 'TEST PASSED') -and ($SimText -notmatch 'TEST FAILED|FATAL:') -and $WaveOk
    if ($Passed) {
        Write-Host "[PASS] $($t.Name) (warnings=$WarnCount)" -ForegroundColor Green
        $Results += [PSCustomObject]@{
            Tier     = $t.Tier
            Test     = $t.Name
            Status   = "PASS"
            Warnings = $WarnCount
            LogPath  = $LogFilePath
            WavePath = if ($Wave) { $VcdFilePath } else { "-" }
        }
    } else {
        Write-Host "[FAIL] $($t.Name) (sim_exit=$SimExit, warnings=$WarnCount)" -ForegroundColor Red
        $AnyFailed = $true
        $Results += [PSCustomObject]@{
            Tier     = $t.Tier
            Test     = $t.Name
            Status   = "FAIL"
            Warnings = $WarnCount
            LogPath  = $LogFilePath
            WavePath = if ($Wave -and (Test-Path $VcdFilePath)) { $VcdFilePath } else { "-" }
        }
    }
}

Write-Host ""
Write-Host "=== E2E Execution Summary ===" -ForegroundColor Yellow
$Results | Format-Table -AutoSize

if ($AnyFailed) {
    exit 1
}
exit 0
