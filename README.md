# Docker Desktop vs VirtualBox — Virtualization Conflict

> Root-cause analysis and automated fix for Docker Desktop failing to start on Windows hosts that have previously run VirtualBox.

---

## 🛑 The Problem

Docker Desktop refuses to start with one of these errors:
- **"Starting the Docker Engine..."** — stuck indefinitely
- **"Virtualization support not detected"** — after resetting WSL

This happens when VirtualBox (or any script that provisions VirtualBox) has previously disabled Windows virtualization features (`VirtualMachinePlatform`, `HypervisorPlatform`) that Docker Desktop requires.

---

## 🧠 Root Cause

```text
VirtualBox Host Prep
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

**The hidden culprit is Windows Fast Boot.** It saves a hibernation image of the kernel state, so a normal "restart" restores the old (disabled) feature state — even after running `dism.exe` to re-enable the features.

---

## ⚡ The Fix

Run the included remediation script as **Administrator**:

```powershell
Set-ExecutionPolicy Bypass -Scope Process -Force
.\Restore-DockerVirtualization.ps1
```

The script automatically:
1. Re-enables `VirtualMachinePlatform` and `Microsoft-Windows-Subsystem-Linux`
2. Restores `bcdedit` hypervisor launch type to `auto`
3. Disables Windows Fast Boot via registry (`HiberbootEnabled = 0`)
4. Performs a **full shutdown** (not restart) after a 10-second countdown

After shutdown, manually power on your machine. Docker Desktop should start normally.

---

## 📂 Repository Structure

```text
.
├── README.md                            # This file
├── Restore-DockerVirtualization.ps1     # One-click automated fix
└── docker-engine-failure.md             # Full debug timeline & log analysis
```

---

## ⚠️ Key Takeaway

> [!WARNING]
> **VirtualBox and Docker Desktop (WSL2) cannot coexist on the same Windows host.**
>
> - VirtualBox requires `VirtualMachinePlatform` to be **disabled**.
> - Docker Desktop requires `VirtualMachinePlatform` to be **enabled**.
>
> When switching between these tools, always perform a **full shutdown** (`shutdown /s /t 0`), never a restart, to bypass the Fast Boot hibernation cache.

## License

[MIT](LICENSE)
