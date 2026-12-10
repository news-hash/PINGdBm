$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'MeasurementMath.ps1')
$checks=0
function Check([string]$name,[bool]$ok){if(-not $ok){throw "FAIL: $name"};$script:checks++;Write-Output "PASS: $name"}
function Near([double]$a,[double]$b){return [math]::Abs($a-$b) -lt 0.00001}
$x=@((New-SpeedInterval 0 1 34075000 'down'),(New-SpeedInterval 1 1.2 1745000 'down'))
$s=Get-SpeedIntervalStats $x
Check 'Screenshot case average 238.8' (Near $s.Avg 238.8)
Check 'Screenshot case tail contributes minimum 69.8' (Near $s.Min 69.8)
Check 'Screenshot case maximum 272.6' (Near $s.Max 272.6)
Check 'Screenshot case min <= mean <= max' ($s.Min -le $s.Avg -and $s.Avg -le $s.Max)
$x=@((New-SpeedInterval 0 1 12500000 'down' '1'),(New-SpeedInterval 0 9 11250000 'down' '2'))
$s=Get-SpeedIntervalStats $x
Check 'Rounds are weighted by their actual interval durations' (Near $s.Avg 19)
Check 'Merging rounds preserves byte count' (Near $s.Bytes 23750000)
$x=@((New-SpeedInterval 0 1 12500000 'down'),(New-SpeedInterval 1 2 0 'down'))
$s=Get-SpeedIntervalStats $x
Check 'Real zero is included in minimum' ($s.Min -eq 0)
Check 'Real zero is included in average' (Near $s.Avg 50)
$s=Get-SpeedIntervalStats @()
Check 'No measurement is unknown, not zero' ($null -eq $s.Avg -and $null -eq $s.Min -and $s.Count -eq 0)
$x=@(New-SpeedInterval 0 0.1 1250000 'down');$s=Get-SpeedIntervalStats $x
Check 'Short partial interval is mathematically represented' (Near $s.Avg 100)
$bad=$false;try{[void](New-SpeedInterval 1 1 42 'down')}catch{$bad=$true}
Check 'Zero interval duration is rejected' $bad
$bad=$false;try{[void](New-SpeedInterval 0 1 -42 'down')}catch{$bad=$true}
Check 'Negative byte count is rejected' $bad
$bad=$false;try{[void](New-SpeedInterval 0 1 ([double]::NaN) 'down')}catch{$bad=$true}
Check 'Non-finite measurement is rejected' $bad
$records=New-Object System.Collections.Generic.List[object];$records.Add([double[]]@(0,2,25000000))
$u=@(Get-ConfirmedUploadIntervals $records 0.5 2.3 '1/1');$s=Get-SpeedIntervalStats $u
Check 'Confirmed upload retains the final partial interval' ($u.Count -eq 2)
Check 'Confirmed upload accounts for measured stall at end' (Near $s.Min 62.5)
Check 'Confirmed upload uses the same weighted basis' (Near $s.Avg (18.75*8/1.8))
Check 'Confirmed upload stays within observed interval range' ($s.Min -le $s.Avg -and $s.Avg -le $s.Max)
Check 'Unconfirmed upload does not fabricate throughput' (@(Get-ConfirmedUploadIntervals @() 0 5).Count -eq 0)

$path=Join-Path $root 'PINGdBm.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
$functions=@($ast.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst]},$true))
foreach($name in @('Start-SpeedTest','Invoke-ManualSpeedTest','Watch-SpeedWorker')){
 $f=@($functions|Where-Object Name -eq $name)[0];. ([scriptblock]::Create($f.Extent.Text))
}
function T([string]$key){return $key}
function Get-Num($value,$default){if($null -eq $value){return $default};return [double]$value}
function Get-SpeedDur{return @{S=30;R=1}}
$cfg=@{MaxMB=10};$SpeedServers=@{Down=@();Up=@()}
$SpeedMathDefinitions=[IO.File]::ReadAllText((Join-Path $root 'MeasurementMath.ps1'))
$SpeedScript={param($sync,$req)
 $interval=New-SpeedInterval 0 1 12500000 'down';$summary=Get-SpeedIntervalStats @($interval)
 $sync.ProbeAverage=$summary.Avg;$sync.SpeedRunning=$false;$sync.SpeedDone=$true
}
$sync=[hashtable]::Synchronized(@{SpeedRunning=$false});$ui=@{}
$btnSpRun=[pscustomobject]@{};$btnSpRun|Add-Member ScriptMethod PerformClick {throw 'Hidden button must not be called'}
try {
 Check 'First start directly invokes the engine' (Invoke-ManualSpeedTest)
 Check 'Started worker terminates' ($ui.SpeedAsync.AsyncWaitHandle.WaitOne(3000))
 [void]$ui.SpeedPs.EndInvoke($ui.SpeedAsync)
 Check 'Worker can access shared math definitions after param binding' ($sync.ProbeAverage -eq 100)
 Check 'First start publishes completion' (-not $sync.SpeedRunning -and $sync.SpeedDone)
 Check 'Second start works after completed first run' (Invoke-ManualSpeedTest)
 [void]$ui.SpeedAsync.AsyncWaitHandle.WaitOne(3000);[void]$ui.SpeedPs.EndInvoke($ui.SpeedAsync)
 $sync.SpeedRunning=$true;$sync.SpeedCancel=$false
 Check 'Cancel does not launch another worker' (-not (Invoke-ManualSpeedTest) -and $sync.SpeedCancel)
 $sync.SpeedRunning=$false;$ui.Meas=@{Name='active room'}
 Check 'Room measurement blocks manual start without hidden UI dependencies' (-not (Invoke-ManualSpeedTest) -and $sync.Status -eq 'find.busy')
 $ui.Meas=$null;$SpeedScript={param($sync,$req) throw 'synthetic worker failure'}
 Check 'Failed worker can be launched for recovery test' (Invoke-ManualSpeedTest)
 [void]$ui.SpeedAsync.AsyncWaitHandle.WaitOne(3000)
 Watch-SpeedWorker
 Check 'Unexpected worker termination releases the running state' (-not $sync.SpeedRunning -and $sync.SpeedPhase -eq 'failed')
 Check 'Unexpected worker termination retains error details' ([bool]$ui.SpeedStartError)
} finally {if($ui.SpeedPs){$ui.SpeedPs.Dispose()}}
$old=[pscustomobject]@{Down=238.8;DownMin=272.6;DownMax=272.6;Up=10;UpMin=8;UpMax=12}
$old=Protect-SpeedSummary $old
Check 'Invalid old ranges are hidden, never clamped to invented values' ($null -eq $old.DownMin -and $null -eq $old.DownMax -and $old.Down -eq 238.8 -and $old.StatsWarning)
Check 'Valid old upload range survives validation' ($old.UpMin -eq 8 -and $old.UpMax -eq 12)
. (Join-Path $root 'CompactView.ps1')
$now=Get-Date;$ui=@{Last=[pscustomobject]@{Time=$now;Down=3.0;Up=0.0;Ping=7;Loss=$false}};$sync=@{SpeedRunning=$false}
$c=Get-CompactSnapshot $now
Check 'Compact view labels current traffic honestly' ($c.Source -eq 'router-traffic' -and $c.Down -eq 3 -and $c.Up -eq 0 -and $c.Ping -eq 7)
$ui.Last.Time=$now.AddSeconds(-20);$c=Get-CompactSnapshot $now
Check 'Compact view does not show stale measurements as live data' ($c.Source -eq 'stale' -and $null -eq $c.Down -and $null -eq $c.Ping)
$cfg.CompactMode='result';$ui.LastSpeed=@{Down=100;Up=20;Time=$now.AddMinutes(-1)};$c=Get-CompactSnapshot $now
Check 'Compact view distinguishes last test from current traffic' ($c.Source -eq 'last-test' -and $c.Down -eq 100)
$cfg.CompactMode='live';$sync.SpeedRunning=$true;$sync.SpeedPhase='down';$sync.SpeedLive=0;$c=Get-CompactSnapshot $now
Check 'Compact view preserves actual live zero' ($c.Source -eq 'active-test' -and $c.Down -eq 0 -and $null -eq $c.Up)
$sync.SpeedPhase='wait';$sync.SpeedLive=$null;$c=Get-CompactSnapshot $now
Check 'Compact view does not invent a speed during a pause' ($null -eq $c.Down -and $null -eq $c.Up)
. (Join-Path $root 'LocalTraffic.ps1')
$cfg.CompactMode='live';$sync=@{SpeedRunning=$false};$now=Get-Date
$ui=@{Last=[pscustomobject]@{Time=$now;Ping=8;Loss=$false;Rsrp5=-84;Sinr5=18;Down=$null;Up=$null}}
$prev=@{Stamp=10.0;Time=$now.AddSeconds(-2);Counters=@{a=@{Received=1000;Sent=2000};b=@{Received=0;Sent=0}};Names=@{a='WLAN';b='LAN'}}
$curr=@{Stamp=12.0;Time=$now;Counters=@{a=@{Received=25001000;Sent=2502000};b=@{Received=2500000;Sent=0}};Names=@{a='WLAN';b='LAN'}}
$t=Measure-LocalTraffic $prev $curr 'a'
Check 'Selected adapter computes bytes per elapsed time' ((Near $t.Down 100) -and (Near $t.Up 10) -and $t.Count -eq 1)
$t=Measure-LocalTraffic $prev $curr 'all'
Check 'All-adapter option sums only matching counter deltas' ((Near $t.Down 110) -and $t.Count -eq 2)
Check 'First passive counter reading is unknown' ($null -eq (Measure-LocalTraffic $null $curr).Down)
Check 'Missing selected adapter is not fabricated as zero' ($null -eq (Measure-LocalTraffic $prev $curr 'missing').Down)
$curr.Stamp=10
Check 'Invalid counter elapsed time is rejected' ($null -eq (Measure-LocalTraffic $prev $curr).Down)
$curr.Stamp=30
Check 'A long suspended gap is not shown as a live rate' ($null -eq (Measure-LocalTraffic $prev $curr).Down)
$curr.Stamp=12;$curr.Counters.a.Received=1
$t=Measure-LocalTraffic $prev $curr 'a'
Check 'Reset counters do not produce negative rates' ($null -eq $t.Down)
$curr.Counters.a.Received=1000;$curr.Counters.a.Sent=2000
$t=Measure-LocalTraffic $prev $curr 'a'
Check 'Idle adapter produces measured zero' ($t.Down -eq 0 -and $t.Up -eq 0)
$curr.Counters.a.Received=25001000;$curr.Counters.a.Sent=2502000
$ui.CompactTraffic=Measure-LocalTraffic $prev $curr 'a'
$c=Get-CompactSnapshot $now
Check 'Live view works without a router API' ($c.Source -eq 'pc-traffic' -and $c.Down -eq 100 -and $c.Ping -eq 8)
Check 'Live view exposes actual radio data when present' ($c.Rsrp5 -eq -84 -and $c.Sinr5 -eq 18)
$ui.LastSpeed=[pscustomobject]@{Time=$now.AddMinutes(-1);Down=200;Up=30;Ping=10;Jitter=2;Loss=0;DownMin=180;DownMax=220;UpMin=20;UpMax=35;Error=''}
$c=Get-CompactSnapshot $now
Check 'Older result never replaces current PC traffic in live mode' ($c.Source -eq 'pc-traffic' -and $c.Down -eq 100)
$cfg.CompactMode='result';$c=Get-CompactSnapshot $now
Check 'Result mode reads object results and average statistics' ($c.Source -eq 'last-test' -and $c.Down -eq 200 -and $c.DownAvg -eq 200 -and $c.DownMin -eq 180)
Check 'Result ping is from that test, not the current connection' ($c.Ping -eq 10 -and $c.Jitter -eq 2)
Check 'Historical result does not mix in current radio signal' ($null -eq $c.Rsrp5)
$sync.SpeedRes=@{Time=$now;Down=90;Up=$null;Ping=12;Error='CANCELLED';DownMin=80;DownMax=100}
$c=Get-CompactSnapshot $now
Check 'New partial result is displayed and cancellation labelled' ($c.Down -eq 90 -and $c.Status -eq 'speed.cancelled')
$sync.SpeedRes.LimitReached=$true;$c=Get-CompactSnapshot $now
Check 'Data-budget-limited result is explicitly labelled' ($c.Status -eq 'compact.limited')
$cfg.CompactMode='live';$sync=@{SpeedRunning=$true;SpeedPhase='up';SpeedLive=15;SpeedStats=@{Kind='up';Min=10;Avg=14;Max=19}}
$c=Get-CompactSnapshot $now
Check 'Active test takes priority over background traffic' ($c.Source -eq 'active-test' -and $c.Up -eq 15 -and $null -eq $c.Down)
Check 'Selectable live statistics reflect the current phase' ($c.UpMin -eq 10 -and $c.UpAvg -eq 14 -and $c.UpMax -eq 19)
$sync=@{SpeedRunning=$false;SpeedPhase='failed'};$c=Get-CompactSnapshot $now
Check 'Failed start is visible and does not display previous speeds' ($c.Source -eq 'failed' -and $null -eq $c.Down)
$sync=@{SpeedRunning=$false};$ui.CompactTraffic.Time=$now.AddSeconds(-5);$ui.Last.Time=$now.AddSeconds(-20);$c=Get-CompactSnapshot $now
Check 'Stale PC traffic is not presented as current' ($c.Source -eq 'stale' -and $null -eq $c.Down)
# The reader runs on .NET; check it returns a coherent structure on this host.
$actual=Get-LocalTrafficCounters
Check 'Passive counter reader returns timestamp and adapter table' ($actual.Stamp -gt 0 -and $actual.Counters -is [hashtable] -and $actual.Names -is [hashtable])
# Compact view: values only (no own speed test); fields that only a test can give come from the last test.
function Save-Config {}
function Get-LocalTrafficCounters {return $curr}
function Format-Speed($v){return [string]$v}
$sync=@{SpeedRunning=$false;SpeedStartedAt=$now;SpeedRes=@{Time=$now;Down=90;Up=18;Ping=7;Error='';DownMin=80;DownMax=100;UpMin=15;UpMax=20;Jitter=3}}
$cfg.CompactMode='live';$cfg.CompactAdapter='a';$cfg.MaxMB=20
$ui=@{Compact=[pscustomobject]@{IsDisposed=$false};CompactFields=@('DownMax','Jitter','Ping');CompactNextCounters=$now.AddMinutes(1);CompactTraffic=$null;LastSpeed=$null;CompactTipText=@('','','')}
$ui.CompactValues=@();$ui.CompactCaptions=@()
for($i=0;$i -lt 3;$i++){$ui.CompactValues+= [pscustomobject]@{Text=''};$ui.CompactCaptions+= [pscustomobject]@{Text=''}}
$ui.CompactTips=[pscustomobject]@{};$ui.CompactTips|Add-Member ScriptMethod SetToolTip {param($c,$text)}
function TF {param($key,$a,$b);return $key}
function Show($value){if($null -eq $value){return '-'};return [string]$value}
Update-CompactView
Check 'Compact view fills test-only fields from the last test' ($ui.CompactValues[0].Text -eq '100' -and $ui.CompactValues[1].Text -eq '3')
Check 'Compact view never shows a test value as live ping' ($ui.CompactValues[2].Text -eq '-')
Set-CompactChoice @{Kind='field';Slot=0;Value='Down'}
Check 'Click selection changes the field and retains preference' ($cfg.CompactFields -eq 'Down,Jitter,Ping')
$ui.Last=[pscustomobject]@{Time=$now;Loss=$false;Ping=2};Update-CompactView
Check 'Live ping comes from the connection monitor' ($ui.CompactValues[2].Text -eq '2')
Set-CompactChoice @{Kind='adapter';Value='b'}
Check 'Adapter change resets baseline to avoid mixing counters' ($cfg.CompactAdapter -eq 'b' -and $null -eq $ui.CompactTraffic -and $null -eq $ui.CompactCounters)
Set-CompactChoice @{Kind='opacity';Value=80}
Check 'Transparency choice is saved' ($cfg.CompactOpacity -eq '80')

. (Join-Path $root 'SpeedPresentation.ps1')
$Cul=[Globalization.CultureInfo]::InvariantCulture
Check 'Sub-Mbit rates retain kbit units' ((Format-Speed 0.0123) -eq '12.3 kbit/s')
Check 'Sub-kbit rates are not rounded to false zero' ((Format-Speed 0.0004) -eq '400 bit/s')
Check 'Unknown rate remains unknown' ((Format-Speed $null) -eq '—')
Check 'Measured zero remains a measured zero' ((Format-Speed 0) -eq '0 Mbit/s')
# Extract current duration choices so the regression checks configuration rather than a copy.
$mainAst=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
foreach($vname in @('$SpeedDurs','$SpeedDurDefault')){
 $node=@($mainAst.FindAll({param($n)$n -is [Management.Automation.Language.AssignmentStatementAst]},$true)|Where-Object {$_.Left.Extent.Text -eq $vname})[0]
 . ([scriptblock]::Create($node.Extent.Text))
}
Check 'Default preset is the short single-round test' ($SpeedDurDefault -eq 20 -and $SpeedDurs[0].S -eq 20 -and $SpeedDurs[0].R -eq 1)
$source=[IO.File]::ReadAllText($path)
Check 'Old persisted default is explicitly migrated once' ($source.Contains("if(`$cfg.SpeedPresetVersion -ne '4')"))
Check 'Speed test runs on the start page of the main window (no separate speed window)' ((-not (Test-Path (Join-Path $root 'SpeedWindow.ps1'))) -and (Test-Path (Join-Path $root 'GlutUI.cs')) -and $source.Contains('PINGdBmUI.HomeView'))
Check 'Speed phases end when the value is stable' ($source.Contains('$req.Adaptive') -and $source.Contains('SpeedStableAt'))

$doctor=@($mainAst.FindAll({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Run-Doctor'},$true))[0]
. ([scriptblock]::Create($doctor.Extent.Text))
function Get-NetIPConfiguration {return @()}
function netsh {return ''}
function Invoke-WebRequest {throw 'fixture offline'}
$sync=@{RouterType='none';RouterIp='192.168.178.1'}
$pinger=[pscustomobject]@{};$pinger|Add-Member ScriptMethod Send {param($hostName,$timeout);return [pscustomobject]@{Status=[Net.NetworkInformation.IPStatus]::TimedOut}}
Run-Doctor
Check 'Connection-only doctor checks connectivity instead of returning a green selection hint' (@($sync.DoctorResult|Where-Object {$_.L -eq 'err'}).Count -gt 0 -and $sync.DoctorResult.Count -ge 3)
Check 'Unsupported router actions are not offered in connection-only mode' ($sync.DoctorActions.Count -eq 0)

Write-Output "RESULT: $checks checks OK"
