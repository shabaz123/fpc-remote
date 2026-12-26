# Offline tests — no firewall rule creation/deletion, UAC, or network changes.
$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot 'firewall_session.ps1'
$tokens = $null
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if ($errors.Count -gt 0) { throw ($errors | Out-String) }
$source = Get-Content -Raw -LiteralPath $path
$match = [regex]::Match($source, '(?s)\$common = @''\r?\n(.*?)\r?\n''@')
if (-not $match.Success) { throw 'Could not locate shared functions.' }
. ([ScriptBlock]::Create($match.Groups[1].Value))
function Assert($condition,[string]$message) { if (-not $condition) { throw $message } }
$nonce = [guid]::NewGuid().ToString('N')
$name = $prefix + $nonce
$ticks = ProcessTicks $PID
$desc = "FPCRemote.DHCP.Session.v1-$PID-$ticks-$PID-$ticks-$nonce"
$own = OwnedSession $name $group $desc
Assert ($desc -notmatch '\|') 'Description must not contain a pipe'
Assert ($null -ne $own) 'Exact owner should match'
Assert (-not (StaleSession $own)) 'Active process should never be cleaned'
Assert ($null -eq (OwnedSession $name 'Unrelated' $desc)) 'Wrong group must not match'
Assert ($null -eq (OwnedSession 'Unrelated' $group $desc)) 'Wrong name must not match'
Assert ($null -eq (OwnedSession $name $group ($desc + 'bad'))) 'Wrong description must not match'
Assert ($null -eq (OwnedSession ($prefix + [guid]::NewGuid().ToString('N')) $group $desc)) 'Mismatched nonce must not match'
$stale = OwnedSession $name $group "FPCRemote.DHCP.Session.v1-$PID-1-$PID-$ticks-$nonce"
Assert (StaleSession $stale) 'PID reuse should be considered stale'
$staleGuard = OwnedSession $name $group "FPCRemote.DHCP.Session.v1-$PID-$ticks-$PID-1-$nonce"
Assert (StaleSession $staleGuard) 'Dead/reused guard should be considered stale'
Write-Host 'Firewall ownership and PowerShell parser tests passed.'
