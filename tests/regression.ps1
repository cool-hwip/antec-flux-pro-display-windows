# Regression checks for encoding and sensor priority. Does not open hardware.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'antec-display.ps1'
Add-Type -Path (Join-Path $root 'lhm\LibreHardwareMonitorLib.dll')

$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    $source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) { throw "Display script has parser errors" }

# Load only the pure functions being tested; do not start the display loop.
foreach ($name in @('Encode-Temp', 'Build-Payload', 'Read-CpuTemp', 'Read-GpuTemp')) {
    $functionAst = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $node.Name -eq $name
    }, $true)
    if (-not $functionAst) { throw "Missing function: $name" }
    Invoke-Expression $functionAst.Extent.Text
}

function Write-Log($msg, $level = 'INFO') { $script:lastLog = $msg }
function Assert-Equal($actual, $expected, [string]$label) {
    if ($actual -ne $expected) {
        throw "$label`: expected '$expected', got '$actual'"
    }
}
function Assert-Temp($actual, [float]$expected, [string]$label) {
    if ($null -eq $actual -or [Math]::Abs([float]$actual - $expected) -gt 0.01) {
        throw "$label`: expected $expected, got $actual"
    }
}
function New-Sensor([string]$name, $value) {
    [pscustomobject]@{
        SensorType = [LibreHardwareMonitor.Hardware.SensorType]::Temperature
        Name = $name
        Value = $value
        Identifier = "/test/$name"
    }
}
function New-Hardware([string]$type, [string]$name, [object[]]$sensors) {
    $hardware = [pscustomobject]@{
        HardwareType = [Enum]::Parse([LibreHardwareMonitor.Hardware.HardwareType], $type)
        Name = $name
        Sensors = $sensors
    }
    $hardware | Add-Member -MemberType ScriptMethod -Name Update -Value { } -PassThru
}

$script:ShowSensors = $false
Assert-Equal ((Encode-Temp 56.9) -join ',') '5,6,9' '56.9 encoding'
Assert-Equal ((Encode-Temp 46.0) -join ',') '4,6,0' '46.0 encoding'
Assert-Equal ((Encode-Temp 99.96) -join ',') '9,9,9' 'high clamp'
Assert-Equal ((Encode-Temp $null) -join ',') '238,238,238' 'missing reading'
Assert-Equal ((Build-Payload 56.9 46.0 | ForEach-Object { '{0:x2}' -f $_ }) -join ' ') `
    '55 aa 01 01 06 05 06 09 04 06 00 25' 'HID payload'

$script:computer = [pscustomobject]@{ Hardware = @(
    (New-Hardware 'Cpu' 'AMD Ryzen 7 9800X3D' @(
        (New-Sensor 'CPU Package' 52.3), (New-Sensor 'Core (Tctl/Tdie)' 41.4)))) }
Assert-Temp (Read-CpuTemp) 41.4 'Ryzen sensor priority'
Assert-Equal $script:cpuSensorName 'Core (Tctl/Tdie)' 'Ryzen sensor name'

$script:computer = [pscustomobject]@{ Hardware = @(
    (New-Hardware 'Cpu' 'AMD Ryzen' @(
        (New-Sensor 'Core (Tctl/Tdie)' 0), (New-Sensor 'CPU Package' 50)))) }
Assert-Temp (Read-CpuTemp) 50 'invalid Ryzen reading fallback'
Assert-Equal $script:cpuSensorName 'CPU Package' 'fallback sensor name'

$script:computer = [pscustomobject]@{ Hardware = @(
    (New-Hardware 'Cpu' 'Intel Core' @(
        (New-Sensor 'Core Max' 60), (New-Sensor 'CPU Package' 55.5)))) }
Assert-Temp (Read-CpuTemp) 55.5 'Intel package priority'

$amdGpu = New-Hardware 'GpuAmd' 'AMD Radeon Graphics' @((New-Sensor 'GPU Core' 49))
$nvidiaGpu = New-Hardware 'GpuNvidia' 'NVIDIA RTX 3090' @((New-Sensor 'GPU Core' 35))
$script:computer = [pscustomobject]@{ Hardware = @($amdGpu, $nvidiaGpu) }
Assert-Temp (Read-GpuTemp) 35 'NVIDIA over AMD iGPU'
Assert-Equal $script:gpuHardwareName 'NVIDIA RTX 3090' 'GPU hardware name'

$nvidiaGpu = New-Hardware 'GpuNvidia' 'NVIDIA RTX 3090' @((New-Sensor 'GPU Core' 0))
$script:computer = [pscustomobject]@{ Hardware = @($amdGpu, $nvidiaGpu) }
Assert-Equal (Read-GpuTemp) $null 'no silent AMD iGPU fallback'
$script:computer = [pscustomobject]@{ Hardware = @($amdGpu) }
Assert-Temp (Read-GpuTemp) 49 'AMD-only GPU'

Write-Host 'Encoding and sensor selection regression checks passed.'
