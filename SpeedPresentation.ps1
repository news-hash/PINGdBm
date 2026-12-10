function Format-Speed($Mbit) {
    if($null -eq $Mbit){return '—'}
    $v=[double]$Mbit
    if($v -gt 0 -and $v -lt 0.001){return (($v*1000000).ToString('0.#',$Cul)+' bit/s')}
    if($v -gt 0 -and $v -lt 1){return (($v*1000).ToString('0.#',$Cul)+' kbit/s')}
    return ($v.ToString('0.#',$Cul)+' Mbit/s')
}
