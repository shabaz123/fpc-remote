# Invoked using an encoded command by Flutter (no elevation of a writable .ps1).
# Input variables: $Action, $AdapterId (GUID), $ViewerPid (integer), $Nonce (GUID N).
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$common = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$group = 'FPCRemote.DHCP.Temporary.v1'
$prefix = 'FPCRemote.DHCP.Session.v1.'
function ProcessTicks([int]$id) {
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($null -eq $p) { return $null }
    try { return $p.StartTime.ToUniversalTime().Ticks.ToString() }
    catch { return 'unknown' }
}
function Alive([int]$id, [string]$ticks) {
    return (ProcessTicks $id) -ceq $ticks
}
# MS-FASP FW_RULE forbids pipe characters in the rule description.
function OwnedSession($name, $groupName, $description) {
    if ($groupName -cne $group -or $name -cnotmatch '^FPCRemote\.DHCP\.Session\.v1\.([0-9a-f]{32})$') { return $null }
    $nonceFromName = $Matches[1]
    if ($description -cnotmatch '^FPCRemote\.DHCP\.Session\.v1-([0-9]{1,10})-([0-9]{1,19})-([0-9]{1,10})-([0-9]{1,19})-([0-9a-f]{32})$') { return $null }
    if ($Matches[5] -cne $nonceFromName) { return $null }
    try {
        return [pscustomobject]@{ Viewer=[int]$Matches[1]; ViewerTicks=$Matches[2]; Guard=[int]$Matches[3]; GuardTicks=$Matches[4] }
    } catch { return $null }
}
function StaleSession($owner) {
    if ($null -eq $owner) { return $false }
    $v = ProcessTicks $owner.Viewer
    $g = ProcessTicks $owner.Guard
    return ($v -cne 'unknown' -and $v -cne $owner.ViewerTicks) -or ($g -cne 'unknown' -and $g -cne $owner.GuardTicks)
}
# Migration from v0.4: only the precise name, display name and rule shape created by our old setup script.
function LegacyRule($r) {
    if ($r.Name -notmatch '^FPC-Remote-DHCP-\{?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\}?$' -or
        $r.DisplayName -notmatch '^FPC Remote DHCP \((.+)\)$' -or $r.Direction -ne 'Inbound' -or $r.Action -ne 'Allow') { return $false }
    $alias = $Matches[1]
    $port = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $r
    $iface = Get-NetFirewallInterfaceFilter -AssociatedNetFirewallRule $r
    return ($port.Protocol -eq 'UDP' -and $port.LocalPort -eq '67' -and $port.RemotePort -eq '68' -and
        @($iface.InterfaceAlias).Count -eq 1 -and $iface.InterfaceAlias -eq $alias)
}
function CleanOwnedRules {
    # Only the local persistent store. Never delete corporate/GPO or unrelated rules.
    $rules = @(Get-NetFirewallRule -PolicyStore PersistentStore)
    foreach ($r in $rules) {
        $owner = OwnedSession $r.Name $r.Group $r.Description
        if (($r.DisplayName -ceq $r.Name -and (StaleSession $owner)) -or (LegacyRule $r)) {
            Remove-NetFirewallRule -PolicyStore PersistentStore -Name $r.Name -ErrorAction Stop
        }
    }
}
function SelectedAdapter([string]$id) {
    $guid = [guid]::Parse($id)
    $n = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { ([string]$_.Id).Trim([char[]]'{}') -ieq $guid.ToString() })
    if ($n.Count -ne 1 -or [int]$n[0].NetworkInterfaceType -notin @(6,62,69,117) -or -not $n[0].Supports([Net.NetworkInformation.NetworkInterfaceComponent]::IPv4)) {
        throw 'Selected Ethernet adapter unavailable.'
    }
    $p = $n[0].GetIPProperties()
    $idx = $p.GetIPv4Properties().Index
    $physical = @(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -eq $idx })
    if ($physical.Count -ne 1) { throw 'Selected adapter is not physical.' }
    if (@($p.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' -and $_.Address.ToString() -ne '0.0.0.0' }).Count -gt 0) { throw 'Adapter has a default gateway; refusing.' }
    return [pscustomobject]@{ Nic=$n[0]; Properties=$p; Index=$idx; Alias=$physical[0].Name }
}
function ShowFirewallError([string]$step, $record) {
    $detail = "Step: $step`r`n`r`n" + $record.Exception.Message + "`r`n`r`n" + $record.FullyQualifiedErrorId
    if ($record.InvocationInfo.PositionMessage) { $detail += "`r`n" + $record.InvocationInfo.PositionMessage }
    if ($detail.Length -gt 2200) { $detail = $detail.Substring(0,2200) }
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show($detail,'FPC Remote - firewall diagnostic',
            [System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Error)
    } catch {
        # The numeric step code is still returned to the viewer if the dialog fails.
    }
}
function ValidateReady($a) {
    $p = $a.Properties
    $v4 = @($p.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' })
    if ($a.Nic.OperationalStatus -ne 'Up' -or $p.GetIPv4Properties().IsDhcpEnabled -or
        $v4.Count -ne 1 -or $v4[0].Address.ToString() -ne '192.168.50.1' -or $v4[0].IPv4Mask.ToString() -ne '255.255.255.0') {
        throw 'Adapter must be connected and configured as 192.168.50.1/24 without a gateway.'
    }
}
'@
. ([ScriptBlock]::Create($common))

function Encode([string]$s) { [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($s)) }
function StartElevated([string]$code) {
    # Windows displays UAC if the current process is not elevated.
    return (Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',(Encode $code)))
}
function WaitSuccess($process) {
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "Elevated operation failed (exit $($process.ExitCode))." }
}

try {
    switch ($Action) {
        'check' {
            # COM read-only enumeration avoids UAC on normal startup. The elevated
            # cleanup rechecks exact rule Name, ownership description and store.
            $policy = New-Object -ComObject HNetCfg.FwPolicy2
            $count = 0
            foreach ($r in $policy.Rules) {
                $owner = OwnedSession $r.Name $r.Grouping $r.Description
                if ((StaleSession $owner) -or ($r.Name -match '^FPC Remote DHCP \(.+\)$' -and $r.Direction -eq 1 -and $r.Action -eq 1 -and $r.Protocol -eq 17 -and $r.LocalPorts -eq '67' -and $r.RemotePorts -eq '68')) { $count++ }
            }
            Write-Output "STALE $count"
        }
        'cleanup' {
            $code = $common + "`n" + { try { CleanOwnedRules; exit 0 } catch { exit 1 } }.ToString()
            WaitSuccess (StartElevated $code)
            Write-Output 'CLEAN'
        }
        { $_ -in @('configure','restore') } {
            $id = [guid]::Parse($AdapterId).ToString()
            $mode = $Action
            $code = "`$adapterId = '$id'`n`$mode = '$mode'`n" + $common + "`n" + {
                try {
                    $a = SelectedAdapter $adapterId
                    if ($mode -eq 'configure') {
                        if ($a.Nic.OperationalStatus -ne 'Up') { throw 'Connect the cable first.' }
                        if (@(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceIndex -ne $a.Index -and $_.IPAddress -like '192.168.50.*' }).Count -gt 0) { throw 'Subnet already used.' }
                        & netsh interface ipv4 set address "name=$($a.Index)" source=static address=192.168.50.1 mask=255.255.255.0 gateway=none | Out-Null
                    } else {
                        # Only restore adapters currently in the exact app configuration.
                        ValidateReady $a
                        & netsh interface ipv4 set address "name=$($a.Index)" source=dhcp | Out-Null
                    }
                    if ($LASTEXITCODE -ne 0) { throw 'netsh failed.' }
                    exit 0
                } catch { exit 1 }
            }.ToString()
            WaitSuccess (StartElevated $code)
            Write-Output 'CONFIGURED'
        }
        'guard' {
            $id = [guid]::Parse($AdapterId).ToString()
            $nonce = [guid]::ParseExact($Nonce,'N').ToString('N')
            $viewer = [int]$ViewerPid
            $viewerTicks = ProcessTicks $viewer
            $launcher = $PID
            $launcherTicks = ProcessTicks $launcher
            if ($viewerTicks -notmatch '^[0-9]+$') { throw 'Viewer exited.' }
            $eventName = "Local\FPCRemote.DHCP.Ready.$nonce"
            # A random event name and a same-session ACL. The event conveys only
            # readiness; no privileged file is written into a user-writable directory.
            $security = New-Object System.Security.AccessControl.EventWaitHandleSecurity
            $userSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
            $adminSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
            foreach ($sid in @($userSid,$adminSid)) {
                $access = [System.Security.AccessControl.EventWaitHandleRights]::FullControl
                $security.AddAccessRule([System.Security.AccessControl.EventWaitHandleAccessRule]::new($sid,$access,[Security.AccessControl.AccessControlType]::Allow))
            }
            $created = $false
            $ev = [System.Threading.EventWaitHandle]::new($false,[System.Threading.EventResetMode]::ManualReset,$eventName,[ref]$created,$security)
            if (-not $created) { $ev.Dispose(); throw 'Readiness event collision.' }
            try {
                # Build a fully encoded, immutable command from fixed source and validated literals.
                $params = @(
                    "`$adapterId='$id'", "`$nonce='$nonce'", "`$viewer=$viewer", "`$viewerTicks='$viewerTicks'",
                    "`$launcher=$launcher", "`$launcherTicks='$launcherTicks'", "`$eventName='$eventName'"
                ) -join "`n"
                $code = $params + "`n" + $common + "`n" + {
                    $name = $prefix + $nonce
                    $createdRule = $false
                    $ready = $null
                    $exitCode = 0
                    $failure = $null
                    $step = '10 - check viewer and launcher'
                    $stepCode = 10
                    try {
                        if (-not (Alive $viewer $viewerTicks) -or -not (Alive $launcher $launcherTicks)) { throw 'Viewer stopped.' }
                        $step = '11 - open readiness event'
                        $stepCode = 11
                        $ready = [System.Threading.EventWaitHandle]::OpenExisting($eventName)
                        $step = '12 - identify selected physical adapter'
                        $stepCode = 12
                        $a = SelectedAdapter $adapterId
                        $step = '13 - validate adapter IPv4 configuration'
                        $stepCode = 13
                        ValidateReady $a
                        $step = '14 - inspect and clean previous app-owned firewall rules'
                        $stepCode = 14
                        CleanOwnedRules
                        $step = '15 - identify guard process'
                        $stepCode = 15
                        $guardTicks = ProcessTicks $PID
                        if ($guardTicks -notmatch '^[0-9]+$') { throw 'Cannot identify guard process.' }
                        $description = "FPCRemote.DHCP.Session.v1-$viewer-$viewerTicks-$PID-$guardTicks-$nonce"
                        $step = '16 - check firewall rule name'
                        $stepCode = 16
                        if (@(Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object { $_.Name -ceq $name }).Count -ne 0) { throw 'Rule collision.' }
                        if (-not (Alive $viewer $viewerTicks) -or -not (Alive $launcher $launcherTicks)) { throw 'Viewer stopped.' }
                        $step = '17 - create temporary scoped firewall rule'
                        $stepCode = 17
                        New-NetFirewallRule -PolicyStore PersistentStore -Name $name -DisplayName $name -Group $group -Description $description -Direction Inbound -Action Allow -Protocol UDP -LocalPort 67 -RemotePort 68 -InterfaceAlias $a.Alias -Profile Any | Out-Null
                        $createdRule = $true
                        $step = '18 - signal readiness'
                        $stepCode = 18
                        [void]$ready.Set()
                        $step = '19 - monitor viewer and launcher'
                        $stepCode = 19
                        while ((Alive $viewer $viewerTicks) -and (Alive $launcher $launcherTicks)) {
                            Start-Sleep -Milliseconds 400
                        }
                    } catch {
                        $failure = $_
                        $exitCode = $stepCode
                    } finally {
                        if ($createdRule) {
                            try {
                                # Verify exact ownership before deleting our own rule.
                                $r = Get-NetFirewallRule -PolicyStore PersistentStore -Name $name -ErrorAction SilentlyContinue
                                if ($null -ne $r -and $r.Description -ceq $description -and $r.Group -ceq $group -and $r.DisplayName -ceq $name) {
                                    Remove-NetFirewallRule -PolicyStore PersistentStore -Name $name -ErrorAction Stop
                                }
                            } catch {
                                $failure = $_
                                $step = '20 - remove temporary rule'
                                $exitCode = 20
                            }
                        }
                        if ($null -ne $ready) { $ready.Dispose() }
                    }
                    # Display full diagnostics before exiting. Do not display a
                    # popup on intentional cancellation or normal viewer exit.
                    if ($null -ne $failure -and (Alive $viewer $viewerTicks) -and (Alive $launcher $launcherTicks)) {
                        ShowFirewallError $step $failure
                    }
                    exit $exitCode
                }.ToString()
                $child = StartElevated $code
                while (-not $ev.WaitOne(200)) {
                    if ($child.HasExited) { throw "Firewall guard failed at step $($child.ExitCode). See the Windows diagnostic dialog." }
                    if (-not (Alive $viewer $viewerTicks)) { exit 0 }
                }
                Write-Output 'READY'
                [Console]::Out.Flush()
                while (-not $child.WaitForExit(400)) {
                    if (-not (Alive $viewer $viewerTicks)) { exit 0 }
                }
                throw "Firewall guard stopped ($($child.ExitCode))."
            } finally { $ev.Dispose() }
        }
        default { throw 'Unknown action.' }
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
