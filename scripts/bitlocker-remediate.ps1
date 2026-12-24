# THE Intune Dashboard - BitLocker (remediation)
# Run as SYSTEM, 64-bit PowerShell, signature check off.
# Turns on BitLocker for the OS drive when it is off, adds one recovery
# password protector when none exists, and backs that protector up to Entra.
# Does not print the recovery password.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-BitLocker.log

$ErrorActionPreference = 'Stop'
$LogDir = 'C:\ProgramData\Microsoft\IntuneManagementExtension\Logs'
$LogPath = Join-Path $LogDir 'IntuneDashboard-BitLocker.log'
$StampPath = Join-Path $LogDir 'IntuneDashboard-BitLocker.stamp'

function Write-BlLog {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        if ((Test-Path -LiteralPath $LogPath) -and (Get-Item -LiteralPath $LogPath).Length -gt 1MB) {
            Set-Content -LiteralPath $LogPath -Value ("{0} [remediate] log rotated" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
        }
        Add-Content -LiteralPath $LogPath -Value ("{0} [remediate] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
    } catch {}
}

try {
    if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
        Write-BlLog 'BitLocker cmdlets are not on this edition. Nothing to do.'
        exit 0
    }

    $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive
    Write-BlLog ("Start. Mount={0} Status={1} Protection={2}" -f $env:SystemDrive, $vol.VolumeStatus, $vol.ProtectionStatus)

    if ($vol.VolumeStatus -eq 'FullyDecrypted') {
        Enable-BitLocker -MountPoint $env:SystemDrive -EncryptionMethod XtsAes256 -UsedSpaceOnly -TpmProtector -SkipHardwareTest | Out-Null
        Write-BlLog 'Enable-BitLocker started (XtsAes256, used space only, TPM).'
        $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive
    } elseif ($vol.VolumeStatus -eq 'FullyEncrypted' -and $vol.ProtectionStatus -ne 'On') {
        Resume-BitLocker -MountPoint $env:SystemDrive | Out-Null
        Write-BlLog 'Resume-BitLocker. Protection was off on an encrypted volume.'
        $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive
    }

    $recoveries = @($vol.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })
    if ($recoveries.Count -eq 0) {
        Add-BitLockerKeyProtector -MountPoint $env:SystemDrive -RecoveryPasswordProtector | Out-Null
        Write-BlLog 'Added one recovery password protector.'
        $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive
        $recoveries = @($vol.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })
    }
    if ($recoveries.Count -eq 0) { throw 'No recovery password protector after adding one.' }

    foreach ($p in $recoveries) {
        BackupToAAD-BitLockerKeyProtector -MountPoint $env:SystemDrive -KeyProtectorId $p.KeyProtectorId -ErrorAction Stop | Out-Null
        Write-BlLog ("Backed up protector {0} to Entra." -f $p.KeyProtectorId)
    }

    $ids = (@($recoveries | ForEach-Object { $_.KeyProtectorId }) | Sort-Object) -join ','
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    Set-Content -LiteralPath $StampPath -Value $ids -Encoding UTF8
    Write-BlLog ("Done. Escrow stamp written for {0}." -f $ids)
    exit 0
} catch {
    Write-BlLog ("FAILED: {0}" -f $_.Exception.Message)
    exit 1
}
