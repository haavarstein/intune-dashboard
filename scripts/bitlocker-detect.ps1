# THE Intune Dashboard - BitLocker (detection)
# Run as SYSTEM, 64-bit PowerShell, signature check off.
# Exit 0 = encrypted, protection on, recovery password present, and this
# script pair has backed that protector up to Entra.
# Exit 1 = remediation should encrypt and/or escrow.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-BitLocker.log
# The recovery password is never written to the log.

$ErrorActionPreference = 'Stop'
$LogDir = 'C:\ProgramData\Microsoft\IntuneManagementExtension\Logs'
$LogPath = Join-Path $LogDir 'IntuneDashboard-BitLocker.log'
$StampPath = Join-Path $LogDir 'IntuneDashboard-BitLocker.stamp'

function Write-BlLog {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        if ((Test-Path -LiteralPath $LogPath) -and (Get-Item -LiteralPath $LogPath).Length -gt 1MB) {
            Set-Content -LiteralPath $LogPath -Value ("{0} [detect] log rotated" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
        }
        Add-Content -LiteralPath $LogPath -Value ("{0} [detect] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
    } catch {}
}

function Exit-BlDetect {
    param([int]$Code, [string]$Message)
    Write-BlLog $Message
    exit $Code
}

if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
    Exit-BlDetect 0 'BitLocker cmdlets are not on this edition. Nothing to do.'
}

try {
    $vol = Get-BitLockerVolume -MountPoint $env:SystemDrive
} catch {
    Exit-BlDetect 0 ("BitLocker volume not available: {0}" -f $_.Exception.Message)
}

if ($vol.VolumeStatus -in 'EncryptionInProgress', 'DecryptionInProgress') {
    Exit-BlDetect 0 ("Volume status is {0}. Leaving it alone." -f $vol.VolumeStatus)
}

$recoveries = @($vol.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' })
$ids = (@($recoveries | ForEach-Object { $_.KeyProtectorId }) | Sort-Object) -join ','
$healthy = ($vol.ProtectionStatus -eq 'On' -and $vol.VolumeStatus -eq 'FullyEncrypted' -and $ids)
if (-not $healthy) {
    Exit-BlDetect 1 ("Needs remediation. Status={0} Protection={1} RecoveryProtectors={2}" -f $vol.VolumeStatus, $vol.ProtectionStatus, $recoveries.Count)
}

$stamp = ''
if (Test-Path -LiteralPath $StampPath) { $stamp = (Get-Content -LiteralPath $StampPath -Raw).Trim() }
if ($stamp -eq $ids) {
    Exit-BlDetect 0 ("Encrypted and recovery protector escrowed. {0}" -f $ids)
}
Exit-BlDetect 1 'Encrypted with a recovery protector, but it has not been escrowed to Entra by this remediation.'
