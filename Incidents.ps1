# PINGdBm - incidents ("it just stuttered")
# A press on the flag (mini view, tools card, Ctrl+Alt+R anywhere in Windows) or an automatic trigger (outage, ping spike)
# marks a moment. PINGdBm keeps measuring for one more minute, then looks at 2 minutes before and 1 minute after:
# router ping, internet ping, losses, traffic, radio values - and says in plain words which part most likely caused it.
# Extra checks right at the moment: large packets (MTU), a real web connection (TCP 443), name lookup (DNS), Windows network events.
# Everything stays local: measurements\incidents.csv (one line per incident) and measurements\incidents\incident-*.csv (the samples).

$IncBefore = 120; $IncAfter = 60
$IncCsvHead = "Time;Trigger;Verdict;Text;PingTypical_ms;PingPeak_ms;RouterPingPeak_ms;LostSamples;Notes`r`n"
$IncRowHead = "Time;Ping_ms;RouterPing_ms;Network;Band;PCI;RSRQ4G_dB;SINR4G_dB;SINR5G_dB;Download_Mbit_s;Upload_Mbit_s`r`n"

function Inc-Median($vals) {
    $a = @($vals | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ } | Sort-Object)
    if ($a.Count -eq 0) { return $null }
    if ($a.Count % 2) { return $a[[int][math]::Floor($a.Count / 2)] }
    return ($a[$a.Count / 2 - 1] + $a[$a.Count / 2]) / 2.0
}
function Inc-Max($vals) {
    $a = @($vals | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ })
    if ($a.Count -eq 0) { return $null }
    return ($a | Measure-Object -Maximum).Maximum
}

# extra checks in the background (they must not stop the window): right now + Windows events of the whole time window
$IncProbeScript = {
    param($res, [datetime]$from, [datetime]$due)
    try {
        $pg = New-Object System.Net.NetworkInformation.Ping
        $opt = New-Object System.Net.NetworkInformation.PingOptions(64, $true)
        $ok = [System.Net.NetworkInformation.IPStatus]::Success
        # MTU: a full-size packet (1472 bytes + headers = 1500) must pass without being split; if only smaller ones pass, the path is too narrow
        $big = $false; $small = $false
        try { $big = ($pg.Send('1.1.1.1', 1500, (New-Object byte[] 1472), $opt).Status -eq $ok) } catch { }
        if (-not $big) { try { $small = ($pg.Send('1.1.1.1', 1500, (New-Object byte[] 1200), $opt).Status -eq $ok) } catch { } }
        $res.MtuBig = $big; $res.MtuSmall = $small
        # a real connection like a browser opens it (some networks treat ping differently)
        $sw = [Diagnostics.Stopwatch]::StartNew(); $tc = New-Object System.Net.Sockets.TcpClient
        try { $ar = $tc.BeginConnect('1.1.1.1', 443, $null, $null); if ($ar.AsyncWaitHandle.WaitOne(3000) -and $tc.Connected) { $res.TcpMs = [int]$sw.ElapsedMilliseconds } else { $res.TcpMs = -1 } } catch { $res.TcpMs = -1 } finally { $tc.Close() }
        # name lookup through the resolver (a random name, so no cached answer)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try { $null = [System.Net.Dns]::GetHostAddresses('pdbm' + (Get-Random -Maximum 99999999) + '.wikipedia.org') } catch { }
        $res.DnsMs = [int]$sw.ElapsedMilliseconds
    } catch { }
    # Windows network events of the whole window (readable without admin rights)
    while ((Get-Date) -lt $due) { Start-Sleep -Milliseconds 500 }
    $ev = New-Object System.Collections.ArrayList
    $sets = @(
        @{ LogName = 'System'; Id = @(1014, 4201, 4202, 27, 32, 10400, 10401); StartTime = $from; EndTime = $due },
        @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = @(8001, 8002, 8003, 11004, 11005, 11010); StartTime = $from; EndTime = $due }
    )
    foreach ($fh in $sets) {
        try { foreach ($e in @(Get-WinEvent -FilterHashtable $fh -MaxEvents 40 -ErrorAction Stop)) { [void]$ev.Add(@{ Time = $e.TimeCreated; Id = [int]$e.Id; Log = $fh.LogName }) } } catch { }
    }
    $res.Events = @($ev)
    $res.Done = $true
}

# mark the moment; $trigger: manual / loss / spike
function Mark-Incident([string]$trigger) {
    $now = Get-Date
    if (-not $ui.IncPending) { $ui.IncPending = New-Object System.Collections.ArrayList }
    # two presses within 20 seconds are the same incident
    foreach ($p in $ui.IncPending) { if ([math]::Abs(($now - $p.At).TotalSeconds) -lt 20) { if ($trigger -eq 'manual') { $p.Trigger = 'manual'; Toast-Info (T 'inc.marked') }; return } }
    $res = [hashtable]::Synchronized(@{ Done = $false })
    $inc = @{ At = $now; Trigger = $trigger; Due = $now.AddSeconds($IncAfter); Probe = $res; Speed = [bool]$sync.SpeedRunning; Ps = $null; Async = $null }
    try {
        $ps = [powershell]::Create(); [void]$ps.AddScript($IncProbeScript.ToString()).AddArgument($res).AddArgument($now.AddSeconds(-$IncBefore)).AddArgument($inc.Due)
        $inc.Ps = $ps; $inc.Async = $ps.BeginInvoke()
    } catch { $res.Done = $true }
    [void]$ui.IncPending.Add($inc); $ui.IncLast = $now
    if ($trigger -eq 'manual') { Toast-Info (T 'inc.marked') }
}

# called for every sample: automatic triggers and finishing incidents whose minute is over
function Update-Incidents($s, $ev) {
    $now = Get-Date
    if ($cfg.IncAuto -ne '0' -and (-not $ui.IncLast -or ($now - $ui.IncLast).TotalMinutes -ge 3)) {
        if ($ev -and $ev.Kind -like 'down_*') { Mark-Incident 'loss' }
        elseif ($null -ne $s.Ping -and -not $sync.SpeedRunning -and $Raw.Count -ge 30) {
            $busy = ($null -ne $s.Down -and $s.Down -ge 5) -or ($null -ne $s.Up -and $s.Up -ge 2)
            if (-not $busy -and $s.Ping -ge 250) {
                # the typical ping is worked out only when it matters (cheap: no work on every sample)
                $n0 = [math]::Min(60, $Raw.Count); $tail = $Raw.GetRange($Raw.Count - $n0, $n0)
                $base = Inc-Median @($tail | Where-Object { -not $_.Loss } | ForEach-Object { $_.Ping })
                if ($null -ne $base -and $s.Ping -ge [math]::Max(250.0, 4 * $base)) { Mark-Incident 'spike' }
            }
        }
    }
    if (-not $ui.IncPending -or $ui.IncPending.Count -eq 0) { return }
    foreach ($inc in @($ui.IncPending)) {
        if ($now -lt $inc.Due) { continue }
        # wait for the background checks at most 20 more seconds
        if (-not $inc.Probe.Done -and ($now - $inc.Due).TotalSeconds -lt 20) { continue }
        $ui.IncPending.Remove($inc)
        try { Complete-Incident $inc } catch { }
        try { if ($inc.Ps) { $inc.Ps.Dispose() } } catch { }
    }
}

function Get-IncidentRows([datetime]$at) {
    $a = $at.AddSeconds(-$IncBefore); $b = $at.AddSeconds($IncAfter)
    return @($Raw | Where-Object { $_.Time -ge $a -and $_.Time -le $b })
}

# the verdict: which part of the way most likely caused it
function Get-IncidentVerdict($rows, [datetime]$at, $probe, [bool]$speed) {
    $pre  = @($rows | Where-Object { $_.Time -lt $at.AddSeconds(-20) })
    $core = @($rows | Where-Object { $_.Time -ge $at.AddSeconds(-20) -and $_.Time -le $at.AddSeconds(40) })
    if ($core.Count -eq 0) { $core = $rows }
    $v = @{ Code = 'none'; Base = $null; Peak = $null; GwPeak = $null; Lost = 0; Notes = @() }
    $v.Base = Inc-Median @($pre | Where-Object { -not $_.Loss } | ForEach-Object { $_.Ping })
    if ($null -eq $v.Base) { $v.Base = Inc-Median @($rows | Where-Object { -not $_.Loss } | ForEach-Object { $_.Ping }) }
    $v.Peak = Inc-Max @($core | ForEach-Object { $_.Ping })
    $v.Lost = @($core | Where-Object { $_.Loss }).Count
    $hasGw = @($rows | Where-Object { $_.GwIp }).Count -gt 0
    $gwBase = Inc-Median @($pre | ForEach-Object { $_.GwPing })
    $v.GwPeak = Inc-Max @($core | ForEach-Object { $_.GwPing })
    $gwLost = @($core | Where-Object { $_.GwLoss }).Count
    $b0 = if ($null -ne $v.Base) { [double]$v.Base } else { 30.0 }
    $spike = $null -ne $v.Peak -and $v.Peak -ge [math]::Max(100.0, 3 * $b0 + 30)
    $gwBad = $hasGw -and ($gwLost -ge 1 -or ($null -ne $v.GwPeak -and $v.GwPeak -ge [math]::Max(30.0, 4 * $(if ($null -ne $gwBase) { [double]$gwBase } else { 2.0 }) + 10)))
    $pcis = @($core | ForEach-Object { [string]$_.Pci } | Where-Object { $_ } | Select-Object -Unique)
    $bands = @($core | ForEach-Object { [string]$_.Band } | Where-Object { $_ } | Select-Object -Unique)
    $handover = $pcis.Count -gt 1 -or $bands.Count -gt 1
    $td = Tarif-Down; $tu = Tarif-Up
    $load = $speed -or @($core | Where-Object { ($null -ne $_.Down -and $_.Down -ge 0.7 * $td) -or ($null -ne $_.Up -and $_.Up -ge 0.7 * $tu) }).Count -gt 0
    $sinrMin = Inc-Max @($core | ForEach-Object { $q = $_.Sinr5; if ($null -eq $q) { $q = $_.Sinr4 }; if ($null -ne $q) { -[double]$q } }); if ($null -ne $sinrMin) { $sinrMin = -$sinrMin }
    $rqPre = Inc-Median @($pre | ForEach-Object { $_.Rsrq4 }); $rqMin = Inc-Max @($core | ForEach-Object { if ($null -ne $_.Rsrq4) { -[double]$_.Rsrq4 } }); if ($null -ne $rqMin) { $rqMin = -$rqMin }
    $radio = ($null -ne $sinrMin -and $sinrMin -lt 0) -or ($null -ne $rqPre -and $null -ne $rqMin -and $rqMin -le $rqPre - 4)
    # line values of the router (UPnP): link down, new line speed (resync), new dial-in, new public IP
    $linkDown = @($core | Where-Object { $_.LinkUp -eq $false }).Count -gt 0
    $syncs = @($rows | ForEach-Object { $_.SyncDown } | Where-Object { $null -ne $_ -and $_ -gt 0 } | Select-Object -Unique)
    $resync = $false; if ($syncs.Count -gt 1) { $mx = ($syncs | Measure-Object -Maximum -Minimum); $resync = ($mx.Maximum - $mx.Minimum) -ge 0.03 * $mx.Maximum }
    $redial = $false; $prevUp = $null; foreach ($r0 in $rows) { if ($null -ne $r0.WanUptime) { if ($null -ne $prevUp -and $r0.WanUptime + 5 -lt $prevUp) { $redial = $true }; $prevUp = $r0.WanUptime } }
    $ipNew = @($rows | ForEach-Object { [string]$_.WanTag } | Where-Object { $_ } | Select-Object -Unique).Count -gt 1
    if ($gwBad) { $v.Code = 'home' }
    elseif ($linkDown -or $resync -or $redial) { $v.Code = 'line' }
    elseif ($handover -and ($spike -or $v.Lost -gt 0)) { $v.Code = 'handover' }
    elseif ($v.Lost -gt 0) { $v.Code = $(if ($radio) { 'radio' } else { 'outside_loss' }) }
    elseif ($spike -and $load) { $v.Code = 'load' }
    elseif ($spike -and $radio) { $v.Code = 'radio' }
    elseif ($spike) { $v.Code = 'outside_delay' }
    # what the extra checks saw
    if ($probe) {
        if ($probe.ContainsKey('MtuBig') -and -not $probe.MtuBig -and $probe.MtuSmall) { $v.Notes += T 'inc.n.mtu' }
        if ($probe.ContainsKey('TcpMs')) { if ($probe.TcpMs -lt 0) { $v.Notes += T 'inc.n.tcpfail' } elseif ($probe.TcpMs -ge 800) { $v.Notes += TF 'inc.n.tcpslow' $probe.TcpMs } }
        if ($probe.ContainsKey('DnsMs') -and $probe.DnsMs -ge 1000) { $v.Notes += TF 'inc.n.dns' $probe.DnsMs }
        foreach ($e in @($probe.Events)) {
            $nm = T ('inc.ev.' + $e.Id); if ($nm -eq ('inc.ev.' + $e.Id)) { $nm = 'Windows-Ereignis ' + $e.Id }
            $v.Notes += TF 'inc.n.ev' ($e.Time.ToString('HH:mm:ss')) $nm
        }
    }
    if ($handover) { $v.Notes += TF 'inc.n.cell' (($pcis + $bands) -join ' → ') }
    if ($linkDown) { $v.Notes += T 'inc.n.linkdown' }
    if ($resync) { $v.Notes += TF 'inc.n.resync' ((@($syncs | ForEach-Object { ([double]$_ / 1000).ToString('0.#', $Cul) + ' Mbit/s' })) -join ' → ') }
    if ($redial) { $v.Notes += T 'inc.n.redial' }
    if ($ipNew) { $v.Notes += T 'inc.n.newip' }
    return $v
}

function Get-IncidentText($v) {
    $txt = T ('inc.v.' + $v.Code)
    if ($v.Code -eq 'home' -and $null -ne $v.GwPeak) { $txt += ' ' + (TF 'inc.v.home.val' ([int]$v.GwPeak)) }
    return $txt
}

function Complete-Incident($inc) {
    $rows = Get-IncidentRows $inc.At
    $v = Get-IncidentVerdict $rows $inc.At $inc.Probe $inc.Speed
    $text = Get-IncidentText $v
    $notes = ($v.Notes -join ' · ')
    $rec = [pscustomobject]@{ Time = $inc.At; Trigger = $inc.Trigger; Code = $v.Code; Text = $text; Base = $v.Base; Peak = $v.Peak; GwPeak = $v.GwPeak; Lost = $v.Lost; Notes = $notes }
    if (-not $ui.Incidents) { $ui.Incidents = New-Object System.Collections.ArrayList }
    [void]$ui.Incidents.Insert(0, $rec)
    if (-not $SelfTest) {
        try {
            $dir = Join-Path $ui.LogDir 'incidents'; [void][IO.Directory]::CreateDirectory($dir)
            $sb = New-Object Text.StringBuilder; [void]$sb.Append($IncRowHead)
            foreach ($r in $rows) {
                $pt = if ($r.Loss) { 'LOSS' } else { CsvNum $r.Ping }; $gt = if ($r.GwLoss) { 'LOSS' } else { CsvNum $r.GwPing }
                [void]$sb.Append((@($r.Time.ToString($TimeFmt), $pt, $gt, $r.Net, $r.Band, [string]$r.Pci, (CsvNum $r.Rsrq4), (CsvNum $r.Sinr4), (CsvNum $r.Sinr5), (CsvNum $r.Down), (CsvNum $r.Up)) -join ';') + "`r`n")
            }
            [IO.File]::WriteAllText((Join-Path $dir ('incident-' + $inc.At.ToString('yyyyMMdd-HHmmss') + '.csv')), $sb.ToString(), (New-Object Text.UTF8Encoding($true)))
            $file = Join-Path $ui.LogDir 'incidents.csv'
            if (-not (Test-Path $file)) { [IO.File]::WriteAllText($file, $IncCsvHead, (New-Object Text.UTF8Encoding($true))) }
            $line = @($inc.At.ToString($TimeFmt), $inc.Trigger, $v.Code, ($text -replace ';', ','), (CsvNum $v.Base), (CsvNum $v.Peak), (CsvNum $v.GwPeak), $v.Lost, ($notes -replace ';', ',')) -join ';'
            [IO.File]::AppendAllText($file, $line + "`r`n", [Text.Encoding]::UTF8)
        } catch { }
    }
    try { Save-IncidentResult $rec } catch { }
    if ($inc.Trigger -eq 'manual') { Toast-Info ((T 'inc.done') + ' ' + $text) }
    if ($ui.IncForm -and -not $ui.IncForm.IsDisposed) { try { Fill-IncidentList } catch { } }
}

function Load-Incidents {
    $ui.Incidents = New-Object System.Collections.ArrayList
    $file = Join-Path $ui.LogDir 'incidents.csv'
    if (-not (Test-Path $file)) { return }
    try {
        foreach ($line in [IO.File]::ReadAllLines($file, [Text.Encoding]::UTF8)) {
            $c = $line.Split(';'); if ($c.Count -lt 9) { continue }
            $tm = PTime $c[0]; if ($null -eq $tm) { continue }
            $ln = 0; [void][int]::TryParse($c[7], [ref]$ln)
            [void]$ui.Incidents.Insert(0, [pscustomobject]@{ Time = $tm; Trigger = $c[1]; Code = $c[2]; Text = $c[3]; Base = (PNum $c[4]); Peak = (PNum $c[5]); GwPeak = (PNum $c[6]); Lost = $ln; Notes = $c[8] })
        }
    } catch { }
}

function Read-IncidentRows([datetime]$at) {
    $file = Join-Path (Join-Path $ui.LogDir 'incidents') ('incident-' + $at.ToString('yyyyMMdd-HHmmss') + '.csv')
    $l = New-Object System.Collections.ArrayList
    if (-not (Test-Path $file)) { return ,$l }
    foreach ($line in [IO.File]::ReadAllLines($file, [Text.Encoding]::UTF8)) {
        $c = $line.Split(';'); if ($c.Count -lt 3) { continue }
        $tm = PTime $c[0]; if ($null -eq $tm) { continue }
        [void]$l.Add(@{ Time = $tm; Loss = ($c[1] -eq 'LOSS'); Ping = (PNum $c[1]); GwLoss = ($c[2] -eq 'LOSS'); GwPing = (PNum $c[2]) })
    }
    return ,$l
}

function Get-IncidentDetail($rec) {
    $l = @()
    $l += (TF 'inc.d.head' ($rec.Time.ToString('g', $Cul)) (T ('inc.trig.' + $rec.Trigger)))
    $l += ''
    $l += $rec.Text
    $l += ''
    $vals = @()
    if ($null -ne $rec.Base) { $vals += TF 'inc.d.base' ([int]$rec.Base) }
    if ($null -ne $rec.Peak) { $vals += TF 'inc.d.peak' ([int]$rec.Peak) }
    if ($null -ne $rec.GwPeak) { $vals += TF 'inc.d.gw' ([int]$rec.GwPeak) }
    $vals += TF 'inc.d.lost' $rec.Lost
    $l += ($vals -join ' · ')
    if ($rec.Notes) { $l += ''; $l += (T 'inc.d.notes'); foreach ($n in ($rec.Notes -split ' · ')) { $l += '• ' + $n } }
    return ($l -join "`r`n")
}

function Fill-IncidentList {
    $f = $ui.IncForm; if (-not $f -or $f.IsDisposed) { return }
    $lb = $f.Tag.List; $lb.BeginUpdate(); $lb.Items.Clear()
    foreach ($r in $ui.Incidents) { [void]$lb.Items.Add($r.Time.ToString('g', $Cul) + '  ·  ' + (T ('inc.short.' + $r.Code))) }
    $lb.EndUpdate()
    $f.Tag.Empty.Visible = ($ui.Incidents.Count -eq 0)
    if ($lb.Items.Count -gt 0 -and $lb.SelectedIndex -lt 0) { $lb.SelectedIndex = 0 }
}

function Draw-IncidentChart($g, [Drawing.Rectangle]$rc, $rows, [datetime]$at) {
    $g.SmoothingMode = 'AntiAlias'; $g.Clear($C.White)
    $fnt = $FontSmall; $mut = New-Object Drawing.SolidBrush($C.Text); $grid = New-Object Drawing.Pen($C.Border)
    if (-not $rows -or $rows.Count -lt 2) { $g.DrawString((T 'inc.nochart'), $fnt, $mut, [single](S 10), [single](S 10)); $mut.Dispose(); $grid.Dispose(); return }
    $x0 = [double](S 46); $y0 = [double](S 10); $cw = $rc.Width - $x0 - (S 10); $ch = $rc.Height - $y0 - (S 30)
    $from = $at.AddSeconds(-$IncBefore); $span = [double]($IncBefore + $IncAfter)
    $vmax = 50.0; foreach ($r in $rows) { foreach ($vv in @($r.Ping, $r.GwPing)) { if ($null -ne $vv -and $vv -gt $vmax) { $vmax = [double]$vv } } }
    $vmax = [math]::Ceiling($vmax * 1.15 / 10) * 10
    foreach ($q in 0, 0.5, 1) { $yy = [single]($y0 + $ch * (1 - $q)); $g.DrawLine($grid, [single]$x0, $yy, [single]($x0 + $cw), $yy); $g.DrawString(([string][int]($vmax * $q)) + ' ms', $fnt, $mut, [single]0, [single]($yy - $fnt.Height / 2)) }
    $xOf = { param($tm) [single]($x0 + $cw * [math]::Max(0.0, [math]::Min(1.0, ($tm - $from).TotalSeconds / $span))) }
    # losses: red bands
    $bad = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(90, $C.Worst))
    foreach ($r in $rows) { if ($r.Loss) { $xx = & $xOf $r.Time; $g.FillRectangle($bad, [single]($xx - (S 2)), [single]$y0, [single](S 4), [single]$ch) } }
    $bad.Dispose()
    # the moment that was marked
    $mk = New-Object Drawing.Pen($C.Info, [single](S 2)); $mk.DashStyle = 'Dash'; $xm = & $xOf $at; $g.DrawLine($mk, $xm, [single]$y0, $xm, [single]($y0 + $ch)); $mk.Dispose()
    # two lines: internet (accent) and own router (green)
    foreach ($ln in @(@('GwPing', $C.Best, (T 'inc.leg.gw')), @('Ping', $C.Info, (T 'inc.leg.inet')))) {
        $pts = New-Object System.Collections.Generic.List[Drawing.PointF]
        $pen = New-Object Drawing.Pen($ln[1], [single](S 2))
        foreach ($r in $rows) {
            $vv = $r.($ln[0])
            if ($null -eq $vv) { if ($pts.Count -ge 2) { $g.DrawLines($pen, $pts.ToArray()) }; $pts.Clear(); continue }
            $pts.Add((New-Object Drawing.PointF((& $xOf $r.Time), [single]($y0 + $ch * (1 - [math]::Min(1.0, [double]$vv / $vmax))))))
        }
        if ($pts.Count -ge 2) { $g.DrawLines($pen, $pts.ToArray()) }
        $pen.Dispose()
    }
    # time axis and legend
    $yb = [single]($y0 + $ch + (S 6))
    $g.DrawString('-2 min', $fnt, $mut, [single]$x0, $yb); $g.DrawString('0', $fnt, $mut, [single]($xm - (S 4)), $yb); $g.DrawString('+1 min', $fnt, $mut, [single]($x0 + $cw - (S 40)), $yb)
    $lx = [single]($x0 + $cw * 0.22)
    foreach ($ln in @(@($C.Info, (T 'inc.leg.inet')), @($C.Best, (T 'inc.leg.gw')), @($C.Worst, (T 'inc.leg.loss')))) {
        $bb = New-Object Drawing.SolidBrush($ln[0]); $g.FillRectangle($bb, $lx, [single]($yb + (S 5)), [single](S 12), [single](S 4)); $bb.Dispose()
        $g.DrawString($ln[1], $fnt, $mut, [single]($lx + (S 16)), $yb); $lx += [single]((S 22) + $g.MeasureString($ln[1], $fnt).Width)
    }
    $mut.Dispose(); $grid.Dispose()
}

function Show-Incidents {
    if ($ui.IncForm -and -not $ui.IncForm.IsDisposed) { $ui.IncForm.Activate(); return }
    if (-not $ui.Incidents) { Load-Incidents }
    $f = New-Dialog ((T 'inc.title') + '  ·  ' + $AppTitle) 900 620
    $f.MinimumSize = New-Object Drawing.Size((S 760), (S 520))
    $card = New-Card $f; $card.SetBounds((S 12), (S 12), (S 876), (S 548)); $card.Anchor = 'Top,Bottom,Left,Right'
    $hd = New-Lbl $card (T 'inc.title') $FontTitle $C.Ink; $hd.SetBounds((S 20), (S 12), (S 600), (S 32))
    $sub = New-Lbl $card (T 'inc.text') $FontDetail $C.Text; $sub.SetBounds((S 20), (S 46), (S 836), (S 40)); $sub.Anchor = 'Top,Left,Right'
    if ($cfg.SpeakExpert -eq '1') { $sub.Visible = $false }
    $lb = New-Object Windows.Forms.ListBox; $lb.SetBounds((S 20), (S 94), (S 270), (S 400)); $lb.Anchor = 'Top,Bottom,Left'
    $lb.Font = $FontUi; $lb.BackColor = $C.White; $lb.ForeColor = $C.Ink; $lb.BorderStyle = 'None'; $lb.IntegralHeight = $false; $lb.AccessibleName = T 'inc.list'
    $card.Controls.Add($lb)
    $empty = New-Lbl $card (T 'inc.empty') $FontDetail $C.Text; $empty.SetBounds((S 24), (S 100), (S 262), (S 80))
    $pb = New-Object Windows.Forms.PictureBox; $pb.SetBounds((S 306), (S 94), (S 550), (S 200)); $pb.Anchor = 'Top,Left,Right'; $pb.BackColor = $C.White
    $pb.AccessibleName = T 'inc.chart'; $pb.AccessibleRole = 'Graphic'
    $card.Controls.Add($pb)
    $tx = New-Object Windows.Forms.TextBox; $tx.Multiline = $true; $tx.ReadOnly = $true; $tx.ScrollBars = 'Vertical'; $tx.BorderStyle = 'None'
    $tx.SetBounds((S 306), (S 302), (S 550), (S 192)); $tx.Anchor = 'Top,Bottom,Left,Right'; $tx.BackColor = $C.White; $tx.ForeColor = $C.Ink; $tx.Font = $FontUi; $tx.AccessibleName = T 'inc.detail'
    $card.Controls.Add($tx)
    $ck = New-Object Windows.Forms.CheckBox; $ck.Text = T 'inc.auto'; $ck.Checked = ($cfg.IncAuto -ne '0'); $ck.BackColor = $C.White; $ck.ForeColor = $C.Ink; $ck.Font = $FontDetail
    $ck.SetBounds((S 20), (S 504), (S 520), (S 26)); $ck.Anchor = 'Bottom,Left'; $card.Controls.Add($ck)
    $ck.Add_CheckedChanged({ $cfg.IncAuto = $(if ($this.Checked) { '1' } else { '0' }); Save-Config })
    $bMark = New-Button $f (T 'inc.mark') 12 572 240 38 $true; $bMark.Anchor = 'Bottom,Left'
    $bCopy = New-Button $f (T 'inc.copy') 500 572 150 38 $false; $bCopy.Anchor = 'Bottom,Right'
    $bDir = New-Button $f (T 'tool.short.folder') 660 572 150 38 $false; $bDir.Anchor = 'Bottom,Right'
    $bClose = New-Button $f (T 'btn.close') 820 572 68 38 $false; $bClose.Anchor = 'Bottom,Right'; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $f.Tag = @{ List = $lb; Chart = $pb; Text = $tx; Empty = $empty; Rows = $null; Rec = $null }
    $ui.IncForm = $f
    $lb.Add_SelectedIndexChanged({
        $tg = $ui.IncForm.Tag; $i = $this.SelectedIndex; if ($i -lt 0 -or $i -ge $ui.Incidents.Count) { return }
        $rec = $ui.Incidents[$i]; $tg.Rec = $rec
        $rows = @(Get-IncidentRows $rec.Time); if ($rows.Count -lt 2) { $rows = @(Read-IncidentRows $rec.Time) }
        $tg.Rows = $rows; $tg.Text.Text = Get-IncidentDetail $rec; $tg.Chart.Invalidate()
    })
    $pb.Add_Paint({ $tg = $ui.IncForm.Tag; if ($tg.Rec) { Draw-IncidentChart $_.Graphics $this.ClientRectangle $tg.Rows $tg.Rec.Time } else { $_.Graphics.Clear($C.White) } })
    $pb.Add_Resize({ $this.Invalidate() })
    $bMark.Add_Click({ Mark-Incident 'manual' })
    $bCopy.Add_Click({ $tg = $ui.IncForm.Tag; if ($tg.Rec) { try { [Windows.Forms.Clipboard]::SetText('PINGdBm ' + $AppVersion + "`r`n" + (Get-IncidentDetail $tg.Rec)); Toast-Info (T 'inc.copied') } catch { } } })
    $bDir.Add_Click({ $d = Join-Path $ui.LogDir 'incidents'; if (-not (Test-Path $d)) { $d = $ui.LogDir }; if (Test-Path $d) { Start-Process explorer.exe ('"' + $d + '"') } })
    $f.Add_FormClosed({ $ui.IncForm = $null })
    Fill-IncidentList
    $f.Show($form)
}

# Ctrl+Alt+R anywhere in Windows marks the moment (if no other program uses this key combination)
function Register-IncidentHotKey {
    if (-not $GlutOk -or $SelfTest) { return }
    try {
        $ui.IncHotKey = New-Object PINGdBmUI.HotKey(3, [Windows.Forms.Keys]::R)
        if ($ui.IncHotKey.Ok) { $ui.IncHotKey.add_Pressed({ try { Mark-Incident 'manual' } catch { } }) } else { $ui.IncHotKey.Dispose(); $ui.IncHotKey = $null }
    } catch { $ui.IncHotKey = $null }
}
