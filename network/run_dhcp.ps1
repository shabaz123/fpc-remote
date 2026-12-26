param([Parameter(Mandatory=$true)][string]$AdapterId, [Parameter(Mandatory=$true)][int]$ParentPid)
$ErrorActionPreference = 'Stop'
try {
    $nic = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.Id -eq $AdapterId })
    if ($nic.Count -ne 1) { throw 'Selected adapter unavailable.' }
    $idx = $nic[0].GetIPProperties().GetIPv4Properties().Index
    if (@(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -eq $idx }).Count -ne 1) { throw 'Selected adapter is not a physical interface.' }
    Add-Type -Path (Join-Path $PSScriptRoot 'dhcp_server.cs')
    [FpcDhcpServer]::Run($AdapterId, $ParentPid)
} catch {
    [Console]::Error.WriteLine($_.Exception.ToString())
    exit 1
}
