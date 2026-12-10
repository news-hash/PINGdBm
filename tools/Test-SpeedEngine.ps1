$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$path=Join-Path $root 'PINGdBm.ps1'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'MeasurementMath.ps1')
$a=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
$assign=@($a.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst]},$true))
$node=@($assign|Where-Object {$_.Left.Extent.Text -eq '$SpeedScript'})[0]
. ([scriptblock]::Create($node.Extent.Text))
$b=[Management.Automation.Language.Parser]::ParseInput($SpeedScript.ToString(),[ref]$null,[ref]$null)
foreach($name in @('$dlWorker','$ulWorker')){
 $n=@($b.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst]},$true)|Where-Object {$_.Left.Extent.Text -eq $name})[0]
 . ([scriptblock]::Create($n.Extent.Text))
}
foreach($name in @('Get-Median','Run-Load')){
 $f=@($b.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true))[0]
 . ([scriptblock]::Create($f.Extent.Text))
}
$sync=[hashtable]::Synchronized(@{Running=$true;SpeedCancel=$false;SpeedStartedAt=(Get-Date);SpeedRound='1/1';SpeedSamples=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]');SpeedTrace=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')})
$pg=[pscustomobject]@{};$pg|Add-Member ScriptMethod Send {param($hostName,$timeout) return [pscustomobject]@{Status=[Net.NetworkInformation.IPStatus]::Success;RoundtripTime=5}}
$r=Run-Load 'down' @(@{U='http://127.0.0.1:18762/test';N='local'}) 1 3.5 50000000 'local'
if($null -eq $r.Mbit -or $r.Mbit -lt 6 -or $r.Mbit -gt 12){throw ('Download out of expected throttle range: '+($r|ConvertTo-Json -Compress))}
if($r.Samples.Count -lt 2 -or $sync.SpeedTrace.Count -lt 2){throw 'Raw interval capture missing'}
"PASS: loopback download $($r.Mbit) Mbit/s, $($r.Samples.Count) raw intervals"
$r=Run-Load 'up' @(@{U='http://127.0.0.1:18762/up';N='local';M='POST'}) 1 2.5 30000000 ''
if($null -eq $r.Mbit -or $r.Mbit -le 0){throw ('Confirmed local upload missing: '+($r|ConvertTo-Json -Compress))}
"PASS: confirmed loopback upload $($r.Mbit) Mbit/s"
$source=[IO.File]::ReadAllText($path)
if($source -notmatch 'flow.Controls.Remove\(\$btnFind\)' -or $source -notmatch '\$btnFind.SetBounds'){throw 'Permanent room entry missing'}
if($source -notmatch "Id='none';.*Type='none'"){throw 'Connection only profile missing'}
if($r.Bytes -gt 30000000){throw 'Upload payload exceeds budget'}
'PASS: upload payload budget respected'
'PASS: permanent room entry and API-free connection profile present'

if($r.Mbit -gt 0){$lo=($r.Samples|Measure-Object -Minimum).Minimum;$hi=($r.Samples|Measure-Object -Maximum).Maximum;if($r.Mbit -lt $lo-0.00001 -or $r.Mbit -gt $hi+0.00001){throw "Upload statistics use inconsistent intervals"}}

$r=Run-Load 'down' @(@{U='http://127.0.0.1:18762/slow';N='local slow'}) 1 2.0 1000000 ''
if($null -eq $r.Mbit -or $r.Mbit -le 0 -or $r.Mbit -ge 0.1){throw ('Low-rate measurement lost: '+($r|ConvertTo-Json -Compress))}
"PASS: real low-rate HTTP transfer retained $($r.Mbit*1000) kbit/s"
$watch=[Diagnostics.Stopwatch]::StartNew()
$r=Run-Load 'down' @(@{U='http://127.0.0.1:18762/stall';N='local stall'}) 1 1.0 1000000 ''
if($watch.Elapsed.TotalSeconds -gt 3 -or $null -ne $r.Mbit -or $r.Err -ne 'NO_PAYLOAD_RECEIVED'){throw 'Stalled connection not bounded/unknown'}
'PASS: stalled transfer stopped within bound and did not invent capacity zero'
$sync=[hashtable]::Synchronized(@{Running=$true;SpeedCancel=$false;SpeedStartedAt=(Get-Date);SpeedLimitReached=$false;SpeedSamples=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]');SpeedTrace=(New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')})
$req=@{Down=@(@{U='http://127.0.0.1:18762/test';N='local';H='127.0.0.1';P=18762});Up=@(@{U='http://127.0.0.1:18762/up';N='local';H='127.0.0.1';P=18762;M='POST'});Streams=1;DownSec=2;UpSec=2;Dur=120;Rounds=1;MaxMB=2;PingTargets=@('127.0.0.1')}
# Larger than original 3 MB admission floor; small enough to trigger the phase cap.
$req.MaxMB=4
$ps=[powershell]::Create();$defs=[IO.File]::ReadAllText((Join-Path $root 'MeasurementMath.ps1'))
try{
 [void]$ps.AddScript($defs).AddStatement().AddScript($SpeedScript.ToString()).AddArgument($sync).AddArgument($req)
 $watch.Restart();$async=$ps.BeginInvoke()
 if(-not $async.AsyncWaitHandle.WaitOne(12000)){$sync.SpeedCancel=$true;throw 'Budget-limited test still waits for selected long duration'}
 [void]$ps.EndInvoke($async)
 if(-not $sync.SpeedRes -or $null -eq $sync.SpeedRes.Down -or -not $sync.SpeedRes.LimitReached){throw ('Full test did not publish bounded partial result: '+($sync.SpeedRes|ConvertTo-Json -Compress)+($ps.Streams.Error|Out-String))}
 "PASS: full 120 s configured test returned after budget in $([math]::Round($watch.Elapsed.TotalSeconds,2)) s"
 if($sync.SpeedRes.DownMin -gt $sync.SpeedRes.Down -or $sync.SpeedRes.Down -gt $sync.SpeedRes.DownMax){throw 'Full test statistics inconsistent'}
 'PASS: full worker result retains consistent interval statistics'
}finally{$ps.Dispose()}
