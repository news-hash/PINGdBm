# PINGdBm - results folder: every finished measurement is saved at once as PDF (searchable) and as text,
# in measurements\<Ergebnisse>. By default each kind keeps only its newest result (the file is replaced),
# so the folder never fills up; with "keep older results" in the settings every result gets its own file with date and time.

function Get-ResultDir {
    $d = Join-Path $ui.LogDir (T 'res.dir')
    if (-not (Test-Path $d)) { [void][IO.Directory]::CreateDirectory($d) }
    return $d
}
function Get-ResultFile([string]$key, [string]$ext) {
    $name = (T ('res.name.' + $key)) -replace '[\\/:*?"<>|]', '-'
    if ($cfg.KeepResults -eq '1') { $name += ' ' + (Get-Date).ToString('yyyy-MM-dd HH-mm') }
    return (Join-Path (Get-ResultDir) ($name + $ext))
}

# simple document: title, lines of text (a line starting with "## " is a heading), optional pictures; flows over pages
function Write-ResultPdf([string]$path, [string]$title, [string[]]$lines, $images) {
    $PW = 1240; $PH = 1754; $M = 90.0; $K = 2
    $pt = Enter-PrintTheme
    $pages = New-Object System.Collections.Generic.List[object]
    $fT = New-Font $FFHd 18 $HdStyle; $fH = New-Font $FFHd 11 $HdStyle; $fN = New-Font $FF 9.5; $fS = New-Font $FF 8
    $acc = $(if ($GlutOk) { [PINGdBmUI.Glut]::Accent } else { [Drawing.Color]::FromArgb(249, 115, 22) })
    $brAcc = New-Object Drawing.SolidBrush $acc
    try {
        $newPage = {
            $bmp = New-Object Drawing.Bitmap ($PW * $K), ($PH * $K); $bmp.SetResolution(150, 150)
            $g = [Drawing.Graphics]::FromImage($bmp); $g.ScaleTransform($K, $K)
            $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.InterpolationMode = 'HighQualityBicubic'
            $g.Clear([Drawing.Color]::White); $g.FillRectangle($brAcc, 0, 0, $PW, 10)
            return @{ B = $bmp; G = $g; Y = $M; Txt = (New-Object System.Collections.ArrayList) }
        }
        $doc = @{ Pg = (& $newPage) }
        $put = {
            param([string]$s, $font, $brush, [double]$x, [double]$w)
            $sz = $doc.Pg.G.MeasureString($s, $font, [int]$w)
            if ($doc.Pg.Y + $sz.Height -gt $PH - $M - 60) { $pages.Add($doc.Pg); $doc.Pg = & $newPage }
            $doc.Pg.G.DrawString($s, $font, $brush, [Drawing.RectangleF]::new([single]$x, [single]$doc.Pg.Y, [single]$w, [single]($sz.Height + 2)))
            if ($s) { [void]$doc.Pg.Txt.Add(@{ S = $s; X = $x; Y = $doc.Pg.Y; H = $doc.Pg.G.MeasureString('Ag', $font).Height; W = $w }) }
            $doc.Pg.Y += $sz.Height
        }
        & $put $title $fT $BrText $M ($PW - 2 * $M); $doc.Pg.Y += 6
        & $put ((TF 'rep.created' (Get-Date).ToString('F', $Cul)) + '   ·   ' + $AppTitle + ' ' + $AppVersion) $fS $BrSub $M ($PW - 2 * $M); $doc.Pg.Y += 24
        foreach ($ln in $lines) {
            if ($ln -like '## *') { $doc.Pg.Y += 14; & $put $ln.Substring(3) $fH $BrText $M ($PW - 2 * $M); $doc.Pg.Y += 6 }
            elseif (-not $ln) { $doc.Pg.Y += 12 }
            else { & $put $ln $fN $BrText $M ($PW - 2 * $M); $doc.Pg.Y += 4 }
        }
        foreach ($img in @($images)) {
            if (-not $img) { continue }
            $w = $PW - 2 * $M; $h = $w * $img.Height / $img.Width
            if ($doc.Pg.Y + $h + 20 -gt $PH - $M - 60) { $pages.Add($doc.Pg); $doc.Pg = & $newPage }
            $doc.Pg.Y += 16; $doc.Pg.G.DrawImage($img, [single]$M, [single]$doc.Pg.Y, [single]$w, [single]$h); $doc.Pg.Y += $h
        }
        $pages.Add($doc.Pg)
        $out = @()
        for ($i = 0; $i -lt $pages.Count; $i++) {
            $p0 = $pages[$i]
            $dis = T 'rep.disclaimer'; $p0.G.DrawString($dis, $fS, $BrSub, [Drawing.RectangleF]::new([single]$M, [single]($PH - 62), [single]($PW - 2 * $M), [single]50))
            [void]$p0.Txt.Add(@{ S = $dis; X = $M; Y = $PH - 62; H = $p0.G.MeasureString('Ag', $fS).Height; W = $PW - 2 * $M })
            $p0.G.Dispose(); $out += @{ W = $PW * $K; H = $PH * $K; Jpg = (To-Jpeg $p0.B); Txt = $p0.Txt }; $p0.B.Dispose()
        }
        Write-ImagePdf $out $path $title
    } finally {
        Exit-PrintTheme $pt
        foreach ($o in @($fT, $fH, $fN, $fS, $brAcc)) { try { $o.Dispose() } catch { } }
    }
}

# text-only result as a real text PDF (no picture): made in a few milliseconds, small, searchable, readable by screen readers
function Get-PdfTextWidth([string]$t, [double]$size) {
    $w = 0.0
    foreach ($ch in $t.ToCharArray()) {
        $c1 = [string]$ch
        if ($c1 -eq ' ') { $w += 0.278 } elseif ('il.,:;|!'.Contains($c1)) { $w += 0.25 } elseif ('fjrt()-'.Contains($c1)) { $w += 0.33 }
        elseif ([char]::IsUpper($ch) -or 'mwMW%'.Contains($c1)) { $w += 0.72 } elseif ([char]::IsDigit($ch)) { $w += 0.556 } else { $w += 0.53 }
    }
    return $w * $size
}
function Write-TextPdf([string]$path, [string]$title, [string[]]$lines) {
    $pagesC = New-Object System.Collections.Generic.List[string]
    $st0 = @{ Sb = (New-Object Text.StringBuilder); Y = 0.0 }
    $L = 56.0; $maxW = 595.0 - 2 * $L
    $acc = $(if ($GlutOk) { [PINGdBmUI.Glut]::Accent } else { [Drawing.Color]::FromArgb(249, 115, 22) })
    $accTxt = ($acc.R / 255.0).ToString('0.###', $Inv) + ' ' + ($acc.G / 255.0).ToString('0.###', $Inv) + ' ' + ($acc.B / 255.0).ToString('0.###', $Inv)
    $newPage = { if ($st0.Sb.Length) { $pagesC.Add($st0.Sb.ToString()) }; [void]$st0.Sb.Clear(); [void]$st0.Sb.Append($accTxt + " rg 0 834 595 8 re f 0 g`n"); $st0.Y = 790.0 }
    $emit = {
        param([string]$t, [string]$font, [double]$size, [double]$gray, [double]$gap)
        $words = $t.Split(' '); $cur = ''
        $out = New-Object System.Collections.Generic.List[string]
        foreach ($wd in $words) { $try = $(if ($cur) { $cur + ' ' + $wd } else { $wd }); if ($cur -and (Get-PdfTextWidth $try $size) -gt $maxW) { $out.Add($cur); $cur = $wd } else { $cur = $try } }
        $out.Add($cur)
        foreach ($ln in $out) {
            if ($st0.Y -lt 70) { & $newPage }
            [void]$st0.Sb.Append('BT ' + $gray.ToString('0.##', $Inv) + ' g /' + $font + ' ' + $size.ToString('0.#', $Inv) + ' Tf 1 0 0 1 ' + $L.ToString('0.#', $Inv) + ' ' + $st0.Y.ToString('0.#', $Inv) + ' Tm ' + (Pdf-Str $ln) + " Tj ET`n")
            $st0.Y -= $size * 1.35
        }
        $st0.Y -= $gap
    }
    & $newPage
    & $emit $title 'F2' 20 0.1 4
    & $emit ((TF 'rep.created' (Get-Date).ToString('F', $Cul)) + '   ·   ' + $AppTitle + ' ' + $AppVersion) 'F1' 9 0.4 16
    foreach ($ln in $lines) {
        if ($ln -like '## *') { $st0.Y -= 8; & $emit $ln.Substring(3) 'F2' 13 0.1 4 }
        elseif (-not $ln) { $st0.Y -= 8 }
        else { & $emit $ln 'F1' 11 0.12 3 }
    }
    $pagesC.Add($st0.Sb.ToString())
    # footer on every page
    $foot = T 'rep.disclaimer'
    for ($i = 0; $i -lt $pagesC.Count; $i++) {
        $pagesC[$i] += 'BT 0.45 g /F1 8 Tf 1 0 0 1 56 36 Tm ' + (Pdf-Str $foot) + " Tj ET`n" + 'BT 0.45 g /F1 8 Tf 1 0 0 1 500 36 Tm ' + (Pdf-Str (TF 'rep.page' ($i + 1) $pagesC.Count)) + " Tj ET`n"
    }
    $ms = New-Object IO.MemoryStream; $offsets = New-Object System.Collections.Generic.List[long]
    $put = { param([string]$t) $b = [Text.Encoding]::ASCII.GetBytes($t); $ms.Write($b, 0, $b.Length) }
    & $put "%PDF-1.4`n%"; $bin = [byte[]](0xE2, 0xE3, 0xCF, 0xD3, 0x0A); $ms.Write($bin, 0, $bin.Length)
    $n = $pagesC.Count; $pdfLang = [string]$cfg.Lang; if (-not $pdfLang) { $pdfLang = 'de' }
    $offsets.Add($ms.Position); & $put ("1 0 obj`n<< /Type /Catalog /Pages 2 0 R /Lang " + (Pdf-Str $pdfLang) + " /ViewerPreferences << /DisplayDocTitle true >> >>`nendobj`n")
    $kids = (@(0..($n - 1) | ForEach-Object { [string](6 + 2 * $_) + ' 0 R' })) -join ' '
    $offsets.Add($ms.Position); & $put "2 0 obj`n<< /Type /Pages /Kids [$kids] /Count $n >>`nendobj`n"
    $offsets.Add($ms.Position); & $put "3 0 obj`n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>`nendobj`n"
    $offsets.Add($ms.Position); & $put "4 0 obj`n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>`nendobj`n"
    $offsets.Add($ms.Position); & $put ("5 0 obj`n<< /Title " + (Pdf-Str $title) + " /Creator " + (Pdf-Str ($AppTitle + ' ' + $AppVersion)) + " /Producer (PINGdBm) /CreationDate (D:" + (Get-Date).ToString('yyyyMMddHHmmss') + ") >>`nendobj`n")
    for ($i = 0; $i -lt $n; $i++) {
        $po = 6 + 2 * $i; $c0 = $pagesC[$i]
        $offsets.Add($ms.Position); & $put "$po 0 obj`n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents $($po + 1) 0 R >>`nendobj`n"
        $offsets.Add($ms.Position); & $put "$($po + 1) 0 obj`n<< /Length $($c0.Length) >>`nstream`n$c0`nendstream`nendobj`n"
    }
    $xref = $ms.Position; $total = $offsets.Count + 1
    & $put "xref`n0 $total`n0000000000 65535 f `n"; foreach ($o in $offsets) { & $put ($o.ToString('0000000000') + " 00000 n `n") }
    & $put "trailer`n<< /Size $total /Root 1 0 R /Info 5 0 R >>`nstartxref`n$xref`n%%EOF`n"
    [IO.File]::WriteAllBytes($path, $ms.ToArray())
}

# save one result: PDF + text with the same content; $show = short note where it is (for results you started yourself)
function Save-Result([string]$key, [string[]]$lines, $images = @(), [bool]$show = $true) {
    if ($SelfTest) { return $null }
    $title = T ('res.title.' + $key)
    $pdf = Get-ResultFile $key '.pdf'
    try {
        [IO.File]::WriteAllText([IO.Path]::ChangeExtension($pdf, '.txt'), ((@($title, ('PINGdBm ' + $AppVersion + ' · ' + (Get-Date).ToString('g', $Cul)), '') + @($lines | ForEach-Object { $_ -replace '^## ', '' })) -join "`r`n"), (New-Object Text.UTF8Encoding($true)))
        if (@($images | Where-Object { $_ }).Count) { Write-ResultPdf $pdf $title $lines $images } else { Write-TextPdf $pdf $title $lines }
        $ui.LastResultFile = $pdf
        if ($show) { Toast-Info (TF 'res.saved' ((Split-Path (Split-Path $pdf -Parent) -Leaf) + '\' + (Split-Path $pdf -Leaf))) }
        return $pdf
    } catch {
        try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  result file failed ($key): $($_.Exception.Message)`r`n", [Text.Encoding]::UTF8) } catch { }
        return $null
    }
}

# ---- the single kinds of results
function Save-SpeedResult($res, [bool]$show) {
    if (-not $res -or $null -eq $res.Down) { return }
    $l = @()
    $l += TF 'res.sp.when' $res.Time.ToString('F', $Cul)
    $l += '## ' + (T 'res.sp.values')
    $l += TF 'res.sp.down' (Format-Speed $res.Down) ([string](Pct-Raw $res.Down (Tarif-Down))) (Show (Tarif-Down))
    if ($null -ne $res.Up) { $l += TF 'res.sp.up' (Format-Speed $res.Up) (Show (Tarif-Up)) }
    if ($null -ne $res.Ping) { $l += TF 'res.sp.ping' (Show $res.Ping) (Show $res.Jitter) (Show $res.Loss) }
    $pl = $null; foreach ($v in @($res.PingDown, $res.PingUp)) { if ($null -ne $v -and ($null -eq $pl -or $v -gt $pl)) { $pl = $v } }
    if ($null -ne $pl) { $l += TF 'res.sp.load' (Show $res.PingDown) (Show $res.PingUp) (Get-BloatGrade $res) }
    if ($null -ne $res.DownMin) { $l += TF 'res.sp.range' (Format-Speed $res.DownMin) (Format-Speed $res.DownMax) }
    $l += '## ' + (T 'res.sp.how')
    $l += TF 'res.sp.servers' ([string]$res.ServerDown) ([string]$res.ServerUp)
    $durS = Get-Num $res.ActualDuration 0; if ($durS -le 0) { $durS = [double]$res.Dur }
    $l += TF 'res.sp.data' ([string][int]$res.MB) ([string][int]$durS)
    try { $lt = Get-LinkType; if ($lt) { $l += (T 'ask.d.link') + ': ' + $lt } } catch { }
    if ($cfg.RouterName) { $l += (T 'rep.router') + ': ' + $cfg.RouterName }
    if ($cfg.Isp) { $l += (T 'set.isp').TrimEnd(':') + ': ' + $cfg.Isp }
    $l += ''; $l += T 'res.sp.note'
    [void](Save-Result 'speed' $l @() $show)
}
function Save-StepsResult($r) {
    $l = @((TF 'res.sp.when' ([datetime]$r.Time).ToString('F', $Cul)), '')
    $l += @(Get-StepsVerdict $r)
    $img = $null
    try {
        $dummy = New-Object Windows.Forms.Panel; $dummy.Size = New-Object Drawing.Size(2120, 720)
        $img = New-Object Drawing.Bitmap 2120, 720; $img.SetResolution(300, 300); $g = [Drawing.Graphics]::FromImage($img)
        $pt = Enter-PrintTheme; try { $g.Clear([Drawing.Color]::White); Draw-StepsChart $dummy $g $r $null } finally { Exit-PrintTheme $pt }
        $g.Dispose(); $dummy.Dispose()
    } catch { $img = $null }
    [void](Save-Result 'steps' $l @($img) $false)
    if ($img) { $img.Dispose() }
}
function Save-CheckResult($res, [string]$why) {
    $l = @((TF 'res.sp.when' (Get-Date).ToString('F', $Cul)), '')
    foreach ($r in $res) {
        $mark = $(if ($r.L -eq 'ok' -or $r.L -eq 'sum') { T 'res.mark.ok' } elseif ($r.L -eq 'warn') { T 'res.mark.warn' } else { T 'res.mark.err' })
        $l += $mark + ' – ' + $r.T
        if ($r.F) { $l += '      ' + (T 'chk.howto') + ' ' + $r.F }
    }
    [void](Save-Result 'check' $l @() ($why -ne 'auto'))
}
function Save-ProResult([string]$k) {
    $txt = Get-ProText $k; if (-not $txt) { return $null }
    return (Save-Result ('pro.' + $k) @($txt -split "`r?`n" | Select-Object -Skip 1) @() $false)
}
function Save-GameResult($gm) {
    $img = $null
    try { $img = New-Object Drawing.Bitmap $gm.Chart.Width, $gm.Chart.Height; $gm.Chart.DrawToBitmap($img, (New-Object Drawing.Rectangle(0, 0, $img.Width, $img.Height))) } catch { $img = $null }
    $l = @((TF 'res.sp.when' (Get-Date).ToString('F', $Cul)), '') + @(([string]$gm.Res.Text) -split "`r?`n")
    [void](Save-Result 'game' $l @($img) $true)
    if ($img) { $img.Dispose() }
}
function Save-IncidentResult($rec) {
    [void](Save-Result 'incident' @((Get-IncidentDetail $rec) -split "`r?`n") @() $false)
}
function Open-ResultDir { try { Start-Process explorer.exe ('"' + (Get-ResultDir) + '"') } catch { } }
