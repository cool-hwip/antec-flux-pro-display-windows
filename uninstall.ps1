# ============================================================
# uninstall.ps1 - Remove the Antec Display tool from your system
# Does NOT remove PawnIO (it might be used by other tools)
# ============================================================

#Requires -RunAsAdministrator

Write-Host ""
Write-Host "Uninstalling Antec Display tool..." -ForegroundColor Cyan
$runtimeDir = Join-Path $env:ProgramFiles 'AntecDisplay'
$runtimeScriptPattern = [regex]::Escape((Join-Path $runtimeDir 'antec-display.ps1'))

function Assert-NoReparsePoint([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to remove a redirected runtime path: $Path"
    }
    if ($item.PSIsContainer) {
        foreach ($child in Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop) {
            Assert-NoReparsePoint $child.FullName
        }
    }
}

if (Test-Path -LiteralPath $runtimeDir) {
    $programFiles = Get-Item -LiteralPath $env:ProgramFiles -Force -ErrorAction Stop
    if ($programFiles.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing redirected Program Files path: $env:ProgramFiles"
    }
    Assert-NoReparsePoint $runtimeDir
}

# Stop and remove scheduled task
$task = Get-ScheduledTask -TaskName "AntecDisplay" -ErrorAction SilentlyContinue
if ($task) {
    Stop-ScheduledTask -TaskName "AntecDisplay" -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName "AntecDisplay" -Confirm:$false
    Write-Host "[OK] Removed scheduled task 'AntecDisplay'" -ForegroundColor Green
} else {
    Write-Host "[--] Scheduled task 'AntecDisplay' was not present" -ForegroundColor Gray
}

# Kill any running instances
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.CommandLine -match $runtimeScriptPattern) {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        Write-Host "[OK] Killed running instance PID $($_.ProcessId)" -ForegroundColor Green
    }
}

# Remove the protected runtime and its log
if (Test-Path -LiteralPath $runtimeDir) {
    Remove-Item -LiteralPath $runtimeDir -Recurse -Force
    Write-Host "[OK] Removed runtime directory $runtimeDir" -ForegroundColor Green
}

Write-Host ""
Write-Host "Done. The display will go blank on next reboot." -ForegroundColor Cyan
Write-Host ""
Write-Host "Note: PawnIO driver was NOT removed (it may be used by other tools)." -ForegroundColor Yellow
Write-Host "      To remove it manually, use Windows Settings > Apps." -ForegroundColor Yellow
Write-Host ""
