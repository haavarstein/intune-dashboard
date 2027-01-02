# THE Intune Dashboard

Client-side Microsoft Intune / Entra ops dashboard for MSPs and admins. Runs in the browser only — no backend. Sign in with Microsoft Graph (MSAL); optional Claude/OpenRouter or xAI Grok for log and error analysis.

🔗 **Live:** [haavarstein.github.io/intune-dashboard](https://haavarstein.github.io/intune-dashboard/)  
🔒 **Security:** [SECURITY.md](SECURITY.md)  
📘 **Full feature reference:** [docs/FEATURES.md](docs/FEATURES.md) (detailed tabs, endpoints, edge cases)

---

## What you get

| Tab | Purpose |
|-----|---------|
| **Local** | Visualize uninstall registry from CSV or Intune Collect diagnostics `.reg` files |
| **Intune** | Live tenant: 23 sub-tabs (apps, hardware, MAA, Autopilot, BitLocker, Secure Boot, posture, Defender views, metering, MCP activity, …) |
| **Analyze** | Drop IME / AgentExecutor / MSI logs → AI triage (optional API key) |
| **Settings** | MSP customer list, approvers, metering script IDs, Claude/OpenRouter or xAI Grok key |

**Intune sub-tabs (22):** Overview · Installed · Approvals · Failed Install · Required Install · Required Uninstall · Software Metering · Remediation · Hardware · Disk Space · App Versions · Autopilot · BitLocker · **Secure Boot** · Management Health · Assignments · Posture · Vulnerabilities (P2/E5) · Drift & Compliance (P2/E5) · Soft-Deleted · Stale Users (P1) · AI Agents (P2/E5)

Highlights that fill portal gaps: failed-install session-noise verdicts, search by Intune app id (the GUID from a Defender or Sentinel block), an Intune scan that rates each fix from 1 to 10 and exports a colored customer PDF, MAA queue + email notifications, management-certificate health, Secure Boot on/off from DHA, BitLocker key-escrow gaps plus a one-click proactive remediation, with Windows 365 Cloud PCs left out of the BitLocker-off count, compliance + Conditional Access posture audit, app version sprawl cleanup, software metering via Proactive Remediation, Autopilot v1/v2 counts, orphan delete, and Device Link CSV upload.

---

## Quick start

### Local tab
1. Export uninstall data (PowerShell snippet in [docs/FEATURES.md](docs/FEATURES.md#exporting-the-registry-for-the-local-tab), or Intune **Collect diagnostics** `.reg` files).
2. Open the [live dashboard](https://haavarstein.github.io/intune-dashboard/) → **Local**.
3. Drop `.csv` or `.reg` files. Search, sort, copy uninstall strings.

### Intune tab
1. **Sign in with Microsoft** (popup → multi-tenant `login.microsoftonline.com/common`).
2. Consent to the read scopes (listed below). Write scopes are requested only when you use a write action.
3. **Overview** loads first; open any other sub-tab as needed.

### Analyze tab
1. Settings → pick **Claude** or **Grok**, then paste the matching key (stored in browser `localStorage`; switching provider or leaving a key field saves immediately).
   - Claude: Anthropic (`sk-ant-…`) or OpenRouter (`sk-or-v1-…`). Prefer Haiku for cost/speed.
   - Grok: xAI key from [console.x.ai](https://console.x.ai) (`xai-…`) — this is the Grok API at `api.x.ai`, not Twitter/X developer.x.com. Prefer Grok 4.3. An `xai-` key in either field uses Grok even if the picker still says Claude.
2. Drop log files → **Analyze**.

### Local development
Do **not** open `index.html` as `file://` (MSAL redirect fails). From the repo root:

```bash
python -m http.server 8080
# open http://localhost:8080/
```

---

## Connecting to Intune

Pre-registered multi-tenant public client (MSAL.js). Tokens stay in **`sessionStorage`**. Customer list / API key use **`localStorage`** (no refresh tokens persisted across browser restarts).

### Read scopes (sign-in)

| Scope | Used for |
|-------|----------|
| `DeviceManagementManagedDevices.Read.All` | Devices, hardware, disk, cert health, … |
| `DeviceManagementApps.Read.All` | Apps, install reports, audit history |
| `DeviceManagementScripts.Read.All` | Remediations, PowerShell scripts |
| `DeviceManagementConfiguration.Read.All` | Policies, MAA queue list, update profiles |
| `DeviceManagementServiceConfig.Read.All` | Autopilot |
| `Group.Read.All` | Assignment group names |
| `User.Read` | Signed-in display name |
| `User.Read.All` + `AuditLog.Read.All` | Stale users (`signInActivity`) |
| `ThreatHunting.Read.All` | Defender KQL (Vulnerabilities, Drift, AI agents) — needs P2/E5 + security role |
| `BitlockerKey.ReadBasic.All` | BitLocker key **metadata only** (no recovery material) |
| `Device.Read.All` | Entra devices (hygiene / Autopilot duplicates / soft-delete list) |

### Optional scopes (just-in-time / Grant button)

| Scope | Used for |
|-------|----------|
| `Policy.Read.All` | **Posture** Conditional Access section only — not requested at sign-in; Grant on the tab |
| `https://api.loganalytics.io/Data.Read` | **MCP Activity** — read `MicrosoftGraphActivityLogs` in a Log Analytics workspace. Not a Graph scope. Asked the first time that tab queries. The account also needs the **Log Analytics Reader** role on the workspace |

### Write scopes (just-in-time)

Requested only on first use of the matching action:

| Scope | Action |
|-------|--------|
| `DeviceManagementApps.ReadWrite.All` | Delete apps; MAA approve/reject/complete (apps) |
| `Mail.Send` | MAA notification emails from your mailbox |
| `DeviceManagementScripts.ReadWrite.All` | Auto-deploy metering / AI scan / BitLocker / .NET cleanup / IME check-in scripts |
| `Directory.AccessAsUser.All` | Restore soft-deleted Entra devices |
| `User.RevokeSessions.All` / `User.EnableDisableAccount.All` | Stale users actions |
| `DeviceManagementManagedDevices.PrivilegedOperations.All` | On-demand IME check-in |
| `DeviceManagementManagedDevices.ReadWrite.All` | Device delete/wipe; complete device MAA; Autopilot Device Link collect-diagnostics |
| `DeviceManagementServiceConfig.ReadWrite.All` | Delete orphan Autopilot registrations; upload a Device Link CSV to Autopilot v2 |
| `DeviceManagementRBAC.ReadWrite.All` / `DeviceManagementConfiguration.ReadWrite.All` | Complete certain MAA create/update requests |

Stricter tenants may need admin consent for write scopes. This site does not download a Win32 `.intunewin`. App Versions links to [IntuneWin Downloader 0.6.127](https://github.com/call4cloud-code/Intunewin-Downloader-Public/raw/main/0.6.127.zip): unzip it anywhere and run `IntuneWinDownloader.WinUI.exe` on an enrolled PC. Full endpoint list and edge cases: [docs/FEATURES.md](docs/FEATURES.md#connecting-to-intune).

---

## Multi-customer (MSP)

In **Settings → Customers**, add short codes (e.g. `ACME`), login email, optional approvers and metering script GUIDs. With **2+** customers, a code-only dropdown appears in the auth bar (screenshot-safe). Switching uses MSAL `loginHint` / cached accounts; no tokens stored for the list. Details: [docs/FEATURES.md](docs/FEATURES.md#multi-customer-msp-workflow).

---

## Optional AI

- **Claude (Anthropic or OpenRouter)** or **Grok (xAI)** in Settings; pick the provider, then the model. Haiku 4.5 is the Claude default; Grok 4.3 is the xAI default (Grok 4.6 is the escalate option).
- Used for error-code analysis and log triage; keys never sent to Microsoft Graph.
- xAI keys: [console.x.ai](https://console.x.ai) → `https://api.x.ai` (not Twitter/X developer.x.com).
- Prefer a **spend-capped** key. See [SECURITY.md](SECURITY.md).

---

## Scripts

Proactive Remediation collectors (software metering, AI agent scan, IME required-app check-in) live under [`scripts/`](scripts/) with deploy steps in [`scripts/README.md`](scripts/README.md). Third-party notices: [`scripts/THIRD_PARTY_NOTICES.md`](scripts/THIRD_PARTY_NOTICES.md).

---

## Tech

| Piece | Location |
|-------|----------|
| UI + tab logic | `index.html` |
| Styles | `css/dashboard.css` |
| MSAL config + read scopes | `js/msal-config.js` |
| Graph helpers | `js/graph.js` |
| Collectors | `scripts/*.ps1` |

No build step. MSAL + PapaParse from CDN. Static hosting (GitHub Pages).

### Scale notes (large tenants)

There is no hard device cap, but Graph rate limits and browser work still matter:

| Surface | Behavior |
|---------|----------|
| **Pagination** | Collection GETs use `$top=999` when the caller does not set `$top` (fewer pages). |
| **Access tokens** | Read-scope tokens are cached until near expiry so thousands of GETs do not each call MSAL. |
| **Hardware** | Device list + storage/OS render first; RAM is filled with concurrency 25 and a progress line. **✕ Cancel** aborts paging/RAM mid-walk (keeps partial data). Refresh / tenant switch also abandons in-flight work. |
| **Hardware slim mode** | Settings → **Large tenants** → skip RAM backfill entirely (list still loads). |
| **Assignments** | Nine policy endpoints load in parallel with **per-endpoint progress** in the status line; **✕ Cancel** stops the index. |
| **Installed apps** | Slim `$select` + assignment id expand; progress while paging. Zero-install tile still pages the install-summary report. |
| **Failed → by error** | Per-app install-status reports run with concurrency 8. |
| **Overview** | Slim device `$select` only (no RAM fan-out). |
| **Cache** | Sub-tab Graph results stay in memory until Refresh or tenant switch; tokens in `sessionStorage`; customers/API key/scale toggles in `localStorage`. In-app notes under Settings. |

Expect multi-minute Hardware RAM backfill on fleets of several thousand devices; the table is usable before that finishes. Use Cancel or slim mode when you only need storage/OS.

---

## Contributing / docs map

| Doc | Content |
|-----|---------|
| [README.md](README.md) | Overview, quick start, scopes (this file) |
| [docs/FEATURES.md](docs/FEATURES.md) | Full tab-by-tab reference, Graph calls, registry export snippet |
| [SECURITY.md](SECURITY.md) | Data flow, storage, reporting vulnerabilities |
| [scripts/README.md](scripts/README.md) | Deploy metering / AI scan / IME check-in |
| [tasks/todo.md](tasks/todo.md) | Active backlog |
| [CLAUDE.md](CLAUDE.md) | Agent coding rules for this repo |

---

## Acknowledgements

Vendored remediations and licenses: [`scripts/THIRD_PARTY_NOTICES.md`](scripts/THIRD_PARTY_NOTICES.md).  
IME Required App Check-in: [Rudy Ooms / Call4Cloud](https://github.com/call4cloud-code/Required-App-Checkin-public) (MIT).

## License

MIT — see [LICENSE](LICENSE).
