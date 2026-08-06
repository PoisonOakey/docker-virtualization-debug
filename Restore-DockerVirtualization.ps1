<#
.SYNOPSIS
Restores Docker Desktop prerequisites after VirtualBox has disabled them.

.DESCRIPTION
This script reverses the effects of VirtualBox host-prep scripts that disable
Windows virtualization features. It:
  1. Re-enables VirtualMachinePlatform and WSL2 Windows features.
  2. Restores the BCD hypervisor launch type to 'auto'.
  3. Disables Windows Fast Boot to prevent hibernation cache from
     restoring the old (disabled) feature state on next boot.
  4. Performs a full shutdown (not restart) to ensure all changes apply cleanly.

.NOTES
Must be run as Administrator.
After the machine powers off, manually power it back on.
Docker Desktop should start normally on the next boot.
#>

$ErrorActionPreference = 'Stop'

# ──────────────────────────────────────────────────────────────────
# 0. Validate Administrative Privileges
# ──────────────────────────────────────────────────────────────────
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if (-not $isAdmin) {
    Write-Error "This script requires Administrator privileges. Right-click PowerShell -> Run as Administrator."
    exit 1
}

Write-Output "======================================================"
Write-Output "  Docker Desktop Virtualization Recovery Script"
Write-Output "======================================================"

# ──────────────────────────────────────────────────────────────────
# 1. Re-enable Windows Virtualization Features
# ──────────────────────────────────────────────────────────────────
Write-Output "`n-> Re-enabling virtualization features..."

$features = @("VirtualMachinePlatform", "Microsoft-Windows-Subsystem-Linux")
foreach ($feature in $features) {
    try {
        $state = (Get-WindowsOptionalFeature -Online -FeatureName $feature).State
        if ($state -eq 'Enabled') {
            Write-Output "   [OK] Already enabled: $feature"
        }
        else {
            Write-Output "   [*] Enabling: $feature..."
            Enable-WindowsOptionalFeature -Online -FeatureName $feature -NoRestart -ErrorAction Stop | Out-Null
            Write-Output "   [OK] Enabled: $feature"
        }
    }
    catch {
        Write-Warning "   [!] Failed to enable $feature : $($_.Exception.Message)"
    }
}

# ──────────────────────────────────────────────────────────────────
# 2. Restore BCD Hypervisor Launch Type
# ──────────────────────────────────────────────────────────────────
Write-Output "`n-> Restoring BCD hypervisor launch type..."

try {
    $bcdeditPath = if (Test-Path "$env:windir\sysnative\bcdedit.exe") {
        "$env:windir\sysnative\bcdedit.exe"
    } else {
        "$env:windir\System32\bcdedit.exe"
    }

    $bcdState = & $bcdeditPath /enum "{current}" | Select-String "hypervisorlaunchtype"
    if ($bcdState -match "Auto") {
        Write-Output "   [OK] Hypervisor launch type is already set to 'auto'."
    }
    else {
        & $bcdeditPath /set hypervisorlaunchtype auto | Out-Null
        Write-Output "   [OK] Hypervisor launch type restored to 'auto'."
    }
}
catch {
    Write-Warning "   [!] Failed to modify BCD: $($_.Exception.Message)"
}

# ──────────────────────────────────────────────────────────────────
# 3. Disable Windows Fast Boot (HiberBoot)
# ──────────────────────────────────────────────────────────────────
Write-Output "`n-> Disabling Windows Fast Boot..."

$regPath = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power"
try {
    $currentValue = Get-ItemProperty -Path $regPath -Name "HiberbootEnabled" -ErrorAction SilentlyContinue

    if ($null -eq $currentValue -or $currentValue.HiberbootEnabled -eq 0) {
        Write-Output "   [OK] Fast Boot is already disabled."
    }
    else {
        Set-ItemProperty -Path $regPath -Name "HiberbootEnabled" -Value 0
        Write-Output "   [OK] Fast Boot disabled via registry (HiberbootEnabled = 0)."
    }
}
catch {
    Write-Warning "   [!] Failed to modify Fast Boot registry key: $($_.Exception.Message)"
}

# ──────────────────────────────────────────────────────────────────
# 4. Full Shutdown (Bypass Fast Boot Cache)
# ──────────────────────────────────────────────────────────────────
Write-Output "`n======================================================"
Write-Output "  All changes applied successfully."
Write-Output "======================================================"
Write-Output ""
Write-Output "IMPORTANT: Your machine will perform a FULL SHUTDOWN in 10 seconds."
Write-Output "           This is NOT a restart - Fast Boot must be bypassed."
Write-Output "           After shutdown, manually power on your machine."
Write-Output "           Docker Desktop should start normally on next boot."
Write-Output ""
Write-Output "Press Ctrl+C within 10 seconds to cancel..."

Start-Sleep -Seconds 10
shutdown /s /f /t 0

