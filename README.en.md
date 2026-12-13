<h1 align="center">Gemini Membership</h1>

<p align="center">
  Check six Google AI balances from the Windows tray with Edge, on demand or on a schedule.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011-1665C0.png" alt="Windows 10 / 11">
  <img src="https://img.shields.io/badge/PowerShell-5.1%20%2F%207-384D77.png" alt="PowerShell 5.1 / 7">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-087E77.png" alt="MIT License"></a>
</p>

<p align="center">
  <a href="https://github.com/Voss-zeji/Google-AI-Quota-Plugin/releases/tag/v1.0.3">v1.0.3</a> &nbsp; · &nbsp; <a href="README.md">简体中文</a> · <strong>English</strong>
  &nbsp; · &nbsp; <a href="https://github.com/Voss-zeji/Google-AI-Quota-Plugin/archive/refs/tags/v1.0.3.zip">Download v1.0.3 ZIP</a>
  &nbsp; · &nbsp; <a href="#quick-start">Quick start</a>
  &nbsp; · &nbsp; <a href="#connect-edge">Connect Edge</a>
  &nbsp; · &nbsp; <a href="#data-and-privacy">Data and privacy</a>
</p>

<table>
<tr>
<td width="43%" align="center">
<img src="results/preview.en.png" width="350" alt="Gemini Membership overview with fictional data">
</td>
<td valign="middle">

### Overview

Check monthly EECU hours, free storage, asset slots and Colab usage. See when Google last reported usage and when the quota resets.

### History

See a cumulative curve and a continuous heatmap across months. Pick a day or open the latest 100 readings.

### Benefits

Check eligibility dates, plans and credit balances. Update claimed credits from Edge or review a manual import.

### Switch languages

The first launch uses Chinese. Select **English** in the upper right, use the tray menu or press <kbd>Ctrl</kbd> + <kbd>L</kbd>. Select **中文** to switch back. The app remembers your choice.

</td>
</tr>
</table>

## Quick start

Download and extract the ZIP, then open PowerShell in the project root. Use Windows 10 or 11 with `winsqlite3.dll` and Windows PowerShell 5.1 or PowerShell 7 in STA mode. The interface uses Inter and Noto Sans SC when available and falls back to Windows system fonts.

**Run the offline self-check first.** No Google account is required for this step.

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -SelfTest
```

Configure Earth Engine and Colab independently. Launch the desktop app with the command below, then [connect Edge](#connect-edge) for all six checks.

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1
```

**Optional desktop shortcut**  Run the command below from the project root to create a shortcut with the app icon. Restore a minimized window from the taskbar, or reopen it from the tray after clicking ×.

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -CreateShortcut
```

| Action | How to do it |
| --- | --- |
| Update balances | Select **Sync all** in the app or from the tray menu. |
| Keep tracking in the background | Click × to hide the window. Clear **Auto-refresh** to pause scheduled queries. |
| Set the refresh interval | Enter 1–1440 minutes in the footer and press Enter or **Apply**. The default is 120 minutes. Both the interval and enabled state survive restarts. |
| Sign in | Open **Accounts** to check Earth Engine, Colab and browser sign-in options. |
| Reopen or quit | Click the tray icon to reopen. Right-click and choose **Quit** to stop the app. |
| Change the Cloud project | Click the project ID on the Earth Engine card. |
| Find the database | Open **History → Readings** and select **Open SQLite database folder**. |

## Connect Edge

<table><tr>
<td width="42%"><img src="results/accounts.en.png" alt="Example of the four Edge panel results on the Accounts tab"></td>
<td valign="middle">

### Six checks in one click

**Earth Engine** and **Colab** use their existing local Google authorizations. **Gemini, Flow, NotebookLM and Developer Program credits** use the Google account already signed in to Edge. Keep the desktop app and the Edge profile with the extension running.

Choose **Sync all** in the app or tray, or click the extension icon. The footer counts successful checks. **Accounts → Edge sync** lists the four web results. All previews use fictional data.

### Schedule

The app checks once at launch and then follows the interval in the footer, initially 120 minutes. Click × to keep it running in the tray. You can still use Sync all while automatic updates are paused.

</td></tr></table>

1. Verify Colab under **Accounts**. Use the same Google account on all four sites in Edge. For first-time setup, see [Earth Engine](#earth-engine) and [Colab](#colab) below.
2. Quit the previous version from the tray and run this command in the project root. The installer uses the Windows .NET Framework compiler to register a [native messaging host](https://learn.microsoft.com/en-us/microsoft-edge/extensions/developer-guide/native-messaging) for the current user. No administrator rights are needed.

```powershell
powershell.exe -NoProfile -File .\src\install-edge.ps1
```

3. In the signed-in Edge profile, open `edge://extensions`, turn on **Developer mode**, click **Load unpacked** and choose the entire **`src\edge-extension` folder**. Review the permissions. Keep the folder in place and use a single profile. [Microsoft’s guide](https://learn.microsoft.com/en-us/microsoft-edge/extensions/getting-started/extension-sideloading)
4. Open the desktop app. The extension retries a lost local connection every minute. Click its icon to reconnect immediately. Once you see **Edge connected**, select **Sync all** and check for **6/6** in the footer.

Each run opens four temporary background tabs. The extension works only in the tabs it created. Switching to one of these tabs interrupts its check and leaves the tab open. In NotebookLM it opens only **Settings → Usage**. It never claims credits, changes billing settings, generates content or starts a compute session.

| What you see | How to proceed |
| --- | --- |
| Edge offline or a ! badge | Check the app, extension and install folder. Click the extension icon to reconnect. Earth Engine and Colab still work independently. |
| Account mismatch or Check sign-in | Open the sites listed below in the same Edge profile and check the active Google account against Colab. |
| Page unavailable, incomplete data or timeout | Check connectivity and site permissions. If a layout has changed, the app keeps the previous reading. Manual sync is available below. |

To upgrade, quit from the tray, keep `data/`, rerun the installer and select **Reload** in Edge. Before moving the project, unregister the original host with `powershell.exe -NoProfile -File .\src\install-edge.ps1 -Uninstall` and remove the extension in Edge. This leaves your database intact.

## Usage trends and calendar

Choose Earth Engine or Colab under **History**. The first local reading for the selected project or account sets the baseline. The curve shows cumulative observed changes.

The heatmap covers the entire interval from the first recorded day to the latest. Up to two weeks appear as a strip of dates. Longer histories use one column per week, Monday through Sunday, with month and year markers above. The grid adjusts to fit the window. Hover for daily usage or select a day to see its reading and interval counts. **Readings** shows the latest 100 snapshots.

| Service | Method |
| --- | --- |
| Earth Engine | Add increases in EECU hours used within the same quota period. Ignore repeated reports and restart the baseline after a reset or downward correction. |
| Colab | Add decreases in the CU balance. Account top-ups do not count as usage. Expired credits can also reduce the balance. |

Dates follow Beijing time (UTC+8). Intervals crossing midnight count toward the later check. Gaps longer than 24 hours are excluded. Darker cells show higher observed use within each service. The palest shade means zero. White means no comparable readings. Dates outside the recorded range are omitted.

<table><tr>
<td width="50%"><img src="results/activity.en.png" alt="Six months of fictional activity in one heatmap"></td>
<td width="50%"><img src="results/creative.en.png" alt="Sample Flow, Gemini and NotebookLM quotas"></td>
</tr></table>

## Media and research

With Edge connected, choose **Sync all** to update all three cards in **Media & AI**. To review a manual reading, copy the complete usage panel from the site, select **Manual** on the relevant card and confirm the preview. Website links open in your default browser.

| Card | Where to check | What the numbers mean |
| --- | --- | --- |
| [Google Flow](https://flow.google.com/) | Click **View usage** and copy the [Flow activity page](https://one.google.com/ai/activity?utm_source=flow&utm_medium=web&utm_campaign=flow_ai_credits_page). | The balance includes today's remaining Flow credits. Extra AI credits are separate. Video costs depend on generation settings. [Learn more](https://support.google.com/flow/answer/16526234) |
| [Gemini](https://gemini.google.com/app) | Copy the current and weekly sections from [Usage limits](https://gemini.google.com/usage). | Remaining percentages are derived from reported usage. Image, video and music requests use varying amounts of compute. [Learn more](https://support.google.com/gemini/answer/16275805) |
| [NotebookLM / Gemini Notebook](https://notebook.google.com/) | In the top right, open **Settings → Usage** and copy the session and weekly readings. | This service has its own remaining percentages and reset times. [Learn more](https://support.google.com/gemininotebook/answer/17670842) |

The app reads the clipboard only on request and stores parsed values under the linked account. All reset times assume your browser displays UTC+8. Cards flag low balances and prompt you to sync after a Gemini or Notebook reset. The Flow reminder at midnight in Beijing marks a local snapshot as stale. Check the official page for the actual credit reset.

## Sign in and connect

Open **Accounts** to review connection status and masked addresses. The services use separate sessions. The app never reads browser cookies or asks you to type passwords or authorization codes into the dashboard.

- **Earth Engine** uses Google Cloud CLI user ADC. Confirming **Sign in again** replaces the local ADC used by other applications too. If gcloud is missing, use the installation link.
- **Colab** opens the official CLI when you select **Sign in / verify**. It verifies an existing session or prompts you to sign in.
- **Benefits sign-in** under **Edge sync** opens the benefits page in your browser. Check that it uses the same Google account as your linked Colab account.

### Earth Engine

1. Install [Google Cloud CLI](https://cloud.google.com/sdk/docs/install), then configure user Application Default Credentials with `gcloud auth application-default login`. Existing valid ADC can be reused.
2. Choose a project registered for Earth Engine with permission to read Monitoring time series, Service Usage quotas, and Earth Engine assets. Replace the sample project ID below with your own.

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -Project example-cloud-project
```

The app checks `-Project` first, then the first configured project, then the `GOOGLE_CLOUD_PROJECT` environment variable. Monthly usage comes from the latest monthly quota reading in Cloud Monitoring. The quota limit uses the effective Service Usage value when available. Missing values appear as dashes. Monthly quotas for noncommercial projects reset in Pacific Time, and the interface shows Beijing time (UTC+8).

See [Earth Engine noncommercial tiers](https://developers.google.com/earth-engine/guides/noncommercial_tiers) and [Cloud Monitoring quota metrics](https://cloud.google.com/monitoring/alerts/using-quota-metrics) for the official definitions.

### Colab

Install the [official Google Colab CLI](https://github.com/googlecolab/google-colab-cli). This application has been tested on Windows with the `usage` and `whoami` commands in CLI 0.8.1, although Windows is not yet officially supported upstream. The CLI requires Python 3.12 or later. If `colab.exe` is already available on PATH, installation can be skipped. Otherwise, install the CLI in an isolated environment with [uv](https://docs.astral.sh/uv/).

```powershell
$cli = Join-Path $env:LOCALAPPDATA 'GEE-Colab-Quota\cli'
uv venv --python 3.12 $cli
uv pip install --python "$cli\Scripts\python.exe" google-colab-cli==0.8.1
```

Connect your account once.

```powershell
powershell.exe -NoProfile -STA -File .\src\gee-quota.ps1 -ConnectColab
```

Enter the authorization code returned by Google only in the official CLI window. This application does not start a compute runtime. The first connection stores a hashed identifier for the local CLI account in the user configuration. If the signed-in account differs, the current balance remains visible while history writes for the original account are paused.

## Sync claimed credits

1. Open **Benefits → View / claim**. Check the Google account and wait for the monthly credit cards to load. To claim a credit, choose a billing account and confirm on Google.
2. Choose **Sync all** or wait for the next scheduled update. Check the month, balance, expiration date and timestamp. Use [Cloud Billing](https://console.cloud.google.com/billing/credits) for verification.
3. To sync manually, open the [Developer Program benefits page](https://me.developers.google.com/benefits), press <kbd>Ctrl</kbd> + <kbd>A</kbd> followed by <kbd>Ctrl</kbd> + <kbd>C</kbd>, then select **Manual sync** under **Benefits**. Review the preview before saving.

Balances reflect the last successful check. The app supports monthly USD cards in Chinese and English. Each account has one record per month. Unclaimed or expired credits are excluded from the available total. If an applied card has no visible balance, automatic sync preserves the previous reading.

## Alerts and benefits

By default, a low-balance warning appears at **10%** remaining. Eligibility reminders start **90 days** before expiry. Colab warnings use your monthly allowance as the baseline. The current balance can exceed that allowance.

Edit `data/benefits.json` using the [example configuration](benefits.example.json). Before the first connection, you can copy the example to that path. Keep the existing `accountHash` if you already have a configuration. Restart the app after changing the project list.

| Setting | What to enter |
| --- | --- |
| `projects` | Check `id`, `tier`, `hours`, `partnerExpires` and `noncommercialExpires` in [Earth Engine configuration](https://console.cloud.google.com/earth-engine/configuration). Use YYYY-MM-DD dates and `null` for unknown values. |
| Plan details | `plan`, `monthlyCU`, `storageTB`, `monthlySkills`, `monthlyCloudUSD` and `verified` |
| `credits` | Include `month`, `amount`, `expires` and `status` for each credit. |
| Reminders | `warningPercent` sets the balance threshold. `warningDays` sets the expiry notice period. |

Plan details and eligibility dates come from your local settings. Synced credits take priority over manually configured ones. Use [Google Developer Program benefits](https://me.developers.google.com/benefits) to choose a billing account and apply credits to eligible Gemini API, AI Studio, Firebase or Google Maps API usage. Gemini API prepaid accounts require a positive prepaid balance. The app never claims credits or links a billing account for you.

[Credit rules](https://developers.google.com/profile/help/benefits) · [Gemini API billing](https://ai.google.dev/gemini-api/docs/billing)

## Data and privacy

The extension has site access only to `gemini.google.com`, `one.google.com`, `notebook.google.com` and `me.developers.google.com`. It checks the visible account in the page using a per-request hash and returns only quota fields, status and dates. Native messaging relays these results to a Windows named pipe restricted to the current user. The extension requests no cookie, clipboard, browsing history or debugger privileges, and sends no data to third-party services. The desktop app reads the clipboard only when you choose manual import.

| File | Contents |
| --- | --- |
| `data/usage.sqlite3` | `gee_readings` groups readings by project, `colab_readings` by account hash, `creative_usage` holds media and research snapshots, `developer_credits` stores monthly credit balances, and `app_settings` stores the interface language and refresh preferences. |
| `data/edge/` | Locally built relay and native messaging manifest with this installation’s path |
| `data/benefits.json` | Local account identifier, plan details, projects and warning thresholds |
| `data/colab-usage.csv` | Optional legacy history file. Previously imported rows need no further action. |
| `data/gemini-membership.ico` | Local multi-size Windows icon cache. Run `-CreateShortcut` to regenerate it. |

Paths are relative to the project root. Use `-DataDirectory` for an isolated data directory. Git ignores `data/`. The SQLite database contains project IDs and balances without additional encryption. Keep real configurations, databases, credentials, CSV files and account screenshots private.

<details>
<summary><strong>Command-line queries and CSV import</strong></summary>

`-Once` queries Earth Engine and Colab only. `-Credits` and `-CreativeUsage` read saved snapshots. The desktop app coordinates all six checks. Use the latest reading for cumulative usage. Adding snapshots together would double-count usage.

```powershell
& .\src\gee-quota.ps1 -Once
& .\src\gee-quota.ps1 -Credits
& .\src\gee-quota.ps1 -CreativeUsage
& .\src\gee-quota.ps1 -History
& .\src\gee-quota.ps1 -GeeHistory -Project example-cloud-project
& .\src\gee-quota.ps1 -ImportCsv .\data\colab-usage.csv
```

Link the correct Colab account before importing. The CSV columns are `ObservedCST,RemainingCU,CUPerHour,ActiveSessions,Source` with timestamps formatted as `yyyy-MM-dd HH:mm:ss +08:00`. Reimporting the same file does not duplicate rows. Failed imports roll back without changing the source file.

</details>

<details>
<summary><strong>Upgrade from an older version</strong></summary>

Exit the application from the tray first. Move `usage.sqlite3` and `benefits.json` together from the original `%LOCALAPPDATA%\GEE-Colab-Quota` directory into the project's `data/` directory. You can keep an original CSV file as `data/colab-usage.csv`. Records already imported do not need to be imported again. Check and back up any same-named files before moving data. Colab CLI and Google sign-in credentials remain in their existing locations. If you already use the project data directory, restart the app. It will add the settings and credit tables without removing your history.

</details>

<details>
<summary><strong>Run the offline regression tests</strong></summary>

```powershell
powershell.exe -NoProfile -STA -File .\tests\QuotaHistory.Tests.ps1
powershell.exe -NoProfile -STA -File .\tests\EdgeBridge.Tests.ps1
node --test .\tests\edge-extension.test.js
```

The extension tests use Node.js 22 without npm packages. The tests cover Edge messaging, account matching, scheduled updates, panel parsing, credit parsing in both languages, sign-in status, interval settings, language preferences, tray controls, SQLite imports and rollback, project and account isolation, date boundaries and missing values. They make no Google requests.

</details>

## License

[MIT License](LICENSE) · Copyright © 2026 [Voss-zeji](https://github.com/Voss-zeji)
