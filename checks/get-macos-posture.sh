#!/bin/sh
# Read-only. Prints this Mac's facts as JSON. Usage: sh get-macos-posture.sh [device-name] > mac.json
name=$(printf '%s' "${1:-$(hostname -s)}" | tr -cd 'A-Za-z0-9._-')

# $1 = command output, $2 = pattern meaning on, $3 = pattern meaning off. Anything else is unknown.
state() {
  if printf '%s' "$1" | grep -qi "$2"; then echo true
  elif printf '%s' "$1" | grep -qi "$3"; then echo false
  else echo null; fi
}

fw=/usr/libexec/ApplicationFirewall/socketfilterfw
version=$(sw_vers -productVersion 2>/dev/null)
case $version in *.*) ;; ?*) version="$version.0" ;; esac

cat <<JSON
{
  "device": "$name",
  "platform": "macos",
  "facts": {
    "storageRequireEncryption": $(state "$(fdesetup status 2>/dev/null)" 'FileVault is On' 'FileVault is Off'),
    "firewallEnabled": $(state "$($fw --getglobalstate 2>/dev/null)" 'is enabled' 'is disabled'),
    "firewallEnableStealthMode": $(state "$($fw --getstealthmode 2>/dev/null)" 'stealth mode is on\|stealth mode enabled' 'stealth mode is off\|stealth mode disabled'),
    "systemIntegrityProtectionEnabled": $(state "$(csrutil status 2>/dev/null)" 'status: enabled' 'status: disabled'),
    "osMinimumVersion": "$version"
  }
}
JSON
