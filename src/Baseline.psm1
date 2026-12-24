# One baseline file drives both the Intune policies and the compliance report.
$ErrorActionPreference = 'Stop'

function New-CompliancePolicy($Baseline, [ValidateSet('windows', 'macos')]$Platform) {
    $type = @{ windows = 'windows10CompliancePolicy'; macos = 'macOSCompliancePolicy' }[$Platform]
    $policy = [ordered]@{
        '@odata.type' = "#microsoft.graph.$type"
        displayName   = "Baseline - $Platform"
        description   = 'Generated from config/baseline.json'
    }
    foreach ($c in $Baseline.controls) {
        if ($c.platform -eq $Platform -and $c.intune) { $policy[$c.setting] = $c.value }
    }
    # Graph wants exactly one "block" action on a per-platform compliance policy.
    $policy.scheduledActionsForRule = @(@{
            ruleName                      = 'PasswordRequired'
            scheduledActionConfigurations = @(@{ actionType = 'block'; gracePeriodHours = [int]$Baseline.gracePeriodHours })
        })
    $policy
}

# Pass, Fail or Unknown. A fact the device could not read is never a pass.
function Test-Control($Control, $Actual) {
    if ($null -eq $Actual) { return 'Unknown' }
    switch ($Control.setting) {
        'osMinimumVersion' {
            $have = $null
            if (-not [version]::TryParse([string]$Actual, [ref]$have)) { return 'Unknown' }
            $ok = $have -ge [version]$Control.value
        }
        'passwordMinutesOfInactivityBeforeLock' {
            if ($Actual -isnot [int] -and $Actual -isnot [long]) { return 'Unknown' }
            $ok = $Actual -gt 0 -and $Actual -le $Control.value
        }
        default {
            if ($Actual -isnot [bool]) { return 'Unknown' }
            $ok = $Actual -eq $Control.value
        }
    }
    if ($ok) { 'Pass' } else { 'Fail' }
}

function Get-DeviceResult($Baseline, $Device) {
    if (-not $Device.device -or $Device.platform -notin 'windows', 'macos') {
        throw "Device file needs 'device' and a 'platform' of windows or macos."
    }
    foreach ($c in $Baseline.controls) {
        if ($c.platform -ne $Device.platform -or -not $c.local) { continue }
        $actual = $Device.facts.($c.setting)
        [pscustomobject]@{
            Device = $Device.device; Platform = $Device.platform; Control = $c.title; Iso = $c.iso
            Required = $c.value; Actual = $actual; Status = Test-Control $c $actual
        }
    }
}

function ConvertTo-Cell($Value) {
    if ($null -eq $Value) { return 'not read' }
    ([string]$Value) -replace '[\r\n]+', ' ' -replace '\|', '\|' -replace '<', '&lt;'
}

function New-ComplianceReport($Results) {
    $devices = @($Results | Group-Object Device)
    $bad = @($devices | Where-Object { $_.Group.Status -ne 'Pass' })
    $lines = @(
        '# Device compliance report', ''
        "$($devices.Count - $bad.Count) of $($devices.Count) devices pass every locally checked control.", ''
        '| Device | Platform | Pass | Fail | Unknown |', '|---|---|---|---|---|'
    )
    foreach ($d in $devices) {
        $n = @{}
        foreach ($s in 'Pass', 'Fail', 'Unknown') { $n[$s] = @($d.Group | Where-Object Status -eq $s).Count }
        $lines += "| $(ConvertTo-Cell $d.Name) | $($d.Group[0].Platform) | $($n.Pass) | $($n.Fail) | $($n.Unknown) |"
    }
    $lines += '', '## Gaps', '', '| Device | Control | ISO 27001 | Required | Found | Status |', '|---|---|---|---|---|---|'
    foreach ($r in $Results | Where-Object Status -ne 'Pass') {
        $lines += "| $(ConvertTo-Cell $r.Device) | $($r.Control) | $($r.Iso) | $($r.Required) | $(ConvertTo-Cell $r.Actual) | $($r.Status) |"
    }
    $lines
}

# Creates the policy unless one with that name exists, then reads it back and compares every setting.
function Publish-CompliancePolicy([string]$Json) {
    $uri = 'https://graph.microsoft.com/v1.0/deviceManagement/deviceCompliancePolicies'
    $want = $Json | ConvertFrom-Json
    $next = $uri
    while ($next) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $next
        if (@($page.value | Where-Object { $_.displayName -eq $want.displayName })) { return "Skipped $($want.displayName): it already exists" }
        $next = $page.'@odata.nextLink'
    }
    $id = (Invoke-MgGraphRequest -Method POST -Uri $uri -Body $Json -ContentType 'application/json').id
    $have = Invoke-MgGraphRequest -Method GET -Uri "$uri/$id"
    $wrong = foreach ($p in $want.PSObject.Properties | Where-Object Name -ne 'scheduledActionsForRule') {
        if ($have.($p.Name) -ne $p.Value) { $p.Name }
    }
    if ($wrong) { throw "Intune stored $($want.displayName) ($id) with different values for: $($wrong -join ', ')" }
    "Created $($want.displayName) ($id), unassigned; stored settings match"
}

Export-ModuleMember -Function Publish-CompliancePolicy, New-CompliancePolicy, Test-Control, Get-DeviceResult, New-ComplianceReport
