# Small status view sharing the existing speed engine. No extra speed window.
function Get-CompactFieldKeys { return @('Down','Up','Ping','DownMin','DownAvg','DownMax','UpMin','UpAvg','UpMax','Jitter','Loss','PingDown','PingUp','MB','Rsrp5','Sinr5','Rsrp4','Sinr4') }
function Get-CompactFieldName([string]$Key) { return (T ('compact.field.'+$Key)) }
function Get-CompactUnit([string]$Key) {
    if($Key -match '^(Down|Up)'){return 'Mbit/s'}
    if($Key -in @('Ping','PingDown','PingUp','Jitter')){return 'ms'}
    if($Key -eq 'Loss'){return '%'};if($Key -eq 'MB'){return 'MB'}
    if($Key -like 'Rsrp*'){return 'dBm'};return 'dB'
}
function Get-CompactSnapshot([datetime]$Now=(Get-Date)) {
    $s=@{Source='none';Status=(T 'compact.wait');Detail='';ResultTime=$null}
    foreach($k in (Get-CompactFieldKeys)){$s[$k]=$null}
    if($cfg.CompactMode -eq 'result'){
        $r=$ui.LastSpeed
        if($sync.SpeedRes -and (-not $r -or $sync.SpeedRes.Time -ge $r.Time)){$r=$sync.SpeedRes}
        if($r){
            $r=Protect-SpeedSummary $r
            foreach($k in (Get-CompactFieldKeys)){if($k -notmatch '^(Rsrp|Sinr)'){$s[$k]=$r.$k}}
            $s.DownAvg=$r.Down;$s.UpAvg=$r.Up;$s.Source='last-test';$s.Status=T 'compact.last';$s.ResultTime=$r.Time
            if($r.Time){$s.Status+=' · '+$r.Time.ToString('HH:mm:ss')}
            if($r.Error -eq 'CANCELLED'){$s.Status=T 'speed.cancelled'}elseif($r.Error){$s.Status=T 'compact.partial'}
            if($r.LimitReached){$s.Status=T 'compact.limited'}
            $s.Detail=$s.Status
            if($r.Error){$s.Detail+=' · '+$r.Error}
            if($r.StatsWarning){$s.Detail+=' · '+(T 'speed.statslegacy')}
        }
        return $s
    }
    $fresh=$ui.Last -and ($Now-$ui.Last.Time).TotalSeconds -ge 0 -and ($Now-$ui.Last.Time).TotalSeconds -le 6
    if($fresh){
        if(-not $ui.Last.Loss){$s.Ping=$ui.Last.Ping}
        foreach($k in @('Rsrp5','Sinr5','Rsrp4','Sinr4')){$s[$k]=$ui.Last.$k}
    }
    if($sync.SpeedRunning){
        $s.Source='active-test';$s.Status=T ('speed.phase.'+$sync.SpeedPhase)
        if($sync.SpeedPhase -eq 'down'){$s.Down=$sync.SpeedLive}
        if($sync.SpeedPhase -eq 'up'){$s.Up=$sync.SpeedLive}
        $v=$sync.SpeedStats
        if($v){$prefix=if($v.Kind -eq 'down'){'Down'}else{'Up'};foreach($p in @('Min','Avg','Max')){$s[$prefix+$p]=$v[$p]}}
        $s.Detail=T 'compact.testing'
    }elseif($sync.SpeedPhase -eq 'failed'){
        $s.Source='failed';$s.Status=T 'speed.startfailed';$s.Detail=[string]$ui.SpeedStartError
    }elseif($ui.CompactTraffic -and ($Now-$ui.CompactTraffic.Time).TotalSeconds -ge 0 -and ($Now-$ui.CompactTraffic.Time).TotalSeconds -le 5 -and $ui.CompactTraffic.Count -gt 0){
        $s.Source='pc-traffic';$s.Down=$ui.CompactTraffic.Down;$s.Up=$ui.CompactTraffic.Up;$s.Status=T 'compact.pc'
        $s.Detail=(T 'compact.pc.tip')+' · '+($ui.CompactTraffic.Names -join ', ')
    }elseif($fresh -and ($null -ne $ui.Last.Down -or $null -ne $ui.Last.Up)){
        $s.Source='router-traffic';$s.Down=$ui.Last.Down;$s.Up=$ui.Last.Up;$s.Status=T 'compact.traffic'
    }elseif($ui.Last -and -not $fresh){$s.Source='stale';$s.Status=T 'compact.stale'}
    if($ui.CompactCounters -and $ui.CompactCounters.ReadError -and $s.Source -in @('none','stale')){$s.Detail=$ui.CompactCounters.ReadError}
    return $s
}
function Start-CompactSpeedTest {
    $wasRunning=[bool]$sync.SpeedRunning
    $started=Invoke-ManualSpeedTest
    if($started){$cfg.CompactMode='live';$ui.CompactStartedTest=$sync.SpeedStartedAt;Save-Config}
    if(-not $started -and -not $wasRunning){$ui.CompactNotice=[string]$sync.Status;$ui.CompactNoticeUntil=(Get-Date).AddSeconds(6)}
    return $started
}
# live values (traffic, ping, signal) plus, for the fields only a test can give (jitter, loss, min/avg/max ...), the last speed test
$CompactLiveKeys = @('Down','Up','Ping','Rsrp5','Sinr5','Rsrp4','Sinr4')
function Get-CompactValues([datetime]$Now=(Get-Date)) {
    $mode=$cfg.CompactMode;$cfg.CompactMode='live'
    try{$s=Get-CompactSnapshot $Now}finally{$cfg.CompactMode=$mode}
    $s.Origin=@{}
    foreach($k in (Get-CompactFieldKeys)){if($null -ne $s[$k]){$s.Origin[$k]='live'}}
    $r=$ui.LastSpeed
    if($sync.SpeedRes -and (-not $r -or $sync.SpeedRes.Time -ge $r.Time)){$r=$sync.SpeedRes}
    if($r -and -not $sync.SpeedRunning){
        try{$r=Protect-SpeedSummary $r}catch{}
        foreach($k in (Get-CompactFieldKeys)){
            if($k -in $CompactLiveKeys -or $null -ne $s[$k]){continue}
            $v=$r.$k;if($k -eq 'DownAvg'){$v=$r.Down};if($k -eq 'UpAvg'){$v=$r.Up}
            if($null -ne $v){$s[$k]=$v;$s.Origin[$k]='test'}
        }
        $s.TestTime=$r.Time
    }
    return $s
}
function Set-CompactChoice($Choice) {
    switch($Choice.Kind){
        'field' {$ui.CompactFields[[int]$Choice.Slot]=$Choice.Value;$cfg.CompactFields=$ui.CompactFields -join ','}
        'adapter' {$cfg.CompactAdapter=$Choice.Value;$ui.CompactTraffic=$null;$ui.CompactCounters=$null}
        'opacity' {$cfg.CompactOpacity=[string]$Choice.Value;if($ui.Compact -and -not $ui.Compact.IsDisposed){$ui.Compact.Opacity=[double]$Choice.Value/100.0}}
        'snap' {$cfg.CompactSnap=$(if($cfg.CompactSnap -eq '0'){'1'}else{'0'});if($GlutOk -and $ui.Compact -and -not $ui.Compact.IsDisposed){[PINGdBmUI.Glut]::SetSnap($ui.Compact,($cfg.CompactSnap -ne '0'))}}
    }
    Save-Config;Update-CompactView
}
function New-CompactMenu {
    if($ui.CompactMenu){$ui.CompactMenu.Dispose()}
    $menu=New-Object Windows.Forms.ContextMenuStrip;$menu.Font=$FontUi;$ui.CompactMenu=$menu
    return $menu
}
function Add-CompactChoice($Parent,[string]$Text,$Tag,[bool]$Checked=$false){
    $item=New-Object Windows.Forms.ToolStripMenuItem($Text);$item.Tag=$Tag;$item.Checked=$Checked
    $item.Add_Click({Set-CompactChoice $this.Tag});[void]$Parent.Add($item)
}
# click on a value or its caption: choose what this field shows (saved, the same next time)
function Show-CompactChoices($Control,[int]$Slot=0) {
    $menu=New-CompactMenu
    foreach($key in (Get-CompactFieldKeys)){Add-CompactChoice $menu.Items (Get-CompactFieldName $key) @{Kind='field';Slot=$Slot;Value=$key} ($ui.CompactFields[$Slot] -eq $key)}
    [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    $ad=New-Object Windows.Forms.ToolStripMenuItem((T 'compact.adapter'));[void]$menu.Items.Add($ad)
    Add-CompactChoice $ad.DropDownItems (T 'compact.adapters.all') @{Kind='adapter';Value='all'} ($cfg.CompactAdapter -eq 'all')
    if($ui.CompactCounters){foreach($id in $ui.CompactCounters.Names.Keys){Add-CompactChoice $ad.DropDownItems $ui.CompactCounters.Names[$id] @{Kind='adapter';Value=$id} ($cfg.CompactAdapter -eq $id)}}
    if($GlutOk){[PINGdBmUI.Glut]::StyleMenu($menu)}
    $menu.Show($Control,(New-Object Drawing.Point(0,$Control.Height)))
}
function Show-CompactOpacity($Control) {
    $menu=New-CompactMenu
    $cur=[int](Get-Num $cfg.CompactOpacity 100)
    foreach($v in @(100,90,80,70,60,50)){
        $txt=if($v -eq 100){T 'compact.opacity.off'}else{TF 'compact.opacity.pct' (100-$v)}
        Add-CompactChoice $menu.Items $txt @{Kind='opacity';Value=$v} ($cur -eq $v)
    }
    [void]$menu.Items.Add((New-Object Windows.Forms.ToolStripSeparator))
    # magnetic: sticks to the screen edges and to the task bar when moved near them
    Add-CompactChoice $menu.Items (T 'compact.snap') @{Kind='snap'} ($cfg.CompactSnap -ne '0')
    if($GlutOk){[PINGdBmUI.Glut]::StyleMenu($menu)}
    $menu.Show($Control,(New-Object Drawing.Point(0,$Control.Height)))
}
function Update-CompactView {
    if(-not $ui.Compact -or $ui.Compact.IsDisposed){return}
    $now=Get-Date
    if(-not $ui.CompactNextCounters -or $now -ge $ui.CompactNextCounters){
        $ui.CompactNextCounters=$now.AddSeconds(1)
        try{$current=Get-LocalTrafficCounters;$ui.CompactTraffic=Measure-LocalTraffic $ui.CompactCounters $current $cfg.CompactAdapter;$ui.CompactCounters=$current}catch{$ui.CompactTraffic=$null}
    }
    $s=Get-CompactValues $now
    if(-not $ui.CompactHold){$ui.CompactHold=@{}}
    for($i=0;$i -lt 3;$i++){
        $key=$ui.CompactFields[$i];$name=Get-CompactFieldName $key;$unit=Get-CompactUnit $key
        # keep the last value until a new one arrives (no jumping between a number and "-"), at most 8 s
        $val=$s[$key]
        if($null -ne $val){$ui.CompactHold[$key]=@{V=$val;T=$now}}
        elseif($ui.CompactHold[$key] -and ($now-$ui.CompactHold[$key].T).TotalSeconds -le 8){$val=$ui.CompactHold[$key].V}
        $text=Show $val;$cap=$name+' · '+$unit+'  ▾'
        if($key -match '^(Down|Up)' -and $null -ne $val){$text=Format-Speed $val;$cap=$name+'  ▾'}
        if($ui.CompactValues[$i].Text -ne $text){$ui.CompactValues[$i].Text=$text}
        if($ui.CompactCaptions[$i].Text -ne $cap){$ui.CompactCaptions[$i].Text=$cap}
        # where the number comes from: only in the tooltip, the window itself stays calm
        $src=if($s.Origin[$key] -eq 'test'){(T 'compact.last')+$(if($s.TestTime){' · '+$s.TestTime.ToString('HH:mm')})}elseif($s.Source -eq 'pc-traffic' -and $key -in @('Down','Up')){T 'compact.pc'}elseif($s.Source -eq 'active-test'){T 'compact.src.test'}elseif($null -eq $val){$s.Status}else{T 'compact.mode.live'}
        $tip=$name+' · '+$src;if($tip.Length -gt 220){$tip=$tip.Substring(0,217)+'…'}
        if($ui.CompactTipText[$i] -ne $tip){$ui.CompactTipText[$i]=$tip;$ui.CompactTips.SetToolTip($ui.CompactValues[$i],$tip);$ui.CompactTips.SetToolTip($ui.CompactCaptions[$i],$tip)}
    }
}
function Restore-MainView {
    if($ui.Quitting -or $ui.RestoringCompact){return}
    $ui.RestoringCompact=$true
    try {
        if($ui.Compact -and -not $ui.Compact.IsDisposed){$ui.Compact.Close()}
        if($ui.MainBeforeCompact -and $ui.MainBeforeCompact -ne 'Minimized'){$form.WindowState=$ui.MainBeforeCompact}else{$form.WindowState='Normal'}
        $form.Activate()
    }finally{$ui.RestoringCompact=$false}
}
# size decides how the values are arranged: wide = side by side, tall = one below the other, small = one value
# (no variable $w/$h here: PowerShell does not tell $W and $w apart - that once put the buttons in the wrong place)
function Set-CompactLayout($f) {
    $t=$f.Tag; if(-not $t -or -not $t.Close){return}
    $cw=$f.ClientSize.Width;$ch=$f.ClientSize.Height
    $head=S 34;$cellW=S 100;$cellH=S 50
    $cols=[int][math]::Max(1,[math]::Min(3,[math]::Floor(($cw-(S 20))/$cellW)))
    $rows=[int][math]::Max(1,[math]::Min(3,[math]::Floor(($ch-$head-(S 6))/$cellH)))
    $n=[int][math]::Min(3,$cols*$rows)
    $useCols=[int][math]::Min($cols,$n);$useRows=[int][math]::Ceiling($n/$useCols)
    $ui.CompactSlots=$n
    $sw=($cw-(S 20))/$useCols;$sh=[math]::Min(($ch-$head-(S 6))/$useRows,$cellH*1.3)
    $y0=$head+(($ch-$head-(S 6))-$sh*$useRows)/2
    for($i=0;$i -lt 3;$i++){
        $vis=($i -lt $n)
        $ui.CompactCaptions[$i].Visible=$vis;$ui.CompactValues[$i].Visible=$vis
        if($vis){
            $col=$i % $useCols;$row=[math]::Floor($i/$useCols)
            $cx=[int]((S 10)+$col*$sw);$cellWidth=[int]($sw-(S 4));$cy=[int]($y0+$row*$sh+($sh-(S 46))/2)
            $ui.CompactCaptions[$i].SetBounds($cx,$cy,$cellWidth,(S 18));$ui.CompactValues[$i].SetBounds($cx,$cy+(S 18),$cellWidth,(S 28))
        }
    }
    $ix=$cw-(S 26);foreach($ic in @($t.Close,$t.Open,$t.Opac,$t.Pin,$t.Top,$t.Mark)){$ic.Left=$ix;$ix-=(S 22)}
    # narrow: first the word "PINGdBm" goes, then the small logo - the buttons always stay
    $t.Title.Visible=($t.Mark.Left-(S 38) -ge (S 80));$t.Logo.Visible=($t.Mark.Left -ge (S 34))
    $f.Invalidate()
}
# two separate switches with their own small symbol (orange = on):
#   ⤒ always in front of all other windows      ◉ fix in place (cannot be moved or resized)
function Set-CompactTop([bool]$on) {
    $cfg.CompactTop=if($on){'1'}else{'0'};Save-Config
    if($ui.Compact -and -not $ui.Compact.IsDisposed){$ui.Compact.TopMost=$on;$p=$ui.Compact.Tag.Top;$p.ForeColor=if($on){[PINGdBmUI.Glut]::AccentText}else{$C.Text};$p.Tag=$p.ForeColor;$p.AccessibleName=(T 'compact.front')+': '+$(if($on){T 'acc.on.short'}else{T 'acc.off.short'})}
}
function Set-CompactPin([bool]$on) {
    $cfg.CompactLock=if($on){'1'}else{'0'};Save-Config
    if($ui.Compact -and -not $ui.Compact.IsDisposed){if($GlutOk){[PINGdBmUI.Glut]::SetLocked($ui.Compact,$on)};$ui.Compact.Invalidate();$p=$ui.Compact.Tag.Pin;$p.ForeColor=if($on){[PINGdBmUI.Glut]::AccentText}else{$C.Text};$p.Tag=$p.ForeColor;$p.AccessibleName=(T 'compact.lock')+': '+$(if($on){T 'acc.on.short'}else{T 'acc.off.short'})}
}
function Show-CompactView {
    if($ui.Compact -and -not $ui.Compact.IsDisposed){$ui.Compact.Activate();return}
    $ui.CompactFields=@(([string]$cfg.CompactFields).Split(','))
    $allowed=Get-CompactFieldKeys
    if($ui.CompactFields.Count -ne 3 -or @($ui.CompactFields|Where-Object {$_ -notin $allowed}).Count){$ui.CompactFields=@('Down','Up','Ping')}
    if(-not $cfg.CompactAdapter){$cfg.CompactAdapter='all'}
    $f=New-Object Windows.Forms.Form
    # minimal: no Windows frame, only the values; drag at any calm place, width at the right edge
    $f.Text='PINGdBm · '+(T 'compact.title');$f.FormBorderStyle='None';$f.MaximizeBox=$false;$f.MinimizeBox=$false
    $minW=S 150;$maxW=S 420;$minH=S 86;$maxH=S 220
    $w0=[int](Get-Num $cfg.CompactW 0);if($w0 -lt $minW -or $w0 -gt $maxW){$w0=S 370}
    $h0=[int](Get-Num $cfg.CompactH 0);if($h0 -lt $minH -or $h0 -gt $maxH){$h0=$minH}
    $f.AutoScaleMode='None';$f.ClientSize=New-Object Drawing.Size($w0,$h0);$f.ShowInTaskbar=$false
    $f.StartPosition='Manual';$area=[Windows.Forms.Screen]::FromControl($form).WorkingArea
    $loc=New-Object Drawing.Point(($area.Right-$f.Width-(S 16)),($area.Bottom-$f.Height-(S 24)))
    # same place as last time, if that place is still on a screen
    if([string]$cfg.CompactPos -match '^(-?\d+),(-?\d+)$'){
        $pt=New-Object Drawing.Point([int]$matches[1],[int]$matches[2])
        foreach($scr in [Windows.Forms.Screen]::AllScreens){if($scr.WorkingArea.Contains($pt) -and $scr.WorkingArea.Contains((New-Object Drawing.Point(($pt.X+$f.Width-20),($pt.Y+20))))){$loc=$pt;break}}
    }
    $f.Location=$loc
    $f.Opacity=[math]::Max(0.3,[math]::Min(1.0,(Get-Num $cfg.CompactOpacity 100)/100.0))
    $f.BackColor=$C.Bg;$f.ForeColor=$C.Ink;$f.Font=$FontUi
    $f.Add_Paint({
        $g=$_.Graphics;$p=New-Object Drawing.Pen($C.Border);$g.DrawRectangle($p,0,0,$this.ClientSize.Width-1,$this.ClientSize.Height-1);$p.Dispose()
        # small dots in the lower right corner: "here you can make me bigger or smaller" (hidden while pinned)
        if($cfg.CompactLock -ne '1'){
            $b=New-Object Drawing.SolidBrush($C.Border);$x=$this.ClientSize.Width-(S 5);$y=$this.ClientSize.Height-(S 5)
            foreach($d in @(@(0,0),@(-5,0),@(0,-5),@(-10,0),@(-5,-5),@(0,-10))){$g.FillEllipse($b,[single]($x+(S $d[0])-1.5),[single]($y+(S $d[1])-1.5),[single]3,[single]3)};$b.Dispose()
        }
    })
    if($GlutOk){$f.Add_HandleCreated({[PINGdBmUI.Glut]::StyleWindow($this)})}
    $logo=New-Object Windows.Forms.PictureBox;$logo.SetBounds((S 10),(S 7),(S 22),(S 22));$logo.SizeMode='Zoom'
    if($AppIcon){$logo.Image=$AppIcon.ToBitmap();$f.Icon=$AppIcon}
    $title=New-Object Windows.Forms.Label;$title.Text='PINGdBm';$title.Font=$FontBold;$title.SetBounds((S 38),(S 8),(S 90),(S 22))
    $mkIcon={param([string]$txt,[string]$name)
        $l=New-Object Windows.Forms.Label;$l.Text=$txt;$l.TextAlign='MiddleCenter';$l.SetBounds(0,(S 7),(S 20),(S 20));$l.ForeColor=$C.Text;$l.Cursor=[Windows.Forms.Cursors]::Hand
        $l.AccessibleName=$name;$l.AccessibleRole='PushButton';$l.TabStop=$true
        $l.Add_MouseEnter({$this.Tag=$this.ForeColor;$this.ForeColor=$C.Ink});$l.Add_MouseLeave({if($this.Tag){$this.ForeColor=$this.Tag}});return $l}
    $top=& $mkIcon ([string][char]0x2912) (T 'compact.front')
    $pin=& $mkIcon ([string][char]0x25C9) (T 'compact.lock')
    $mark=& $mkIcon ([string][char]0x2691) (T 'inc.mark');$mark.Add_Click({Mark-Incident 'manual'})
    $opac=& $mkIcon ([string][char]0x25D0) (T 'compact.opacity');$open=& $mkIcon ([string][char]0x2922) (T 'compact.openmain');$close=& $mkIcon ([string][char]0x2715) (T 'btn.close')
    $pin.Add_Click({Set-CompactPin ($cfg.CompactLock -ne '1')});$top.Add_Click({Set-CompactTop ($cfg.CompactTop -ne '1')})
    $opac.Add_Click({Show-CompactOpacity $this});$open.Add_Click({Restore-MainView});$close.Add_Click({$ui.Compact.Close()})
    $f.Controls.AddRange([Windows.Forms.Control[]]@($logo,$title,$mark,$top,$pin,$opac,$open,$close))
    $ui.CompactValues=@();$ui.CompactCaptions=@();$ui.CompactTipText=@('','','');$ui.CompactTips=New-Object Windows.Forms.ToolTip;if($GlutOk){[PINGdBmUI.Glut]::StyleTip($ui.CompactTips)}
    $ui.CompactTips.SetToolTip($opac,(T 'compact.opacity'));$ui.CompactTips.SetToolTip($open,(T 'compact.openmain'));$ui.CompactTips.SetToolTip($pin,(T 'compact.pin.tip'));$ui.CompactTips.SetToolTip($top,(T 'compact.top.tip'));$ui.CompactTips.SetToolTip($close,(T 'btn.close'));$ui.CompactTips.SetToolTip($mark,(T 'inc.mark.tip'));$ui.CompactTips.SetToolTip($f,(T 'compact.grip.tip'))
    for($i=0;$i -lt 3;$i++){
        $caption=New-Object Windows.Forms.Label;$caption.ForeColor=$C.Text;$caption.Font=$FontDetail
        $caption.SetBounds((S (12+120*$i)),(S 42),(S 114),(S 20));$caption.AutoEllipsis=$true
        $value=New-Object Windows.Forms.Label;$value.Font=$FontRate;$value.SetBounds((S (12+120*$i)),(S 63),(S 114),(S 30));$value.AutoEllipsis=$true
        foreach($ctl in @($value,$caption)){$ctl.Tag=$i;$ctl.Cursor=[Windows.Forms.Cursors]::Hand;$ctl.Add_Click({Show-CompactChoices $this ([int]$this.Tag)})}
        $f.Controls.AddRange([Windows.Forms.Control[]]@($caption,$value));$ui.CompactValues+= $value;$ui.CompactCaptions+= $caption
    }
    if($GlutOk){foreach($dc in @($f,$logo,$title)){[PINGdBmUI.Glut]::MakeDraggable($dc,$f)}}
    $tm=New-Object Windows.Forms.Timer;$tm.Interval=250
    $tm.Add_Tick({try{Update-CompactView}catch{}})
    $ui.Compact=$f;$f.Tag=@{Timer=$tm;Image=$logo.Image;Pin=$pin;Top=$top;Logo=$logo;Opac=$opac;Open=$open;Close=$close;Title=$title;Mark=$mark}
    # all edges and corners are real Windows size edges: wider = values side by side, taller = one below the other
    if($GlutOk){[PINGdBmUI.Glut]::EdgeResize($f,[int](S 7),[int]$minW,[int]$maxW,[int]$minH,[int]$maxH);[PINGdBmUI.Glut]::SetSnap($f,($cfg.CompactSnap -ne '0'))}
    $f.Add_Resize({try{Set-CompactLayout $this}catch{}})
    $f.Add_ResizeEnd({$cfg.CompactW=[string]$this.ClientSize.Width;$cfg.CompactH=[string]$this.ClientSize.Height;try{Save-Config}catch{}})
    $f.Add_Shown({try{Set-CompactLayout $this}catch{}})
    Set-CompactLayout $f;$f.TopMost=($cfg.CompactTop -eq '1');Set-CompactTop ($cfg.CompactTop -eq '1');Set-CompactPin ($cfg.CompactLock -eq '1')
    $f.Add_FormClosing({$cfg.CompactPos=[string]$this.Location.X+','+[string]$this.Location.Y;$cfg.CompactW=[string]$this.ClientSize.Width;$cfg.CompactH=[string]$this.ClientSize.Height;try{Save-Config}catch{}})
    $f.Add_FormClosed({
        $this.Tag.Timer.Stop();$this.Tag.Timer.Dispose();if($this.Tag.Image){$this.Tag.Image.Dispose()}
        if($ui.CompactMenu){$ui.CompactMenu.Dispose();$ui.CompactMenu=$null};$ui.CompactTips.Dispose()
        $ui.Compact=$null;$ui.CompactCounters=$null;$ui.CompactTraffic=$null;$ui.CompactNextCounters=$null
        if(-not $ui.Quitting -and -not $ui.RestoringCompact){Restore-MainView}
    })
    if($ui.SpeedWindow -and -not $ui.SpeedWindow.IsDisposed){$ui.SpeedWindow.Close()}
    $ui.MainBeforeCompact=$form.WindowState
    # Do not hide the modal main form: retain the collector and message loop.
    $f.Show();$form.WindowState='Minimized';Update-CompactView;$tm.Start();$f.Activate()
}
