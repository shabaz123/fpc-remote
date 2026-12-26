# Offline unit tests. No sockets, firewall changes, or administrator privileges.
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'dhcp_server.cs')
function Packet([int]$Kind, [byte]$MacLast=1, [int]$RequestedLast=2, [int]$ServerLast=1) {
    $p = New-Object byte[] 300
    $p[0]=1; $p[1]=1; $p[2]=6; $p[4]=12; $p[7]=34
    $p[28]=2; $p[33]=$MacLast
    [Array]::Copy([byte[]]@(99,130,83,99),0,$p,236,4)
    [Array]::Copy([byte[]]@(53,1,$Kind,50,4,192,168,50,$RequestedLast,54,4,192,168,50,$ServerLast,255),0,$p,240,16)
    return ,$p
}
function Check($Condition, $Message) { if (-not $Condition) { throw $Message } }
$p=Packet 1
$r=[FpcDhcpServer]::Reply($p,$p.Length)
Check ($r[242] -eq 2 -and $r[16] -eq 192 -and $r[19] -eq 2 -and $r[4] -eq 12 -and $r[7] -eq 34) 'Offer mismatch'
$p=Packet 3
$r=[FpcDhcpServer]::Reply($p,$p.Length)
Check ($r[242] -eq 5) 'ACK missing'
$p=Packet 3 1 99
$r=[FpcDhcpServer]::Reply($p,$p.Length)
Check ($r[242] -eq 6 -and $r[19] -eq 0) 'NAK mismatch'
$p=Packet 3 1 2 9
Check ($null -eq [FpcDhcpServer]::Reply($p,$p.Length)) 'Must ignore another server'
$p=Packet 1 2
Check ($null -eq [FpcDhcpServer]::Reply($p,$p.Length)) 'Must refuse second client'
$p=Packet 1
Check ($null -eq [FpcDhcpServer]::Reply($p,239)) 'Short packet accepted'
$p[24]=1
Check ($null -eq [FpcDhcpServer]::Reply($p,$p.Length)) 'Relay packet accepted'
Write-Host 'DHCP packet tests passed.'
