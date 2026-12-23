# Read-only. Writes this PC's facts as JSON. Run as administrator to read BitLocker.
param([string]$Name = $env:COMPUTERNAME, [string]$OutFile)
$ErrorActionPreference = 'Stop'

function Read-Fact([scriptblock]$Block) { try { & $Block } catch { $null } }

$facts = [ordered]@{
    bitLockerEnabled                      = Read-Fact { [string](Get-BitLockerVolume -MountPoint $env:SystemDrive).ProtectionStatus -eq 'On' }
    secureBootEnabled                     = Read-Fact { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State').UEFISecureBootEnabled -eq 1 }
    osMinimumVersion                      = Read-Fact { (Get-CimInstance Win32_OperatingSystem).Version }
    passwordMinutesOfInactivityBeforeLock = Read-Fact {
        # Machine policy first, then this user's password-protected screen saver. 0 means no automatic lock.
        $machine = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').InactivityTimeoutSecs
        $desk = Get-ItemProperty 'HKCU:\Control Panel\Desktop'
        $seconds = if ($machine) { $machine } elseif ($desk.ScreenSaveActive -eq '1' -and $desk.ScreenSaverIsSecure -eq '1') { [int]$desk.ScreenSaveTimeOut } else { 0 }
        [int][math]::Ceiling($seconds / 60)
    }
    firewallEnabled                       = Read-Fact { @(Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { "$($_.Enabled)" -ne 'True' }).Count -eq 0 }
    antivirusEnabled                      = Read-Fact { [bool](Get-MpComputerStatus).RealTimeProtectionEnabled }
}
$json = [ordered]@{ device = $Name; platform = 'windows'; facts = $facts } | ConvertTo-Json
if ($OutFile) { Set-Content $OutFile $json -Encoding UTF8 } else { $json }
