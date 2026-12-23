# Device compliance baseline for Windows and macOS

One file, [`config/baseline.json`](config/baseline.json), says what a compliant laptop looks like and which ISO/IEC 27001:2022 Annex A control each rule supports. From it this project builds:

- Intune compliance policies for [Windows](policies/compliance-windows.json) and [macOS](policies/compliance-macos.json) (Microsoft Graph format)
- read-only check scripts that report what a device actually has
- a [compliance report](docs/sample-report.md) listing every gap

A [Conditional Access policy](policies/conditional-access-compliant-device.json) requires a compliant device. It ships in **report-only** mode.

## What was and was not run

| | |
|---|---|
| Pester tests (18) | Run, passing |
| Report from fictional sample devices | Run |
| Windows check script | Run on one real Windows 11 laptop, without administrator rights |
| macOS check script | Run in CI on a GitHub-hosted macOS runner, where it read all five values. Not tried on a user's Mac |
| Policies imported into Intune, `-Deploy`, Conditional Access upload | **Not verified**: no tenant |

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
2. `.\Invoke-Baseline.ps1 -Deploy` creates the two compliance policies **unassigned**. Running it twice creates duplicates.
3. Assign them to a test group in Intune.
4. Upload the Conditional Access file under Entra > Conditional Access > Policies > Upload policy file. Before switching it on, exclude an emergency access account.

Intune needs a licence. Microsoft offers a [30-day trial](https://learn.microsoft.com/en-us/intune/fundamentals/free-trial-sign-up) that asks for a payment method.

## Design choices

- A value the script cannot read is **Unknown**, never a pass.
- Firewall and antivirus on Windows are checked locally but are not in the generated Windows policy, which uses the Graph v1.0 properties only.
- Password rules (and the screen lock on macOS) are enforced by Intune and are not checked locally.
- The Windows screen lock check reads the machine inactivity policy and the screen saver. A lock that comes only from sleep settings shows as a gap.
- The ISO mapping shows which control a setting supports. It does not mean the control is fully met.
