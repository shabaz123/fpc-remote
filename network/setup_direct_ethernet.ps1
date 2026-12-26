# Run in an Administrator PowerShell, with the dedicated USB Ethernet adapter
# plugged DIRECTLY into the FPC. Never run against the normal LAN/Wi-Fi NIC.
param([Parameter(Mandatory=$true)][int]$InterfaceIndex)
$ErrorActionPreference = 'Stop'
$adapter = @(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -eq $InterfaceIndex })
if ($adapter.Count -ne 1) { throw 'Select exactly one physical adapter by its interface index.' }
$nic = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
    $_.Supports([Net.NetworkInformation.NetworkInterfaceComponent]::IPv4) -and $_.GetIPProperties().GetIPv4Properties().Index -eq $InterfaceIndex
})
if ($nic.Count -ne 1 -or [int]$nic[0].NetworkInterfaceType -notin @(6,62,69,117)) { throw 'Not an Ethernet adapter.' }
if ($adapter[0].Status -ne 'Up') { throw 'Connect the dedicated cable first.' }
if (@(Get-NetIPConfiguration -InterfaceIndex $InterfaceIndex | Where-Object { $_.IPv4DefaultGateway }).Count -gt 0) { throw 'Adapter has a default gateway; refuse to reconfigure it.' }
if (@(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceIndex -ne $InterfaceIndex -and $_.IPAddress -like '192.168.50.*' }).Count -gt 0) { throw 'Another adapter already uses the proposed subnet.' }
$adapter | Format-Table Name, InterfaceDescription, ifIndex, Status -AutoSize
Write-Host 'This replaces IPv4 addressing on ONLY the adapter above with 192.168.50.1/24 and no gateway.'
Write-Host 'No firewall rule is installed; the viewer manages a temporary rule when connecting.'
Write-Host 'Do not use this on a shared LAN. Existing custom IPv4 settings are not backed up.'
if ((Read-Host 'Type DIRECT to confirm that this adapter is dedicated to the FPC') -cne 'DIRECT') { exit }
& netsh interface ipv4 set address "name=$InterfaceIndex" source=static address=192.168.50.1 mask=255.255.255.0 gateway=none
if ($LASTEXITCODE -ne 0) { throw 'Setting static IPv4 failed.' }
Write-Host 'Ready. Refresh adapters in FPC Remote and select this adapter.'
Write-Host "To return the adapter to DHCP later: netsh interface ipv4 set address name=$InterfaceIndex source=dhcp"

