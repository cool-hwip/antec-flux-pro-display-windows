# Antec Flux Pro Display Driver for Windows (travisyo fork)

Open-source replacement for **Antec iUnity** that drives the side-panel
display ("Vortex View Screen") on Antec Flux Pro and Vortex View 360 cases.

This fork builds on [motiop's original PowerShell project](https://github.com/motiop/antec-flux-pro-display-windows).
It keeps the same lightweight script and installation approach while improving
temperature selection, diagnostics, and installer security.

> Tired of iUnity freezing every few hours? **You're not alone.** This tool
> replaces it with a small PowerShell script. No background bloat,
> no random "Connection Error" popups, no unexplained freezes.

![Display showing CPU and GPU temperatures](images/display.png)

---

## Improvements in this fork

- Automatically selects useful AMD Ryzen or Intel CPU temperature sensors;
  **no manual CPU-specific variable changes are needed**.
- Prefers a dedicated NVIDIA GPU over an AMD integrated GPU and fixes the
  temperature digit encoding reported in [upstream issue #2](https://github.com/motiop/antec-flux-pro-display-windows/issues/2).
- Prints selected sensor names and raw readings with `-ShowSensors` for comparison
  with another monitor.
- Copies the SYSTEM task's script and DLLs into a protected Program Files folder,
  checks its permissions, validates the bundled PawnIO installer's expected
  publisher before launching it, and avoids a writable temporary task file.

The hardware changes are also proposed to upstream in [PR #3](https://github.com/motiop/antec-flux-pro-display-windows/pull/3).

---

## Why this exists

Antec's official iUnity software has well-documented stability issues:

- The `iUnityService` process freezes after a few hours of operation
- Display goes blank while the service still appears "Running"
- iUnity GUI shows `Connection Error` and "Restart" button often fails to fix it
- Process uses 200+ MB of RAM as an Electron app

This tool is a clean replacement that does **only** what's needed:

- Reads CPU and GPU temperatures
- Sends them to the display every second over USB HID
- Runs as a Windows Scheduled Task (boots automatically, ~10 MB RAM)
- Logs activity to a small file you can tail

---

## Compatibility

**Physically tested configurations:**

| Tester | Case and display | CPU and motherboard | GPU | OS |
|---|---|---|---|---|
| Original author | Antec Flux Pro (Vortex View Screen) | Intel Core Ultra 9 285K, ASUS ProArt Z890-CREATOR WIFI | NVIDIA RTX 5070 | Windows 11 Pro |
| This fork | Antec FLUX Pro | AMD Ryzen 7 9800X3D, Gigabyte B850 AORUS ELITE WIFI7 | NVIDIA GeForce RTX 3090 | Windows 11 |

The fork's CPU/GPU selection and display output were tested on the AMD system.
The final combined release, including the latest installer and verification
changes, still needs an end-to-end physical retest.

**Expected, but not physically tested for this fork:** other Intel and Ryzen
CPUs supported by LibreHardwareMonitor and PawnIO, AMD-only GPUs with a valid
`GPU Core` sensor, and other displays using USB VID `0x2022` PID `0x0522`
(including the Antec Vortex 360 AIO). Intel integrated GPU monitoring is not
implemented.

If you have different hardware and it works (or doesn't), please open an issue
or pull request to update this list.

---

## Installation

### 1. Download and check the release

Download the versioned ZIP and its `.sha256` file from this fork's
[Releases page](../../releases). Compare the SHA-256 value with:

```powershell
Get-FileHash .\antec-flux-pro-display-windows-*.zip -Algorithm SHA256
```

Extract the ZIP to a folder you control, such as `C:\Tools\antec-display\`.
Keep the extracted folder for upgrades, verification, or uninstallation.

### 2. Run the installer as administrator

Open **Windows PowerShell 5.1 as Administrator**, then run:

```powershell
cd C:\Tools\antec-display
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

The installer will:
1. Check the required files and the Program Files installation path.
2. If PawnIO is missing, validate the bundled installer's signature and
   `namazso.eu` publisher before asking you to install it.
3. Copy the script and bundled `lhm` files to `%ProgramFiles%\AntecDisplay`;
   reject writable or redirected runtime paths.
4. Register a boot task that runs the protected copy as SYSTEM, then start it.

Administrator rights are required to install, upgrade, or uninstall. The
installed task runs without a user sign-in. The default installed log is
`%ProgramFiles%\AntecDisplay\antec_display.log`.

### 3. Verify it's working

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\verify.ps1
```

`verify.ps1` checks the protected runtime, task, driver, recent log, and
temperature readings. A warning can mean a sensor is temporarily unavailable;
see [PREREQUISITES.md](PREREQUISITES.md) for diagnosis.

### Upgrade

Download and extract the newer ZIP, then run its `install.ps1` as Administrator.
The installer stops the old task, refreshes the protected copy, and registers
the task again. Run the newer `verify.ps1` afterward. PawnIO is retained when
already installed. Stop an interactive script before upgrading so it does not
compete for the display.

### Uninstall

From the extracted folder, run `uninstall.ps1` as Administrator. It removes
the scheduled task, protected runtime, and installed log. It leaves the PawnIO
driver and your extracted release folder in place.

---

## Interactive sensor validation

If PawnIO is already installed and running, you can test the display directly
from the extracted folder in an administrator PowerShell console without
running `install.ps1` or creating a scheduled task:

```powershell
cd C:\Tools\antec-display
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\antec-display.ps1 -ShowSensors
```

The console prints the selected CPU and GPU hardware and sensor names, with
their unrounded LibreHardwareMonitor readings on every poll. For example:

```text
CPU AMD Ryzen 7 9800X3D / Core (Tctl/Tdie): 56.9 C | GPU NVIDIA GeForce RTX 3090 / GPU Core: 46 C
```

Compare those sensor names and readings with HWiNFO or another monitor while
watching the display. The display shows one decimal place, so its value may
round the raw console reading. Press `Ctrl+C` to stop the interactive run.
If a scheduled `AntecDisplay` task is running, stop it first with
`schtasks /end /tn AntecDisplay` from an administrator console; restart it with
`schtasks /run /tn AntecDisplay` after the test. Close iUnity too so only one
program writes to the USB display. CPU readings need an already installed
and running PawnIO service; this command does not install it.
If the console shows `Core (Tctl/Tdie): 0 C (unavailable for display)`
and `CPU: N/A`, check `Get-Service PawnIO` and confirm that PowerShell is
running as administrator. The script leaves zero off the display because it
is not a valid CPU temperature. If the driver is running and an elevated run
still returns zero, capture the log and CPU sensor output for diagnosis.

---

## Automatic sensor selection

The script uses LibreHardwareMonitor sensor names at runtime. Users do not
need to edit variables for Intel or AMD CPUs.

| Reading | Selection order and fallback |
|---|---|
| CPU | First valid `Core (Tctl/Tdie)`, `Core (Tdie)`, `CPU Package`, then `Core Max`. Ryzen normally uses a die/control sensor; Intel normally uses `CPU Package`. A zero, missing, or implausible reading is skipped. If none is valid, the display receives `EE`. |
| GPU | If an NVIDIA GPU is present, use its valid `GPU Core` sensor. Otherwise use an AMD GPU's `GPU Core`. An unavailable NVIDIA reading does not silently switch to an AMD integrated GPU; it displays `EE`. |

With multiple AMD GPUs and no NVIDIA GPU, the first AMD GPU reported by
LibreHardwareMonitor is used; a dedicated AMD card is not explicitly preferred
over an AMD integrated GPU. This configuration has not been physically tested.

Readings must be above 0 and at most 125 °C. For display output, each valid
reading is rounded once to a tenth and limited to 99.9 °C before the digits
are encoded. This avoids the digit-by-digit rounding error in
[upstream issue #2](https://github.com/motiop/antec-flux-pro-display-windows/issues/2).
`-ShowSensors` prints the selected hardware, sensor names, and raw readings.
Motherboard and memory monitoring are disabled because this script displays
only CPU and GPU temperatures.

## How it works

The Antec Vortex View Screen is a USB HID device that accepts a 12-byte packet:

```
[0x55, 0xAA, 0x01, 0x01, 0x06,
 cpu_tens, cpu_ones, cpu_tenths,
 gpu_tens, gpu_ones, gpu_tenths,
 checksum]   # wrapping byte sum of the previous 11 bytes
```

We send one of these every second. That's it.

CPU and GPU readings come from
[LibreHardwareMonitorLib](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor).
CPU access can require [PawnIO](https://github.com/namazso/PawnIO);
NVIDIA GPU readings use the NVIDIA driver through the library. The selected
CPU and GPU sensors are recorded in the log.

The protocol was reverse-engineered by [@nishtahir](https://github.com/nishtahir/antec-flux-pro-display)
for Linux. This project is the Windows counterpart.

---

## Configuration

The script accepts optional parameters for an interactive run:

```powershell
.\antec-display.ps1 `
    -PollSeconds 1 `                              # How often to send updates
    -LhmPath ".\lhm" `                           # Path to LibreHardwareMonitor DLLs
    -LogPath ".\antec_display.log" `             # Optional log file override
    -ShowSensors                                  # Print raw sensor readings
```

By default, DLLs and the log are beside the running script. The installed
SYSTEM task runs the protected copy under `%ProgramFiles%\AntecDisplay`, so its
log is `%ProgramFiles%\AntecDisplay\antec_display.log`. An interactive run from
the extracted folder writes `antec_display.log` there instead. `verify.ps1`
checks the installed log.

To change the poll interval permanently, edit the scheduled task arguments
(`Task Scheduler > AntecDisplay > Properties > Actions`) or edit the source
`antec-display.ps1` and re-run `install.ps1` to refresh the protected copy.

---

## Useful commands

```powershell
# Installed task log
Get-Content "$env:ProgramFiles\AntecDisplay\antec_display.log" -Tail 20 -Wait -Encoding UTF8

# Restart the tool
schtasks /run /tn AntecDisplay

# Stop the tool
schtasks /end /tn AntecDisplay

# Run prerequisites check from the extracted folder
.\verify.ps1

# Uninstall (does NOT remove PawnIO)
.\uninstall.ps1
```

---

## Troubleshooting

See [PREREQUISITES.md](PREREQUISITES.md) for a complete checklist of what
needs to be in place and how to diagnose common problems. `CPU: N/A` with a
raw `Core (Tctl/Tdie)` reading of zero usually calls for checking administrator
rights and the PawnIO service. A visible AMD integrated GPU does not imply
that its temperature will be used when an NVIDIA GPU is present.

---

## Security and bundled dependencies

The installer checks that ordinary users cannot modify the Program Files
runtime before registering a SYSTEM task. It rejects redirected runtime
paths and verifies both the Authenticode status and expected `namazso.eu`
publisher of the bundled PawnIO installer when the driver must be installed.
The task is registered directly, without a predictable temporary XML file.
See [SECURITY.md](SECURITY.md) for private issue reporting.

| Bundled component | Version in this fork | License and source |
|---|---|---|
| `LibreHardwareMonitorLib.dll` and `lhm/` package | 0.9.6 | [MPL-2.0](licenses/LibreHardwareMonitor-MPL-2.0.txt), [third-party notices](licenses/LibreHardwareMonitor-THIRD-PARTY-NOTICES.txt), [source release](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/tag/v0.9.6) |
| `HidSharp.dll` | 2.6.4 | [Apache-2.0](licenses/HidSharp-Apache-2.0.txt), [NOTICE](licenses/HidSharp-NOTICE.txt), [source](https://github.com/IntergatedCircuits/HidSharp/tree/2.6.4) |
| `PawnIO_setup.exe` | 2.2.0 | Signed by `namazso.eu`; driver [GPL-2.0-or-later](licenses/PawnIO-GPL-2.0.txt) with an [interface exception](licenses/PawnIO-LICENSE-EXCEPTION.txt), [driver source](https://github.com/namazso/PawnIO/tree/2.2.0), [official installer release](https://github.com/namazso/PawnIO.Setup/releases/tag/2.2.0) |

The original project's own PowerShell code remains MIT-licensed. Bundled
third-party files retain their own licenses and notices. The `lhm/` directory
contains additional files from the LibreHardwareMonitor package; its upstream
third-party notices identify their separate terms.

---

## What this tool does NOT do

- **Custom layouts / fonts / colors:** the display has fixed firmware that
  shows two values side by side. Anything richer (the layouts iUnity offered)
  uses a different USB protocol that hasn't been reverse-engineered yet.
- **Fan control:** AIO pumps and case fans are typically wired to the
  motherboard's fan headers. Use BIOS / fan-control software for those.
- **RGB control:** if your case fans have RGB, that's a separate
  controller (Aura, iCUE, etc.).

If you want to extend the tool to display additional values like RAM or
storage temperatures, the protocol header byte (`0x06`) might support
additional modes — but in our testing, it didn't change anything.
PRs welcome if you find different modes that work.

---

## Related projects

If this PowerShell approach isn't what you want, there are other options:

- **[nishtahir/antec-flux-pro-display](https://github.com/nishtahir/antec-flux-pro-display)** —
  Linux daemon written in Rust. The original project that documented the USB
  protocol; this Windows port wouldn't exist without it.
- **[shroudedhorizon/antec-flux-pro-display-lightweight](https://github.com/shroudedhorizon/antec-flux-pro-display-lightweight)** —
  Windows alternative written in C# as a system-tray app. Same sensor stack
  (LibreHardwareMonitor + PawnIO), different deployment model (compiled `.exe`
  in user session vs. our PowerShell script running as SYSTEM at boot).

### Why this project vs. the others?

Pick this one if you:
- Prefer a transparent, hackable script you can read and modify in seconds
- Want it to run as a background service from boot (no tray icon, no user login required)
- Like having a built-in `verify.ps1` that runs 15 checks to diagnose problems

Pick `shroudedhorizon`'s if you:
- Prefer a compiled binary you just double-click
- Want a system-tray indicator
- Don't need / want to read the source

Both related projects list GPL-3.0 licenses; they are credited here, and their
source code is not bundled in this fork.

## Credits

- **[@nishtahir](https://github.com/nishtahir)** — reverse-engineered the
  USB protocol for the Linux project that made this possible
- **[LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor)**
  team — sensor library
- **[PawnIO](https://github.com/namazso/PawnIO)** by @namazso — signed
  kernel driver
- **[HidSharp](https://github.com/IntergatedCircuits/HidSharp)** — .NET HID library

---

## License

The original PowerShell project and this fork use the [MIT license](LICENSE).
Bundled software has the separate terms listed above and in `licenses/`.

---

## Disclaimer

This is an **unofficial** community tool. Not affiliated with, endorsed by,
or supported by Antec or Brilltek. Use at your own risk. The tool talks
to your hardware via signed kernel drivers (PawnIO) — same as official
sensor utilities — but if anything breaks, you get to keep both pieces.
