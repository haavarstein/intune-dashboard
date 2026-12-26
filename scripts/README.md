# Proactive Remediation scripts

## BitLocker

`bitlocker-detect.ps1` and `bitlocker-remediate.ps1` are the pair behind **BitLocker → ⚡ Deploy remediation**. Deploy from the dashboard. Both run as SYSTEM. The device log is `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-BitLocker.log`. The recovery password is not logged. After a successful escrow the detection script stays quiet while `IntuneDashboard-BitLocker.stamp` in that same folder lists the current recovery protector id. Delete the stamp to force another backup to Entra.

## .NET cleanup

`dotnet-cleanup-detect.ps1` and `dotnet-cleanup-remediate.ps1` are the pair behind **Drift & Compliance → ⚡ Clean up .NET**. On each PC they keep the newest patch of each .NET major, separately for the runtime, the Windows Desktop Runtime, ASP.NET Core, the host, and the hosting bundle, and for x64, x86, and arm64. .NET Framework, SDKs, and targeting packs are not uninstalled. A newer major does not remove an older major. The log is `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-DotNetCleanup.log`.

## Software Metering — collection script

PowerShell detection script for THE Intune Dashboard's Software Metering sub-tab. Reports per-user application last-execution data on Windows devices, agentless, via Microsoft's existing Intune Management Extension.

## What it does

1. Walks the **BAM (Background Activity Moderator)** registry per user SID for last-execution timestamps of every executable.
2. Enumerates installed apps from `HKLM\...\Uninstall` (32-bit and 64-bit) and maps BAM exe paths to their parent app via `InstallLocation` prefix match.
3. Reduces to `(app, userInitial) → mostRecentLastRun`. Computes `daysSinceUse`.
4. Adds rows for **installed-but-never-launched** apps (`daysSinceUse = -1`) — the strongest reclaim-license signal.
5. Sorts by reclaim value (never-launched first, then idle-descending), serializes to a compact pipe-separated format, gzip+base64-encodes it, and writes the result to stdout on a single line.
6. Always exits 0. If anything fails, writes `v1|error|<message>` (uncompressed, well under 2 KB) instead.
7. Appends a structured log line per checkpoint to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-SoftwareMetering.log` (alongside IME's own logs), auto-rotating at 1 MB. Counts only — no exe paths or usernames — so the log leaks nothing the wire payload doesn't already. Inspect on a real device for live debugging:
   ```
   Get-Content 'C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-SoftwareMetering.log' -Tail 20
   ```
   Typical successful run:
   ```
   2026-05-28 03:01:14 [INFO] === Run started · schema v1 · PS 5.1.19041.4291 · OS 10.0.22631.0 ===
   2026-05-28 03:01:14 [INFO] Drive map: 2 entries
   2026-05-28 03:01:15 [INFO] Installed apps with InstallLocation: 142
   2026-05-28 03:01:16 [INFO] BAM entries: 1247 total · 612 mapped to installed apps · 3 user initial(s)
   2026-05-28 03:01:16 [INFO] Rows built: 87 launched · 55 never-launched · 4 dropped (>180 days old)
   2026-05-28 03:01:16 [INFO] Payload: 142 rows · 1816 bytes base64-gzip (cap 1950)
   2026-05-28 03:01:16 [INFO] === Run completed ===
   ```

## What it does NOT collect

- No window titles
- No document names or URLs
- No file paths
- No usernames — only the first initial of the username
- No exact timestamps in the wire format — only `daysSinceUse` (integer)
- No CPU / network / memory usage data
- Only executables matched to an installed app via ARP `InstallLocation` are reported. Stand-alone exes, OS components, dev tools run from `\bin\` folders, etc. are skipped.

The dashboard surfaces all of this further reduced (aggregates to "days since last use" on hover, never exact timestamps).

## Deploying to Intune

1. **Intune admin center** → **Devices** → **Scripts and remediations** → **Add** → **Windows**.
2. Name: `THE Intune Dashboard - Software Metering`. Description: copy from this README's "What it does / does not collect."
3. **Detection script file**: upload `software-metering-detect.ps1`.
4. **Remediation script file**: leave **empty**. This is a detection-only deployment — there's nothing to remediate.
5. **Run this script using the logged-on credentials**: **No** (run as SYSTEM).
6. **Enforce script signature check**: **No** (script is unsigned).
7. **Run script in 64-bit PowerShell**: **Yes**. Required — 32-bit PowerShell can't read the 64-bit registry hive where ARP and BAM live without WOW64 redirection workarounds.
8. **Assign** to your device group. Recommended: a pilot group (10–50 devices) first.
9. **Schedule**: **Daily**. Hourly is overkill (BAM data doesn't move that fast); run-once leaves you with stale snapshots.
10. After creation, **copy the script's GUID** from the URL (`…/intune/…/scriptPolicyId/<GUID>/…`). You'll paste this into the dashboard's Settings → Customers row.

## Configuring the dashboard

In THE Intune Dashboard:
- **Settings** → **Customers** → click your customer's row.
- Paste the script GUID into **Metering script ID**.
- Save.
- Switch to that customer, open the **Intune** tab → **Software Metering** sub-tab.

If no script ID is set, the sub-tab shows an empty-state with a link back to Settings.

## Output format

The script writes a single base64-encoded line on success. After base64-decode → gunzip you get:

```
v1|<UTC ISO timestamp>
app|publisher|ver|userInitial|daysSinceUse
Microsoft Visual Studio Code|Microsoft Corporation|1.96.2|t|0
Adobe Acrobat Reader|Adobe Inc.|24.2|t|92
Visio|Microsoft Corporation|16.0.18000|?|-1
...
```

- `userInitial` is one lowercase character (first letter of username), or `?` for never-launched / unresolvable.
- `daysSinceUse = -1` means installed but never launched (or BAM has no record).
- If the snapshot was truncated to fit the byte budget, the header line includes a `truncated=KofN` suffix: `v1|...|truncated=80of200`.

Error sentinel (not base64):

```
v1|error|<short message>
```

The dashboard detects errors by checking if the raw output starts with `v1|error|` before attempting base64-decode.

## Byte budget

Output is capped at **1950 bytes** by the script (conservative target under Intune's ~2 KB cap on `preRemediationDetectionScriptOutput`). After gzip, realistic device data fits roughly **70–100 launched-app rows + never-launched rows**. When a device exceeds the cap, the script drops rows from the tail of the reclaim-value sort — i.e., it drops actively-used rows first to preserve the idle/never-launched signal that drives the reclaim use case.

Truncation is visible via the `truncated=KofN` header flag — the dashboard surfaces a per-device "partial snapshot" footnote when present.

If your tenant's actual Intune capture limit turns out to be higher than 2 KB (some sources suggest 4–8 KB in newer Intune), bump `$MaxOutputBytes` in the script. Check by looking at the `preRemediationDetectionScriptOutput` length on real `deviceRunStates` after the script has been deployed for a day.

## Testing locally before deploying

The script reads `HKLM\SYSTEM\CurrentControlSet\Services\bam\State\UserSettings`, which requires **SYSTEM** privileges. Running it as a regular user (or even as a local admin) returns the error sentinel:

```
v1|error|Exception calling "OpenSubKey" with "1" argument(s): "Requested registry access is not allowed."
```

To test the real path on a dev machine, run it as SYSTEM via a one-shot scheduled task **from an elevated PowerShell**:

```powershell
$script = 'C:\path\to\software-metering-detect.ps1'
$out    = "$env:TEMP\metering-test.txt"
Remove-Item $out -Force -ErrorAction SilentlyContinue
$action    = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument "/c powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" > `"$out`""
$principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName 'MeteringLocalTest' -Action $action -Principal $principal -Force | Out-Null
Start-ScheduledTask -TaskName 'MeteringLocalTest'
Start-Sleep -Seconds 5
Get-Content $out
Unregister-ScheduledTask -TaskName 'MeteringLocalTest' -Confirm:$false
```

To decode the base64 output for inspection:

```powershell
$b64 = Get-Content $out -Raw
$bytes = [System.Convert]::FromBase64String($b64.Trim())
$ms = New-Object System.IO.MemoryStream(,$bytes)
$gz = New-Object System.IO.Compression.GZipStream($ms, [System.IO.Compression.CompressionMode]::Decompress)
$sr = New-Object System.IO.StreamReader($gz)
$sr.ReadToEnd()
```

Or, via PsExec (if Sysinternals installed): `PsExec64.exe -s -i powershell.exe -File software-metering-detect.ps1`.

## Limitations

- **Windows only.** BAM is a Windows kernel service; macOS / iOS / Android have no agentless equivalent.
- **Apps without `InstallLocation` in ARP are invisible.** Many MSI-only deployments (some Office variants, internal LOB MSIs) don't set this. Workaround: re-author the MSI with an `INSTALLDIR` property, or accept the blind spot.
- **BAM resets on Windows feature updates.** A device that just took a feature update will report most apps as never-launched until they're opened again. Mitigation: the dashboard surfaces "median snapshot age" — sudden mass shifts in never-launched counts after a Patch Tuesday week are a known false-positive pattern.
- **Roaming / multi-user devices**: BAM is per-SID; the script aggregates per-user-initial. Two users whose names start with the same letter collapse into one row (acceptable noise for the use case; preserves privacy).
- **Apps installed but launched only via custom shortcuts to a different exe** may fail the prefix match. Edge case; usually fine.

## Versioning

Schema header is `v1`. If the row format changes, bump to `v2` and the dashboard rejects older payloads with a "device running outdated metering script" badge. Deploy a new script with the new version, retire the old one.

---

# IME Required App Check-in — remediation scripts

`ime-required-app-checkin-detect.ps1` (detection) and `ime-required-app-checkin-remediate.ps1` (remediation) are vendored verbatim from Rudy Ooms / Call4Cloud's [Required-App-Checkin](https://github.com/call4cloud-code/Required-App-Checkin-public) repo. The dashboard uses them as an **on-demand, device-targeted** tool — not a scheduled or group-assigned Proactive Remediation rollout.

## What it does

The remediation calls the Intune Management Extension's internal `IStatusService.CheckInAsync(Guid)` on the local StatusService named pipe (`net.pipe://localhost/IntuneManagementExtension/StatusService/`). This starts the **required + available apps check-in path** that normally only runs when a user clicks *Settings → Sync* in Company Portal — cutting the well-known ~60-minute wait for required Win32 apps after Autopilot or a fresh assignment. It does **not** restart the IME service and does **not** use `intunemanagementextension://syncapp` (both are weaker). The detection script returns non-compliant (exit 1) on purpose so the remediation always runs; both scripts hide their console window.

## Required Intune configuration (the dashboard sets these for you on auto-create)

| Setting | Value |
| --- | --- |
| Run this script using the logged-on credentials | **Yes** |
| Run script in 64-bit PowerShell | **Yes** |
| Enforce script signature check | **No** (unless you sign the scripts yourself) |
| Assignment | **None** — created unassigned; run on-demand per device |

> **Logged-on user is mandatory.** Running as SYSTEM fails with *"IME cannot resolve the user ID for the caller"* — the StatusService pipe is per-user. A user must be signed in to the device for a check-in to take effect.
>
> **On-demand is not queued.** Per Microsoft, the **Run remediation** on-demand action requires the device to be online and reachable via Intune + **Windows Push (WNS)** at the moment it's sent — it is *not* held for offline devices. An unreachable device returns **404 ResourceNotFound**; force a device sync and retry. Only one on-demand run can be in flight per device at a time.

## How the dashboard uses it (on-demand only)

There's no API to push an arbitrary script to a single device ad-hoc, so on-demand always references an *existing* remediation by ID. The dashboard therefore:

1. **Auto-creates the remediation once, unassigned**, the first time you run a check-in in a tenant — it reads both `.ps1` files from this folder, base64-encodes them into one `deviceHealthScript` (`detectionScriptContent` + `remediationScriptContent`) with the settings above, and stores the resulting script ID **and a content fingerprint** against the active customer. Idempotent: if a same-named script already exists it's reused. Needs **DeviceManagementScripts.ReadWrite.All** (requested just-in-time).
   - **Self-updating + self-healing:** the fingerprint is a hash of the local script content. Before every run the dashboard verifies the stored remediation still exists in Intune — if you deleted it manually it's **recreated**; if you edited either `.ps1` it's `PATCH`ed in place (drift detection); if it's unchanged it's used as-is. No manual delete/recreate needed.
2. **Runs it on the device of your choice** via `POST /deviceManagement/managedDevices/{id}/initiateOnDemandProactiveRemediation` with the script's `scriptPolicyId` — the same on-demand path as *Run remediation* in the Intune portal. Needs **DeviceManagementManagedDevices.PrivilegedOperations.All** (requested just-in-time) and an Intune Administrator role.

You pick the device either from the search box on the **Remediation** sub-tab or with the **⚡ Check-in** button on any row in the **Hardware** or **Failed Install** tabs (on the **Management health** tab it lives inside the per-device Health Assessment panel). The created remediation carries no assignment and no schedule — it exists solely as the vehicle for these per-device runs.

## Verifying a run on the device

Because the remediation runs as the **logged-on user**, it logs to that user's profile (the only location reliably writable from a non-elevated user token — `%ProgramData%\...\IntuneManagementExtension\Logs` is SYSTEM-owned and silently denies the user). Check it **on the device, signed in as that user**:

```powershell
Get-Content "$env:LOCALAPPDATA\IMERequiredAppCheckinRemediation\Logs\IMERequiredAppCheckin_*.log" -Tail 30
```

Or paste this into File Explorer's address bar:

```
%LOCALAPPDATA%\IMERequiredAppCheckinRemediation\Logs
```

A new `IMERequiredAppCheckin_<timestamp>.log` per run records whether the `IStatusService.CheckInAsync` call succeeded. Note: the remediation will always report **"With issues"** in Intune — the detection script exits 1 by design so the remediation runs every time, so the post-remediation re-detection never reports compliant. That's expected; the log (or a required app installing faster) is the real success signal.

This tool is unofficial and not supported by Microsoft.

---

# AI Agent Scan — detection script

PowerShell detection script (`ai-agent-detect.ps1`) for THE Intune Dashboard's **AI agents** sub-tab. Hunts locally installed AI agents (shadow-AI inventory) on Windows devices, agentless, until Microsoft Defender's agent-discovery preview is enabled by default — at which point the dashboard's native Defender sources take over automatically.

## What it does

1. Runs as SYSTEM, so it sweeps **every user profile** under `C:\Users\*` plus machine-wide locations.
2. Checks seven detection channels against a catalog of known agents (Claude Code, Codex CLI, Gemini CLI, GitHub Copilot CLI, Grok Build — WinGet `xAI.GrokBuild` + `~/.grok` + process `grok`, community Grok CLIs via npm, Claude/ChatGPT/Ollama/LM Studio/Poe desktop apps, Cursor, Windsurf, Cline, Roo Code, Continue, Aider, OpenCode, OpenClaw — npm global + `~/.openclaw`, Hermes Agent — `~/.hermes` + `%LOCALAPPDATA%\hermes` incl. desktop `Hermes.exe` version):
   - **winget** — `%LOCALAPPDATA%\Microsoft\WinGet\Packages\<id>_*` (catches user-profile installs like `Anthropic.ClaudeCode`)
   - **arp** — machine-wide `HKLM\...\Uninstall` entries
   - **desktop** — `%LOCALAPPDATA%\Programs\<app>`
   - **npm** — `%APPDATA%\npm\node_modules\@anthropic-ai\claude-code` etc.
   - **vscode** — `<profile>\.vscode\extensions\<publisher>.<ext>-*`
   - **config** — agent config dirs (`.claude`, `.codex`, `.gemini`, `.ollama`, …) that survive even if the binary moved
   - **process** — running processes at scan time (catches portable installs)
3. Dedupes to one row per `(agent, user)`; the strongest channel wins, `daysAgo` keeps the oldest artifact as the install-date proxy.
4. Serializes `agent|vendor|ver|user|via|daysAgo`, gzip+base64-encodes, writes to stdout (≤ ~2 KB). Always exits 0; on failure writes `v1|error|<message>`.
5. Logs per-run progress to `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneDashboard-AiAgentScan.log` (auto-rotating at 1 MB).

## What it does NOT collect

- No prompts, conversations, file contents, document names, or URLs
- No usage data — install presence only
- Unlike the metering script, the **profile username is transmitted** (this is a security inventory; knowing *who* runs an agent is the point). Stated in the script header and the Intune description.

## Deploying

**Easiest:** Intune tab → **AI agents** sub-tab → empty state → **⚡ Deploy AI Agent Scan…** — same auto-deploy wizard as Software Metering (create + assign + daily schedule, MAA-aware, idempotent on name collision). Requires `DeviceManagementScripts.ReadWrite.All` just-in-time.

**Manual:** Intune admin center → Devices → Scripts and remediations → Add → Windows. Name it exactly `THE Intune Dashboard - AI Agent Scan` (the dashboard self-links by display name — no GUID paste needed), detection script = `ai-agent-detect.ps1`, no remediation script, run as SYSTEM, 64-bit PowerShell, no signature check, assign + schedule Daily.

This tool is unofficial and not supported by Microsoft.
