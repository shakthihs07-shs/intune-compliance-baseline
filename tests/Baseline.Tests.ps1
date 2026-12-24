BeforeAll {
    $script:Root = Split-Path $PSScriptRoot
    Import-Module (Join-Path $Root 'src\Baseline.psm1') -Force
    $script:Baseline = Get-Content (Join-Path $Root 'config\baseline.json') -Raw | ConvertFrom-Json
    function Get-Control($platform, $setting) { $Baseline.controls | Where-Object { $_.platform -eq $platform -and $_.setting -eq $setting } }
}

Describe 'Test-Control' {
    It '<setting> with <actual> is <expected>' -ForEach @(
        @{ setting = 'bitLockerEnabled'; actual = $true; expected = 'Pass' }
        @{ setting = 'bitLockerEnabled'; actual = $false; expected = 'Fail' }
        @{ setting = 'bitLockerEnabled'; actual = $null; expected = 'Unknown' }
        @{ setting = 'bitLockerEnabled'; actual = 'False'; expected = 'Unknown' }
        @{ setting = 'osMinimumVersion'; actual = '10.0.26200'; expected = 'Pass' }
        @{ setting = 'osMinimumVersion'; actual = '10.0.9999'; expected = 'Fail' }
        @{ setting = 'osMinimumVersion'; actual = 'garbage'; expected = 'Unknown' }
        @{ setting = 'passwordMinutesOfInactivityBeforeLock'; actual = 15; expected = 'Pass' }
        @{ setting = 'passwordMinutesOfInactivityBeforeLock'; actual = 16; expected = 'Fail' }
        @{ setting = 'passwordMinutesOfInactivityBeforeLock'; actual = 0; expected = 'Fail' }
    ) { Test-Control (Get-Control 'windows' $setting) $actual | Should -Be $expected }
}

Describe 'New-CompliancePolicy' {
    It 'has the right type and exactly one block action for <p>' -ForEach @(@{ p = 'windows' }, @{ p = 'macos' }) {
        $policy = New-CompliancePolicy $Baseline $p
        $policy.'@odata.type' | Should -Match 'CompliancePolicy$'
        @($policy.scheduledActionsForRule[0].scheduledActionConfigurations | Where-Object actionType -eq 'block').Count | Should -Be 1
    }
    It 'leaves out controls Intune does not have on Windows' {
        $policy = New-CompliancePolicy $Baseline 'windows'
        $policy.Contains('antivirusEnabled') | Should -BeFalse
        $policy.bitLockerEnabled | Should -BeTrue
    }
    It 'matches the committed policy file for <p>' -ForEach @(@{ p = 'windows' }, @{ p = 'macos' }) {
        $file = Get-Content (Join-Path $Root "policies\compliance-$p.json") -Raw | ConvertFrom-Json
        $fresh = New-CompliancePolicy $Baseline $p | ConvertTo-Json -Depth 6 | ConvertFrom-Json
        ($file | ConvertTo-Json -Depth 6 -Compress) | Should -Be ($fresh | ConvertTo-Json -Depth 6 -Compress)
    }
}

Describe 'Report' {
    It 'marks a missing fact Unknown and counts the device as not passing' {
        $device = [pscustomobject]@{ device = 'a|b'; platform = 'windows'; facts = [pscustomobject]@{} }
        $results = @(Get-DeviceResult $Baseline $device)
        @($results.Status | Sort-Object -Unique) | Should -Be 'Unknown'
        $report = New-ComplianceReport $results
        $report | Should -Contain '0 of 1 devices pass every locally checked control.'
        ($report -join "`n") | Should -Match 'a\\\|b'
    }
    It 'rejects a file without a known platform' {
        { Get-DeviceResult $Baseline ([pscustomobject]@{ device = 'x'; platform = 'linux' }) } | Should -Throw
    }
}

Describe 'Conditional Access' {
    It 'ships in report-only mode' {
        (Get-Content (Join-Path $Root 'policies\conditional-access-compliant-device.json') -Raw | ConvertFrom-Json).state |
            Should -Be 'enabledForReportingButNotEnforced'
    }
}

Describe 'Windows check' {
    BeforeAll {
        function Read-Posture {
            $file = Join-Path $TestDrive 'pc.json'
            & (Join-Path $Root 'checks\Get-WindowsPosture.ps1') -Name x -OutFile $file 2>$null
            (Get-Content $file -Raw | ConvertFrom-Json).facts
        }
    }
    It 'reports a value it is not allowed to read as unread, not as off' {
        # Same behaviour as Windows without administrator rights: an error that does not stop the script.
        function Get-BitLockerVolume { [CmdletBinding()]param($MountPoint) Write-Error 'Access denied' }
        function Get-MpComputerStatus { [CmdletBinding()]param() }
        function Get-NetFirewallProfile { [CmdletBinding()]param($PolicyStore) }
        $facts = Read-Posture
        $facts.bitLockerEnabled | Should -BeNullOrEmpty
        $facts.bitLockerEnabled | Should -Not -Be $false
        $facts.antivirusEnabled | Should -Not -Be $false
        $facts.firewallEnabled | Should -Not -Be $false
        $facts.firewallEnabled | Should -Not -Be $true
    }
    It 'still reads on and off' {
        function Get-BitLockerVolume { [CmdletBinding()]param($MountPoint) [pscustomobject]@{ ProtectionStatus = 'Off' } }
        function Get-MpComputerStatus { [CmdletBinding()]param() [pscustomobject]@{ RealTimeProtectionEnabled = $true } }
        function Get-NetFirewallProfile { [CmdletBinding()]param($PolicyStore) 'True', 'True', 'False' | ForEach-Object { [pscustomobject]@{ Enabled = $_ } } }
        $facts = Read-Posture
        $facts.bitLockerEnabled | Should -Be $false
        $facts.antivirusEnabled | Should -Be $true
        $facts.firewallEnabled | Should -Be $false
    }
}

Describe 'Publish-CompliancePolicy' {
    BeforeAll {
        # A stand-in for Intune: keeps what it is sent and serves it back in two pages.
        function global:Invoke-MgGraphRequest($Method, $Uri, $Body, $ContentType) {
            if ($Method -eq 'POST') { $p = $Body | ConvertFrom-Json; $h = @{ id = 'new' }; $p.PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value }; $global:Stored += $h; return $h }
            if ($Uri -like '*/new') { $h = $global:Stored[-1].Clone(); if ($global:Tamper) { $h.bitLockerEnabled = $false }; return $h }
            if ($Uri -like '*page2') { return @{ value = $global:Stored } }
            @{ value = @(@{ displayName = 'Something else' }); '@odata.nextLink' = 'https://graph.microsoft.com/page2' }
        }
        $script:Json = New-CompliancePolicy $Baseline 'windows' | ConvertTo-Json -Depth 6
    }
    BeforeEach { $global:Stored = @(); $global:Tamper = $false }
    AfterAll { Remove-Item function:global:Invoke-MgGraphRequest; Remove-Variable Stored, Tamper -Scope Global }
    It 'creates the policy once and skips it the second time' {
        Publish-CompliancePolicy $Json | Should -Match '^Created .* match$'
        Publish-CompliancePolicy $Json | Should -Match '^Skipped'
        $global:Stored.Count | Should -Be 1
    }
    It 'fails when Intune stored something else' {
        $global:Tamper = $true
        { Publish-CompliancePolicy $Json } | Should -Throw '*bitLockerEnabled*'
    }
}

Describe 'Deploy' {
    It 'refuses to run without a tenant' {
        { & (Join-Path $Root 'Invoke-Baseline.ps1') -Deploy } | Should -Throw '*TenantId*'
    }
}
