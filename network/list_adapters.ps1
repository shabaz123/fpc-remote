$ErrorActionPreference = 'Stop'
$physical = @(Get-NetAdapter -Physical | ForEach-Object { $_.ifIndex })
$result = @(
    foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ([int]$n.NetworkInterfaceType -notin @(6,62,69,117)) { continue }
        $p = $n.GetIPProperties()
        if (-not $n.Supports([Net.NetworkInformation.NetworkInterfaceComponent]::IPv4)) { continue }
        $v4 = $p.GetIPv4Properties()
        if ($null -eq $v4 -or $v4.Index -notin $physical) { continue }
        $addresses = @($p.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' })
        $gateway = @($p.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' })
        $ready = $n.OperationalStatus -eq 'Up' -and -not $v4.IsDhcpEnabled -and $addresses.Count -eq 1 -and $addresses[0].Address.ToString() -eq '192.168.50.1' -and $addresses[0].IPv4Mask.ToString() -eq '255.255.255.0' -and $gateway.Count -eq 0
        [pscustomobject]@{ id=$n.Id; name=$n.Name; description=$n.Description; index=$v4.Index; addresses=($addresses | ForEach-Object {$_.Address.ToString()}) -join ', '; ready=[bool]$ready }
    }
)
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
ConvertTo-Json -InputObject $result -Compress
