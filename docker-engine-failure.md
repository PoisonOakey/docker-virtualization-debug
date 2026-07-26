# Docker Desktop Engine Failure — Debug Report

> Full root-cause analysis of Docker Desktop refusing to start on a Windows host that previously ran VirtualBox-based infrastructure provisioning.

---

## Symptoms

- Docker Desktop stuck indefinitely at **"Starting the Docker Engine..."**
- After WSL distro reset, error changed to: **"Virtualization support not detected"**
- Intel VT-x was confirmed **enabled** in BIOS the entire time

---

## Environment

| Component | Detail |
|---|---|
| **Host** | MSI GF63 (Intel CPU) |
| **OS** | Windows 10/11 |
| **Docker Desktop** | v29.6.1 (WSL2 backend) |
| **Conflicting Software** | VirtualBox 7+ (ZTP Homelab project) |

---

## Debug Timeline

### Phase 1: Initial Diagnosis

**Observation:** Docker Desktop UI showed "Starting the Docker Engine" spinner indefinitely.

**Action:** Checked WSL distro state.
```powershell
wsl -l -v
```
**Result:** `docker-desktop` distro was in a `Stopped` state.

---

### Phase 2: WSL Reset Attempts

**Action:** Killed all Docker processes and reset WSL.
```powershell
Get-Process *docker* | Stop-Process -Force
wsl --shutdown
wsl --update
```
**Result:** Docker Desktop relaunched but engine still failed to start.

---

### Phase 3: Backend Log Analysis

**Action:** Read the Docker backend engine logs.
```powershell
Get-Content "$env:LOCALAPPDATA\Docker\log\host\com.docker.backend.exe.log" -Tail 50
```
**Result:** Logs revealed the engine was spamming `/ping` requests to the WSL VM with `context deadline exceeded` errors for 4+ minutes straight. The WSL VM was completely unresponsive.

Key log entries:
```
[com.docker.backend.exe.enginedependencies] still waiting for init control API to respond after 3m40s
[com.docker.backend.exe.apiproxy] still waiting for the engine to respond to _ping after 3m46s: HTTP 500
```

---

### Phase 4: Nuclear WSL Reset

**Action:** Unregistered the corrupted Docker WSL distros to force a clean rebuild.
```powershell
Get-Process *docker* | Stop-Process -Force
wsl --shutdown
wsl --unregister docker-desktop
wsl --unregister docker-desktop-data
```
**Result:** Docker Desktop relaunched but now showed a new error: **"Virtualization support not detected."**

---

### Phase 5: Virtualization Feature Check

**Action:** Checked system virtualization support.
```powershell
systeminfo | findstr /i "Hyper-V"
```
**Result:** Output was incomplete — only showed `VM Monitor Mode Extensions: Yes`. The critical line `Virtualization Enabled In Firmware: Yes` was missing, confirming that virtualization features were disabled at the OS level.

**Action:** Confirmed Intel VT-x was enabled in BIOS (entered BIOS setup manually).

**Result:** VT-x was enabled. The issue was **not** at the BIOS/firmware level.

---

### Phase 6: Root Cause Identified — Windows Fast Boot

**Root Cause:** Windows Fast Boot (aka Fast Startup / HiberBoot).

When Windows features are modified (e.g., disabling `VirtualMachinePlatform` and `HypervisorPlatform` via the ZTP provisioning script), Fast Boot prevents the changes from being fully applied during a normal "restart." Fast Boot saves a hibernation image of the kernel state, meaning the old (disabled) feature state gets cached and restored on the next boot — even after running `dism.exe` to re-enable the features.

**The Fix (Automated):**

Run the included remediation script as Administrator. It handles everything automatically:
```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
.\Restore-DockerVirtualization.ps1
```

The script will:
1. Re-enable `VirtualMachinePlatform` and `Microsoft-Windows-Subsystem-Linux`
2. Restore `bcdedit` hypervisor launch type to `auto`
3. Disable Windows Fast Boot via registry (`HiberbootEnabled = 0`)
4. Perform a **full shutdown** (not restart) after a 10-second countdown

After shutdown, manually power the machine back on. Docker Desktop should start normally.

**Manual Fix (if you prefer):**
1. Disable Fast Boot: **Control Panel** → **Power Options** → **Choose what the power buttons do** → Uncheck **"Turn on fast startup"**
2. Run in elevated PowerShell:
   ```powershell
   dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
   dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
   ```
3. Full shutdown: `shutdown /s /t 0`
4. Power on manually. Docker Desktop should start normally.

---

## Root Cause Chain

```text
ZTP Script (01-host-prep.ps1)
  │
  ├── Disables: Microsoft-Hyper-V-All
  ├── Disables: HypervisorPlatform
  ├── Disables: VirtualMachinePlatform    ← Docker Desktop needs this
  └── Sets: bcdedit /set hypervisorlaunchtype off
  │
  ▼
User re-enables features via dism.exe and "restarts"
  │
  ▼
Windows Fast Boot restores cached kernel state (features still disabled)
  │
  ▼
Docker Desktop cannot find virtualization support → Engine fails to start
```

---

## Prevention

> [!WARNING]
> **VirtualBox and Docker Desktop (WSL2) cannot coexist on the same Windows host.**
> 
> - VirtualBox requires Hyper-V and VirtualMachinePlatform to be **disabled**.
> - Docker Desktop requires VirtualMachinePlatform to be **enabled**.
> 
> When switching between these tools, always perform a **full shutdown** (not restart) to ensure Windows feature changes are fully applied, bypassing the Fast Boot hibernation cache.

---

## Lessons Learned

1. **Fast Boot is invisible:** It silently prevents OS-level feature changes from taking effect. Always use `shutdown /s /t 0` instead of "Restart" when modifying Windows features.
2. **`systeminfo` is your friend:** The `Hyper-V Requirements` section in `systeminfo` output immediately reveals whether virtualization features are active.
3. **Read the backend logs:** The Docker Desktop UI gives useless error messages. The real diagnostics are in `$env:LOCALAPPDATA\Docker\log\host\com.docker.backend.exe.log`.
