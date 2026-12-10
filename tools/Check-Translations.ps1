# Checks all language files against lang\de.lang (the original):
#  - every key used in PINGdBm.ps1 with T '...' / TF '...' exists in de.lang
#  - missing / extra keys per language
#  - placeholders {0} {1} ... are the same as in German
# Exit code 0 = OK, 1 = problems found. Missing keys in languages other than de/en are only warnings (English is the fallback).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$langDir = Join-Path $root 'lang'

function Read-Lang([string]$path) {
    $map = @{}
    foreach ($line in [IO.File]::ReadAllLines($path, [Text.Encoding]::UTF8)) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#') -or $t.StartsWith('@')) { continue }
        $i = $t.IndexOf('=')
        if ($i -lt 1) { continue }
        $map[$t.Substring(0, $i).Trim()] = $t.Substring($i + 1).Trim()
    }
    return $map
}
function Get-Holders([string]$text) {
    $list = @()
    foreach ($mt in [regex]::Matches($text, '\{(\d+)\}')) { $list += $mt.Groups[1].Value }
    return (@($list | Sort-Object -Unique) -join ',')
}

$de = Read-Lang (Join-Path $langDir 'de.lang')
$bad = 0

$code = ((Get-ChildItem $root -Filter '*.ps1' | ForEach-Object {[IO.File]::ReadAllText($_.FullName,[Text.Encoding]::UTF8)}) -join "`n")
foreach ($mt in [regex]::Matches($code, "\bTF?\s+'([a-z0-9_.]+)'")) {
    $k = $mt.Groups[1].Value
    if (-not $de.ContainsKey($k)) { Write-Host ("ERROR  de: key used in code but missing: " + $k); $bad++ }
}

foreach ($f in Get-ChildItem $langDir -Filter '*.lang' | Sort-Object Name) {
    $lc = $f.BaseName
    $map = Read-Lang $f.FullName
    $missing = @($de.Keys | Where-Object { -not $map.ContainsKey($_) })
    $extra = @($map.Keys | Where-Object { -not $de.ContainsKey($_) })
    $ph = 0
    foreach ($k in $map.Keys) {
        if ($de.ContainsKey($k) -and (Get-Holders $de[$k]) -ne (Get-Holders $map[$k])) { Write-Host ("ERROR  " + $lc + ": placeholders differ in " + $k); $ph++ }
        $rest = [regex]::Replace($map[$k], '\{\d+\}', '')
        if ($rest -match '[{}]') { Write-Host ("ERROR  " + $lc + ": stray brace in " + $k); $ph++ }
    }
    $level = 'OK   '
    if ($ph) { $level = 'ERROR'; $bad += $ph }
    if ($missing.Count -and ($lc -eq 'en')) { $level = 'ERROR'; $bad += $missing.Count }
    elseif ($missing.Count -and $level -eq 'OK   ') { $level = 'WARN ' }
    Write-Host ("{0}  {1}: {2} keys, {3} missing, {4} extra" -f $level, $lc, $map.Count, $missing.Count, $extra.Count)
    foreach ($k in $missing | Select-Object -First 15) { Write-Host ("         missing: " + $k) }
}
if ($bad) { Write-Host ("{0} problem(s) found" -f $bad); exit 1 }
Write-Host 'translations OK'
exit 0
