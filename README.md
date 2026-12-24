# Device compliance baseline for Windows and macOS

[![CI](https://github.com/shakthihs07-shs/intune-compliance-baseline/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/shakthihs07-shs/intune-compliance-baseline/actions/workflows/ci.yml)

**[Sample gap report](docs/sample-report.md)** · **[Portfolio](https://shakthihs07-shs.github.io/)**

<img src="docs/preview.png" alt="Sample compliance result: 1 of 3 devices passes every check" width="560">

*Summary of real output from the tool, on fictional sample data.*

One file, [`config/baseline.json`](config/baseline.json), says what a compliant laptop looks like and which ISO/IEC 27001:2022 Annex A control each rule supports. From it this project builds:

- Intune compliance policies for [Windows](policies/compliance-windows.json) and [macOS](policies/compliance-macos.json) (Microsoft Graph format)
- read-only check scripts that report what a device actually has
- a [compliance report](docs/sample-report.md) listing every gap

A [Conditional Access policy](policies/conditional-access-compliant-device.json) requires a compliant device. It ships in **report-only** mode.

## What was and was not run

| | |
|---|---|
| Pester tests (23) | Run, passing |
| Policy files against Microsoft Graph's published v1.0 definitions (`tests/check_graph_schema.py`) | Run in CI: every name, type and allowed value is valid |
| Report from fictional sample devices | Run |
| Windows check script | Run on one real Windows 11 laptop, without administrator rights |
| macOS check script | Run in CI on a GitHub-hosted macOS runner, where it read all five values. Not tried on a user's Mac |
| `-Deploy` | Tested against a stand-in for Intune only |
| Policies imported into Intune, Conditional Access upload, an enrolled device | **Not verified**: needs an Intune licence |

## Try it (no tenant needed)

```powershell
powershell -ExecutionPolicy Bypass -File .\Invoke-Baseline.ps1
```

Check your own device. Results go to `results/` and `out/`, which git ignores.

```powershell
New-Item -ItemType Directory -Force results; .\checks\Get-WindowsPosture.ps1 -OutFile results\pc.json; .\Invoke-Baseline.ps1 -Devices results
```

On a Mac: `sh checks/get-macos-posture.sh > results/mac.json`

## With a tenant

1. `Install-Module Microsoft.Graph.Authentication -Scope CurrentUser`
2. `.\Invoke-Baseline.ps1 -Deploy -TenantId <tenant>` creates the two compliance policies **unassigned**, then reads them back and compares every setting. A policy that already exists is skipped, not updated.
3. Assign them to a test group in Intune.
4. Upload the Conditional Access file under Entra > Conditional Access > Policies > Upload policy file. Before switching it on, exclude an emergency access account.

Intune needs a licence. Microsoft offers a [30-day trial](https://learn.microsoft.com/en-us/intune/fundamentals/free-trial-sign-up) that asks for a payment method.

## Design choices

- A value the script cannot read is **Unknown**, never a pass and never a fail. BitLocker needs administrator rights to read.
- The minimum Windows version is 25H2, because support for 24H2 on Home and Pro ended in October 2026. Enterprise and Education have longer support, so adjust it to your edition.
- Firewall and antivirus on Windows are checked locally but are not in the generated Windows policy, which uses the Graph v1.0 properties only.
- Password rules (and the screen lock on macOS) are enforced by Intune and are not checked locally.
- The Windows screen lock check reads the machine inactivity policy and the screen saver. A lock that comes only from sleep settings shows as a gap.
- The ISO mapping shows which control a setting supports. It does not mean the control is fully met.
