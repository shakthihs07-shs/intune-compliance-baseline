<#
.SYNOPSIS
  Builds the compliance report and the Intune policy files from config/baseline.json.
  Nothing is sent to Microsoft unless -Deploy is given.
#>
param(
    [string]$Devices,
    [string]$Report,
    [switch]$Deploy,
    [string]$TenantId
)
$ErrorActionPreference = 'Stop'
if ($Deploy -and -not $TenantId) { throw '-Deploy needs -TenantId (or its domain), so the policies cannot land in the wrong tenant.' }
# Not in param(): $PSScriptRoot is empty there when Windows PowerShell 5.1 starts a script with -File.
if (-not $Devices) { $Devices = Join-Path $PSScriptRoot 'data\devices' }
if (-not $Report) { $Report = Join-Path $PSScriptRoot 'out\report.md' }
Import-Module (Join-Path $PSScriptRoot 'src\Baseline.psm1') -Force
$baseline = Get-Content (Join-Path $PSScriptRoot 'config\baseline.json') -Raw | ConvertFrom-Json

$policyDir = Join-Path $PSScriptRoot 'policies'
$policies = foreach ($p in 'windows', 'macos') {
    $json = New-CompliancePolicy $baseline $p | ConvertTo-Json -Depth 6
    Set-Content (Join-Path $policyDir "compliance-$p.json") $json -Encoding Ascii
    $json
}

$files = @(Get-ChildItem $Devices -Filter *.json)
if (-not $files) { throw "No device results (*.json) in $Devices" }
$results = foreach ($f in $files) { Get-DeviceResult $baseline (Get-Content $f.FullName -Raw | ConvertFrom-Json) }
New-Item -ItemType Directory -Force (Split-Path $Report) | Out-Null
$text = New-ComplianceReport $results
Set-Content $Report $text -Encoding UTF8
$text

if ($Deploy) {
    # Creates the two policies, unassigned: no device is affected until you assign them in Intune.
    Import-Module Microsoft.Graph.Authentication
    Connect-MgGraph -TenantId $TenantId -Scopes 'DeviceManagementConfiguration.ReadWrite.All' -NoWelcome
    foreach ($json in $policies) { Publish-CompliancePolicy $json }
}
