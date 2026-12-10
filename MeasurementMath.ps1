# Shared interval definitions for UI, worker and repeatable offline tests.
function New-SpeedInterval([double]$Start,[double]$End,[double]$Bytes,[string]$Kind,[string]$Round='') {
    foreach($v in @($Start,$End,$Bytes)){if([double]::IsNaN($v) -or [double]::IsInfinity($v)){throw 'Invalid interval number'}}
    if($End -le $Start -or $Bytes -lt 0){throw 'Invalid interval duration or byte count'}
    [pscustomobject]@{Start=$Start;End=$End;Seconds=($End-$Start);Bytes=$Bytes;Value=($Bytes*8.0/1e6/($End-$Start));Kind=$Kind;Round=$Round;Provisional=$false}
}
function Get-SpeedIntervalStats($Intervals) {
    $bytes=0.0;$seconds=0.0;$min=$null;$max=$null;$count=0
    foreach($i in $Intervals){
        if($null -eq $i){continue}
        if($i.Seconds -le 0 -or $i.Bytes -lt 0){throw 'Invalid speed interval'}
        $v=[double]$i.Bytes*8.0/1e6/[double]$i.Seconds
        if([double]::IsNaN($v) -or [double]::IsInfinity($v)){throw 'Invalid speed interval'}
        $bytes+=$i.Bytes;$seconds+=$i.Seconds;$count++
        if($null -eq $min -or $v -lt $min){$min=$v};if($null -eq $max -or $v -gt $max){$max=$v}
    }
    $avg=$null;if($seconds -gt 0){$avg=$bytes*8.0/1e6/$seconds}
    [pscustomobject]@{Min=$min;Avg=$avg;Max=$max;Bytes=$bytes;Seconds=$seconds;Count=$count}
}
function Get-ConfirmedUploadIntervals($Records,[double]$Start,[double]$End,[string]$Round='') {
    # Confirmed requests are apportioned uniformly over their request duration.
    # This is an application-transfer estimate, not per-packet timestamping.
    if($End -le $Start -or ($null -eq $Records -or $Records.Count -eq 0)){return}
    for($t=$Start;$t -lt $End;$t+=1.0){
        $to=[math]::Min($End,$t+1.0);$bytes=0.0
        foreach($r in $Records){
            if($r[1] -le $r[0] -or $r[2] -lt 0){throw 'Invalid confirmed upload record'}
            $overlap=[math]::Min($to,[double]$r[1])-[math]::Max($t,[double]$r[0])
            if($overlap -gt 0){$bytes += $r[2]*$overlap/($r[1]-$r[0])}
        }
        New-SpeedInterval $t $to $bytes 'up' $Round
    }
}
function Protect-SpeedSummary($Result) {
    if($null -eq $Result){return $null}
    $bad=$false
    foreach($kind in @('Down','Up')){
        $minKey=$kind+'Min';$maxKey=$kind+'Max'
        $min=$Result.$minKey;$avg=$Result.$kind;$max=$Result.$maxKey
        if($null -eq $min -and $null -eq $max){continue}
        $valid=$null -ne $min -and $null -ne $avg -and $null -ne $max
        if($valid){
            foreach($n in @($min,$avg,$max)){if([double]::IsNaN([double]$n) -or [double]::IsInfinity([double]$n)){$valid=$false}}
            if($min -lt 0 -or $min -gt $avg -or $avg -gt $max){$valid=$false}
        }
        if(-not $valid){$Result.$minKey=$null;$Result.$maxKey=$null;$bad=$true}
    }
    if($bad){
        if($Result -is [hashtable]){$Result['StatsWarning']=$true}
        else{$Result | Add-Member -NotePropertyName StatsWarning -NotePropertyValue $true -Force}
    }
    return $Result
}
