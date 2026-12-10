# Read-only AVM IGD adapter. No credentials, port mappings or configuration writes.
function Read-SafeRouterXml([string]$Text) {
    if($Text.Length -gt 524288){throw 'ROUTER_XML_TOO_LARGE'}
    $settings=New-Object Xml.XmlReaderSettings;$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
    $reader=[Xml.XmlReader]::Create((New-Object IO.StringReader($Text)),$settings)
    try{$doc=New-Object Xml.XmlDocument;$doc.XmlResolver=$null;$doc.Load($reader);return ,$doc}finally{$reader.Dispose()}
}
function Invoke-FritzRead([uri]$Url,[string]$Body='',[string]$Action='') {
    $rq=[Net.HttpWebRequest]::Create($Url);$rq.Timeout=1200;$rq.ReadWriteTimeout=1200;$rq.AllowAutoRedirect=$false;$rq.Proxy=$null
    if($Body){
        $rq.Method='POST';$rq.ContentType='text/xml; charset="utf-8"';$rq.Headers.Add('SOAPAction','"urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1#'+$Action+'"')
        $bytes=[Text.Encoding]::UTF8.GetBytes($Body);$rq.ContentLength=$bytes.Length
        $stream=$rq.GetRequestStream();try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
    }
    $response=$null;$reader=$null
    try{$response=$rq.GetResponse();$reader=New-Object IO.StreamReader($response.GetResponseStream());return (Read-SafeRouterXml $reader.ReadToEnd())}
    finally{if($reader){$reader.Dispose()};if($response){$response.Dispose()};$rq.Abort()}
}
function Get-FritzWanTraffic([string]$BaseUrl) {
    $base=[uri]$BaseUrl
    if($base.Scheme -ne 'http' -or $base.UserInfo){throw 'INVALID_FRITZ_ENDPOINT'}
    $desc=Invoke-FritzRead ([uri]::new($base,'/igddesc.xml'))
    $service=$desc.SelectSingleNode("//*[local-name()='service'][*[local-name()='serviceType' and text()='urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1']]")
    if(-not $service){throw 'FRITZ_IGD_NOT_AVAILABLE'}
    $path=$service.SelectSingleNode("*[local-name()='controlURL']").InnerText
    $url=[uri]::new($base,$path)
    if($url.Scheme -ne $base.Scheme -or $url.Host -ne $base.Host -or $url.Port -ne $base.Port -or $url.UserInfo){throw 'FRITZ_CONTROL_NOT_LOCAL'}
    $body='<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetAddonInfos xmlns:u="urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1" /></s:Body></s:Envelope>'
    $answer=Invoke-FritzRead $url $body 'GetAddonInfos'
    $result=@{Down=$null;Up=$null;Source='FRITZ! IGD'}
    foreach($pair in @(@('Down','NewByteReceiveRate'),@('Up','NewByteSendRate'))){
        $node=$answer.SelectSingleNode("//*[local-name()='$($pair[1])']");$v=0L
        if($node -and [long]::TryParse($node.InnerText,[ref]$v) -and $v -ge 0){$result[$pair[0]]=[double]$v*8/1e6}
    }
    if($null -eq $result.Down -and $null -eq $result.Up){throw 'FRITZ_NO_RATE_VALUES'}
    return $result
}
