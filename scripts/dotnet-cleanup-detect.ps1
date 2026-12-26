# THE Intune Dashboard - .NET cleanup (detection)
# Run as SYSTEM, 64-bit PowerShell, signature check off.
# Exit 1 when a machine has more than one patch of the same .NET major
# for a runtime family (runtime, desktop, ASP.NET, host, hosting).
# Exit 0 when each family + architecture + major has only its newest patch.
# Does not consider .NET Framework, SDKs, or targeting packs.
# Log: C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-DotNetCleanup.log

$ErrorActionPreference = 'Stop'
$LogDir = 'C:\ProgramData\Microsoft\IntuneManagementExtension\Logs'
$LogPath = Join-Path $LogDir 'IntuneDashboard-DotNetCleanup.log'

function Write-NetLog {
    param([string]$Message)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        if ((Test-Path -LiteralPath $LogPath) -and (Get-Item -LiteralPath $LogPath).Length -gt 1MB) {
            Set-Content -LiteralPath $LogPath -Value ("{0} [detect] log rotated" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
        }
        Add-Content -LiteralPath $LogPath -Value ("{0} [detect] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message) -Encoding UTF8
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
            }
        }
    }
    $found
}

$installs = @(Get-DotNetInstalls)
$remove = [System.Collections.Generic.List[object]]::new()
foreach ($group in @($installs | Group-Object Family, Arch, Major)) {
    $newest = ($group.Group | Sort-Object Version -Descending | Select-Object -First 1).Version
    foreach ($old in @($group.Group | Where-Object { $_.Version -lt $newest })) { $remove.Add($old) }
}
if ($remove.Count -eq 0) {
    Write-NetLog ("Nothing to remove. {0} .NET runtime install(s)." -f $installs.Count)
    exit 0
}
Write-NetLog ("Older patches: {0}" -f (($remove | ForEach-Object { $_.Name }) -join '; '))
exit 1
