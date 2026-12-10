# Passive counters only. No packets, speed probe, external tools or installation.
function Get-LocalTrafficCounters {
    $items=@{};$names=@{};$readError=''
    try{$interfaces=[Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()}catch{$interfaces=@();$readError=$_.Exception.Message}
    foreach($nic in $interfaces) {
        if($nic.OperationalStatus -ne [Net.NetworkInformation.OperationalStatus]::Up){continue}
        if($nic.NetworkInterfaceType -notin @([Net.NetworkInformation.NetworkInterfaceType]::Ethernet,[Net.NetworkInformation.NetworkInterfaceType]::Wireless80211,[Net.NetworkInformation.NetworkInterfaceType]::GigabitEthernet,[Net.NetworkInformation.NetworkInterfaceType]::FastEthernetT)){continue}
        try {
            $v=$nic.GetIPStatistics()
            $items[$nic.Id]=@{Received=[double]$v.BytesReceived;Sent=[double]$v.BytesSent}
            $names[$nic.Id]=$nic.Name
        }catch{}
    }
    return @{Stamp=([double][Diagnostics.Stopwatch]::GetTimestamp()/[Diagnostics.Stopwatch]::Frequency);Counters=$items;Names=$names;Time=(Get-Date);ReadError=$readError}
}
function Measure-LocalTraffic($Previous,$Current,[string]$Adapter='all') {
    $out=@{Down=$null;Up=$null;Time=$Current.Time;Names=@();Count=0}
    if(-not $Previous){return $out}
    $seconds=$Current.Stamp-$Previous.Stamp
    if($seconds -lt 0.1 -or $seconds -gt 10){return $out}
    $received=0.0;$sent=0.0
    foreach($id in $Current.Counters.Keys){
        if($Adapter -ne 'all' -and $id -ne $Adapter){continue}
        if(-not $Previous.Counters.ContainsKey($id)){continue}
        $now=$Current.Counters[$id];$old=$Previous.Counters[$id]
        if($now.Received -lt $old.Received -or $now.Sent -lt $old.Sent){continue}
        $received+=$now.Received-$old.Received;$sent+=$now.Sent-$old.Sent
        $out.Count++;$out.Names+= $Current.Names[$id]
    }
    if($out.Count){$out.Down=$received*8/1e6/$seconds;$out.Up=$sent*8/1e6/$seconds}
    return $out
}
