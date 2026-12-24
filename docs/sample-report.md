# Device compliance report

1 of 3 devices pass every locally checked control.

| Device | Platform | Pass | Fail | Unknown |
|---|---|---|---|---|
| NL-LT-014 | windows | 6 | 0 | 0 |
| NL-LT-022 | windows | 3 | 2 | 1 |
| NL-MB-007 | macos | 3 | 2 | 0 |

## Gaps

| Device | Control | ISO 27001 | Required | Found | Status |
|---|---|---|---|---|---|
| NL-LT-022 | Disk encryption (BitLocker) | A.8.24 | True | not read | Unknown |
| NL-LT-022 | Supported OS version | A.8.8 | 10.0.26200 | 10.0.22621 | Fail |
| NL-LT-022 | Screen lock after inactivity (minutes) | A.7.7 | 15 | 0 | Fail |
| NL-MB-007 | Application firewall | A.8.20 | True | False | Fail |
| NL-MB-007 | Firewall stealth mode | A.8.20 | True | False | Fail |
