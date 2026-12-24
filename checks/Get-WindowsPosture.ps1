# Read-only. Writes this PC's facts as JSON. Run as administrator to read BitLocker.
param([string]$Name = $env:COMPUTERNAME, [string]$OutFile)
$ErrorActionPreference = 'Stop'

function Read-Fact([scriptblock]$Block) { try { & $Block } catch { $null } }
# A missing value must stay unread: $null -eq 'On' would turn it into a wrong "false".
function Get-Value($Object, [string]$Name) {
    if ($null -eq $Object -or $null -eq $Object.$Name -or '' -eq "$($Object.$Name)") { throw "$Name could not be read" }
    $Object.$Name
}

$facts = [ordered]@{
    bitLockerEnabled                      = Read-Fact { [string](Get-Value (Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop) 'ProtectionStatus') -eq 'On' }
    secureBootEnabled                     = Read-Fact { (Get-Value (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop) 'UEFISecureBootEnabled') -eq 1 }
    osMinimumVersion                      = Read-Fact { (Get-CimInstance Win32_OperatingSystem).Version }
    passwordMinutesOfInactivityBeforeLock = Read-Fact {
        # Machine policy first, then this user's password-protected screen saver. 0 means no automatic lock.
        $machine = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').InactivityTimeoutSecs
        $desk = Get-ItemProperty 'HKCU:\Control Panel\Desktop'
        $seconds = if ($machine) { $machine } elseif ($desk.ScreenSaveActive -eq '1' -and $desk.ScreenSaverIsSecure -eq '1') { [int]$desk.ScreenSaveTimeOut } else { 0 }
        [int][math]::Ceiling($seconds / 60)
    }
    firewallEnabled                       = Read-Fact { $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        if ($profiles.Count -lt 3) { throw 'firewall profiles could not be read' }
        @($profiles | Where-Object { [string](Get-Value $_ 'Enabled') -ne 'True' }).Count -eq 0
    }
    antivirusEnabled                      = Read-Fact { [bool](Get-Value (Get-MpComputerStatus -ErrorAction Stop) 'RealTimeProtectionEnabled') }
}
$json = [ordered]@{ device = $Name; platform = 'windows'; facts = $facts } | ConvertTo-Json
if ($OutFile) { Set-Content $OutFile $json -Encoding UTF8 } else { $json }
