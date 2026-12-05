# Prerequisites & Troubleshooting

This document explains what must be in place for the tool to work,
and how to diagnose problems if it isn't working.

**Quick check:** run `verify.ps1` from the extracted release folder after
installation. Run it as Administrator to inspect the SYSTEM task directly.
The script selects Intel and AMD CPU sensors automatically; no CPU-specific
variables need to be edited.

---

## 1. Hardware

| Requirement | Why | How to check |
|---|---|---|
| Antec display physically connected | Source of the USB device | `Get-PnpDevice -InstanceId "*VID_2022*PID_0522*"` |
| Internal USB hub powered | Device path | Look for "Generic USB Hub" in Device Manager |
| If using SATA-powered hub: SATA cable connected | Powers the hub | If missing, devices on hub disappear |

---

## 2. Software (required)

### 2.1 PawnIO (kernel driver)

**Why:** Reading some Intel and AMD CPU sensors requires privileged hardware
access. PawnIO is the signed kernel driver used by LibreHardwareMonitor for
that access. An administrator PowerShell console is recommended when testing
CPU readings interactively.

**Bundled installer version:** 2.2.0. The original author's Intel Arrow Lake
setup and this fork's Ryzen 7 9800X3D setup used PawnIO 2.2.0. Other versions
and CPU models are not physically verified for this fork.

**Verify:**
```powershell
sc.exe query PawnIO    # Should show STATE: 4 RUNNING
```

The elevated `install.ps1` checks the bundled installer's valid Authenticode
signature and expected `namazso.eu` publisher before launching it if PawnIO
is missing. The installer is from the [official PawnIO.Setup release](https://github.com/namazso/PawnIO.Setup/releases/tag/2.2.0).
Do not run a copy with an invalid or unexpected signature.

### 2.2 LibreHardwareMonitor library

The release archive includes LibreHardwareMonitor 0.9.6 and HidSharp 2.6.4
in the `lhm/` folder. See the license and source links in [README.md](README.md#security-and-bundled-dependencies).
If you accidentally deleted them, re-extract the release ZIP.

### 2.3 GPU driver

With an NVIDIA card present, the script selects its `GPU Core` sensor rather
than an AMD integrated GPU. If there is no NVIDIA card, it checks AMD `GPU Core`.
It does not silently fall back to the AMD integrated GPU if an NVIDIA reading
is missing. With multiple AMD GPUs and no NVIDIA card, it uses the first AMD
GPU reported by LibreHardwareMonitor. Other GPU combinations are not physically
tested for this fork.

For an NVIDIA card, check the driver with:

**Verify:**
```powershell
nvidia-smi
```

If `nvidia-smi` fails, install or repair the NVIDIA driver.

---

## 3. System configuration

### 3.1 Scheduled task

The elevated installer copies the script and DLLs into
`%ProgramFiles%\AntecDisplay`, rejects ordinary-user writable or redirected
runtime paths, then creates a boot task that runs the protected script as
SYSTEM. Installation, upgrades, uninstallation, and direct task inspection
require administrator rights.

**Verify (as administrator):**
```powershell
Get-ScheduledTask -TaskName "AntecDisplay"
(Get-ScheduledTask -TaskName "AntecDisplay").Actions
```

Should show:
- State: Ready or Running
- Principal.UserId: S-1-5-18 (NT AUTHORITY\SYSTEM)
- Action: `powershell.exe` runs `%ProgramFiles%\AntecDisplay\antec-display.ps1`

The installed log is `%ProgramFiles%\AntecDisplay\antec_display.log`.
`verify.ps1` checks the installed runtime and this log. An interactive run
from the extracted folder writes its log beside that script instead.

**Recreate if missing:**
```powershell
cd C:\Tools\antec-display
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

### 3.2 Interactive readings

Stop the installed task before an interactive test so the two processes do not
compete for the display. With PawnIO already installed and running, use an
administrator PowerShell console:

```powershell
schtasks /end /tn AntecDisplay
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\antec-display.ps1 -ShowSensors
```

Compare the printed raw sensor names and temperatures with HWiNFO or another
trusted monitor. Press `Ctrl+C` to stop, then run
`schtasks /run /tn AntecDisplay` to restart the installed task. This test
does not install a driver or register a task.

---

## 4. Conflicts that block the tool

### 4.1 iUnity reinstalled

**Why this breaks things:** iUnity acquires the USB device exclusively, blocking our tool from writing.

**Verify:**
```powershell
Get-Service "Antec iUnity Service" -ErrorAction SilentlyContinue
Get-Process -Name "iunity*" -ErrorAction SilentlyContinue
```

**Fix:** Uninstall iUnity from Windows Settings > Apps.

### 4.2 Other vendor utilities

Some vendor tools (CPUID, AIDA64, OpenHardwareMonitor) load their own kernel drivers that may conflict with PawnIO. Stop them temporarily to test.

---

## 5. Symptoms & diagnoses

| Symptom | Likely cause | Fix |
|---|---|---|
| Display blank | Tool not running or device disconnected | Check USB, task state, then `schtasks /run /tn AntecDisplay` |
| Display shows EE/EE | No valid temperature sensor | Check PawnIO, GPU driver, and `-ShowSensors` output |
| GPU works but CPU is N/A and raw Core (Tctl/Tdie) is 0 | Driver access or CPU sensor support | Check `Get-Service PawnIO`; retry as Administrator; the script skips zero and tries other CPU sensors |
| CPU works but GPU is N/A | NVIDIA `GPU Core` unavailable or no supported AMD sensor | Check GPU driver and `-ShowSensors`; an AMD iGPU is not silently selected over NVIDIA |
| Display works briefly then freezes | iUnity is running in background | Uninstall iUnity |
| `verify.ps1` cannot inspect the task | Not running as Administrator | Re-run as Administrator for direct task checks |

---

## 6. Quick recovery

**Tool not working — restart it:**
```powershell
# As administrator
schtasks /end /tn AntecDisplay
Start-Sleep 2
schtasks /run /tn AntecDisplay
Start-Sleep 5
Get-Content "$env:ProgramFiles\AntecDisplay\antec_display.log" -Tail 5 -Encoding UTF8
```

**CPU temperature stuck at N/A:**
```powershell
# As administrator
Restart-Service PawnIO
schtasks /end /tn AntecDisplay
schtasks /run /tn AntecDisplay
```

**Refresh or upgrade the protected copy:**
```powershell
# As administrator
cd C:\Tools\antec-display
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

For an upgrade, use the extracted folder from the newer release. The installer
replaces the protected runtime and task; an uninstall is not required. Run
the newer `verify.ps1` afterward. `uninstall.ps1` removes the task and
protected runtime but leaves PawnIO installed.

---

## 7. When to file an issue

Open a GitHub issue if:
- `verify.ps1` shows failures you can't fix from PREREQUISITES.md
- The display shows wrong values consistently
- You see new errors in the log that aren't documented here

When filing, include:
1. Output of `verify.ps1`
2. Last 50 lines of the installed log: `Get-Content "$env:ProgramFiles\AntecDisplay\antec_display.log" -Tail 50 -Encoding UTF8`
3. Your CPU model and motherboard
4. Windows version: `winver`

Review logs before posting them publicly; redact user names and local paths.
