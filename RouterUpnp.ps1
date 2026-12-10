# PINGdBm - read-only router adapters that need no password
#
# 1) UPnP IGD ("Internet Gateway Device"): understood by most home routers worldwide when UPnP is on
#    (FRITZ!Box, Speedport, Vodafone Station, Swisscom Internet-Box, A1/Magenta boxes, Livebox, Freebox, Bbox, SFR Box,
#     Netgear, ASUS, TP-Link, Linksys, NEC Aterm, Buffalo ...). Reads: traffic of the internet line, line speed (sync),
#     link up/down, how long the internet connection has been up (a reset = new dial-in / resync), a fingerprint of the public IP.
#    Never: port mappings, settings, anything that writes.
# 2) T-Mobile Home Internet / Nokia FastMile style 5G gateways (US): their status page is open on the home network
#    (signal, bands, cell) - read only.
# All addresses must be local (private ranges); XML is read without DTD; answers are size limited.

function Test-LocalHost([string]$h) {
    $ip = $null
    if (-not [Net.IPAddress]::TryParse($h, [ref]$ip)) { return $false }
    $b = $ip.GetAddressBytes(); if ($b.Length -ne 4) { return $false }
    return ($b[0] -eq 10) -or ($b[0] -eq 192 -and $b[1] -eq 168) -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 169 -and $b[1] -eq 254)
}
function Invoke-UpnpHttp([uri]$Url, [string]$Body = '', [string]$Soap = '') {
    if ($Url.Scheme -ne 'http' -or $Url.UserInfo -or -not (Test-LocalHost $Url.Host)) { throw 'UPNP_NOT_LOCAL' }
    $rq = [Net.HttpWebRequest]::Create($Url); $rq.Timeout = 1500; $rq.ReadWriteTimeout = 1500; $rq.AllowAutoRedirect = $false; $rq.Proxy = $null
    if ($Body) {
        $rq.Method = 'POST'; $rq.ContentType = 'text/xml; charset="utf-8"'; $rq.Headers.Add('SOAPAction', '"' + $Soap + '"')
        $bytes = [Text.Encoding]::UTF8.GetBytes($Body); $rq.ContentLength = $bytes.Length
        $stream = $rq.GetRequestStream(); try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    }
    $response = $null; $reader = $null
    try {
        $response = $rq.GetResponse(); $reader = New-Object IO.StreamReader($response.GetResponseStream())
        $buf = New-Object char[] 262145; $n = $reader.ReadBlock($buf, 0, $buf.Length); if ($n -gt 262144) { throw 'UPNP_TOO_LARGE' }
        return [string]::new($buf, 0, $n)
    } finally { if ($reader) { $reader.Dispose() }; if ($response) { $response.Dispose() }; $rq.Abort() }
}

# find the router's description through SSDP (a short multicast question on the home network, answered only by UPnP devices)
function Find-IgdLocation([string]$gw) {
    $udp = New-Object Net.Sockets.UdpClient(0); $udp.Client.ReceiveTimeout = 400
    try {
        foreach ($stv in @('urn:schemas-upnp-org:device:InternetGatewayDevice:2', 'urn:schemas-upnp-org:device:InternetGatewayDevice:1')) {
            $msg = "M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 1`r`nST: $stv`r`n`r`n"
            $b = [Text.Encoding]::ASCII.GetBytes($msg); [void]$udp.Send($b, $b.Length, (New-Object Net.IPEndPoint([Net.IPAddress]::Parse('239.255.255.250'), 1900)))
        }
        $until = (Get-Date).AddMilliseconds(1600)
        while ((Get-Date) -lt $until) {
            $ep = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
            try { $data = $udp.Receive([ref]$ep) } catch { continue }
            $txt = [Text.Encoding]::ASCII.GetString($data)
            $m = [regex]::Match($txt, '(?im)^LOCATION:\s*(\S+)')
            if (-not $m.Success) { continue }
            $loc = $null; if (-not [uri]::TryCreate($m.Groups[1].Value, 'Absolute', [ref]$loc)) { continue }
            # only the router itself (the answer must come from the gateway and point to it)
            if ($loc.Host -eq $gw -and $ep.Address.ToString() -eq $gw) { return $loc.AbsoluteUri }
        }
    } finally { $udp.Close() }
    return $null
}

# read the description once and remember where the services answer
function Get-IgdInfo([string]$location) {
    $base = [uri]$location
    $doc = Read-SafeRouterXml (Invoke-UpnpHttp $base)
    $info = @{ Base = $base; Common = $null; Conn = $null; ConnType = ''; Fritz = ($base.Port -eq 49000); Last = $null; Name = '' }
    $fn = $doc.SelectSingleNode("//*[local-name()='device']/*[local-name()='friendlyName']"); if ($fn) { $info.Name = [string]$fn.InnerText }
    foreach ($svc in @($doc.SelectNodes("//*[local-name()='service']"))) {
        $type = [string]$svc.SelectSingleNode("*[local-name()='serviceType']").InnerText
        $ctl = [string]$svc.SelectSingleNode("*[local-name()='controlURL']").InnerText
        $url = [uri]::new($base, $ctl)
        if ($url.Host -ne $base.Host -or $url.Port -ne $base.Port -or $url.UserInfo) { continue }
        if ($type -like 'urn:schemas-upnp-org:service:WANCommonInterfaceConfig:*' -and -not $info.Common) { $info.Common = @{ Url = $url; Type = $type } }
        elseif (($type -like 'urn:schemas-upnp-org:service:WANIPConnection:*' -or $type -like 'urn:schemas-upnp-org:service:WANPPPConnection:*') -and -not $info.Conn) { $info.Conn = @{ Url = $url; Type = $type } }
    }
    if (-not $info.Common -and -not $info.Conn) { throw 'IGD_NO_WAN_SERVICE' }
    return $info
}

function Invoke-IgdAction($svc, [string]$action) {
    $body = '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:' + $action + ' xmlns:u="' + $svc.Type + '" /></s:Body></s:Envelope>'
    $doc = Read-SafeRouterXml (Invoke-UpnpHttp $svc.Url $body ($svc.Type + '#' + $action))
    $h = @{}
    foreach ($n in @($doc.SelectNodes("//*[local-name()='Body']/*/*"))) { $h[$n.LocalName] = [string]$n.InnerText }
    return $h
}
function Get-LongOf($h, [string]$k) { $v = 0L; if ($h -and $h.ContainsKey($k) -and [long]::TryParse([string]$h[$k], [ref]$v)) { return $v }; return $null }

# one reading: traffic (Mbit/s), line speed (kbit/s), link state, connection uptime (s), fingerprint of the public IP
function Read-Igd($info) {
    $r = @{ Down = $null; Up = $null; SyncDown = $null; SyncUp = $null; LinkUp = $null; Uptime = $null; IpTag = ''; Status = '' }
    $now = Get-Date
    if ($info.Common) {
        if ($info.Fritz) {
            try { $a = Invoke-IgdAction $info.Common 'GetAddonInfos'; $d = Get-LongOf $a 'NewByteReceiveRate'; $u = Get-LongOf $a 'NewByteSendRate'; if ($null -ne $d) { $r.Down = $d * 8 / 1e6 }; if ($null -ne $u) { $r.Up = $u * 8 / 1e6 } } catch { }
        }
        if ($null -eq $r.Down) {
            # rate from the byte counters (32-bit counters wrap at 4 GB)
            try {
                $rx = Get-LongOf (Invoke-IgdAction $info.Common 'GetTotalBytesReceived') 'NewTotalBytesReceived'
                $tx = Get-LongOf (Invoke-IgdAction $info.Common 'GetTotalBytesSent') 'NewTotalBytesSent'
                if ($info.Last -and $null -ne $rx -and $null -ne $tx) {
                    $dt = ($now - $info.Last.T).TotalSeconds
                    if ($dt -gt 0.5 -and $dt -lt 30) {
                        $dr = $rx - $info.Last.Rx; if ($dr -lt 0) { $dr += 4294967296 }; $ds = $tx - $info.Last.Tx; if ($ds -lt 0) { $ds += 4294967296 }
                        if ($dr -lt 4294967296 -and $ds -lt 4294967296) { $r.Down = [math]::Round($dr * 8 / 1e6 / $dt, 1); $r.Up = [math]::Round($ds * 8 / 1e6 / $dt, 1) }
                    }
                }
                if ($null -ne $rx -and $null -ne $tx) { $info.Last = @{ T = $now; Rx = $rx; Tx = $tx } }
            } catch { }
        }
        try {
            $lp = Invoke-IgdAction $info.Common 'GetCommonLinkProperties'
            $sd = Get-LongOf $lp 'NewLayer1DownstreamMaxBitRate'; $su = Get-LongOf $lp 'NewLayer1UpstreamMaxBitRate'
            if ($sd -gt 0) { $r.SyncDown = [math]::Round($sd / 1000.0) }; if ($su -gt 0) { $r.SyncUp = [math]::Round($su / 1000.0) }
            if ($lp.ContainsKey('NewPhysicalLinkStatus')) { $r.LinkUp = ([string]$lp['NewPhysicalLinkStatus'] -eq 'Up') }
        } catch { }
    }
    if ($info.Conn) {
        try {
            $si = Invoke-IgdAction $info.Conn 'GetStatusInfo'
            $r.Status = [string]$si['NewConnectionStatus']; $r.Uptime = Get-LongOf $si 'NewUptime'
            if ($r.Status -and $null -eq $r.LinkUp) { $r.LinkUp = ($r.Status -eq 'Connected') }
        } catch { }
        try {
            $ex = [string](Invoke-IgdAction $info.Conn 'GetExternalIPAddress')['NewExternalIPAddress']
            if ($ex) { $sha = [Security.Cryptography.SHA256]::Create(); try { $r.IpTag = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes('PINGdBm|' + $ex)), 0, 3) -replace '-', '') } finally { $sha.Dispose() } }
        } catch { }
    }
    if ($null -eq $r.Down -and $null -eq $r.SyncDown -and $null -eq $r.Uptime -and -not $r.Status) { throw 'IGD_NO_VALUES' }
    return $r
}

# T-Mobile Home Internet gateways (Arcadyan KVD21, Sagemcom FAST 5688W, G4AR, G4SE) and Nokia FastMile 5G21
function Read-TmHome([string]$ip, $s) {
    if (-not (Test-LocalHost $ip)) { throw 'NOT_LOCAL' }
    $j = $null
    try { $j = (Invoke-UpnpHttp ([uri]('http://' + $ip + '/TMI/v1/gateway?get=all'))) | ConvertFrom-Json } catch { }
    if ($j -and $j.signal) {
        $g4 = $j.signal.'4g'; $g5 = $j.signal.'5g'; $bands = @()
        if ($g4) { $s.Rsrp4 = $g4.rsrp; $s.Sinr4 = $g4.sinr; $bands += @($g4.bands | ForEach-Object { ([string]$_).ToUpperInvariant() -replace '^B', 'B' }) }
        if ($g5) { $s.Rsrp5 = $g5.rsrp; $s.Sinr5 = $g5.sinr; $bands += @($g5.bands | ForEach-Object { ([string]$_).ToLowerInvariant() }) }
        $s.Band = ($bands | Where-Object { $_ }) -join '+'
        $cell = @{}
        if ($g4) { $cell['rsrq'] = [string]$g4.rsrq; $cell['rssi'] = [string]$g4.rssi; $cell['cell_id'] = [string]$g4.cid + '/' + [string]$g4.eNBID }
        if ($g5) { $cell['nrrsrq'] = [string]$g5.rsrq; if (-not $cell['cell_id']) { $cell['cell_id'] = [string]$g5.cid + '/' + [string]$g5.gNBID } }
        return $cell
    }
    # Nokia FastMile
    $k = (Invoke-UpnpHttp ([uri]('http://' + $ip + '/fastmile_radio_status_web_app.cgi'))) | ConvertFrom-Json
    $l = @($k.cell_LTE_stats_cfg)[0].stat; $n = @($k.cell_5G_stats_cfg)[0].stat
    $cell = @{}
    if ($l) { $s.Rsrp4 = $l.RSRPCurrent; $s.Sinr4 = $l.SNRCurrent; $cell['rsrq'] = [string]$l.RSRQCurrent; $cell['pci'] = [string]$l.PCI; $s.Band = 'B' + [string]$l.Band }
    if ($n) { $s.Rsrp5 = $n.RSRPCurrent; $s.Sinr5 = $n.SNRCurrent; $cell['nrpci'] = [string]$n.PCI; if ($n.Band) { $s.Band = (@($s.Band, ('n' + [string]$n.Band)) | Where-Object { $_ }) -join '+' } }
    if (-not $l -and -not $n) { throw 'TMHOME_NO_VALUES' }
    return $cell
}
