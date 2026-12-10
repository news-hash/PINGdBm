$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'FritzReadOnly.ps1')
$n=0
function Assert($Name,$Value){if(-not $Value){throw $Name};$script:n++;"PASS: $Name"}
$r=Get-FritzWanTraffic 'http://127.0.0.1:18762/'
Assert 'Real local IGD descriptor and SOAP response are parsed' ($r.Down -eq 8 -and $r.Up -eq 0.064)
$bad=$false;try{[void](Read-SafeRouterXml '<!DOCTYPE x [<!ENTITY a SYSTEM "file:///etc/hostname">]><x>&a;</x>')}catch{$bad=$true}
Assert 'Router XML does not allow external entities' $bad
$bad=$false;try{[void](Get-FritzWanTraffic 'https://127.0.0.1:18762/')}catch{$bad=$true}
Assert 'Unexpected scheme is rejected' $bad
function Invoke-FritzRead {param($Url,$Body,$Action);return (Read-SafeRouterXml '<root><service><serviceType>urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1</serviceType><controlURL>http://example.com/control</controlURL></service></root>')}
$bad=$false;try{[void](Get-FritzWanTraffic 'http://127.0.0.1:18762/')}catch{$bad=($_.Exception.Message -eq 'FRITZ_CONTROL_NOT_LOCAL')}
Assert 'Descriptor cannot redirect control calls to another host' $bad
function Invoke-FritzRead {param($Url,$Body,$Action);if(-not $Body){return (Read-SafeRouterXml '<root><service><serviceType>urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1</serviceType><controlURL>/control</controlURL></service></root>')};return (Read-SafeRouterXml '<result><NewByteReceiveRate>-10</NewByteReceiveRate><NewByteSendRate>broken</NewByteSendRate></result>')}
$bad=$false;try{[void](Get-FritzWanTraffic 'http://127.0.0.1:18762/')}catch{$bad=($_.Exception.Message -eq 'FRITZ_NO_RATE_VALUES')}
Assert 'Invalid and negative router data is not reported as valid' $bad
function Invoke-FritzRead {param($Url,$Body,$Action);return (Read-SafeRouterXml '<root />')}
$bad=$false;try{[void](Get-FritzWanTraffic 'http://127.0.0.1:18762/')}catch{$bad=($_.Exception.Message -eq 'FRITZ_IGD_NOT_AVAILABLE')}
Assert 'Missing capability is explicitly reported' $bad
"RESULT: $n FRITZ checks OK (fixture only, no hardware test)"
