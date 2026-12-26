# THE Intune Dashboard - .NET cleanup (remediation)
# Run as SYSTEM, 64-bit PowerShell, signature check off.
# Uninstalls every .NET runtime whose major is below 10. Those lines are end
# of support. For .NET 10, uninstalls older patches and leaves the newest of
# each family and architecture. .NET Framework is left installed.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-DotNetCleanup.log

$ErrorActionPreference = 'Stop'
$LogDir = 'C:\ProgramData\Microsoft\IntuneManagementExtension\Logs'
$LogPath = Join-Path $LogDir 'IntuneDashboard-DotNetCleanup.log'

function Write-NetLog {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        if ((Test-Path -LiteralPath $LogPath) -and (Get-Item -LiteralPath $LogPath).Length -gt 1MB) {
            Set-Content -LiteralPath $LogPath -Value ("{0} [remediate] log rotated" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
        }
        Add-Content -LiteralPath $LogPath -Value ("{0} [remediate] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
    } catch {}
}

function Get-DotNetInstalls {
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $found = @()
    foreach ($root in $roots) {
        foreach ($app in @(Get-ItemProperty -Path $root -ErrorAction SilentlyContinue)) {
            $name = [string]$app.DisplayName
            if (-not $name) { continue }
            if ($name -match '\.NET Framework|Targeting Pack|SDK|Templates') { continue }
            $family = $null; $verText = $null; $arch = $null
            if ($name -match '^Microsoft \.NET Runtime - (\d+(?:\.\d+){2,3}) \((x64|x86|arm64)\)$') {
                $family = 'runtime'; $verText = $Matches[1]; $arch = $Matches[2]
            } elseif ($name -match '^Microsoft Windows Desktop Runtime - (\d+(?:\.\d+){2,3}) \((x64|x86|arm64)\)$') {
                $family = 'desktop'; $verText = $Matches[1]; $arch = $Matches[2]
            } elseif ($name -match '^Microsoft ASP\.NET Core Runtime - (\d+(?:\.\d+){2,3}) \((x64|x86|arm64)\)$') {
                $family = 'aspnet'; $verText = $Matches[1]; $arch = $Matches[2]
            } elseif ($name -match '^Microsoft ASP\.NET Core (\d+(?:\.\d+){2,3}) - Shared Framework \((x64|x86|arm64)\)$') {
                $family = 'aspnet'; $verText = $Matches[1]; $arch = $Matches[2]
            } elseif ($name -match '^Microsoft \.NET Host - (\d+(?:\.\d+){2,3}) \((x64|x86|arm64)\)$') {
                $family = 'host'; $verText = $Matches[1]; $arch = $Matches[2]
            } elseif ($name -match '^Microsoft (?:ASP\.NET Core |\.NET )?(\d+(?:\.\d+){2,3}) - Windows Server Hosting$') {
                $family = 'hosting'; $verText = $Matches[1]; $arch = 'x64'
            }
            if (-not $family) { continue }
            try { $ver = [version]$verText } catch { continue }
            $found += [pscustomobject]@{
                Family = $family; Arch = $arch; Major = $ver.Major; Version = $ver; Name = $name
                Quiet = [string]$app.QuietUninstallString; Uninstall = [string]$app.UninstallString
            }
        }
    }
    $found
}

function Invoke-QuietUninstall {
    param($Item)
    $cmd = if ($Item.Quiet) { $Item.Quiet } else { $Item.Uninstall }
    if (-not $cmd) { throw "No uninstall command for $($Item.Name)" }
    if ($cmd -match 'msiexec') {
        if ($cmd -notmatch '(?i)/qn') { $cmd += ' /qn' }
        if ($cmd -notmatch '(?i)norestart') { $cmd += ' /norestart' }
    } else {
        if ($cmd -notmatch '(?i)/quiet') { $cmd += ' /quiet' }
        if ($cmd -notmatch '(?i)norestart') { $cmd += ' /norestart' }
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/c ' + $cmd
    $psi.WindowStyle = 'Hidden'
    $psi.UseShellExecute = $false
    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.WaitForExit()
    return $proc.ExitCode
}

try {
    $installs = @(Get-DotNetInstalls)
    $remove = [System.Collections.Generic.List[object]]::new()
    foreach ($eos in @($installs | Where-Object { $_.Major -lt 10 })) {
        Write-NetLog ("EOS (below 10): {0}" -f $eos.Name)
        $remove.Add($eos)
    }
    foreach ($group in @($installs | Where-Object { $_.Major -ge 10 } | Group-Object Family, Arch, Major)) {
        $newest = $group.Group | Sort-Object Version -Descending | Select-Object -First 1
        Write-NetLog ("Keep {0}" -f $newest.Name)
        foreach ($old in @($group.Group | Where-Object { $_.Version -lt $newest.Version })) { $remove.Add($old) }
    }
    if ($remove.Count -eq 0) {
        Write-NetLog 'Nothing to remove.'
        exit 0
    }
    $failed = 0
    foreach ($item in ($remove | Sort-Object Version)) {
        $code = Invoke-QuietUninstall -Item $item
        if ($code -in 0, 3010, 1641, 1605) {
            Write-NetLog ("Removed {0} (exit {1})" -f $item.Name, $code)
        } else {
            $failed++
            Write-NetLog ("FAILED {0} (exit {1})" -f $item.Name, $code)
        }
    }
    if ($failed) { exit 1 }
    Write-NetLog 'Done.'
    exit 0
} catch {
    Write-NetLog ("FAILED: {0}" -f $_.Exception.Message)
    exit 1
}
