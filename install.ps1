# ============================================================
# install.ps1 - One-click installer for Antec Display Driver
#
# Run as Administrator. Will:
#   1. Verify all required files are present
#   2. Install PawnIO if not already installed
#   3. Copy runtime files to a protected Program Files directory
#   4. Create a Scheduled Task that runs at every boot as SYSTEM
#   5. Start the tool immediately
# ============================================================

#Requires -RunAsAdministrator

param(
    [string]$InstallDir = $PSScriptRoot
)

$ErrorActionPreference = "Stop"

function Write-Step($msg, $color = "Cyan") {
    Write-Host ""
    Write-Host "===============================================================" -ForegroundColor $color
    Write-Host "  $msg" -ForegroundColor $color
    Write-Host "===============================================================" -ForegroundColor $color
}

function Assert-ProtectedPath([string]$Path) {
    # A SYSTEM task must not run code that an ordinary user can replace.
    $trusted = @(
        'S-1-5-18',        # SYSTEM
        'S-1-5-32-544',    # Administrators
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464' # TrustedInstaller
    )
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing reparse point in runtime path: $Path"
    }
    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -notin $trusted) {
        throw "Runtime path has an untrusted owner ($owner): $Path"
    }
    $rights = [Security.AccessControl.FileSystemRights]
    $writeMask = [int]($rights::WriteData -bor $rights::AppendData -bor
        $rights::WriteExtendedAttributes -bor $rights::WriteAttributes -bor
        $rights::Delete -bor $rights::DeleteSubdirectoriesAndFiles -bor
        $rights::ChangePermissions -bor $rights::TakeOwnership) -bor 0x50000000
    foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or
            ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly)) {
            continue
        }
        if ($rule.IdentityReference.Value -notin $trusted -and
            ([int]$rule.FileSystemRights -band $writeMask)) {
            throw "Runtime path is writable by $($rule.IdentityReference.Value): $Path"
        }
    }
}

function Assert-ProtectedPathTree([string]$Path) {
    Assert-ProtectedPath $Path
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.PSIsContainer) {
        foreach ($child in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop) {
            Assert-ProtectedPathTree $child.FullName
        }
    }
}

# === Pre-flight checks ===
Write-Step "0. Pre-flight checks"

$requiredFiles = @(
    "$InstallDir\antec-display.ps1",
    "$InstallDir\lhm\LibreHardwareMonitorLib.dll",
    "$InstallDir\lhm\HidSharp.dll"
)
foreach ($f in $requiredFiles) {
    if (-not (Test-Path $f)) {
        Write-Host "[FAIL] Missing required file: $f" -ForegroundColor Red
        Write-Host "       Make sure you extracted all release files." -ForegroundColor Yellow
        exit 1
    }
}
Write-Host "[OK] All required files found" -ForegroundColor Green

$runtimeDir = Join-Path $env:ProgramFiles 'AntecDisplay'
$runtimeLhmDir = Join-Path $runtimeDir 'lhm'
Assert-ProtectedPath $env:ProgramFiles
if (Test-Path -LiteralPath $runtimeDir) {
    Assert-ProtectedPathTree $runtimeDir
}
Write-Host "[OK] Program Files runtime path has protected permissions" -ForegroundColor Green

# Check display device is connected
$displayDev = Get-PnpDevice -InstanceId "*VID_2022*PID_0522*" -Status OK -ErrorAction SilentlyContinue
if (-not $displayDev) {
    Write-Host "[WARN] Antec display device not detected (VID_2022 PID_0522)" -ForegroundColor Yellow
    Write-Host "       Continuing anyway - device may appear later." -ForegroundColor Yellow
} else {
    Write-Host "[OK] Antec display device detected" -ForegroundColor Green
}

# === PawnIO ===
Write-Step "1. PawnIO Driver"
$pawnSvc = Get-Service "PawnIO" -ErrorAction SilentlyContinue
if ($pawnSvc) {
    Write-Host "[OK] PawnIO already installed (Status: $($pawnSvc.Status))" -ForegroundColor Green
    if ($pawnSvc.Status -ne "Running") {
        Write-Host "     Starting service..." -ForegroundColor Yellow
        Start-Service PawnIO
    }
} else {
    $setup = "$InstallDir\PawnIO_setup.exe"
    if (Test-Path $setup) {
        $signature = Get-AuthenticodeSignature -LiteralPath $setup
        $publisher = if ($signature.SignerCertificate) {
            $signature.SignerCertificate.GetNameInfo(
                [Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
        }
        if ($signature.Status -ne 'Valid' -or $publisher -ne 'namazso.eu' -or
            $signature.SignerCertificate.Subject -notmatch '(^|,\s*)O=namazso(,|$)') {
            Write-Host "[FAIL] PawnIO installer must be validly signed by namazso.eu (namazso): $setup" -ForegroundColor Red
            exit 1
        }
        Write-Host "Launching PawnIO installer - click 'Install' / 'Next' to continue" -ForegroundColor Yellow
        $proc = Start-Process -FilePath $setup -Wait -PassThru
        Start-Sleep 3
        $pawnSvc = Get-Service "PawnIO" -ErrorAction SilentlyContinue
        if (-not $pawnSvc) {
            Write-Host "[FAIL] PawnIO installation failed - install manually from $setup" -ForegroundColor Red
            exit 1
        }
        Write-Host "[OK] PawnIO installed successfully" -ForegroundColor Green
    } else {
        Write-Host "[FAIL] PawnIO_setup.exe not found in $InstallDir" -ForegroundColor Red
        Write-Host "       Download from: https://github.com/namazso/PawnIO.Setup/releases" -ForegroundColor Yellow
        exit 1
    }
}

# === Protected runtime ===
# The task runs as SYSTEM, so its script and DLLs must not live in a
# user-writable extraction folder.
Write-Step "2. Copy files to protected runtime"
$sourceDir = (Resolve-Path -LiteralPath $InstallDir).ProviderPath
$existingTask = Get-ScheduledTask -TaskName 'AntecDisplay' -ErrorAction SilentlyContinue
if ($existingTask -and $existingTask.State -eq 'Running') {
    Stop-ScheduledTask -TaskName 'AntecDisplay' -ErrorAction Stop
    Start-Sleep -Seconds 2
}
New-Item -ItemType Directory -Path $runtimeLhmDir -Force | Out-Null
Assert-ProtectedPath $runtimeDir
Assert-ProtectedPath $runtimeLhmDir
if (-not [string]::Equals($sourceDir, $runtimeDir, [StringComparison]::OrdinalIgnoreCase)) {
    Copy-Item -LiteralPath (Join-Path $sourceDir 'antec-display.ps1') -Destination $runtimeDir -Force
    Get-ChildItem -LiteralPath (Join-Path $sourceDir 'lhm') -Force |
        Copy-Item -Destination $runtimeLhmDir -Recurse -Force
}
Assert-ProtectedPathTree $runtimeDir
Write-Host "[OK] Runtime files copied to $runtimeDir" -ForegroundColor Green

# === Scheduled Task ===
Write-Step "3. Create Scheduled Task"
$runtimeScript = [System.Security.SecurityElement]::Escape((Join-Path $runtimeDir 'antec-display.ps1'))
$powershellExe = [System.Security.SecurityElement]::Escape(
    (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'))

$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>Antec Flux Pro Display Driver - Open-source replacement for iUnity</Description>
  </RegistrationInfo>
  <Triggers>
    <BootTrigger>
      <Enabled>true</Enabled>
      <Delay>PT15S</Delay>
    </BootTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <UseUnifiedSchedulingEngine>true</UseUnifiedSchedulingEngine>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>3</Count>
    </RestartOnFailure>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$powershellExe</Command>
      <Arguments>-NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$runtimeScript"</Arguments>
    </Exec>
  </Actions>
</Task>
"@

try {
    Register-ScheduledTask -TaskName 'AntecDisplay' -Xml $xml -Force -ErrorAction Stop | Out-Null
    Write-Host "[OK] Scheduled task 'AntecDisplay' created" -ForegroundColor Green
} catch {
    Write-Host "[FAIL] Could not create scheduled task: $_" -ForegroundColor Red
    exit 1
}

# === Start now ===
Write-Step "4. Starting tool"
$startRequestedAt = Get-Date
schtasks /run /tn "AntecDisplay" | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "[FAIL] Could not start scheduled task 'AntecDisplay'" -ForegroundColor Red
    exit 1
}
Start-Sleep 8

$logPath = Join-Path $runtimeDir 'antec_display.log'
if ((Test-Path -LiteralPath $logPath) -and
    (Get-Item -LiteralPath $logPath).LastWriteTime -ge $startRequestedAt) {
    Write-Host "[OK] Tool is running - last log entries:" -ForegroundColor Green
    Get-Content $logPath -Tail 5 -Encoding UTF8 | ForEach-Object {
        Write-Host "    $_" -ForegroundColor Gray
    }
} else {
    Write-Host "[WARN] Log has not updated since task start - check status with verify.ps1" -ForegroundColor Yellow
}

Write-Step "Installation complete!" "Green"
Write-Host ""
Write-Host "The display should now show CPU and GPU temperatures." -ForegroundColor Green
Write-Host ""
Write-Host "Useful commands:" -ForegroundColor Cyan
Write-Host "  Verify everything works:" -ForegroundColor Gray
Write-Host "    powershell -ExecutionPolicy Bypass -File `"$InstallDir\verify.ps1`""
Write-Host "  View live log:" -ForegroundColor Gray
Write-Host "    Get-Content `"$logPath`" -Tail 20 -Wait -Encoding UTF8"
Write-Host "  Restart tool:" -ForegroundColor Gray
Write-Host "    schtasks /run /tn AntecDisplay"
Write-Host "  Stop tool:" -ForegroundColor Gray
Write-Host "    schtasks /end /tn AntecDisplay"
Write-Host ""
