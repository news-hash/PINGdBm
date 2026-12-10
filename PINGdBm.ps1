#requires -Version 5.1
<#
  PINGdBm 2 - find the best spot for your LTE/5G router, log outages and measure real speed
  ---------------------------------------------------------------------------------------------
  - reads 5G/4G signal values (RSRP, SINR, band, cell) from Huawei HiLink routers, every 2 seconds
  - other routers: ping, outages and speed (no signal values)
  - live chart, CSV logging on the USB stick (nothing is installed or copied to Windows)
  - "Find the best spot": 1-minute measurement per spot incl. speed test, up to 10 spots, search beep
  - Speed test Pro: download, upload, ping, ping under load (bufferbloat), jitter, packet loss, DNS
  - daily profile, floor plan heatmap, PDF report, problem check with fixes, 16 languages
  Start: double-click "Start-PINGdBm.bat". Windows 10/11 with Windows PowerShell 5.1 (built in).
  License: PolyForm Noncommercial 1.0.0 (see LICENSE)
#>
param([switch]$Check, [switch]$Demo, [switch]$SelfTest, [switch]$NoSplash, [switch]$ShowConsole, [switch]$Speak, [switch]$Big, [long]$LaunchTicks = 0)
# start times: how long each part of the start takes (written to measurements\start-times.txt, so a slow start can be found)
$StartClock = [Diagnostics.Stopwatch]::StartNew(); $StartMarks = New-Object System.Collections.Generic.List[string]
function Mark-Start([string]$n) { $StartMarks.Add($n + '=' + [int]$StartClock.ElapsedMilliseconds) }

$ErrorActionPreference = 'Stop'
$AppVersion = '2.4.0-beta.50'
$AppTitle   = 'PINGdBm'

# newer accessibility of Windows Forms (screen reader notifications); must be switched on before Windows Forms loads
foreach ($sw in @('Switch.UseLegacyAccessibilityFeatures', 'Switch.UseLegacyAccessibilityFeatures.2', 'Switch.UseLegacyAccessibilityFeatures.3')) { try { [AppContext]::SetSwitch($sw, $false) } catch { } }
try {
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
# an error inside a button or timer must never close the whole program: it is caught, logged and shown (see further below)
try { [Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::CatchException) } catch { }
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# C# parts are compiled only once and then kept as a DLL in pingdbm\cache (on the stick): later starts are seconds faster.
# If the folder is read-only, they are compiled in memory as before.
function Import-CSharp([string]$name, [string]$probe, [string]$source, [string[]]$refs) {
    $hash = ''
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($source + '|' + $PSVersionTable.CLRVersion)) | Select-Object -First 6 | ForEach-Object { $_.ToString('x2') }) -join '')
        $sha.Dispose()
    } catch { }
    $dir = Join-Path $ScriptDir 'cache'
    $dll = Join-Path $dir ($name + '-' + $hash + '.dll')
    # the .exe may be compiling this library right now (first start of a new version, at the same time as PowerShell starts): wait for it
    $flag = Join-Path $dir ($name + '.compiling')
    if ($hash -and -not (Test-Path $dll) -and (Test-Path $flag)) { $w0 = [Diagnostics.Stopwatch]::StartNew(); while ($w0.Elapsed.TotalSeconds -lt 20 -and (Test-Path $flag) -and -not (Test-Path $dll)) { Start-Sleep -Milliseconds 100 } }
    if ($hash -and (Test-Path $dll)) { try { Add-Type -Path $dll } catch { }; if ($probe -as [type]) { return } }
    if ($hash) {
        try {
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            Get-ChildItem -Path $dir -Filter ($name + '-*.dll') -ErrorAction SilentlyContinue | ForEach-Object { try { Remove-Item $_.FullName -Force } catch { } }
            Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -OutputAssembly $dll -OutputType Library
            if (-not ($probe -as [type])) { Add-Type -Path $dll }
        } catch { }
        if ($probe -as [type]) { return }
    }
    Add-Type -TypeDefinition $source -ReferencedAssemblies $refs
}
try {
    if (-not ('SF.Native' -as [type])) {
        Import-CSharp 'native' 'SF.Native' @'
using System; using System.Runtime.InteropServices;
namespace SF {
  public static class Native {
    [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr hIcon);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  }
}
'@ @('System.dll')
    }
} catch { }
# no console window next to the program (fallback if the start file could not hide it)
if (-not $SelfTest -and -not $ShowConsole) { try { $cw = [SF.Native]::GetConsoleWindow(); if ($cw -ne [IntPtr]::Zero) { [void][SF.Native]::ShowWindow($cw, 0) } } catch { } }
if (-not $SelfTest) { try { [void][SF.Native]::SetProcessDPIAware() } catch { } }   # sharp text instead of blurry upscaling
[System.Windows.Forms.Application]::EnableVisualStyles()

# ------------------------------------------------------------------ paths (everything stays next to the script, e.g. on the USB stick)
$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile  = Join-Path $ScriptDir 'settings.ini'
$LangDir     = Join-Path $ScriptDir 'lang'
$DataDir     = Join-Path $ScriptDir 'data'
$LogRoot     = Join-Path $ScriptDir 'measurements'
$AssetDir    = Join-Path $ScriptDir 'assets'
$StickLogDir = $LogRoot
if ($Demo) { $StickLogDir = Join-Path $LogRoot 'demo' }
$Inv         = [Globalization.CultureInfo]::InvariantCulture
$Cul         = [Globalization.CultureInfo]::CurrentCulture
$IntervalMs  = 2000
# support link (PayPal.me, Ko-fi, GitHub Sponsors ...): shown on the start page and under tools only when set
$DonateUrl   = ''

# ------------------------------------------------------------------ settings
$cfg = @{ Lang = ''; Country = ''; RouterIp = '192.168.8.1'; RouterModel = 'none'; TarifDown = '100'; TarifUp = '20'; MaxMB = '300'; AutoBudget = '1'; SpeedDur = '20'
          CompactMode = 'live'; CompactFields = 'Down,Up,Ping'; CompactAdapter = 'all'; CompactTop = '0'; CompactLock = '0'; CompactSnap = '1'; IncAuto = '1'; KeepResults = '0'; RouterName = ''; Isp = ''; Voice = ''; SpeakExpert = '0'; CompactOpacity = '100'; CompactPos = ''; CompactW = ''; CompactH = ''; Speak = '0'; SpeakOut = 'auto'; SpeakRate = '1'; SpeakSet = '0'; BigText = '0'; AutoMin = '0'; Notify = '1'; Splash = '1'; IpAuto = '1'; SecWarn = '1'; LongStart = ''; LongEnd = ''; LongIv = '15'; LongLastStart = ''; LongLastEnd = ''; Theme = 'auto'; Accent = '0'; Setup = '0'; DataDate = ''; DataMB = '0'; Password = ''; PwPlain = ''; RememberPw = $false }
$oldCfg = Join-Path $ScriptDir 'einstellungen.txt'
$cfgSource = $ConfigFile
if (-not (Test-Path $ConfigFile) -and (Test-Path $oldCfg)) { $cfgSource = $oldCfg }   # take over settings of version 1
if (Test-Path $cfgSource) {
    foreach ($line in [IO.File]::ReadAllLines($cfgSource, [Text.Encoding]::UTF8)) {
        if ($line -match '^\s*(\w+)\s*=\s*(.*)$') { $cfg[$matches[1]] = $matches[2].Trim() }
    }
    if ($cfg.TarifMbit) { $cfg.TarifDown = $cfg.TarifMbit }
}
# accessible starts (own start files): read aloud for blind people, large and high-contrast view for people who see poorly
if ($Speak) { $cfg.Speak = '1' }
if ($Big) { $cfg.BigText = '1' }
if($cfg.SpeedPresetVersion -ne '4'){$cfg.SpeedDur='20';$cfg.SpeedPresetVersion='4'}
if ($cfg.Password) {
    # encrypted with Windows (DPAPI): only works for the same Windows user on the same PC
    try {
        $sec  = ConvertTo-SecureString $cfg.Password
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        $cfg.PwPlain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        $cfg.RememberPw = $true
    } catch { $cfg.PwPlain = '' }
}

# router address: the Windows default gateway, found fresh at every start (fast, no CIM call)
function Get-GatewayFast {
    $best = ''; $bestRank = 99
    try {
        foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            $nt = [string]$ni.NetworkInterfaceType
            if ($nt -eq 'Loopback' -or $nt -eq 'Tunnel') { continue }
            $rank = 5
            if ($nt -like '*Ethernet*') { $rank = 1 } elseif ($nt -eq 'Wireless80211') { $rank = 2 }
            if ($ni.Description -match 'Virtual|VPN|Hyper-V|VMware|VirtualBox|TAP|WireGuard|Tailscale|ZeroTier') { $rank += 10 }
            foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                $a = $gw.Address
                if ($a.AddressFamily -eq 'InterNetwork' -and $a.ToString() -ne '0.0.0.0' -and $rank -lt $bestRank) { $best = $a.ToString(); $bestRank = $rank }
            }
        }
    } catch { }
    return $best
}
$DetectedGw = Get-GatewayFast
# unless the user typed an address of his own, the router is always the device the PC is connected to right now
if ($cfg.IpAuto -ne '0' -and $DetectedGw) { $cfg.RouterIp = $DetectedGw }
# remembers whether an address was chosen by hand (only when Windows actually reports a router)
function Set-IpChoice([string]$ip) {
    $gw = Get-GatewayFast; if ($gw) { $script:DetectedGw = $gw }
    if (-not $gw) { return }
    if ($ip -and $ip -ne $gw) { $cfg.IpAuto = '0' } else { $cfg.IpAuto = '1' }
}
# address for a router type: detected gateway first, otherwise the usual address of that model
function Resolve-RouterIp($rm) {
    $gw = Get-GatewayFast
    if ($cfg.IpAuto -ne '0' -and $gw) { return $gw }
    if ($rm -and $rm.Ip) { return [string]$rm.Ip }
    if ($gw) { return $gw }
    return [string]$cfg.RouterIp
}

function Save-Config {
    $keys  = @('SpeedPresetVersion', 'CompactMode', 'CompactFields', 'CompactAdapter', 'CompactTop', 'CompactLock', 'CompactSnap', 'Voice', 'SpeakExpert', 'EstNormal', 'EstSteps', 'ServerPause', 'CompactOpacity', 'CompactPos', 'CompactW', 'CompactH', 'Speak', 'SpeakOut', 'SpeakRate', 'SpeakSet', 'BigText', 'Lang', 'Country', 'RouterModel', 'RouterIp', 'TarifDown', 'TarifUp', 'MaxMB', 'AutoBudget', 'SpeedDur', 'AutoMin', 'Notify', 'Splash', 'IpAuto', 'SecWarn', 'LongStart', 'LongEnd', 'LongIv', 'LongLastStart', 'LongLastEnd', 'Theme', 'Accent', 'Setup', 'DataDate', 'DataMB', 'IncAuto', 'RouterName', 'Isp', 'KeepResults')
    $lines = @('# PINGdBm settings - stays on the USB stick')
    foreach ($k in $keys) { $lines += ($k + '=' + [string]$cfg[$k]) }
    if ($cfg.RememberPw -and $cfg.PwPlain) {
        try { $lines += ('Password=' + (ConvertTo-SecureString $cfg.PwPlain -AsPlainText -Force | ConvertFrom-SecureString)) } catch { }
    }
    try { [IO.File]::WriteAllLines($ConfigFile, [string[]]$lines, (New-Object Text.UTF8Encoding($false))) } catch { }
}

function Get-Num([string]$t, [double]$def) {
    $v = 0.0
    $t2 = ([string]$t).Trim().Replace(',', '.')
    if ([double]::TryParse($t2, [Globalization.NumberStyles]::Float, $Inv, [ref]$v)) { return $v }
    return $def
}

# ------------------------------------------------------------------ languages (lang\xx.lang, key = text)
function Read-LangFile([string]$path) {
    $h = @{}
    foreach ($line in [IO.File]::ReadAllLines($path, [Text.Encoding]::UTF8)) {
        $t = $line.Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $i = $t.IndexOf('=')
        if ($i -lt 1) { continue }
        $h[$t.Substring(0, $i).Trim()] = $t.Substring($i + 1).Trim().Replace('\n', "`n")
    }
    return $h
}

$Languages = New-Object System.Collections.Generic.List[object]
foreach ($f in @(Get-ChildItem -Path $LangDir -Filter '*.lang' -ErrorAction SilentlyContinue | Sort-Object Name)) {
    try {
        $nm = ''
        foreach ($line in [IO.File]::ReadAllLines($f.FullName, [Text.Encoding]::UTF8)) { if ($line -match '^\s*@name\s*=\s*(.+)$') { $nm = $matches[1].Trim(); break } }
        if ($nm) { $Languages.Add([pscustomobject]@{ Code = $f.BaseName; Name = $nm }) }
    } catch { }
}
function Test-LangCode([string]$code) { return [bool]($code -and (Test-Path (Join-Path $LangDir ($code + '.lang')))) }
if (-not (Test-LangCode $cfg.Lang)) {
    $cfg.Lang = 'en'
    $two = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
    if (Test-LangCode $two) { $cfg.Lang = $two }
}
$Lang = @{}
if (Test-LangCode 'en') { $Lang = Read-LangFile (Join-Path $LangDir 'en.lang') }   # English = fallback for missing texts
if ($cfg.Lang -ne 'en') {
    $over = Read-LangFile (Join-Path $LangDir ($cfg.Lang + '.lang'))
    foreach ($k in @($over.Keys)) { $Lang[$k] = $over[$k] }
}
function T([string]$k) {
    $v = $Lang[$k]
    if ($null -eq $v) { return $k }
    return [string]$v
}
function TF {
    param([string]$k)
    $fmt = T $k
    try { return [string]::Format($Cul, $fmt, [object[]]$args) } catch { return $fmt }
}
Mark-Start 'lang'
$IsRtl    = ([string]$Lang['@rtl'] -eq '1')
$LangFont = [string]$Lang['@font']

# ------------------------------------------------------------------ countries (data\countries.csv)
function Get-CountryName([string]$code) {
    if ($code -eq 'XX') { return (T 'country.other') }
    try {
        $ri = New-Object Globalization.RegionInfo $code
        if ($ri.NativeName -and $ri.NativeName -ne $ri.EnglishName) { return ($ri.NativeName + '  -  ' + $ri.EnglishName) }
        return $ri.EnglishName
    } catch { return $code }
}
$Countries = New-Object System.Collections.Generic.List[object]
$countryFile = Join-Path $DataDir 'countries.csv'
if (Test-Path $countryFile) {
    foreach ($line in [IO.File]::ReadAllLines($countryFile, [Text.Encoding]::UTF8)) {
        if (-not $line -or $line.StartsWith('#') -or $line.StartsWith('code;')) { continue }
        $parts = $line.Split(';')
        if ($parts.Count -lt 6) { continue }
        $Countries.Add([pscustomobject]@{ Code = $parts[0].Trim(); Reg = $parts[1].Trim(); RegUrl = $parts[2].Trim(); Tool = $parts[3].Trim()
                                          ToolUrl = $parts[4].Trim(); Flags = $parts[5].Trim(); Name = '' })
    }
}
if (-not @($Countries | Where-Object { $_.Code -eq 'XX' }).Count) { $Countries.Add([pscustomobject]@{ Code = 'XX'; Reg = ''; RegUrl = ''; Tool = ''; ToolUrl = ''; Flags = ''; Name = '' }) }
foreach ($co in $Countries) { $co.Name = Get-CountryName $co.Code }
# the usual internet providers per country (suggestions when typing - any other name can be entered)
function Get-IspList {
    $m = @{
        DE = @('Telekom', 'Vodafone', '1&1', 'o2 (Telefónica)', 'Deutsche Glasfaser', 'PŸUR', 'NetCologne', 'M-net', 'EWE', 'congstar', 'freenet', 'Starlink')
        AT = @('A1', 'Magenta', 'Drei', 'LIWEST', 'Salzburg AG', 'Kabelplus', 'spusu', 'Starlink')
        CH = @('Swisscom', 'Sunrise', 'Salt', 'Quickline', 'iWay', 'Init7', 'Wingo', 'yallo', 'Starlink')
        US = @('Comcast Xfinity', 'Spectrum', 'AT&T', 'Verizon', 'T-Mobile Home Internet', 'Cox', 'Frontier', 'Optimum', 'Google Fiber', 'CenturyLink / Lumen', 'Starlink')
        JP = @('NTT docomo', 'au (KDDI)', 'SoftBank', 'Rakuten Mobile', 'NTT Flets Hikari', 'NURO Hikari', 'BIGLOBE', 'OCN')
        FR = @('Orange', 'SFR', 'Bouygues Telecom', 'Free', 'RED by SFR', 'Sosh', 'Starlink')
    }
    $k = ([string]$cfg.Country).ToUpperInvariant()
    if ($m.ContainsKey($k)) { return $m[$k] }
    return @($m.Values | ForEach-Object { $_ } | Select-Object -Unique)
}
function Get-Country {
    $hit = @($Countries | Where-Object { $_.Code -eq $cfg.Country })
    if ($hit.Count) { return $hit[0] }
    return @($Countries | Where-Object { $_.Code -eq 'XX' })[0]
}
if (-not $cfg.Country) {
    $cfg.Country = 'XX'
    try {
        $rc = [Globalization.RegionInfo]::CurrentRegion.TwoLetterISORegionName
        if (@($Countries | Where-Object { $_.Code -eq $rc }).Count) { $cfg.Country = $rc }
    } catch { }
}

# GitHub address of the project (data\project.ini, RepoUrl=https://github.com/<user>/<repo>)
$RepoUrl = ''
$projFile = Join-Path $DataDir 'project.ini'
if (Test-Path $projFile) {
    foreach ($line in [IO.File]::ReadAllLines($projFile)) { if ($line -match '^\s*RepoUrl\s*=\s*(https://github\.com/[\w.-]+/[\w.-]+)') { $RepoUrl = $matches[1] } }
}

# ------------------------------------------------------------------ supported routers (all Huawei devices with HiLink web UI share one interface)
# Type: huawei = full support · zte / netgear = signal values experimental (please report!) · generic = ping, outages, speed test
$RouterModels = @(
    @{ Id = 'h153';    Name = 'Huawei 5G CPE 5s (H153-381) / Brovi';                                  Type = 'huawei';  Ip = '192.168.8.1' },
    @{ Id = 'hcpe';    Name = 'Huawei 5G CPE Pro / Pro 2 / CPE 5 / Max (H112, H122, H138, H155, H158)'; Type = 'huawei'; Ip = '192.168.8.1' },
    @{ Id = 'h4g';     Name = 'Huawei 4G CPE (B311, B312, B525, B528, B535, B618, B628, B818)';        Type = 'huawei';  Ip = '192.168.8.1' },
    @{ Id = 'hmob';    Name = 'Huawei Mobile WiFi / USB stick (E5576, E5785, E5787, E3372h, E8372h)';  Type = 'huawei';  Ip = '192.168.8.1' },
    @{ Id = 'hop';     Name = (T 'router.operator');                                                  Type = 'huawei';  Ip = '192.168.8.1' },
    @{ Id = 'zte5';    Name = 'ZTE 5G (MC801A, MC888, MC889, MC7010) ' + (T 'router.beta');           Type = 'zte';     Ip = '192.168.0.1' },
    @{ Id = 'zte4';    Name = 'ZTE 4G (MF286, MF289F, MF296, MF79U, MF971) ' + (T 'router.beta');     Type = 'zte';     Ip = '192.168.0.1' },
    @{ Id = 'netgear'; Name = 'Netgear Nighthawk M1 / M2 / M5 / M6 ' + (T 'router.beta');            Type = 'netgear'; Ip = '192.168.1.1' },
    @{ Id = 'fritz';   Name = 'AVM FRITZ!Box LTE / 5G (6820, 6850, 6860, 6890) ' + (T 'router.basic'); Type = 'fritz'; Ip = '192.168.178.1' },
    @{ Id = 'tplink';  Name = 'TP-Link (Archer MR, NX, Deco 4G/5G) ' + (T 'router.basic');            Type = 'generic'; Ip = '192.168.1.1' },
    @{ Id = 'telt';    Name = 'Teltonika (RUT, RUTX, RUTM) ' + (T 'router.basic');                    Type = 'generic'; Ip = '192.168.1.1' },
    @{ Id = 'zyxel';   Name = 'Zyxel (NR5103, NR7101, LTE3301, LTE5398) ' + (T 'router.basic');       Type = 'generic'; Ip = '192.168.1.1' },
    @{ Id = 'glinet';  Name = 'GL.iNet (Spitz, Puli, Mudi) ' + (T 'router.basic');                    Type = 'generic'; Ip = '192.168.8.1' },
    @{ Id = 'alcatel'; Name = 'Alcatel / TCL (LinkHub, LinkZone) ' + (T 'router.basic');              Type = 'generic'; Ip = '192.168.1.1' },
    @{ Id = 'generic'; Name = (T 'router.generic');                                                   Type = 'generic'; Ip = '' }
)
foreach($rm in $RouterModels){$rm.Name=(T 'router.cat.mobile')+' | '+$rm.Name}
$RouterModels = @(@{Id='none';Name=(T 'router.connection');Type='none';Ip=''}) + @(
 @{Id='dsl';Name=(T 'router.cat.dsl')+' | '+(T 'router.any');Type='generic';Ip=''},
 @{Id='cable';Name=(T 'router.cat.cable')+' | '+(T 'router.any');Type='generic';Ip=''},
 @{Id='fiber';Name=(T 'router.cat.fiber')+' | '+(T 'router.any');Type='generic';Ip=''},
 @{Id='mesh';Name=(T 'router.cat.mesh')+' | '+(T 'router.any');Type='generic';Ip=''}
) + $RouterModels
# Profiles share one read-only driver; firmware capability is checked at runtime.
$RouterModels=@($RouterModels | Where-Object {$_.Id -ne 'fritz'})
foreach($group in @(
 @('dsl',@('7510','7530','7530 AX','7590','7590 AX','7690')),
 @('cable',@('6591 Cable','6660 Cable','6670 Cable','6690 Cable')),
 @('fiber',@('5530 Fiber','5590 Fiber','5690 Pro','5690 XGS')),
 @('mobile',@('6820 LTE','6850 LTE','6850 5G','6860 5G','6890 LTE')),
 @('mesh',@('4050','4060','4690')))){
 foreach($name in $group[1]){$RouterModels+=@{Id=('fritz-'+($name -replace ' ','-').ToLowerInvariant());Name=(T ('router.cat.'+$group[0]))+' | FRITZ!Box '+$name+' · '+(T 'router.fritz.level');Type='fritz';Ip='192.168.178.1'}}
}
$RouterModels+=@{Id='fritz';Name=(T 'router.cat.other')+' | '+(T 'router.fritz.other')+' · '+(T 'router.fritz.level');Type='fritz';Ip='192.168.178.1'}
# routers by country (data\routers.csv): only the entries for the chosen country and the ones sold everywhere
$routerCsv = Join-Path $DataDir 'routers.csv'
if (Test-Path $routerCsv) {
    try {
        foreach ($line in [IO.File]::ReadAllLines($routerCsv, [Text.Encoding]::UTF8)) {
            if (-not $line -or $line.StartsWith('#') -or $line.StartsWith('id;')) { continue }
            $c0 = $line.Split(';'); if ($c0.Count -lt 6) { continue }
            $cc = @($c0[1].Split(',') | ForEach-Object { $_.Trim().ToUpperInvariant() })
            if ($cfg.Country -and $cfg.Country -ne 'XX' -and $cc -notcontains '*' -and $cc -notcontains ([string]$cfg.Country).ToUpperInvariant()) { continue }
            $drv = $c0[4].Trim(); if ($drv -notin @('upnp', 'huawei', 'zte', 'netgear', 'fritz', 'tmhome', 'generic')) { $drv = 'generic' }
            $lvl = switch ($drv) { 'upnp' { T 'router.upnp.level' } 'tmhome' { T 'router.beta' } 'generic' { T 'router.basic' } 'fritz' { T 'router.fritz.level' } default { '' } }
            $cat = $c0[2].Trim(); if ($cat -notin @('dsl', 'cable', 'fiber', 'mobile', 'mesh', 'other')) { $cat = 'other' }
            $RouterModels += @{ Id = $c0[0].Trim(); Name = (T ('router.cat.' + $cat)) + ' | ' + $c0[3].Trim() + $(if ($lvl) { ' · ' + $lvl } else { '' }); Type = $drv; Ip = $c0[5].Trim() }
        }
    } catch { }
}
# "any router" of a wired kind: try UPnP first (line values without password), otherwise ping only
foreach ($rm in $RouterModels) { if ($rm.Id -in @('dsl', 'cable', 'fiber', 'mesh')) { $rm.Type = 'upnp' } }
# sorted by kind of connection, so every group stays together in the list (the order inside a group is kept)
$catOrder = @((T 'router.cat.dsl'), (T 'router.cat.cable'), (T 'router.cat.fiber'), (T 'router.cat.mobile'), (T 'router.cat.mesh'), (T 'router.cat.other'))
$RouterModels = @($RouterModels | ForEach-Object -Begin { $ri = 0 } -Process { $cat = ([string]$_.Name -split ' \| ')[0]; $ci = [array]::IndexOf($catOrder, $cat); if ($_.Id -eq 'none') { $ci = -1 } elseif ($ci -lt 0) { $ci = 99 }; [pscustomobject]@{ K = $ci * 10000 + $ri; M = $_ }; $ri++ } | Sort-Object K | ForEach-Object { $_.M })
# settings store the Id; older versions stored the position in the old list of 5 entries
function Get-ModelIdx([string]$v) {
    $old = @('h153', 'hcpe', 'h4g', 'hmob', 'generic')
    $n = 0
    if ([int]::TryParse($v, [ref]$n) -and $n -ge 0 -and $n -lt $old.Count) { $v = $old[$n] }
    for ($i = 0; $i -lt $RouterModels.Count; $i++) { if ($RouterModels[$i].Id -eq $v) { return $i } }
    return 0
}
$modelIdx = Get-ModelIdx $cfg.RouterModel
if ($modelIdx -lt 0 -or $modelIdx -ge $RouterModels.Count) { $modelIdx = 0 }

$ui = @{ HeadOk = @{}; LogDir = $StickLogDir; CurrentPos = $null; MinAcc = $null; OpenEvent = $null; PendKind = $null; PendTime = $null; LastTime = $null
         Last = $null; Had5G = $false; CsvNote = ''; LastAuto = $null; AutoEvent = $null; CheckForm = $null; CheckRt = $null; CheckWaiting = $false
         BtnData = $null; Pending = (New-Object System.Collections.Generic.List[object]); LogOk = $true; NextRetry = [datetime]::MinValue
         LoadingHistory = $false; Restart = $false; NextAutoTest = [datetime]::MaxValue; SpeedPurpose = ''; LastSpeed = $null; Tray = $null
         AlignForm = $null; CellForm = $null; ProfileForm = $null; PlanForm = $null; InfoForm = $null; LastDoctor = @() }
try { New-Item -ItemType Directory -Force -Path $ui.LogDir | Out-Null } catch { $ui.LogOk = $false }

$sync = [hashtable]::Synchronized(@{
    RouterIp      = $cfg.RouterIp
    RouterType    = $RouterModels[$modelIdx].Type
    Demo          = [bool]$Demo
    DemoJump      = $false
    User          = 'admin'
    Password      = $cfg.PwPlain
    Running       = $true
    Reconnect     = $false
    NeedPassword  = $false
    Tone          = $false
    IntervalMs    = $IntervalMs
    AppVersion    = $AppVersion
    L             = $Lang
    Status        = (T 'st.starting')
    Queue         = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    DiagFile      = Join-Path $ui.LogDir 'diagnose.txt'
    DoctorRequest = $null
    DoctorMode    = $null
    DoctorDone    = $false
    DoctorResult  = @()
    DoctorActions = @()
    Action        = $null
    ActionDone    = $false
    ActionResult  = ''
    Cell          = $null
    Plmn          = ''
    DevInfo       = $null
    ApiOk         = @{}
    LoginMethod   = ''
    SpeedRunning  = $false
    SpeedDone     = $false
    SpeedSamples  = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
    SpeedTrace    = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]')
    SpeedStats    = $null
    SpeedStartedAt = (Get-Date)
    SpeedLive     = $null
    SpeedPhase    = ''
    SpeedPhaseProgress = 0.0
    SpeedStableAt = $null
    SpeedRes      = $null
    SpeedReq      = $null
    SpeedCancel   = $false
    SpeedRound    = ''
    SpeedEnd      = (Get-Date)
})

# ------------------------------------------------------------------ measuring part (runs in the background)
$collector = {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'
    $st = @{ Session = $null; Tokens = @(); LoggedIn = $false; DiagDone = $false; LastSample = $null; DemoV = $null
             ToneQ = $null; ToneLoss = $false; NextBeep = [datetime]::MinValue; Wav = @{}; NextPlmn = [datetime]::MinValue }

    function T([string]$k) { $v = $sync.L[$k]; if ($null -eq $v) { return $k }; return [string]$v }
    function TF {
        param([string]$k)
        $fmt = T $k
        try { return [string]::Format($fmt, [object[]]$args) } catch { return $fmt }
    }

    # beep as a short sound through the normal Windows audio output -> follows the Windows volume
    function Get-ToneWav([int]$freq, [int]$ms) {
        $key = "$freq-$ms"
        if ($st.Wav.ContainsKey($key)) { return ,$st.Wav[$key] }
        $rate = 22050
        $n = [int]($rate * $ms / 1000)
        $mem = New-Object IO.MemoryStream
        $bw  = New-Object IO.BinaryWriter($mem)
        $bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $bw.Write([int](36 + $n * 2))
        $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $bw.Write([int]16)
        $bw.Write([int16]1); $bw.Write([int16]1); $bw.Write([int]$rate); $bw.Write([int]($rate * 2))
        $bw.Write([int16]2); $bw.Write([int16]16)
        $bw.Write([Text.Encoding]::ASCII.GetBytes('data')); $bw.Write([int]($n * 2))
        $fade = [int]($rate * 0.006)
        for ($i = 0; $i -lt $n; $i++) {
            $a = 0.5
            if ($i -lt $fade) { $a = $a * $i / $fade } elseif ($i -gt ($n - $fade)) { $a = $a * ($n - $i) / $fade }
            $bw.Write([int16][math]::Round([math]::Sin(2 * [math]::PI * $freq * $i / $rate) * 32000 * $a))
        }
        $bw.Flush()
        $bytes = $mem.ToArray()
        $st.Wav[$key] = $bytes
        return ,$bytes
    }
    function Play-Tone([int]$freq, [int]$ms) {
        $bytes = Get-ToneWav $freq $ms
        $player = New-Object System.Media.SoundPlayer ([IO.MemoryStream]::new($bytes))
        $player.PlaySync()
        $player.Dispose()
    }

    function Get-Base { return ('http://' + $sync.RouterIp) }

    function To-Text($r) {
        $txt = $r.Content
        if ($txt -is [byte[]]) { $txt = [Text.Encoding]::UTF8.GetString($txt) }
        return [string]$txt
    }

    function Check-Xml([string]$text) {
        $t = $text.Trim()
        if (-not $t.StartsWith('<')) { throw 'NOXML' }
        $x = [xml]$t
        if ($x.error) { throw ('HUAWEI:' + [string]$x.error.code) }
        return $x
    }

    function Read-Tokens($r) {
        $one = $null; $two = $null; $plain = $null
        foreach ($k in @($r.Headers.Keys)) {
            $v = [string](@($r.Headers[$k])[0])
            if     ($k -ieq '__RequestVerificationTokenone') { $one = $v }
            elseif ($k -ieq '__RequestVerificationTokentwo') { $two = $v }
            elseif ($k -ieq '__RequestVerificationToken')    { $plain = $v }
        }
        if ($one) { $st.Tokens = @($one); if ($two) { $st.Tokens += $two } }
        elseif ($plain) { $st.Tokens = @($plain) }
    }

    function Note-Api([string]$path, [string]$result) { try { $sync.ApiOk[$path] = $result } catch { } }

    function Api-Get([string]$path) {
        $h = @{ 'X-Requested-With' = 'XMLHttpRequest' }
        if ($st.Tokens.Count -eq 1) { $h['__RequestVerificationToken'] = $st.Tokens[0] }
        try {
            $r = Invoke-WebRequest -Uri ((Get-Base) + $path) -WebSession $st.Session -Headers $h -UseBasicParsing -TimeoutSec 4
            $x = (Check-Xml (To-Text $r)).response
            Note-Api $path 'ok'
            return $x
        } catch {
            $m = $_.Exception.Message
            if ($m -match 'HUAWEI:(\d+)') { Note-Api $path ('error ' + $matches[1]) }
            throw
        }
    }

    function Api-Post([string]$path, [string]$inner) {
        $h = @{ 'X-Requested-With' = 'XMLHttpRequest' }
        if ($st.Tokens.Count -gt 1) {
            $h['__RequestVerificationToken'] = $st.Tokens[0]
            $st.Tokens = @($st.Tokens | Select-Object -Skip 1)
        } elseif ($st.Tokens.Count -eq 1) {
            $h['__RequestVerificationToken'] = $st.Tokens[0]
        }
        $body = '<?xml version="1.0" encoding="UTF-8"?><request>' + $inner + '</request>'
        $r = Invoke-WebRequest -Uri ((Get-Base) + $path) -Method Post -Body $body -ContentType 'application/xml' `
                               -WebSession $st.Session -Headers $h -UseBasicParsing -TimeoutSec 6
        Read-Tokens $r
        return (Check-Xml (To-Text $r)).response
    }

    function New-RouterSession {
        $st.Session  = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $st.Tokens   = @()
        $st.LoggedIn = $false
        $r = Invoke-WebRequest -Uri ((Get-Base) + '/') -WebSession $st.Session -UseBasicParsing -TimeoutSec 4
        $html = To-Text $r
        $mt = [regex]::Matches($html, 'name="csrf_token"\s+content="(\S+)"')
        if ($mt.Count -gt 0) {
            $st.Tokens = @($mt | ForEach-Object { $_.Groups[1].Value })
        } else {
            try { $tk = Api-Get '/api/webserver/token'; $st.Tokens = @([string]$tk.token) }
            catch {
                try {
                    $tk = Api-Get '/api/webserver/SesTokInfo'
                    $st.Tokens = @([string]$tk.TokInfo)
                    $sid = ([string]$tk.SesInfo) -replace '^SessionID=', ''
                    if ($sid) { $st.Session.Cookies.Add([Uri]((Get-Base) + '/'), (New-Object System.Net.Cookie('SessionID', $sid, '/'))) }
                } catch { }
            }
        }
    }

    function Sha256Hex([string]$s) {
        $b = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($s))
        return (-join ($b | ForEach-Object { $_.ToString('x2') }))
    }
    function B64Ascii([string]$s) { return [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($s)) }
    function Hex-ToBytes([string]$hex) {
        $n = [int]($hex.Length / 2)
        $b = New-Object byte[] $n
        for ($i = 0; $i -lt $n; $i++) { $b[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16) }
        return ,$b
    }
    function Hmac([byte[]]$key, [byte[]]$msg) {
        $h = [Security.Cryptography.HMACSHA256]::new($key)
        return ,($h.ComputeHash($msg))
    }

    function Login-Router {
        $state = Api-Get '/api/user/state-login'
        if ([string]$state.State -eq '0') { $st.LoggedIn = $true; return }
        $pw = [string]$sync.Password
        if (-not $pw) { throw 'PW_MISSING' }
        $user  = [string]$sync.User
        $ptype = 0
        [void][int]::TryParse([string]$state.password_type, [ref]$ptype)

        if ($ptype -eq 4) {
            # newer firmware: SCRAM login (same as the router's own web page)
            $rb = New-Object byte[] 32
            [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($rb)
            $first = -join ($rb | ForEach-Object { $_.ToString('x2') })
            $ch = $null; $scram = $true
            try {
                $ch = Api-Post '/api/user/challenge_login' ("<username>$user</username><firstnonce>$first</firstnonce><mode>1</mode>")
            } catch {
                if ($_.Exception.Message -match 'HUAWEI:(100002|100003)') { $scram = $false } else { throw }
            }
            if ($scram -and $ch -and $ch.salt -and $ch.servernonce -and $ch.iterations) {
                $sn     = [string]$ch.servernonce
                $salt   = Hex-ToBytes ([string]$ch.salt)
                $kdf    = [Security.Cryptography.Rfc2898DeriveBytes]::new([Text.Encoding]::UTF8.GetBytes($pw), $salt, [int]$ch.iterations, [Security.Cryptography.HashAlgorithmName]::SHA256)
                $salted = $kdf.GetBytes(32)
                $auth   = [Text.Encoding]::UTF8.GetBytes("$first,$sn,$sn")
                # Huawei swaps key and message compared to the standard (as in the router's web page)
                $clientKey = Hmac ([Text.Encoding]::ASCII.GetBytes('Client Key')) $salted
                $stored    = [Security.Cryptography.SHA256]::Create().ComputeHash($clientKey)
                $csig      = Hmac $auth $stored
                $proof = -join (0..31 | ForEach-Object { ([byte]($clientKey[$_] -bxor $csig[$_])).ToString('x2') })
                [void](Api-Post '/api/user/authentication_login' ("<clientproof>$proof</clientproof><finalnonce>$sn</finalnonce>"))
                $st.LoggedIn = $true
                $sync.LoginMethod = 'scram'
                return
            }
            if ($st.Tokens.Count -eq 0) { New-RouterSession }
            $tok = ''
            if ($st.Tokens.Count -gt 0) { $tok = $st.Tokens[0] }
            $enc = B64Ascii (Sha256Hex ($user + (B64Ascii (Sha256Hex $pw)) + $tok))
            $sync.LoginMethod = 'sha256 (type 4)'
        } else {
            $enc = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pw))
            $sync.LoginMethod = 'base64 (type ' + $ptype + ')'
        }
        [void](Api-Post '/api/user/login' ("<Username>$user</Username><Password>$enc</Password><password_type>$ptype</password_type>"))
        $st.LoggedIn = $true
    }

    # query with automatic login if the router asks for it
    function Get-Auth([string]$path) {
        if (-not $st.Session) { New-RouterSession }
        try { return Api-Get $path }
        catch {
            if ($_.Exception.Message -match 'HUAWEI:(100003|125002|125003)') {
                New-RouterSession
                Login-Router
                return Api-Get $path
            }
            throw
        }
    }

    function Ensure-Login {
        if (-not $st.Session) { New-RouterSession }
        $state = $null
        try { $state = Api-Get '/api/user/state-login' } catch { New-RouterSession; $state = Api-Get '/api/user/state-login' }
        if ([string]$state.State -ne '0') { Login-Router }
        if ($st.Tokens.Count -eq 0) { try { $tk = Api-Get '/api/webserver/token'; $st.Tokens = @([string]$tk.token) } catch { } }
    }

    # ---- ZTE routers (goform interface, e.g. MC801A, MC888, MF289F) - read-only, experimental
    function Zte-Get([string]$cmd) {
        if (-not $st.ZteSess) { $st.ZteSess = New-Object Microsoft.PowerShell.Commands.WebRequestSession }
        $base = Get-Base
        $u = $base + '/goform/goform_get_cmd_process?isTest=false&multi_data=1&cmd=' + $cmd + '&_=' + [DateTime]::Now.Ticks
        $r = Invoke-WebRequest -Uri $u -Headers @{ Referer = ($base + '/index.html') } -WebSession $st.ZteSess -UseBasicParsing -TimeoutSec 5
        return ((To-Text $r) | ConvertFrom-Json)
    }
    function Zte-Login {
        $st.ZteTried = $true
        $base = Get-Base
        $ld = ''
        try { $ld = [string](Zte-Get 'LD').LD } catch { }
        $pw = [string]$sync.Password
        if ($ld) { $pwSend = (Sha256Hex ((Sha256Hex $pw).ToUpper() + $ld)).ToUpper() } else { $pwSend = [uri]::EscapeDataString((B64Ascii $pw)) }
        $body = 'isTest=false&goformId=LOGIN&password=' + $pwSend
        $r = Invoke-WebRequest -Uri ($base + '/goform/goform_set_cmd_process') -Method Post -Body $body -ContentType 'application/x-www-form-urlencoded; charset=UTF-8' `
                               -Headers @{ Referer = ($base + '/index.html') } -WebSession $st.ZteSess -UseBasicParsing -TimeoutSec 6
        $res = [string]((To-Text $r) | ConvertFrom-Json).result
        Note-Api 'zte login' $res
        if ($res -eq '0') { $st.LoggedIn = $true } elseif ($res -eq '3' -or $res -eq '1') { $sync.NeedPassword = $true }
    }
    function Read-Zte($s) {
        $cmd = 'network_type,network_provider,lte_rsrp,lte_snr,lte_rsrq,lte_band,lte_ca_pcell_band,Z5g_rsrp,Z5g_SINR,Z5g_rsrq,nr5g_action_band,realtime_tx_thrpt,realtime_rx_thrpt'
        $j = Zte-Get $cmd
        $s.RouterOk = $true
        $s.Rsrp4 = Num $j.lte_rsrp; $s.Sinr4 = Num $j.lte_snr; $s.Rsrp5 = Num $j.Z5g_rsrp; $s.Sinr5 = Num $j.Z5g_SINR
        if ($null -eq $s.Rsrp4 -and $null -eq $s.Rsrp5 -and $sync.Password -and -not $st.ZteTried) {
            Zte-Login
            $j = Zte-Get $cmd
            $s.Rsrp4 = Num $j.lte_rsrp; $s.Sinr4 = Num $j.lte_snr; $s.Rsrp5 = Num $j.Z5g_rsrp; $s.Sinr5 = Num $j.Z5g_SINR
        }
        $d = Num $j.realtime_rx_thrpt; if ($null -ne $d) { $s.Down = [math]::Round($d * 8 / 1e6, 1) }
        $u = Num $j.realtime_tx_thrpt; if ($null -ne $u) { $s.Up = [math]::Round($u * 8 / 1e6, 1) }
        $bands = @()
        $b4 = [string]$j.lte_ca_pcell_band; if (-not $b4) { $b4 = [string]$j.lte_band }; if ($b4) { $bands += ('B' + ($b4 -replace '\D', '')) }
        $b5 = [string]$j.nr5g_action_band; if ($b5) { $bands += ('n' + ($b5 -replace '\D', '')) }
        $s.Band = $bands -join '+'
        if ($null -ne $s.Rsrp5 -and $null -ne $s.Rsrp4) { $s.Net = '5G+4G' } elseif ($null -ne $s.Rsrp5) { $s.Net = '5G' } elseif ($null -ne $s.Rsrp4) { $s.Net = '4G' } else { $s.Net = [string]$j.network_type }
        if ($j.network_provider) { $sync.Plmn = [string]$j.network_provider }
        Note-Api 'zte goform' $(if ($null -ne $s.Rsrp4 -or $null -ne $s.Rsrp5) { 'ok' } else { 'no signal values' })
    }

    # ---- Netgear Nighthawk mobile routers (M1, M2, M5, M6: /api/model.json) - read-only, experimental
    function Read-Netgear($s) {
        if (-not $st.NgSess) { $st.NgSess = New-Object Microsoft.PowerShell.Commands.WebRequestSession }
        $r = Invoke-WebRequest -Uri ((Get-Base) + '/api/model.json?internalapi=1&x=' + [DateTime]::Now.Ticks) -WebSession $st.NgSess -UseBasicParsing -TimeoutSec 5
        $j = (To-Text $r) | ConvertFrom-Json
        $s.RouterOk = $true
        $w = $j.wwan
        if (-not $w) { Note-Api 'netgear model.json' 'no wwan'; return }
        $sg = $w.signalStrength
        $rsrp = Num $sg.rsrp; $sinr = Num $sg.sinr
        $svc = [string]$w.currentNWserviceType + ' ' + [string]$w.currentPSserviceType
        if ($svc -match 'Nr|NR|5G') { $s.Rsrp5 = $rsrp; $s.Sinr5 = $sinr; $s.Net = '5G' } else { $s.Rsrp4 = $rsrp; $s.Sinr4 = $sinr; if ($null -ne $rsrp) { $s.Net = '4G' } }
        if ($j.wwanadv -and $j.wwanadv.curBand) { $s.Band = [string]$j.wwanadv.curBand }
        if ($w.registerNetworkDisplay) { $sync.Plmn = [string]$w.registerNetworkDisplay }
        Note-Api 'netgear model.json' $(if ($null -ne $rsrp) { 'ok' } else { 'no signal values' })
    }

    function Num($v) {
        $mm = [regex]::Match([string]$v, '-?\d+(\.\d+)?')
        if ($mm.Success) { return [double]::Parse($mm.Value, [Globalization.CultureInfo]::InvariantCulture) }
        return $null
    }

    function Explain([string]$msg) {
        if ($msg -match 'PW_MISSING')                    { return (T 'err.pw_missing') }
        if ($msg -match 'HUAWEI:(108001|108002|108006)') { return (T 'err.pw_wrong') }
        if ($msg -match 'HUAWEI:108007')                 { return (T 'err.locked') }
        if ($msg -match 'HUAWEI:108003')                 { return (T 'err.already') }
        if ($msg -match 'HUAWEI:(\d+)')                  { return (TF 'err.nodata' $matches[1]) }
        if ($msg -match 'NOXML')                         { return (TF 'err.noxml' $sync.RouterIp) }
        return (TF 'err.unreach' $sync.RouterIp)
    }

    # ---------------- problem check: finds the cause and suggests a fix
    function Run-Doctor {
        $connectionOnly=($sync.RouterType -eq 'none')
        $res  = New-Object System.Collections.ArrayList
        $acts = New-Object System.Collections.ArrayList
        function Add-Res([string]$lv, [string]$txt, [string]$fix = '') { [void]$res.Add(@{ L = $lv; T = $txt; F = $fix }); $sync.DoctorStep = $res.Count; $sync.DoctorLast = $txt }
        $ip = [string]$sync.RouterIp

        # 1. laptop
        $gws = @()
        try { $gws = @(Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway } | ForEach-Object { [string]$_.IPv4DefaultGateway.NextHop }) } catch { }
        if($connectionOnly){$ip=if($gws.Count){$gws[0]}else{''}}
        $ssid = ''
        try {
            $w = (netsh wlan show interfaces) -join "`n"
            $mm = [regex]::Match($w, '(?m)^\s*SSID\s*:\s*(.+?)\s*$')
            if ($mm.Success) { $ssid = $mm.Groups[1].Value }
        } catch { }
        if ($gws.Count -eq 0) { Add-Res 'err' (T 'doc.no_net') (T 'doc.no_net.fix') }
        elseif ($ssid) { Add-Res 'ok' (TF 'doc.pc_wifi' $ssid) }
        else { Add-Res 'ok' (T 'doc.pc_cable') }

        # 2. router reachable?
        $routerOk = $false; $connected = $false
        try { $null = Invoke-WebRequest -Uri ((Get-Base) + '/') -UseBasicParsing -TimeoutSec 4; $routerOk = $true } catch { }
        if (-not $routerOk) { try { $routerOk = ($pinger.Send($ip, 1000).Status -eq [System.Net.NetworkInformation.IPStatus]::Success) } catch { } }
        if ($routerOk) { Add-Res 'ok' (TF 'doc.router_ok' $ip) }
        elseif ($gws.Count -gt 0 -and $gws -notcontains $ip) { Add-Res 'err' (TF 'doc.router_other' $ip) (TF 'doc.router_other.fix' $gws[0]) }
        else { Add-Res 'err' (T 'doc.router_none') (T 'doc.router_none.fix') }

        # 3. router details (SIM, mobile data, mobile connection, signal) - only readable on Huawei HiLink routers
        if ($routerOk -and $sync.RouterType -ne 'huawei') { Add-Res 'ok' (T 'doc.generic') }
        if ($routerOk -and $sync.RouterType -eq 'huawei') {
            try {
                if ($authBlocked) { throw 'PW_MISSING' }   # do not risk further failed logins
                $pin = $null
                try { $pin = Get-Auth '/api/pin/status' } catch { if ($_.Exception.Message -notmatch 'HUAWEI:100002') { throw } }
                if ($pin) {
                    $sim = [string]$pin.SimState
                    if     ($sim -eq '257') { Add-Res 'ok' (T 'doc.sim_ok') }
                    elseif ($sim -eq '255') { Add-Res 'err' (T 'doc.sim_none') (T 'doc.sim_none.fix') }
                    elseif ($sim -eq '260') { Add-Res 'err' (T 'doc.sim_pin') (TF 'doc.sim_pin.fix' $ip) }
                    elseif ($sim -eq '261') { Add-Res 'err' (T 'doc.sim_puk') (TF 'doc.sim_puk.fix' $ip) }
                    else                    { Add-Res 'warn' (TF 'doc.sim_odd' $sim) (T 'doc.sim_odd.fix') }
                }
                $ds = $null
                try { $ds = Get-Auth '/api/dialup/mobile-dataswitch' } catch { }
                if ($ds -and [string]$ds.dataswitch -eq '0') {
                    Add-Res 'err' (T 'doc.data_off') (T 'doc.data_off.fix')
                    [void]$acts.Add('dataon')
                }
                $mon  = Get-Auth '/api/monitoring/status'
                $cs   = [string]$mon.ConnectionStatus
                $plmn = ''
                try { $plmn = [string](Get-Auth '/api/net/current-plmn').FullName } catch { }
                if ($cs -eq '901') {
                    $connected = $true
                    $txt = T 'doc.mob_ok'
                    if ($plmn) { $txt += " ($plmn)" }
                    Add-Res 'ok' $txt
                } elseif ($cs -eq '900') {
                    Add-Res 'warn' (T 'doc.mob_wait') (T 'doc.mob_wait.fix')
                    [void]$acts.Add('reboot')
                } else {
                    Add-Res 'err' (TF 'doc.mob_none' $cs) (T 'doc.mob_none.fix')
                    [void]$acts.Add('reboot')
                }
            } catch {
                $m = $_.Exception.Message
                if ($m -match 'PW_MISSING|HUAWEI:1080') { Add-Res 'warn' (T 'doc.need_pw') (T 'doc.need_pw.fix') }
                else { Add-Res 'warn' (TF 'doc.details_err' (Explain $m)) }
            }
            $ls = $st.LastSample
            if ($ls) {
                $q = $ls.Sinr4; $p = $ls.Rsrp4; $netTxt = '4G'
                if ($null -ne $ls.Rsrp5) { $q = $ls.Sinr5; $p = $ls.Rsrp5; $netTxt = '5G' }
                if ($null -ne $q -or $null -ne $p) {
                    if (($null -ne $q -and $q -lt 0) -or ($null -ne $p -and $p -lt -110)) { Add-Res 'warn' (TF 'doc.weak' $netTxt $q $p) (T 'doc.weak.fix') }
                    else { Add-Res 'ok' (TF 'doc.signal_ok' $netTxt $q $p) }
                }
            }
        }

        # 4. internet
        $times = @()
        foreach ($target in @('1.1.1.1', '8.8.8.8')) {
            for ($i = 0; $i -lt 4; $i++) {
                try { $rp = $pinger.Send($target, 1500); if ($rp.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $times += [int]$rp.RoundtripTime } } catch { }
            }
            if ($times.Count -gt 0) { break }
        }
        $inetOk = $times.Count -gt 0
        # DNS and web pages are checked on their own: some networks block ping while the internet works fine
        $dnsOk = $false
        try { $null = [System.Net.Dns]::GetHostAddresses('www.wikipedia.org'); $dnsOk = $true } catch { }
        $webOk = $false; $webIpOk = $false
        if ($dnsOk) { try { $null = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 6; $webOk = $true } catch { } }
        if (-not $webOk) { try { $null = Invoke-WebRequest -Uri 'https://1.1.1.1/cdn-cgi/trace' -UseBasicParsing -TimeoutSec 6; $webIpOk = $true } catch { } }
        $anyWeb = $webOk -or $webIpOk
        if ($inetOk) {
            $avg = [int](($times | Measure-Object -Average).Average)
            if ($times.Count -lt 4) { Add-Res 'warn' (TF 'doc.inet_loss' $times.Count) (T 'doc.inet_loss.fix') }
            elseif ($avg -gt 150)   { Add-Res 'warn' (TF 'doc.inet_slow' $avg) (T 'doc.inet_slow.fix') }
            else                    { Add-Res 'ok' (TF 'doc.inet_ok' $avg) }
        } elseif ($anyWeb) {
            Add-Res 'warn' (T 'doc.ping_blocked') (T 'doc.ping_blocked.fix')
        } elseif ($connected) {
            Add-Res 'err' (T 'doc.inet_none_conn') (T 'doc.inet_none_conn.fix')
            [void]$acts.Add('reboot')
        } else {
            Add-Res 'err' (T 'doc.inet_none') (T 'doc.inet_none.fix')
        }

        # 5. name resolution and web pages (independent of the ping result)
        if (-not $dnsOk -and ($inetOk -or $webIpOk)) {
            Add-Res 'err' (T 'doc.dns') (T 'doc.dns.fix')
            [void]$acts.Add('reboot')
        } elseif ($webOk) {
            Add-Res 'ok' (T 'doc.web_ok')
        } elseif ($dnsOk -and ($inetOk -or $webIpOk)) {
            Add-Res 'warn' (T 'doc.web_fail') (T 'doc.web_fail.fix')
        }

        $nErr  = @($res | Where-Object { $_.L -eq 'err' }).Count
        $nWarn = @($res | Where-Object { $_.L -eq 'warn' }).Count
        if ($nErr -eq 0 -and $nWarn -eq 0) { Add-Res 'sum' (T 'doc.all_ok') (T 'doc.all_ok.fix') }
        $sync.DoctorActions = if($sync.RouterType -eq 'huawei'){@($acts | Select-Object -Unique)}else{@()}
        $sync.DoctorResult  = @($res)
    }

    function Invoke-RouterAction([string]$act) {
        try {
            Ensure-Login
            if ($act -eq 'reboot') {
                [void](Api-Post '/api/device/control' '<Control>1</Control>')
                $st.Session = $null
                $sync.ActionResult = T 'act.reboot_ok'
            } elseif ($act -eq 'dataon') {
                [void](Api-Post '/api/dialup/mobile-dataswitch' '<dataswitch>1</dataswitch>')
                $sync.ActionResult = T 'act.data_ok'
            }
        } catch {
            $sync.ActionResult = TF 'act.failed' (Explain $_.Exception.Message)
        }
        $sync.ActionDone = $true
    }

    # all fields of the signal answer (band, cell, bandwidth ...) for the cell info window
    # default IPv4 gateway of the active connection (when no router is chosen)
    function Get-DefaultGw {
        try {
            foreach ($ni in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($ni.OperationalStatus -ne 'Up') { continue }
                foreach ($ga in $ni.GetIPProperties().GatewayAddresses) {
                    $a0 = $ga.Address
                    if ($a0.AddressFamily -eq 'InterNetwork' -and -not $a0.Equals([System.Net.IPAddress]::Any)) { return $a0.ToString() }
                }
            }
        } catch { }
        return ''
    }
    # Huawei reports the transmit power as "PPusch:23dBm PPucch:10dBm ..." - the data channel (PUSCH) is the one that matters
    function Get-TxPower([string]$t) {
        if (-not $t) { return $null }
        $mm = [regex]::Match($t, 'PPusch\s*:\s*(-?\d+)', 'IgnoreCase')
        if ($mm.Success) { return [double]$mm.Groups[1].Value }
        return Num $t
    }
    function Get-ShortTag([string]$t) {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { $h = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes('PINGdBm|' + $t)); return ([BitConverter]::ToString($h, 0, 3) -replace '-', '') } finally { $sha.Dispose() }
    }
    function Store-Cell($sig) {
        $h = @{}
        foreach ($node in @($sig.ChildNodes)) { if ($node.NodeType -eq 'Element') { $h[$node.Name] = [string]$node.InnerText } }
        $sync.Cell = $h
    }

    $pinger = New-Object System.Net.NetworkInformation.Ping
    $authBlocked = $false

    try {
        while ($sync.Running) {
            $t0 = Get-Date
            if ($sync.Reconnect) {
                $st.FritzRetry=[datetime]::MinValue
                $sync.Reconnect = $false
                $st.Session = $null; $st.LoggedIn = $false; $authBlocked = $false; $st.ZteSess = $null; $st.ZteTried = $false; $st.NgSess = $null
            }
            if ($sync.Action) { $act = $sync.Action; $sync.Action = $null; Invoke-RouterAction $act }
            if ($sync.DoctorRequest) {
                $mode = $sync.DoctorRequest; $sync.DoctorRequest = $null
                try { Run-Doctor }
                catch { $sync.DoctorResult = @(@{ L = 'err'; T = (TF 'doc.aborted' $_.Exception.Message); F = '' }); $sync.DoctorActions = @() }
                $sync.DoctorMode = $mode
                $sync.DoctorDone = $true
                $t0 = Get-Date
            }

            $s = [ordered]@{
                Time = $t0; Net = ''; Band = ''; Rsrp5 = $null; Sinr5 = $null; Rsrp4 = $null; Sinr4 = $null
                Ping = $null; Loss = $false; Down = $null; Up = $null; RouterOk = $false
                Target = ''; GwPing = $null; GwLoss = $false; GwIp = ''
                Pci = ''; Earfcn = ''; NrPci = ''; NrArfcn = ''; Rsrq4 = $null; Rssi4 = $null; Tx = $null; DlBw = ''; NrBw = ''; CellTag = ''
                SyncDown = $null; SyncUp = $null; LinkUp = $null; WanUptime = $null; WanTag = ''
            }

            # --- demo mode: simulated router values (ping stays real)
            if ($sync.Demo) {
                if (-not $st.DemoV) { $st.DemoV = @{ R5 = -88.0; S5 = 14.0; R4 = -93.0; S4 = 9.0; Drop = 0 } }
                $dv = $st.DemoV
                if ($sync.DemoJump) {
                    $sync.DemoJump = $false
                    $dv.R5 = [double](Get-Random -Minimum -108 -Maximum -74); $dv.S5 = [double](Get-Random -Minimum -2 -Maximum 26)
                    $dv.R4 = $dv.R5 - 4; $dv.S4 = $dv.S5 - 4
                }
                foreach ($kv in @(@('R5', -118.0, -68.0), @('S5', -4.0, 29.0), @('R4', -118.0, -68.0), @('S4', -4.0, 29.0))) {
                    $dv[$kv[0]] = [math]::Max([double]$kv[1], [math]::Min([double]$kv[2], $dv[$kv[0]] + (Get-Random -Minimum -12 -Maximum 13) / 10.0))
                }
                if ($dv.Drop -gt 0) { $dv.Drop-- } elseif ((Get-Random -Maximum 150) -eq 0) { $dv.Drop = 8 }
                $s.Rsrp4 = [math]::Round($dv.R4); $s.Sinr4 = [math]::Round($dv.S4)
                if ($dv.Drop -eq 0) { $s.Rsrp5 = [math]::Round($dv.R5); $s.Sinr5 = [math]::Round($dv.S5); $s.Net = '5G+4G'; $s.Band = 'B3+n78' }
                else { $s.Net = '4G'; $s.Band = 'B3' }
                $s.Down = [math]::Round((Get-Random -Minimum 0 -Maximum 450) / 10.0, 1); $s.Up = [math]::Round((Get-Random -Minimum 0 -Maximum 60) / 10.0, 1)
                $s.RouterOk = $true
                $sync.Cell = @{ mode = '7'; band = '3'; nrband = '78'; pci = '211'; cell_id = '0000000'; earfcn = '1300'; nrearfcn = '634080'
                                dlbandwidth = '20MHz'; ulbandwidth = '20MHz'; nrdlbandwidth = '100MHz'; rsrq = '-9dB'; rssi = '-61dBm'
                                rsrp = ([string]$s.Rsrp4 + 'dBm'); sinr = ([string]$s.Sinr4 + 'dB'); nrrsrp = ([string]$s.Rsrp5 + 'dBm'); nrsinr = ([string]$s.Sinr5 + 'dB') }
                $sync.Plmn = 'Demo Mobile'
                $sync.Status = T 'st.demo'
            }

            # --- ZTE / Netgear: read-only, without a known interface fall back to "does the router answer?"
            if (-not $sync.Demo -and ($sync.RouterType -eq 'zte' -or $sync.RouterType -eq 'netgear')) {
                try {
                    if ($sync.RouterType -eq 'zte') { Read-Zte $s } else { Read-Netgear $s }
                } catch { Note-Api $sync.RouterType ('error: ' + $_.Exception.Message) }
                if (-not $s.RouterOk) { try { $rr = $pinger.Send($sync.RouterIp, 800); $s.RouterOk = ($rr.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) } catch { } }
                if ($null -ne $s.Rsrp4 -or $null -ne $s.Rsrp5) { $sync.Status = TF 'st.connected' $sync.RouterIp; if ($st.LoggedIn) { $sync.Status += '  ' + (T 'st.loggedin') } }
                elseif ($s.RouterOk) { $sync.Status = TF 'st.nosig' $sync.RouterIp }
                else { $sync.Status = TF 'err.unreach' $sync.RouterIp }
            }
            # --- signal values from the router
            if (-not $sync.Demo -and $sync.RouterType -eq 'generic') {
                # router without a known interface: only check whether it answers
                try { $rr = $pinger.Send($sync.RouterIp, 800); $s.RouterOk = ($rr.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) } catch { $s.RouterOk = $false }
                if ($s.RouterOk) { $sync.Status = TF 'st.generic_ok' $sync.RouterIp } else { $sync.Status = TF 'st.generic_fail' $sync.RouterIp }
            }
            if (-not $sync.Demo -and -not $authBlocked -and $sync.RouterType -eq 'huawei') {
                try {
                    $sig = Get-Auth '/api/device/signal'
                    Store-Cell $sig
                    $s.Rsrp4 = Num $sig.rsrp
                    $s.Sinr4 = Num $sig.sinr
                    $s.Rsrp5 = Num $sig.nrrsrp
                    $s.Sinr5 = Num $sig.nrsinr
                    $bandParts = @()
                    # newer firmware (e.g. H153-381) reports all carriers: '20MHz@1600(B3) + 70MHz@638334(N78)'
                    foreach ($bm in [regex]::Matches([string]$sig.band, '\(([BbNn])(\d+)\)')) {
                        $bp = 'B'; if ($bm.Groups[1].Value -match '[Nn]') { $bp = 'n' }
                        $bandParts += ($bp + $bm.Groups[2].Value)
                    }
                    if ($bandParts.Count -eq 0) {
                        $b4 = Num $sig.band; if ($null -ne $b4) { $bandParts += ('B' + $b4) }
                    }
                    $b5 = Num $sig.nrband; if ($null -ne $b5 -and $bandParts -notcontains ('n' + $b5)) { $bandParts += ('n' + $b5) }
                    $s.Band = $bandParts -join '+'
                    if ($null -ne $s.Rsrp5 -and $null -ne $s.Rsrp4) { $s.Net = '5G+4G' }
                    elseif ($null -ne $s.Rsrp5) { $s.Net = '5G' }
                    elseif ($null -ne $s.Rsrp4) { $s.Net = '4G' }
                    else { $s.Net = '?' }
                    try {
                        $tr = Api-Get '/api/monitoring/traffic-statistics'
                        $d = Num $tr.CurrentDownloadRate; if ($null -ne $d) { $s.Down = [math]::Round($d * 8 / 1e6, 1) }
                        $u = Num $tr.CurrentUploadRate;   if ($null -ne $u) { $s.Up   = [math]::Round($u * 8 / 1e6, 1) }
                    } catch { }
                    if ((Get-Date) -ge $st.NextPlmn) {
                        $st.NextPlmn = (Get-Date).AddSeconds(60)
                        try { $sync.Plmn = [string](Api-Get '/api/net/current-plmn').FullName } catch { }
                    }
                    $s.RouterOk = $true
                    $sync.Status = TF 'st.connected' $sync.RouterIp
                    if ($st.LoggedIn) { $sync.Status += '  ' + (T 'st.loggedin') }

                    if (-not $st.DiagDone) {
                        $st.DiagDone = $true
                        try {
                            $diag = "PINGdBm diagnosis $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`r`n`r`n/api/device/signal:`r`n" + ($sig.OuterXml -replace '<(cell_id|enodeb_id|nei_cellid)>[^<]*<', '<$1>(removed)<')
                            try { $diag += "`r`n`r`n/api/monitoring/status:`r`n" + (Api-Get '/api/monitoring/status').OuterXml } catch { }
                            try {
                                $di = Api-Get '/api/device/information'
                                $sync.DevInfo = @{ DeviceName = [string]$di.DeviceName; Hardware = [string]$di.HardwareVersion; Software = [string]$di.SoftwareVersion; WebUi = [string]$di.WebUIVersion }
                                $diag += "`r`n`r`n/api/device/information:`r`n" + ($di.OuterXml -replace '<(Imei|Imsi|Iccid|SerialNumber|Msisdn|MacAddress\d*|WanIPAddress|WanIPv6Address)>[^<]*<', '<$1>(removed)<')
                            } catch { }
                            [IO.File]::WriteAllText($sync.DiagFile, $diag, [Text.Encoding]::UTF8)
                        } catch { }
                    }
                } catch {
                    $m = $_.Exception.Message
                    if ($m -match 'PW_MISSING|HUAWEI:10800[1-7]') {
                        $authBlocked = $true
                        $sync.NeedPassword = $true
                        if ($m -match 'HUAWEI:10800[126]') { $sync.Password = '' }
                    } else {
                        $st.Session = $null
                    }
                    $sync.Status = Explain $m
                }
            }

            # --- routers without password: UPnP IGD (FRITZ!Box and most home routers worldwide) - line speed, link, uptime, traffic
            if (-not $sync.Demo -and ($sync.RouterType -eq 'fritz' -or $sync.RouterType -eq 'upnp')) {
                if (-not $st.IgdRetry -or (Get-Date) -ge $st.IgdRetry) {
                    try {
                        if (-not $st.Igd -or $st.IgdIp -ne $sync.RouterIp) {
                            $st.IgdIp = $sync.RouterIp
                            $loc = $null
                            if ($sync.RouterType -eq 'fritz') { $loc = 'http://' + $sync.RouterIp + ':49000/igddesc.xml' }
                            if (-not $loc -or $sync.RouterType -eq 'upnp') { $f0 = Find-IgdLocation ([string]$sync.RouterIp); if ($f0) { $loc = $f0 } }
                            if (-not $loc) { throw 'NO_IGD' }
                            $st.Igd = Get-IgdInfo $loc
                        }
                        $ig = Read-Igd $st.Igd
                        $s.Down = $ig.Down; $s.Up = $ig.Up; $s.SyncDown = $ig.SyncDown; $s.SyncUp = $ig.SyncUp; $s.LinkUp = $ig.LinkUp; $s.WanUptime = $ig.Uptime; $s.WanTag = $ig.IpTag
                        $s.RouterOk = $true
                        $sync.Status = $(if ($sync.RouterType -eq 'fritz') { T 'router.fritz.live' } else { TF 'router.upnp.live' $(if ($st.Igd.Name) { $st.Igd.Name } else { $sync.RouterIp }) })
                    } catch {
                        $st.Igd = $null; $st.IgdRetry = (Get-Date).AddSeconds(60)
                        $sync.Status = $(if ($sync.RouterType -eq 'fritz') { T 'router.fritz.unavailable' } else { T 'router.upnp.none' })
                    }
                }
                if (-not $s.RouterOk) { try { $s.RouterOk = ($pinger.Send($sync.RouterIp, 800).Status -eq [System.Net.NetworkInformation.IPStatus]::Success) } catch { } }
            }
            # --- T-Mobile Home Internet / Nokia FastMile 5G gateways: open status page with signal values
            if (-not $sync.Demo -and $sync.RouterType -eq 'tmhome') {
                try {
                    $cl0 = Read-TmHome ([string]$sync.RouterIp) $s
                    $sync.Cell = $cl0; $s.RouterOk = $true
                    if ($null -ne $s.Rsrp5 -and $null -ne $s.Rsrp4) { $s.Net = '5G+4G' } elseif ($null -ne $s.Rsrp5) { $s.Net = '5G' } elseif ($null -ne $s.Rsrp4) { $s.Net = '4G' }
                    $sync.Status = TF 'st.connected' $sync.RouterIp
                } catch {
                    try { $s.RouterOk = ($pinger.Send($sync.RouterIp, 800).Status -eq [System.Net.NetworkInformation.IPStatus]::Success) } catch { }
                    $sync.Status = $(if ($s.RouterOk) { TF 'st.nosig' $sync.RouterIp } else { TF 'err.unreach' $sync.RouterIp })
                }
            }
            if($sync.RouterType -eq 'none'){$sync.Status=T 'router.connection.note'}
            # --- ping to the internet (two targets; outage only if both do not answer)
            $ok = $false
            foreach ($target in @('1.1.1.1', '8.8.8.8')) {
                try {
                    $rep = $pinger.Send($target, 1500)
                    if ($rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                        $s.Ping = [int]$rep.RoundtripTime; $s.Target = $target; $ok = $true; break
                    }
                } catch { }
            }
            $s.Loss = -not $ok

            # --- ping to the own router (first hop) in the same tick: separates "home network / Wi-Fi / router" from "provider"
            $gw = ''
            if ($sync.RouterType -ne 'none' -and $sync.RouterIp) { $gw = [string]$sync.RouterIp }
            else {
                if (-not $st.GwNext -or (Get-Date) -ge $st.GwNext) { $st.GwNext = (Get-Date).AddSeconds(60); $st.Gw = Get-DefaultGw }
                $gw = [string]$st.Gw
            }
            if ($gw) {
                $s.GwIp = $gw
                try {
                    $gr = $pinger.Send($gw, 600)
                    if ($gr.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $s.GwPing = [int]$gr.RoundtripTime } else { $s.GwLoss = $true }
                } catch { $s.GwLoss = $true }
            }

            # --- radio details the router already reports (only with fresh signal values)
            $cl = $sync.Cell
            if ($cl -and ($null -ne $s.Rsrp4 -or $null -ne $s.Rsrp5)) {
                $s.Pci = [string]$cl['pci']; $s.Earfcn = [string]$cl['earfcn']; $s.NrPci = [string]$cl['nrpci']; $s.NrArfcn = [string]$cl['nrearfcn']
                $s.Rsrq4 = Num $cl['rsrq']; $s.Rssi4 = Num $cl['rssi']
                $s.Tx = Get-TxPower ([string]$cl['txpower']); if ($null -eq $s.Tx) { $s.Tx = Get-TxPower ([string]$cl['nrtxpower']) }
                $s.DlBw = ([string]$cl['dlbandwidth']) -replace '\s', ''; $s.NrBw = ([string]$cl['nrdlbandwidth']) -replace '\s', ''
                # the cell ID itself can locate the tower (and so you): only a short fingerprint is kept, enough to see a change of cell
                $cid = [string]$cl['cell_id']
                if ($cid) {
                    if ($st.CellIdRaw -ne $cid) { $st.CellIdRaw = $cid; $st.CellTag = Get-ShortTag $cid }
                    $s.CellTag = $st.CellTag
                }
            }

            # signal grade 0..1 for the search beep (5G, otherwise 4G; quality 70 %, strength 30 %)
            $rr = $s.Rsrp4; $ss = $s.Sinr4
            if ($null -ne $s.Rsrp5 -or $null -ne $s.Sinr5) { $rr = $s.Rsrp5; $ss = $s.Sinr5 }
            $part = 0.0; $wsum = 0.0
            if ($null -ne $ss) { $part += 0.7 * [math]::Max(0.0, [math]::Min(1.0, ($ss + 5) / 30.0)); $wsum += 0.7 }
            if ($null -ne $rr) { $part += 0.3 * [math]::Max(0.0, [math]::Min(1.0, ($rr + 120) / 45.0)); $wsum += 0.3 }
            $st.ToneQ = $null
            if ($wsum -gt 0) { $st.ToneQ = $part / $wsum }
            $st.ToneLoss = $s.Loss
            $obj = [pscustomobject]$s
            $st.LastSample = $obj
            $sync.Queue.Enqueue($obj)

            # --- wait for the next measurement; beep meanwhile (like a parking aid: faster = better)
            $deadline = $t0.AddMilliseconds($sync.IntervalMs)
            while ((Get-Date) -lt $deadline -and $sync.Running -and -not $sync.Reconnect -and -not $sync.DoctorRequest -and -not $sync.Action) {
                if ($sync.Tone -and (Get-Date) -ge $st.NextBeep) {
                    try {
                        if ($st.ToneLoss -or $null -eq $st.ToneQ) {
                            Play-Tone 880 450
                            $st.NextBeep = (Get-Date).AddMilliseconds(2000)
                        } else {
                            $v = [double]$st.ToneQ
                            Play-Tone 880 70   # always the same pitch, only the tempo shows the quality
                            $st.NextBeep = (Get-Date).AddMilliseconds([int](1300 - 1150 * $v))
                        }
                    } catch { $st.NextBeep = (Get-Date).AddSeconds(10) }
                }
                Start-Sleep -Milliseconds 40
            }
        }
        if ($st.LoggedIn) { try { [void](Api-Post '/api/user/logout' '<Logout>1</Logout>') } catch { } }
    } catch {
        $sync.Status = TF 'st.internal' $_.Exception.Message
    }
}

# ------------------------------------------------------------------ speed test Pro (own background thread; several parallel connections)
# Public test files of hosting providers (meant for speed tests) + Cloudflare. The program picks the fastest-answering servers.
$SpeedServers = @{
    Down = @(
        @{ N = 'Cloudflare';          U = 'https://speed.cloudflare.com/__down?bytes=25000000';  H = 'speed.cloudflare.com';            P = 443 },
        @{ N = 'Tele2 Europe';        U = 'http://speedtest.tele2.net/100MB.zip';                 H = 'speedtest.tele2.net';             P = 80 },
        @{ N = 'OVH France';          U = 'https://proof.ovh.net/files/100Mb.dat';                H = 'proof.ovh.net';                   P = 443 },
        @{ N = 'Hetzner Germany';     U = 'https://fsn1-speed.hetzner.com/100MB.bin';             H = 'fsn1-speed.hetzner.com';          P = 443 },
        @{ N = 'Hetzner Finland';     U = 'https://hel1-speed.hetzner.com/100MB.bin';             H = 'hel1-speed.hetzner.com';          P = 443 },
        @{ N = 'Leaseweb Amsterdam';  U = 'http://speedtest.ams1.nl.leaseweb.net/100mb.bin';      H = 'speedtest.ams1.nl.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb Frankfurt';  U = 'http://speedtest.fra1.de.leaseweb.net/100mb.bin';      H = 'speedtest.fra1.de.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb London';     U = 'http://speedtest.lon1.uk.leaseweb.net/100mb.bin';      H = 'speedtest.lon1.uk.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb Washington'; U = 'http://speedtest.wdc2.us.leaseweb.net/100mb.bin';      H = 'speedtest.wdc2.us.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb Dallas';     U = 'http://speedtest.dal13.us.leaseweb.net/100mb.bin';     H = 'speedtest.dal13.us.leaseweb.net'; P = 80 },
        @{ N = 'Leaseweb San Francisco'; U = 'http://speedtest.sfo12.us.leaseweb.net/100mb.bin';  H = 'speedtest.sfo12.us.leaseweb.net'; P = 80 },
        @{ N = 'Leaseweb Montreal';   U = 'http://speedtest.mtl2.ca.leaseweb.net/100mb.bin';      H = 'speedtest.mtl2.ca.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb Singapore';  U = 'http://speedtest.sin1.sg.leaseweb.net/100mb.bin';      H = 'speedtest.sin1.sg.leaseweb.net';  P = 80 },
        @{ N = 'Leaseweb Tokyo';      U = 'http://speedtest.tyo11.jp.leaseweb.net/100mb.bin';     H = 'speedtest.tyo11.jp.leaseweb.net'; P = 80 },
        @{ N = 'Leaseweb Hong Kong';  U = 'http://speedtest.hkg12.hk.leaseweb.net/100mb.bin';     H = 'speedtest.hkg12.hk.leaseweb.net'; P = 80 },
        @{ N = 'Leaseweb Sydney';     U = 'http://speedtest.syd12.au.leaseweb.net/100mb.bin';     H = 'speedtest.syd12.au.leaseweb.net'; P = 80 }
    )
    Up = @(
        @{ N = 'Cloudflare';   U = 'https://speed.cloudflare.com/__up';      H = 'speed.cloudflare.com'; P = 443; M = 'POST' },
        @{ N = 'Tele2 Europe'; U = 'http://speedtest.tele2.net/upload.php';  H = 'speedtest.tele2.net';  P = 80;  M = 'PUT' }
    )
}

. (Join-Path $ScriptDir 'MeasurementMath.ps1')
$SpeedMathDefinitions=[IO.File]::ReadAllText((Join-Path $ScriptDir 'MeasurementMath.ps1'),[Text.Encoding]::UTF8)

$SpeedScript = {
    param($sync, $req)
    $ErrorActionPreference = 'Stop'
    $res = @{ Down = $null; Up = $null; Ping = $null; Jitter = $null; Loss = $null; PingDown = $null; PingUp = $null; Dns = $null
              MB = 0.0; ServerDown = ''; ServerUp = ''; Error = ''; Time = (Get-Date); PingTcp = $false
              DownMin = $null; DownMax = $null; UpMin = $null; UpMax = $null; PingMin = $null; PingMax = $null; Rounds = 0; Dur = 0; Sent = 0; Lost = 0 }

    function Get-Median($list) {
        $arr = @($list | Sort-Object)
        if ($arr.Count -eq 0) { return $null }
        $mid = [int][math]::Floor($arr.Count / 2)
        if ($arr.Count % 2 -eq 1) { return [double]$arr[$mid] }
        return ([double]$arr[$mid - 1] + [double]$arr[$mid]) / 2.0
    }

    # one download connection: reads test files again and again until "Stop"
    $dlWorker = {
        param($urls, $idx, $ctl)
        $buf = New-Object byte[] 65536
        $k = $idx % $urls.Count
        $fails = 0
        while (-not $ctl.Stop -and $fails -lt 6) {
            if($ctl.Reserved -ge $ctl.Limit){$ctl.LimitHit=$true;break}
            if ($ctl.Bad[$k]) {
                $allBad = $true
                foreach ($bd in $ctl.Bad) { if (-not $bd) { $allBad = $false } }
                if ($allBad) { break }
                $k = ($k + 1) % $urls.Count
                continue
            }
            $rq = $null
            try {
                $rq = [Net.HttpWebRequest]::Create($urls[$k]);$ctl.Requests[$idx]=$rq
                $rq.Timeout = 2500; $rq.ReadWriteTimeout = 2500
                $rq.CachePolicy = New-Object Net.Cache.RequestCachePolicy ([Net.Cache.RequestCacheLevel]::NoCacheNoStore)
                $rq.UserAgent = ('PINGdBm/' + [string]$sync.AppVersion + ' (open-source speed test; fair use, stops when stable)')
                $resp = $rq.GetResponse()
                $stream = $resp.GetResponseStream()
                while (-not $ctl.Stop) {
                    $allow=0
                    [Threading.Monitor]::Enter($ctl.BudgetGate)
                    try { $allow=[int][math]::Min([double]$buf.Length,[double]([math]::Max(0L,$ctl.Limit-$ctl.Reserved)));$ctl.Reserved+=$allow;if($allow -eq 0){$ctl.LimitHit=$true} }
                    finally {[Threading.Monitor]::Exit($ctl.BudgetGate)}
                    if($allow -le 0){break}
                    $n = $stream.Read($buf, 0, $allow)
                    [Threading.Monitor]::Enter($ctl.BudgetGate)
                    try {$ctl.Reserved-=($allow-$n)}finally{[Threading.Monitor]::Exit($ctl.BudgetGate)}
                    if ($n -le 0) { break }
                    $ctl.Bytes[$idx] += $n
                    # load step: no faster than the target rate (the whole test, all connections together)
                    if ($ctl.RateBps -gt 0) { while (-not $ctl.Stop) { $sumB = [long]0; foreach ($bv in $ctl.Bytes) { $sumB += $bv }; $ahead = $sumB - $ctl.RateBps * $ctl.Sw.Elapsed.TotalSeconds; if ($ahead -le 0) { break }; Start-Sleep -Milliseconds ([int][math]::Min(40.0, [math]::Max(2.0, 1000.0 * $ahead / $ctl.RateBps))) } }
                }
                $resp.Close()
                $fails = 0
            } catch {
                if (-not $ctl.Stop) {
                    $ex = $_.Exception
                    while ($ex.InnerException -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
                    $code = 0
                    if ($ex -is [Net.WebException] -and $ex.Response) { try { $code = [int]$ex.Response.StatusCode } catch { } }
                    $ctl.Err = $ex.Message
                    if ($code -eq 429 -or $code -eq 403 -or $code -eq 404 -or $code -eq 410) { $ctl.Bad[$k] = $true }   # server limits us or file is gone: never retry it in this test
                    if (($code -eq 429 -or $code -eq 403) -and $ctl.Limited) { try { $ctl.Limited.Enqueue(([Uri]$urls[$k]).Host) } catch { } }   # remembered: this server gets a break
                    $fails++
                    $k = ($k + 1) % $urls.Count
                    Start-Sleep -Milliseconds 150
                }
            } finally { if ($rq) { try { $rq.Abort() } catch { } } }
        }
    }

    # one upload connection: sends random data; only data the server confirmed counts
    $ulWorker = {
        param($targets, $idx, $ctl)
        $buf = New-Object byte[] 65536
        (New-Object Random ($idx + 7)).NextBytes($buf)
        $k = $idx % $targets.Count
        $size = 524288
        $fails = 0
        while (-not $ctl.Stop -and $fails -lt 6) {
            if($ctl.Reserved -ge $ctl.Limit){$ctl.LimitHit=$true;break}
            if ($ctl.Bad[$k]) {
                $allBad = $true
                foreach ($bd in $ctl.Bad) { if (-not $bd) { $allBad = $false } }
                if ($allBad) { break }
                $k = ($k + 1) % $targets.Count
                continue
            }
            $tg = $targets[$k]
            $rq = $null
            try {
                [Threading.Monitor]::Enter($ctl.BudgetGate)
                try {$size=[int][math]::Min([double]$size,[double]([math]::Max(0L,$ctl.Limit-$ctl.Reserved)));$ctl.Reserved+=$size;if($size -eq 0){$ctl.LimitHit=$true}}
                finally {[Threading.Monitor]::Exit($ctl.BudgetGate)}
                if($size -le 0){break}
                $rq = [Net.HttpWebRequest]::Create([string]$tg.U);$ctl.Requests[$idx]=$rq
                $rq.Method = [string]$tg.M
                $rq.ContentType = 'application/octet-stream'
                $rq.AllowWriteStreamBuffering = $false
                $rq.SendChunked = $false
                $rq.ContentLength = $size
                $rq.Timeout = 2500; $rq.ReadWriteTimeout = 2500
                $rq.CachePolicy = New-Object Net.Cache.RequestCachePolicy ([Net.Cache.RequestCacheLevel]::NoCacheNoStore)
                $rq.UserAgent = ('PINGdBm/' + [string]$sync.AppVersion + ' (open-source speed test; fair use, stops when stable)')
                $t1 = $ctl.Sw.Elapsed.TotalSeconds
                $os = $rq.GetRequestStream()
                $sent = 0
                while ($sent -lt $size -and -not $ctl.Stop) {
                    $n = [int][math]::Min([double]$buf.Length, [double]($size - $sent))
                    $os.Write($buf, 0, $n)
                    $sent += $n
                    $ctl.Bytes[$idx] += $n
                    # load step: no faster than the target rate (the whole test, all connections together)
                    if ($ctl.RateBps -gt 0) { while (-not $ctl.Stop) { $sumB = [long]0; foreach ($bv in $ctl.Bytes) { $sumB += $bv }; $ahead = $sumB - $ctl.RateBps * $ctl.Sw.Elapsed.TotalSeconds; if ($ahead -le 0) { break }; Start-Sleep -Milliseconds ([int][math]::Min(40.0, [math]::Max(2.0, 1000.0 * $ahead / $ctl.RateBps))) } }
                }
                if ($ctl.Stop) { break }
                $os.Close()
                $resp = $rq.GetResponse()
                $resp.Close()
                $t2 = $ctl.Sw.Elapsed.TotalSeconds
                [Threading.Monitor]::Enter($ctl.RecordGate)
                try {$ctl.Rec[$idx].Add([double[]]@($t1, $t2, [double]$size))} finally {[Threading.Monitor]::Exit($ctl.RecordGate)}
                if (($t2 - $t1) -lt 0.6 -and $size -lt 8388608) { $size = $size * 2 }
                $fails = 0
            } catch {
                if (-not $ctl.Stop) {
                    $ex = $_.Exception
                    while ($ex.InnerException -and -not ($ex -is [Net.WebException])) { $ex = $ex.InnerException }
                    $code = 0
                    if ($ex -is [Net.WebException] -and $ex.Response) { try { $code = [int]$ex.Response.StatusCode } catch { } }
                    $ctl.Err = $ex.Message
                    if ($code -eq 429 -or $code -eq 403 -or $code -eq 404 -or $code -eq 405 -or $code -eq 413) { $ctl.Bad[$k] = $true }
                    if (($code -eq 429 -or $code -eq 403) -and $ctl.Limited) { try { $ctl.Limited.Enqueue([string]$targets[$k].H) } catch { } }
                    $fails++
                    $k = ($k + 1) % $targets.Count
                    Start-Sleep -Milliseconds 150
                }
            } finally { if ($rq) { try { $rq.Abort() } catch { } } }
        }
    }

    function Run-Load([string]$kind, $targets, [int]$streams, [double]$secs, [long]$limit, [string]$pingTarget, [double]$rateMbit = 0) {
        $tOff = 0.0; if ($sync.SpeedStartedAt -is [datetime]) { $tOff = ((Get-Date) - $sync.SpeedStartedAt).TotalSeconds }   # upload intervals count from the start of this phase: shift them onto the time of the whole test
        $ctl = [hashtable]::Synchronized(@{ Limited = $sync.SpeedLimited; Stop = $false; RateBps = [double]($rateMbit * 1e6 / 8); Bytes = (New-Object 'long[]' $streams); Bad = (New-Object 'bool[]' $targets.Count)
                                            Err = ''; BudgetGate=(New-Object object); Limit=$limit; Reserved=[long]0; LimitHit=$false; RecordGate=(New-Object object); Rec = (New-Object 'object[]' $streams); Sw = [Diagnostics.Stopwatch]::StartNew() })
        for ($i = 0; $i -lt $streams; $i++) { $ctl.Rec[$i] = New-Object 'System.Collections.Generic.List[double[]]' }
        $ctl.Requests=New-Object 'object[]' $streams
        $pool = [runspacefactory]::CreateRunspacePool(1, $streams)
        $pool.Open()
        $jobs = New-Object System.Collections.Generic.List[object]
        $urls = @($targets | ForEach-Object { [string]$_.U })
        for ($i = 0; $i -lt $streams; $i++) {
            $p = [powershell]::Create()
            $p.RunspacePool = $pool
            if ($kind -eq 'down') { [void]$p.AddScript($dlWorker.ToString()).AddArgument($urls).AddArgument($i).AddArgument($ctl) }
            else { [void]$p.AddScript($ulWorker.ToString()).AddArgument($targets).AddArgument($i).AddArgument($ctl) }
            $jobs.Add(@{ P = $p; H = $p.BeginInvoke() })
        }
        $sw = $ctl.Sw
        $warm = [math]::Min(1.0, $secs * 0.15)
        $tWarm = $null; $bWarm = [long]0
        $lat = New-Object System.Collections.Generic.List[double]
        $prevB = [long]0; $prevT = 0.0; $live = $null; $lastPing = 0.0
        $secB = [long]0; $secT = $null
        $samples = New-Object System.Collections.Generic.List[double]
        $tot = [long]0
        $loadPing=New-Object Net.NetworkInformation.Ping;$pendingPing=$null;$lostN=0;$sentN=0
        $intervals=New-Object System.Collections.Generic.List[object]
        while ($sw.Elapsed.TotalSeconds -lt $secs -and $sync.Running -and -not $sync.SpeedCancel) {
            Start-Sleep -Milliseconds 50
            $sync.SpeedHeartbeat=Get-Date
            $el = $sw.Elapsed.TotalSeconds
            $tot = [long]0
            foreach ($bv in $ctl.Bytes) { $tot += $bv }
            if ($null -eq $tWarm -and $el -ge $warm) { $tWarm = $el; $bWarm = $tot; $secT = $el; $secB = $tot }
            if ($null -ne $secT -and ($el - $secT) -ge 0.25) {
                # 250 ms intervals: all final statistics retain the same basis
                $interval=New-SpeedInterval $secT $el ($tot-$secB) $kind $sync.SpeedRound
                $interval.Provisional=($kind -eq 'up')
                $intervals.Add($interval)
                $samples.Add($interval.Value)
                $point = [pscustomobject]@{ Kind=$kind; Time=((Get-Date)-$sync.SpeedStartedAt).TotalSeconds; Value=$interval.Value; Seconds=$interval.Seconds; Bytes=$interval.Bytes; Round=$sync.SpeedRound; Provisional=$interval.Provisional }
                $sync.SpeedSamples.Enqueue($point); $sync.SpeedTrace.Enqueue($point)
                $stats=Get-SpeedIntervalStats $intervals
                $sync.SpeedStats = @{ Kind=$kind; Min=$stats.Min; Avg=$stats.Avg; Max=$stats.Max }
                $secT = $el; $secB = $tot
                # adaptive length: stop as soon as the rate is stable (three 1-second means within +-5 %), never before MinSec after the start-up phase
                if ($req.Adaptive -and $rateMbit -le 0 -and $null -ne $tWarm -and ($el - $tWarm) -ge [double]$req.MinSec -and $intervals.Count -ge 12) {
                    $means = @()
                    for ($b = 0; $b -lt 3; $b++) {
                        $sumB = 0.0; $sumS = 0.0
                        for ($k = $intervals.Count - 12 + 4 * $b; $k -lt $intervals.Count - 8 + 4 * $b; $k++) { $sumB += $intervals[$k].Bytes; $sumS += $intervals[$k].Seconds }
                        if ($sumS -gt 0) { $means += ($sumB * 8 / 1e6 / $sumS) }
                    }
                    if ($means.Count -eq 3) {
                        $mx = ($means | Measure-Object -Maximum).Maximum; $mn = ($means | Measure-Object -Minimum).Minimum; $av = ($means | Measure-Object -Average).Average
                        if ($av -gt 0 -and ($mx - $mn) / $av -le 0.10) { $sync.SpeedStableAt = $el; break }
                    }
                }
            }
            $sync.SpeedPhaseProgress = [math]::Min(1.0, $el / [math]::Max(1.0, $secs))
            if ($el - $prevT -ge 0.10) {
                $rate = ($tot - $prevB) * 8 / 1e6 / [math]::Max(0.05, $el - $prevT)
                $live = $rate
                $sync.SpeedLive = $live
                $sync.SpeedUsedMB=($used+$tot)/1e6
                $prevB = $tot; $prevT = $el
            }
            # Ping runs asynchronously, so a dropped packet cannot stop rate publication.
            if($pendingPing -and $pendingPing.IsCompleted){
                try{$rp=$pendingPing.GetAwaiter().GetResult();if($rp.Status -ne [Net.NetworkInformation.IPStatus]::Success){$lostN++};if($rp.Status -eq [Net.NetworkInformation.IPStatus]::Success){$lat.Add([double]$rp.RoundtripTime);$sync.SpeedTrace.Enqueue([pscustomobject]@{Kind=('lat-'+$kind);Time=((Get-Date)-$sync.SpeedStartedAt).TotalSeconds;Value=[double]$rp.RoundtripTime})}else{$sync.SpeedTrace.Enqueue([pscustomobject]@{Kind=('lost-'+$kind);Time=((Get-Date)-$sync.SpeedStartedAt).TotalSeconds;Value=0.0})}}catch{}
                $pendingPing=$null
            }
            if($pingTarget -and -not $pendingPing -and $el -ge $warm -and ($el-$lastPing) -ge 0.5){
                $lastPing=$el;try{$pendingPing=$loadPing.SendPingAsync($pingTarget,400);$sentN++}catch{}
            }
            if ($tot -ge $limit) { $sync.SpeedLimitReached=$true; break }
            $allBad = $true
            foreach ($bd in $ctl.Bad) { if (-not $bd) { $allBad = $false } }
            if ($allBad) { break }
            $doneCount = 0
            foreach ($j in $jobs) { if ($j.H.IsCompleted) { $doneCount++ } }
            if ($doneCount -eq $jobs.Count) { break }
        }
        if($ctl.LimitHit){$sync.SpeedLimitReached=$true}
        $ctl.Stop = $true
        $el = $sw.Elapsed.TotalSeconds
        $tot = [long]0
        foreach ($bv in $ctl.Bytes) { $tot += $bv }
        $deadline = (Get-Date).AddSeconds(0.35)
        if($kind -eq 'down'){foreach($rq in $ctl.Requests){if($rq){try{$rq.Abort()}catch{}}}}
        foreach ($j in $jobs) {
            $left = [int][math]::Max(1.0, ($deadline - (Get-Date)).TotalMilliseconds)
            try { [void]$j.H.AsyncWaitHandle.WaitOne($left) } catch { }
        }
        foreach($rq in $ctl.Requests){if($rq){try{$rq.Abort()}catch{}}}
        try{$loadPing.Dispose()}catch{}
        foreach ($j in $jobs) {
            if ($j.H.IsCompleted) { try { [void]$j.P.EndInvoke($j.H) } catch { }; try { $j.P.Dispose() } catch { } }
            else { try { [void]$j.P.BeginStop($null, $null) } catch { } }
        }
        try { [void]$pool.BeginClose($null, $null) } catch { }

        # Snapshot confirmed records under the same lock used by upload writers.
        $records=New-Object System.Collections.Generic.List[object]
        [Threading.Monitor]::Enter($ctl.RecordGate)
        try {foreach($list in $ctl.Rec){foreach($record in $list){$records.Add($record.Clone())}}}
        finally {[Threading.Monitor]::Exit($ctl.RecordGate)}
        if($null -eq $tWarm){$secT=0.0;$secB=0L}
        if($el -gt $secT){
            $tail=New-SpeedInterval $secT $el ([math]::Max(0L,($tot-$secB))) $kind $sync.SpeedRound
            $tail.Provisional=($kind -eq 'up');$intervals.Add($tail)
            $point=[pscustomobject]@{Kind=$kind;Time=((Get-Date)-$sync.SpeedStartedAt).TotalSeconds;Value=$tail.Value;Seconds=$tail.Seconds;Bytes=$tail.Bytes;Round=$sync.SpeedRound;Provisional=$tail.Provisional}
            $sync.SpeedSamples.Enqueue($point);$sync.SpeedTrace.Enqueue($point)
        }
        if($kind -eq 'up'){
            $from=if($null -ne $tWarm){[double]$tWarm}else{0.0}
            $intervals=New-Object System.Collections.Generic.List[object]
            foreach($item in (Get-ConfirmedUploadIntervals $records $from $el $sync.SpeedRound)){$intervals.Add($item)}
            foreach($item in $intervals){$sync.SpeedTrace.Enqueue([pscustomobject]@{Kind='up-confirmed';Time=($tOff+$item.End);Value=$item.Value;Seconds=$item.Seconds;Bytes=$item.Bytes;Round=$item.Round;Provisional=$false;TimeBasis='test-seconds';Time0=$tOff})}
        }
        $stats=Get-SpeedIntervalStats $intervals
        $out = @{ Mbit=$null; Lat=$null; Bytes=$tot; Err=[string]$ctl.Err; Used=@(); Samples=@(); Intervals=@(); Seconds=$stats.Seconds; LatAll=@($lat.ToArray()); LostN=$lostN; SentN=$sentN }
        for($i=0;$i -lt $targets.Count;$i++){if(-not $ctl.Bad[$i]){$out.Used += [string]$targets[$i].N}}
        if($lat.Count -gt 0){$out.Lat=[math]::Round((Get-Median $lat),1)}
        if($stats.Seconds -ge 0.5 -and $stats.Count -gt 0 -and $tot -gt 0){
            $out.Mbit=$stats.Avg;$out.Samples=@($intervals | ForEach-Object {$_.Value});$out.Intervals=@($intervals.ToArray())
        }elseif(-not $out.Err){$out.Err=if($tot -eq 0){'NO_PAYLOAD_RECEIVED'}elseif($kind -eq 'up' -and $records.Count -eq 0){'NO_CONFIRMED_UPLOAD'}else{'MEASUREMENT_TOO_SHORT'}}

        return $out
    }

    try {
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
        try { [Net.ServicePointManager]::DefaultConnectionLimit = 64; [Net.ServicePointManager]::Expect100Continue = $false } catch { }
        $pg = New-Object Net.NetworkInformation.Ping
        $budget = [long]([double]$req.MaxMB * 1000000)
        $used = [long]0

        # 1. find the nearest servers (time to open a connection)
        $sync.SpeedPhase = 'server';$sync.SpeedPhaseStarted=Get-Date
        $hostMs = @{}
        $probes = New-Object System.Collections.Generic.List[object]
        foreach ($sv in (@($req.Down) + @($req.Up))) {
            if ($hostMs.ContainsKey($sv.H)) { continue }
            $hostMs[$sv.H] = $null
            $tc = New-Object Net.Sockets.TcpClient
            try { $ar = $tc.BeginConnect([string]$sv.H, [int]$sv.P, $null, $null); $probes.Add(@{ H = $sv.H; C = $tc; A = $ar; Done = $false }) } catch { try { $tc.Close() } catch { } }
        }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt 2500) {
            $open = 0
            foreach ($pr in $probes) {
                if ($pr.Done) { continue }
                if ($pr.A.IsCompleted) {
                    $pr.Done = $true
                    try { $pr.C.EndConnect($pr.A); $hostMs[$pr.H] = [double]$sw.ElapsedMilliseconds } catch { }
                } else { $open++ }
            }
            if ($open -eq 0) { break }
            Start-Sleep -Milliseconds 2
        }
        foreach ($pr in $probes) { try { $pr.C.Close() } catch { } }
        $downOk = @($req.Down | Where-Object { $null -ne $hostMs[$_.H] } | Sort-Object { $hostMs[$_.H] })
        $upOk   = @($req.Up | Where-Object { $null -ne $hostMs[$_.H] } | Sort-Object { $hostMs[$_.H] })
        if ($downOk.Count -eq 0) { throw 'NO_SERVER' }
        $useDown = @($downOk | Select-Object -First 3)

        # Bounded system DNS lookup of the selected host (may include OS cache).
        $sync.SpeedPhase='dns';$sync.SpeedPhaseStarted=Get-Date
        $sw2=[Diagnostics.Stopwatch]::StartNew()
        try{$dnsTask=[Net.Dns]::GetHostAddressesAsync([string]$useDown[0].H);if($dnsTask.Wait(800)){$res.Dns=$sw2.Elapsed.TotalMilliseconds}}catch{}

        # 3. ping, jitter and packet loss while the line is idle (ICMP; if blocked: time to open a connection)
        $sync.SpeedPhase = 'ping';$sync.SpeedPhaseStarted=Get-Date
        $target = $null
        $pingTargets=if($req.PingTargets){$req.PingTargets}else{@('1.1.1.1','8.8.8.8')}
        foreach ($tg in $pingTargets) {
            try { if ($pg.Send($tg, 350).Status -eq [Net.NetworkInformation.IPStatus]::Success) { $target = $tg; break } } catch { }
        }
        if (-not $target) { $res.PingTcp = $true }
        $h0 = $useDown[0]
        $pings = New-Object System.Collections.Generic.List[double]
        $pst = @{ Sent = 0; Lost = 0 }
        function Ping-Once {
            $pst.Sent++
            if ($target) {
                try { $rp = $pg.Send($target, 400); if ($rp.Status -eq [Net.NetworkInformation.IPStatus]::Success) { $pings.Add([double]$rp.RoundtripTime); $sync.SpeedTrace.Enqueue([pscustomobject]@{ Kind = 'lat-idle'; Time = ((Get-Date) - $sync.SpeedStartedAt).TotalSeconds; Value = [double]$rp.RoundtripTime }); return } } catch { }
                $pst.Lost++
                return
            }
            $tc = New-Object Net.Sockets.TcpClient
            $sw3 = [Diagnostics.Stopwatch]::StartNew()
            try {
                $ar = $tc.BeginConnect([string]$h0.H, [int]$h0.P, $null, $null)
                if ($ar.AsyncWaitHandle.WaitOne(500)) { $tc.EndConnect($ar); $pings.Add($sw3.Elapsed.TotalMilliseconds); $sync.SpeedTrace.Enqueue([pscustomobject]@{ Kind = 'lat-idle'; Time = ((Get-Date) - $sync.SpeedStartedAt).TotalSeconds; Value = [double]$sw3.Elapsed.TotalMilliseconds }) } else { $pst.Lost++ }
            } catch { $pst.Lost++ }
            try { $tc.Close() } catch { }
        }
        # pings once per second until a point in time (pause between the rounds of a long test)
        function Ping-Until([datetime]$until) {
            while ((Get-Date) -lt $until -and $sync.Running -and -not $sync.SpeedCancel) {
                $t1 = Get-Date
                Ping-Once;$sync.SpeedHeartbeat=Get-Date
                $rest = 1000 - ((Get-Date) - $t1).TotalMilliseconds
                if ($rest -gt 0) { Start-Sleep -Milliseconds ([int][math]::Min($rest, [math]::Max(1.0, ($until - (Get-Date)).TotalMilliseconds))) }
            }
        }
        $dur = [double]$req.Dur
        $rounds = [int][math]::Max(1, [int]$req.Rounds)
        $tStart = Get-Date
        $sync.SpeedEnd = $tStart.AddSeconds([math]::Max(0.0, $dur))
        $res.Rounds = $rounds; $res.Dur = $dur
        for ($i = 0; $i -lt 4 -and -not $sync.SpeedCancel; $i++) { Ping-Once; Start-Sleep -Milliseconds 60;$sync.SpeedHeartbeat=Get-Date }
        # the ping at rest is finished now: show it right away instead of only at the end
        if ($pings.Count -gt 0) { $sync.SpeedPingNow = [math]::Round((Get-Median $pings), 1) }

        # 4. + 5. download and upload in one or more rounds, spread over the chosen test time
        $downs = New-Object System.Collections.Generic.List[double]
        $ups = New-Object System.Collections.Generic.List[double]
        $dSmp = New-Object System.Collections.Generic.List[double]
        $dIntervals=New-Object System.Collections.Generic.List[object]
        $uSmp = New-Object System.Collections.Generic.List[double]
        $uIntervals=New-Object System.Collections.Generic.List[object]
        $latD = New-Object System.Collections.Generic.List[double]
        $latU = New-Object System.Collections.Generic.List[double]
        $srvD = @(); $srvU = @(); $lastErr = ''; $dWeight=0.0; $uWeight=0.0; $dWeighted=0.0; $uWeighted=0.0
        if ($req.Steps) {
            # load profile: each direction first at full speed (= capacity), then at 25, 50 and 75 % of it; ping all the time
            $stepsOut = New-Object System.Collections.Generic.List[object]
            function Add-Step($kind, [int]$pct, [double]$target, $run) {
                $la = @($run.LatAll | Sort-Object)
                $med = $null; $p90 = $null
                if ($la.Count) { $med = [double]$la[[int][math]::Floor(($la.Count - 1) / 2)]; $p90 = [double]$la[[int][math]::Ceiling(($la.Count - 1) * 0.9)] }
                $stepsOut.Add(@{ Kind = $kind; Pct = $pct; Target = $target; Actual = $run.Mbit; LatMed = $med; LatP90 = $p90; Lost = [int]$run.LostN; Sent = [int]$run.SentN; N = $la.Count })
            }
            $stepSec = [double]$req.StepSec
            $notes = @()
            foreach ($kind in @('down', 'up')) {
                if ($sync.SpeedCancel -or -not $sync.Running) { break }
                $sync.SpeedLimitReached = $false   # the budget of each direction is counted on its own
                $srv = @(if ($kind -eq 'down') { $useDown } else { $upOk }); if (@($srv).Count -eq 0) { $notes += $kind + ': NO_SERVER'; continue }
                $sync.SpeedPhase = $kind; $sync.SpeedRound = '100 %'; $sync.SpeedPhaseStarted = Get-Date; $sync.SpeedPhaseProgress = 0.0; $sync.SpeedLive = $null
                $left = [long][math]::Max(0.0, [double]($budget - $used))
                $full = Run-Load $kind $srv ([int]$req.Streams) $(if ($kind -eq 'up') { $stepSec + 2 } else { $stepSec }) ([long]($left * $(if ($kind -eq 'down') { 0.45 } else { 0.9 }))) $target
                $used += $full.Bytes
                if ($null -eq $full.Mbit) { $lastErr = $full.Err; $notes += $kind + ': ' + [string]$full.Err; continue }
                if ($kind -eq 'down') { $downs.Add([double]$full.Mbit); foreach ($v in $full.Intervals) { $dIntervals.Add($v) }; if ($null -ne $full.Lat) { $latD.Add([double]$full.Lat) }; $srvD += $full.Used }
                else { $ups.Add([double]$full.Mbit); foreach ($v in $full.Intervals) { $uIntervals.Add($v) }; if ($null -ne $full.Lat) { $latU.Add([double]$full.Lat) }; $srvU += $full.Used }
                Add-Step $kind 100 ([double]$full.Mbit) $full
                foreach ($pct in @(25, 50, 75)) {
                    if ($sync.SpeedCancel -or -not $sync.Running -or $sync.SpeedLimitReached) { break }
                    $sync.SpeedPhase = 'wait'; $sync.SpeedLive = $null; Ping-Until ((Get-Date).AddSeconds(1.5))   # let the queues empty between the steps
                    $sync.SpeedPhase = $kind; $sync.SpeedRound = [string]$pct + ' %'; $sync.SpeedPhaseStarted = Get-Date; $sync.SpeedPhaseProgress = 0.0
                    $rate = [double]$full.Mbit * $pct / 100.0
                    $left = [long][math]::Max(0.0, [double]($budget - $used))
                    $run = Run-Load $kind $srv ([int][math]::Min(4, [int]$req.Streams)) $stepSec $left $target $rate
                    $used += $run.Bytes
                    Add-Step $kind $pct $rate $run
                }
            }
            $res.Steps = @($stepsOut.ToArray() | Sort-Object { $_.Kind -ne 'down' }, { $_.Pct })
            $res.Mode = 'steps'; if ($notes.Count) { $res.StepNote = ($notes -join ' · ') }
            $rounds = 0
        }
        for ($r = 0; $r -lt $rounds -and -not $sync.SpeedCancel -and $sync.Running; $r++) {
            if($sync.SpeedLimitReached){break}
            $sync.SpeedRound = [string]($r + 1) + '/' + $rounds
            $at = $tStart.AddSeconds($dur * $r / $rounds)
            if ((Get-Date) -lt $at) { $sync.SpeedPhase = 'wait'; $sync.SpeedLive = $null; Ping-Until $at }
            if ($sync.SpeedCancel) { break }
            $left = [math]::Max(0.0, [double]($budget - $used))
            $roundBudget = [long]($left / ($rounds - $r))
            if ($roundBudget -lt 3000000) { break }      # data limit used up
            $sync.SpeedPhase = 'down';$sync.SpeedPhaseStarted=Get-Date;$sync.SpeedPhaseProgress=0.0
            $sync.SpeedLive = $null
            $dl = Run-Load 'down' $useDown ([int]$req.Streams) ([double]$req.DownSec) ([long]($roundBudget * 0.75)) $target
            $used += $dl.Bytes
            if ($null -ne $dl.Mbit) { $downs.Add([double]$dl.Mbit); $dWeight += $dl.Seconds; $dWeighted += $dl.Mbit * $dl.Seconds } else { $lastErr = $dl.Err }
            foreach ($v in $dl.Samples) { $dSmp.Add($v) };foreach($v in $dl.Intervals){$dIntervals.Add($v)}
            if ($null -ne $dl.Lat) { $latD.Add([double]$dl.Lat) }
            $srvD += $dl.Used
            if ($req.UpSec -gt 0 -and $upOk.Count -gt 0 -and -not $sync.SpeedCancel -and $null -ne $dl.Mbit) {
                $sync.SpeedPhase = 'up';$sync.SpeedPhaseStarted=Get-Date;$sync.SpeedPhaseProgress=0.0
                $sync.SpeedLive = $null
                $upLimit = [long][math]::Max(0.0, [double]($roundBudget - $dl.Bytes))
                $ul = Run-Load 'up' $upOk ([int]$req.Streams) ([double]$req.UpSec) $upLimit $target
                $used += $ul.Bytes
                if ($null -ne $ul.Mbit) { $ups.Add([double]$ul.Mbit); $uWeight += $ul.Seconds; $uWeighted += $ul.Mbit * $ul.Seconds }
                foreach ($v in $ul.Samples) { $uSmp.Add($v) };foreach($v in $ul.Intervals){$uIntervals.Add($v)}
                if ($null -ne $ul.Lat) { $latU.Add([double]$ul.Lat) }
                $srvU += $ul.Used
            }
        }
        # rest of the test time: keep measuring ping and packet loss
        if ($dur -ge 60 -and -not $sync.SpeedLimitReached -and -not $sync.SpeedCancel -and (Get-Date) -lt $sync.SpeedEnd) { $sync.SpeedPhase = 'wait'; $sync.SpeedRound = ''; $sync.SpeedLive = $null; Ping-Until $sync.SpeedEnd }

        function Avg($list) { if ($list.Count -eq 0) { return $null }; $sum = 0.0; foreach ($v in $list) { $sum += $v }; return $sum / $list.Count }
        function MinOf($list) { if ($list.Count -eq 0) { return $null }; return [double](($list | Measure-Object -Minimum).Minimum) }
        function MaxOf($list) { if ($list.Count -eq 0) { return $null }; return [double](($list | Measure-Object -Maximum).Maximum) }
        $ds=Get-SpeedIntervalStats $dIntervals;$us=Get-SpeedIntervalStats $uIntervals
        if($ds.Count){$res.Down=$ds.Avg;$res.DownMin=$ds.Min;$res.DownMax=$ds.Max}elseif(-not $res.Error){$res.Error=$lastErr}
        if($us.Count){$res.Up=$us.Avg;$res.UpMin=$us.Min;$res.UpMax=$us.Max}
        if($ds.Count -and -not $us.Count -and -not $res.Error){$res.Error='UPLOAD_UNAVAILABLE'}
        if ($latD.Count) { $res.PingDown = [math]::Round((Avg $latD), 1) }
        if ($latU.Count) { $res.PingUp = [math]::Round((Avg $latU), 1) }
        $res.ServerDown = (@($srvD | Select-Object -Unique) -join ', ')
        $res.ServerUp = (@($srvU | Select-Object -Unique) -join ', ')
        if ($pings.Count -gt 0) {
            $res.Ping = [math]::Round((Get-Median $pings), 1)
            $res.PingMin = [math]::Round((MinOf $pings), 1); $res.PingMax = [math]::Round((MaxOf $pings), 1)
            if ($pings.Count -gt 1) {
                $jit = 0.0
                for ($i = 1; $i -lt $pings.Count; $i++) { $jit += [math]::Abs($pings[$i] - $pings[$i - 1]) }
                $res.Jitter = [math]::Round($jit / ($pings.Count - 1), 1)
            }
        }
        $res.Sent = $pst.Sent; $res.Lost = $pst.Lost
        if ($pst.Sent -gt 0) { $res.Loss = [math]::Round(100.0 * $pst.Lost / $pst.Sent, 1) }
        if ($sync.SpeedCancel) { $res.Error = 'CANCELLED' }
    } catch {
        $res.Error = $_.Exception.Message
    }
    $res.ActualDuration=((Get-Date)-$sync.SpeedStartedAt).TotalSeconds
    $res.LimitReached=[bool]$sync.SpeedLimitReached
    $res.MB = [math]::Round($used / 1e6, 1)
    $sync.SpeedRes = $res
    $sync.SpeedPhase = 'done'
    $sync.SpeedRunning = $false
    $sync.SpeedDone = $true
}

# ------------------------------------------------------------------ kind of connection: fixed line or mobile (SIM)?
# Order: Windows itself (mobile broadband in the PC, or a connection marked "metered") > signal values of the router
# > the connection chosen in the settings. Without a clear sign: treat as mobile (data volume is protected).
function Get-WinNetCost {
    try {
        $null = [Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
        $p = [Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile()
        if (-not $p) { return $null }
        $ct = [string]$p.GetConnectionCost().NetworkCostType
        return @{ Wwan = [bool]$p.IsWwanConnectionProfile; Metered = ($ct -eq 'Fixed' -or $ct -eq 'Variable') }
    } catch { return $null }
}
function Get-ConnKind {   # fixed line or mobile (Get-LinkKind further down is WLAN/LAN of the PC)
    if ($ui.LinkKind -and $ui.LinkKindAt -and ((Get-Date) - $ui.LinkKindAt).TotalSeconds -lt 60) { return $ui.LinkKind }
    $k = @{ Kind = 'unknown'; Why = 'none' }
    $wc = Get-WinNetCost
    $sig = $false
    try { if ($Raw.Count -gt 0) { $ls = $Raw[$Raw.Count - 1]; if (((Get-Date) - $ls.Time).TotalMinutes -lt 10 -and ($null -ne $ls.Rsrp4 -or $null -ne $ls.Rsrp5)) { $sig = $true } } } catch { }
    $cat = ''
    try { $m = $RouterModels[[math]::Max(0, (Get-ModelIdx $cfg.RouterModel))]; if ($m.Id -ne 'none') { $cat = ([string]$m.Name -split ' \| ')[0] } } catch { }
    if ($wc -and $wc.Wwan) { $k = @{ Kind = 'mobile'; Why = 'wwan' } }
    elseif ($wc -and $wc.Metered) { $k = @{ Kind = 'mobile'; Why = 'metered' } }
    elseif ($sig) { $k = @{ Kind = 'mobile'; Why = 'signal' } }
    elseif ($cat -eq (T 'router.cat.mobile')) { $k = @{ Kind = 'mobile'; Why = 'router' } }
    elseif ($cat -in @((T 'router.cat.dsl'), (T 'router.cat.cable'), (T 'router.cat.fiber'))) { $k = @{ Kind = 'fixed'; Why = 'router' } }
    $ui.LinkKind = $k; $ui.LinkKindAt = Get-Date
    return $k
}
# data per speed test: on a fixed line the test may run its full time (up to 3 GB), otherwise the limit from the settings applies
$FixedLineMB = 3000.0
function Get-SpeedBudget {
    $mb = [math]::Max(10.0, (Get-Num $cfg.MaxMB 300))
    if ($cfg.AutoBudget -ne '0' -and (Get-ConnKind).Kind -eq 'fixed') { $mb = [math]::Max($mb, $FixedLineMB) }
    return $mb
}

# data for one quick test (long-term test, automatic tests): enough for about 4 s download and 3 s upload at the tariff speed,
# so a fast line still gives a real value; never less than 30 MB and never more than the budget
function Get-QuickMB([double]$budget = -1) {
    if ($budget -lt 0) { $budget = Get-SpeedBudget }
    $need = ((Tarif-Down) * 4.0 + (Tarif-Up) * 3.0) / 8.0 * 1.1
    return [math]::Round([math]::Min($budget, [math]::Max(30.0, $need)))
}
# ---- fair use of the public test servers
# A server that answers 429 (too many requests) or 403 (refused) is left out for 24 hours. Kept in the settings as "host=until;...".
function Get-ServerPause {
    $h = @{}; $now = Get-Date
    foreach ($part in ([string]$cfg.ServerPause -split ';')) { $i = $part.IndexOf('='); if ($i -lt 1) { continue }; $t = [datetime]::MinValue; if ([datetime]::TryParseExact($part.Substring($i + 1), 's', $Inv, 'None', [ref]$t) -and $t -gt $now) { $h[$part.Substring(0, $i)] = $t } }
    return $h
}
function Save-ServerPause {
    $q = $sync.SpeedLimited; if (-not $q -or $q.IsEmpty) { return }
    $h = Get-ServerPause; $host0 = $null; $until = (Get-Date).AddHours(24)
    while ($q.TryDequeue([ref]$host0)) { $h[[string]$host0] = $until }
    $cfg.ServerPause = (@($h.Keys | ForEach-Object { $_ + '=' + $h[$_].ToString('s', $Inv) }) -join ';'); Save-Config
}

function Start-SpeedTest([string]$mode, [string]$purpose) {
    if ($sync.SpeedRunning) { return $false }
    if($ui.SpeedAsync -and -not $ui.SpeedAsync.IsCompleted){$sync.Status=T 'speed.finalizing';return $false}
    if ($ui.SpeedPs) { try { $ui.SpeedPs.Dispose() } catch { } }
    $ui.LinkKind = $null; $maxMB = Get-SpeedBudget
    # Download/upload run until the value is stable (Adaptive), at least MinSec after start-up, at most DownSec/UpSec. The length follows the accuracy, not a fixed time.
    # servers that recently said "too many requests" get a break of 24 hours (as long as enough others are left)
    $pause = Get-ServerPause
    $dl = @($SpeedServers.Down | Where-Object { -not $pause.ContainsKey([string]$_.H) }); if ($dl.Count -lt 3) { $dl = $SpeedServers.Down }
    $ul = @($SpeedServers.Up | Where-Object { -not $pause.ContainsKey([string]$_.H) }); if ($ul.Count -lt 1) { $ul = $SpeedServers.Up }
    $sync.SpeedLimited = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
    $req = @{ Down = $dl; Up = $ul; Streams = 6; DownSec = 15.0; UpSec = 12.0; MaxMB = $maxMB; Dur = 0.0; Rounds = 1; Adaptive = $true; MinSec = 4.0 }
    if ($mode -eq 'full') { $dd=Get-SpeedDur;$req.Rounds=$dd.R;if($dd.S -gt 20){$req.Dur=[double]$dd.S} }
    if ($mode -eq 'place') { $req.DownSec = 10.0; $req.UpSec = 8.0; $req.MinSec = 3.0; $req.Streams = 4; $req.MaxMB = [math]::Min($maxMB, 150.0) }
    if ($mode -eq 'steps') { $req.Steps = $true; $req.StepSec = 6.0; $req.Streams = 6; $req.MaxMB = [math]::Max($maxMB, (Get-StepsBudget)) }
    if ($mode -eq 'quick') { $req.DownSec = 6.0; $req.UpSec = 4.0; $req.Streams = 3; $req.Adaptive = $false; $req.MaxMB = Get-QuickMB $maxMB }
    $sync.SpeedHeartbeat=Get-Date;$sync.SpeedPhaseStarted=Get-Date;$sync.SpeedUsedMB=0.0
    $sync.SpeedLimitReached=$false; $sync.SpeedStartedAt=Get-Date; $sync.SpeedStats=$null
    $sync.SpeedSamples = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $sync.SpeedTrace = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $sync.SpeedReq = $req; $sync.SpeedRes = $null; $sync.SpeedPingNow = $null; $sync.SpeedLive = $null; $sync.SpeedRound = ''; $sync.SpeedEnd = Get-Date
    $sync.SpeedDone = $false; $sync.SpeedCancel = $false; $sync.SpeedPhase = 'server';$sync.SpeedPhaseStarted=Get-Date
    $sync.SpeedRunning = $true
    $ui.SpeedPurpose = $purpose
    try {
        $ps = [powershell]::Create()
        [void]$ps.AddScript($SpeedMathDefinitions).AddStatement().AddScript($SpeedScript.ToString()).AddArgument($sync).AddArgument($req)
        $ui.SpeedPs = $ps
        $ui.SpeedAsync = $ps.BeginInvoke()
    } catch {
        if($ps){$ps.Dispose()};$ui.SpeedPs=$null;$ui.SpeedAsync=$null
        $sync.SpeedRunning=$false;$sync.SpeedPhase='failed';$sync.SpeedDone=$false
        $ui.SpeedStartError=$_.Exception.Message;$sync.Status=(T 'speed.startfailed')
        return $false
    }
    return $true
}

function Invoke-ManualSpeedTest {
    if($sync.SpeedRunning){$sync.SpeedCancel=$true;return $false}
    if($ui.Meas){$sync.Status=T 'find.busy';return $false}
    return (Start-SpeedTest 'full' 'manual')
}
function Watch-SpeedWorker {
    if($sync.SpeedRunning -and $ui.SpeedAsync -and $ui.SpeedAsync.IsCompleted -and -not $sync.SpeedDone){
        $sync.SpeedRunning=$false;$sync.SpeedPhase='failed'
        $ui.SpeedStartError='Speed worker stopped without a completed result'
        if($ui.SpeedPs -and $ui.SpeedPs.Streams.Error.Count){$ui.SpeedStartError=($ui.SpeedPs.Streams.Error | Out-String)}
        $sync.Status=T 'speed.workerfailed'
    }
}

# test duration of the normal speed test: S = seconds, R = rounds of download + upload spread over that time (ping runs the whole time)
$SpeedDurs = @(@{ S = 20; R = 1 }, @{ S = 30; R = 1 }, @{ S = 60; R = 2 }, @{ S = 120; R = 3 }, @{ S = 300; R = 4 }, @{ S = 600; R = 5 }, @{ S = 1800; R = 6 }, @{ S = 3600; R = 8 })
$SpeedDurDefault = 20
function Get-SpeedDur {
    $want = [int](Get-Num $cfg.SpeedDur $SpeedDurDefault)
    foreach ($dd in $SpeedDurs) { if ($dd.S -eq $want) { return $dd } }
    foreach ($dd in $SpeedDurs) { if ($dd.S -eq $SpeedDurDefault) { return $dd } }
    return $SpeedDurs[0]
}

# "2 min  ·  3 rounds" for the selection lists
function Dur-Name($dd, [bool]$markRec = $true) {
    if($dd.S -eq 20){return (T 'speed.standard')}
    $t = TF 'unit.s' $dd.S
    if ($dd.S -ge 3600) { $t = TF 'unit.h' ($dd.S / 3600) } elseif ($dd.S -ge 60) { $t = TF 'unit.min' ($dd.S / 60) }
    if ($markRec -and $dd.S -eq $SpeedDurDefault) { $t += '  ' + (T 'speed.dur.rec') }
    return $t + '  ·  ' + (TF 'speed.dur.rounds' $dd.R)
}

# rating of the delay under load ("bufferbloat"): A+ .. F
function Get-BloatGrade($res) {
    if ($null -eq $res -or $null -eq $res.Ping) { return '' }
    $mx = $null
    foreach ($v in @($res.PingDown, $res.PingUp)) { if ($null -ne $v -and ($null -eq $mx -or $v -gt $mx)) { $mx = $v } }
    if ($null -eq $mx) { return '' }
    $inc = [double]$mx - [double]$res.Ping
    if ($inc -lt 5)   { return 'A+' }
    if ($inc -lt 30)  { return 'A' }
    if ($inc -lt 60)  { return 'B' }
    if ($inc -lt 200) { return 'C' }
    if ($inc -lt 400) { return 'D' }
    return 'F'
}

function Add-DataUsage([double]$mb) {
    $today = (Get-Date).ToString('yyyy-MM-dd')
    if ($cfg.DataDate -ne $today) { $cfg.DataDate = $today; $cfg.DataMB = '0' }
    $cfg.DataMB = ([math]::Round((Get-Num $cfg.DataMB 0) + $mb, 1)).ToString($Inv)
    Save-Config
}
function Get-DataToday {
    if ($cfg.DataDate -ne (Get-Date).ToString('yyyy-MM-dd')) { return 0.0 }
    return (Get-Num $cfg.DataMB 0)
}

# ------------------------------------------------------------------ data in the window
$Raw       = New-Object System.Collections.Generic.List[object]   # single values of the last 2 hours
$Minutes   = New-Object System.Collections.Generic.List[object]   # minute averages of the last 24 hours
$Markers   = New-Object System.Collections.Generic.List[object]
$Events    = New-Object System.Collections.Generic.List[object]
$Places    = New-Object System.Collections.Generic.List[object]   # saved spot measurements (max. 10)
$SpeedHist = New-Object System.Collections.Generic.List[object]   # all speed tests (file speedtests.csv)
$MeasSettle = 5; $MeasTotal = 30; $MaxPlaces = 10                # spot measurement: 10 s to settle, 60 s in total
$Fields    = @('Rsrp5', 'Sinr5', 'Rsrp4', 'Sinr4', 'Ping', 'Sc5', 'Sc4')
$cx = @{ L = 0; W = 1; T0 = (Get-Date); Span = 1 }
$ui.Vis = $null; $ui.VisIsMinutes = $false; $ui.HoverIdx = -1; $ui.Meas = $null; $ui.LastResult = ''; $ui.CardsDirty = $false
$CsvDec = '.'
if ($Cul.NumberFormat.NumberDecimalSeparator -eq ',') { $CsvDec = ',' }
$TimeFmt = 'yyyy-MM-dd HH:mm:ss'

# signal grade 0-100: quality (SINR) counts 70 %, strength (RSRP) 30 %
function Score($rsrp, $sinr) {
    $part = 0.0; $wsum = 0.0
    if ($null -ne $sinr) { $part += 0.7 * [math]::Max(0.0, [math]::Min(1.0, ($sinr + 5) / 30.0)); $wsum += 0.7 }
    if ($null -ne $rsrp) { $part += 0.3 * [math]::Max(0.0, [math]::Min(1.0, ($rsrp + 120) / 45.0)); $wsum += 0.3 }
    if ($wsum -eq 0) { return $null }
    return [int][math]::Round(100 * $part / $wsum)
}

# rating: returns @(text, color, level 0..4)
function Rate([string]$kind, $v) {
    if ($null -eq $v) { return @((T 'rate.none'), $C.None, -1) }
    $hi = $true
    $th = @(80, 60, 40, 20)
    if ($kind -eq 'ping') { $th = @(40, 70, 150, 300); $hi = $false }
    $labels = @((T 'rate.4'), (T 'rate.3'), (T 'rate.2'), (T 'rate.1'))
    for ($i = 0; $i -lt 4; $i++) {
        if (($hi -and $v -ge $th[$i]) -or ((-not $hi) -and $v -le $th[$i])) { return @($labels[$i], $RateCols[4 - $i], (4 - $i)) }
    }
    return @((T 'rate.0'), $C.Worst, 0)
}

function Show($v) { if ($null -eq $v) { return '-' } $fmt=if([math]::Abs([double]$v) -gt 0 -and [math]::Abs([double]$v) -lt 0.1){'0.######'}else{'0.#'};return ([double]$v).ToString($fmt,$Cul) }
function CsvNum($v) { if ($null -eq $v) { return '' } return ([double]$v).ToString('0.######', $Inv).Replace('.', $CsvDec) }
function PNum([string]$t) {
    if (-not $t) { return $null }
    $d = 0.0
    if ([double]::TryParse($t.Trim().Replace(',', '.'), [Globalization.NumberStyles]::Float, $Inv, [ref]$d)) { return $d }
    return $null
}
function PTime([string]$t) {
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($t, $TimeFmt, $Inv, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    return $null
}
function Fmt-Dur([double]$sec) {
    if ($sec -ge 3600) { return (TF 'unit.h' ([math]::Round($sec / 3600, 1).ToString('0.#', $Cul))) }
    if ($sec -ge 120) { return (TF 'unit.min' ([math]::Round($sec / 60).ToString('0', $Cul))) }
    return (TF 'unit.s' ([int]$sec))
}

# problem codes (language independent in the CSV files)
function Get-Problem($s) {
    if ($s.Loss -and (-not $s.RouterOk -or ($s.GwIp -and $s.GwLoss))) { return 'down_router' }   # own router does not answer either: home network
    if ($s.Loss)                       { return 'down_inet' }
    # 5G NSA: the tower drops the 5G carrier on purpose while idle to save power -> only a loss while data flows counts
    if ($ui.Had5G -and $s.RouterOk -and $null -eq $s.Rsrp5 -and $null -ne $s.Rsrp4) {
        $flow = $sync.SpeedRunning -or ($null -ne $s.Down -and $s.Down -ge 1) -or ($null -ne $s.Up -and $s.Up -ge 0.4)
        if ($flow) { return 'lost5g' }
    }
    if ($null -ne $s.Ping -and $s.Ping -gt 300) {
        # a slow ping while data is flowing (speed test, download, streaming) is load, not a fault
        $busy = $sync.SpeedRunning -or ($null -ne $s.Down -and $s.Down -ge 5) -or ($null -ne $s.Up -and $s.Up -ge 2)
        if (-not $busy) { return 'slow' }
    }
    if ($null -ne $s.Sinr5 -and $s.Sinr5 -lt 0)  { return 'noise5g' }
    return $null
}
function Problem-Text([string]$code) { if (-not $code) { return '' } return (T ('ev.' + $code)) }

# returns a newly detected event (otherwise $null)
function Update-Events($s, $k) {
    if ($ui.LastTime -and (($s.Time - $ui.LastTime).TotalSeconds -gt 30)) { $ui.OpenEvent = $null; $ui.PendKind = $null }  # gap (program was closed)
    $ui.LastTime = $s.Time
    if ($k) {
        if ($ui.OpenEvent -and $ui.OpenEvent.Kind -eq $k) { $ui.OpenEvent.End = $s.Time; return $null }
        $ui.OpenEvent = $null
        if ($ui.PendKind -eq $k) {
            # only from two measurements in a row (ignore single outliers)
            $ev = [pscustomobject]@{ Start = $ui.PendTime; End = $s.Time; Kind = $k; Cause = '' }
            $Events.Add($ev)
            $ui.OpenEvent = $ev; $ui.PendKind = $null
            return $ev
        }
        $ui.PendKind = $k; $ui.PendTime = $s.Time
    } else { $ui.OpenEvent = $null; $ui.PendKind = $null }
    return $null
}

function MAvg($m, [string]$f) { if ($m.Cnt[$f]) { return $m.Sum[$f] / $m.Cnt[$f] } return $null }

# speed relative to the tariff (e.g. 50 Mbit/s on throttled tariffs) instead of to the full 5G speed
function Tarif-Down { return [math]::Max(1.0, (Get-Num $cfg.TarifDown 100)) }
function Tarif-Up   { return [math]::Max(0.5, (Get-Num $cfg.TarifUp 20)) }
function Speed-Pct($mbit) { if ($null -eq $mbit) { return $null } return [int][math]::Min(100.0, [math]::Round(100 * $mbit / (Tarif-Down))) }
function Pct-Raw($mbit, [double]$plan) { if ($null -eq $mbit) { return $null } return [int][math]::Round(100 * $mbit / [math]::Max(0.5, $plan)) }
function Up-Pct($mbit) { if ($null -eq $mbit) { return $null } return [int][math]::Min(100.0, [math]::Round(100 * $mbit / (Tarif-Up))) }

function Place-Score($p) {
    $pscore = -9999.0
    if ($null -ne $p.Sc5) { $pscore = [double]$p.Sc5 } elseif ($null -ne $p.Sc4) { $pscore = [double]$p.Sc4 - 15 }
    if ($pscore -eq -9999.0 -and $null -ne $p.Down) {
        $pen = 0.0
        if ($null -ne $p.Ping) { $pen = [math]::Min(30.0, $p.Ping / 10.0) }
        $pscore = [double](Speed-Pct $p.Down) - $pen   # router without signal values
    } elseif ($pscore -gt -9999.0 -and $null -ne $p.Down) {
        $pscore = 0.6 * $pscore + 0.4 * (Speed-Pct $p.Down)   # speed counts too (relative to the tariff)
    }
    if ($p.N -gt 0 -and $p.Loss / $p.N -gt 0.05) { $pscore -= 50 }
    return $pscore
}
# score 0..100 for maps and reports (only places with values)
function Place-Score100($p) {
    $v = Place-Score $p
    if ($v -le -9000) { return $null }
    return [math]::Max(0.0, [math]::Min(100.0, $v))
}

function Speed-Text($p) {
    if ($null -ne $p.Down) {
        $r = Rate 'score' (Speed-Pct $p.Down)
        $txt = TF 'place.speed' (Show $p.Down) (Speed-Pct $p.Down) $r[0]
        if ($null -ne $p.Up) { $txt += '  ·  ' + (TF 'place.up' (Show $p.Up)) }
        return $txt
    }
    return (T 'place.nospeed')
}
function Place-Summary($p) {
    if ($null -ne $p.Sc5) { $r = Rate 'score' $p.Sc5; return (TF 'place.sum5' ([int]$p.Sc5) $r[0]) }
    if ($null -ne $p.Sc4) { $r = Rate 'score' $p.Sc4; return (TF 'place.sum4' ([int]$p.Sc4) $r[0]) }
    return (T 'place.nosignal')
}

function Finish-Measure {
    $m = $ui.Meas
    $ui.Meas = $null; $ui.CurrentPos = $null
    if ($m.N -lt 3) { $ui.LastResult = TF 'find.toofew' $m.Name; return }
    $down = $null; $up = $null
    if ($m.Speed -and $null -ne $m.Speed.Down -and $m.Speed.Down -gt 0) { $down = $m.Speed.Down; $up = $m.Speed.Up }
    $p = [pscustomobject]@{
        Name = $m.Name; Time = $m.Start; Sc5 = (MAvg $m 'Sc5'); Sc4 = (MAvg $m 'Sc4')
        Sinr5 = (MAvg $m 'Sinr5'); Rsrp5 = (MAvg $m 'Rsrp5'); Sinr4 = (MAvg $m 'Sinr4'); Rsrp4 = (MAvg $m 'Rsrp4')
        Ping = (MAvg $m 'Ping'); Loss = $m.Loss; N = $m.N; Down = $down; Up = $up
    }
    $Places.Add($p)
    Save-Places
    if ($null -eq $p.Down -and $m.Speed -and $m.Speed.Error) {
        try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  speed test at '$($m.Name)' failed: $($m.Speed.Error)`r`n`r`n", [Text.Encoding]::UTF8) } catch { }
    }
    $txt = TF 'find.saved' $m.Name (Place-Summary $p)
    if ($null -ne $p.Down) { $txt += ', ' + (Show ([math]::Round($p.Down))) + ' Mbit/s' }
    $ui.LastResult = $txt
    $ui.CardsDirty = $true
}

function Save-Places {
    $lines = @('Name;Time;Score5G;Score4G;SINR5G_dB;RSRP5G_dBm;SINR4G_dB;RSRP4G_dBm;Ping_ms;Outages;Samples;Download_Mbit_s;Upload_Mbit_s')
    foreach ($p in $Places) {
        $lines += (@(([string]$p.Name -replace ';', ','), $p.Time.ToString($TimeFmt), (CsvNum $p.Sc5), (CsvNum $p.Sc4), (CsvNum $p.Sinr5), (CsvNum $p.Rsrp5),
                     (CsvNum $p.Sinr4), (CsvNum $p.Rsrp4), (CsvNum $p.Ping), [string]$p.Loss, [string]$p.N, (CsvNum $p.Down), (CsvNum $p.Up)) -join ';')
    }
    try { [IO.File]::WriteAllLines((Join-Path $ui.LogDir 'places.csv'), [string[]]$lines, (New-Object Text.UTF8Encoding($true))) } catch { }
}

function Load-Places {
    $f = Join-Path $StickLogDir 'places.csv'
    if (-not (Test-Path $f)) { return }
    foreach ($line in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) {
        $cols = $line.Split(';')
        if ($cols.Count -lt 12) { continue }
        $t = PTime $cols[1]
        if ($null -eq $t) { continue }
        $loss = 0; $n = 0
        [void][int]::TryParse($cols[9], [ref]$loss); [void][int]::TryParse($cols[10], [ref]$n)
        $up = $null
        if ($cols.Count -ge 13) { $up = PNum $cols[12] }
        $Places.Add([pscustomobject]@{ Name = $cols[0]; Time = $t; Sc5 = (PNum $cols[2]); Sc4 = (PNum $cols[3]); Sinr5 = (PNum $cols[4]); Rsrp5 = (PNum $cols[5])
                                       Sinr4 = (PNum $cols[6]); Rsrp4 = (PNum $cols[7]); Ping = (PNum $cols[8]); Loss = $loss; N = $n
                                       Down = (PNum $cols[11]); Up = $up })
        if ($Places.Count -ge $MaxPlaces) { break }
    }
}

# ---- speed tests (all: manual, spot measurement, automatic)
function Save-SpeedTest($res, [string]$purpose, [string]$place) {
    $trace = New-Object System.Collections.Generic.List[object]
    $sample=$null
    while($sync.SpeedTrace.TryDequeue([ref]$sample)){$trace.Add($sample)}
    $ui.LastTrace = @($trace.ToArray()); $ui.LastTraceTime = $res.Time   # for "Details ansehen"
    if($trace.Count){
        try {
            $dir=Join-Path $ui.LogDir 'speed-intervals'; [void][IO.Directory]::CreateDirectory($dir)
            $name=$res.Time.ToString('yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N')+'.json'
            @{StatisticsMethod='250ms-interval-bytes-over-duration-v3';AppVersion=$AppVersion;Time=$res.Time;Duration=$res.Dur;ActualDuration=$res.ActualDuration;LimitReached=$res.LimitReached;Rounds=$res.Rounds;Intervals=@($trace.ToArray())} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dir $name) -Encoding UTF8
        }catch{$sync.Status='Interval export failed: '+$_.Exception.Message}
    }
    $f = Join-Path $ui.LogDir 'speedtests.csv'
    $line = @($res.Time.ToString($TimeFmt), $purpose, ([string]$place -replace ';', ','), (CsvNum $res.Down), (CsvNum $res.Up), (CsvNum $res.Ping), (CsvNum $res.Jitter),
              (CsvNum $res.Loss), (CsvNum $res.PingDown), (CsvNum $res.PingUp), (CsvNum $res.Dns), (CsvNum $res.MB), (Get-BloatGrade $res),
              ((([string]$res.ServerDown) + ' / ' + ([string]$res.ServerUp)) -replace ';', ','), (([string]$res.Error) -replace '[;\r\n]', ' '),
              (CsvNum $res.DownMin), (CsvNum $res.DownMax), (CsvNum $res.UpMin), (CsvNum $res.UpMax), (CsvNum $res.PingMin), (CsvNum $res.PingMax),
              [string][int]$res.Rounds, [string][int]$res.Dur, [string][int]$res.Sent, [string][int]$res.Lost) -join ';'
    try {
        if (-not (Test-Path $f)) {
            [IO.File]::AppendAllText($f, "Time;Type;Place;Download_Mbit_s;Upload_Mbit_s;Ping_ms;Jitter_ms;Loss_pct;PingDownload_ms;PingUpload_ms;DNS_ms;Data_MB;Bufferbloat;Servers;Error;DownMin;DownMax;UpMin;UpMax;PingMin;PingMax;Rounds;Duration_s;PingsSent;PingsLost`r`n", (New-Object Text.UTF8Encoding($true)))
        }
        [IO.File]::AppendAllText($f, $line + "`r`n", [Text.Encoding]::UTF8)
    } catch { }
    $o = New-SpeedObj $res.Time $purpose $place $res.Down $res.Up $res.Ping $res.Jitter $res.Loss $res.PingDown $res.PingUp $res.Dns $res.MB (Get-BloatGrade $res)
    foreach ($k in @('DownMin', 'DownMax', 'UpMin', 'UpMax', 'PingMin', 'PingMax', 'Rounds', 'Dur', 'Sent', 'Lost')) { $o.$k = $res.$k }
    $SpeedHist.Add($o)
}
function New-SpeedObj($t, $purpose, $place, $down, $up, $ping, $jit, $loss, $pd, $pu, $dns, $mb, $grade) {
    return [pscustomobject]@{ Time = $t; Type = $purpose; Place = $place; Down = $down; Up = $up; Ping = $ping; Jitter = $jit; Loss = $loss
                              PingDown = $pd; PingUp = $pu; Dns = $dns; MB = $mb; Grade = $grade; Error = ''
                              DownMin = $null; DownMax = $null; UpMin = $null; UpMax = $null; PingMin = $null; PingMax = $null; Rounds = 0; Dur = 0; Sent = 0; Lost = 0 }
}
function Load-SpeedTests {
    $f = Join-Path $StickLogDir 'speedtests.csv'
    if (-not (Test-Path $f)) { return }
    $cut = (Get-Date).AddDays(-30)
    foreach ($line in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) {
        $cols = $line.Split(';')
        if ($cols.Count -lt 13) { continue }
        $t = PTime $cols[0]
        if ($null -eq $t -or $t -lt $cut) { continue }
        if ($cols[1] -eq 'steps') { continue }   # load profiles of older versions: shown under "Ping unter Last", not as a speed test
        $o = New-SpeedObj $t $cols[1] $cols[2] (PNum $cols[3]) (PNum $cols[4]) (PNum $cols[5]) (PNum $cols[6]) (PNum $cols[7]) (PNum $cols[8]) (PNum $cols[9]) (PNum $cols[10]) (PNum $cols[11]) $cols[12]
        if ($cols.Count -ge 15) { $o.Error = $cols[14] }
        if ($cols.Count -ge 25) {
            $o.DownMin = PNum $cols[15]; $o.DownMax = PNum $cols[16]; $o.UpMin = PNum $cols[17]; $o.UpMax = PNum $cols[18]; $o.PingMin = PNum $cols[19]; $o.PingMax = PNum $cols[20]
            $o.Rounds = [int](Get-Num $cols[21] 0); $o.Dur = [int](Get-Num $cols[22] 0); $o.Sent = [int](Get-Num $cols[23] 0); $o.Lost = [int](Get-Num $cols[24] 0)
        }
        [void](Protect-SpeedSummary $o)
        $SpeedHist.Add($o)
    }
}

# ---- minute averages: kept for the chart (24 h) and written to a small file for the daily profile
function Flush-Minute {
    $a = $ui.MinAcc
    if (-not $a) { return }
    $o = [ordered]@{ Time = $a.Time; Loss = $a.Loss; RouterOk = $true }
    foreach ($f in $Fields) {
        if ($a.Cnt[$f]) { $o[$f] = $a.Sum[$f] / $a.Cnt[$f] } else { $o[$f] = $null }
    }
    $obj = [pscustomobject]$o
    $Minutes.Add($obj)
    $cut = (Get-Date).AddHours(-24)
    while ($Minutes.Count -gt 0 -and $Minutes[0].Time -lt $cut) { $Minutes.RemoveAt(0) }
    $ui.MinAcc = $null
    if (-not $ui.LoadingHistory -and -not $SelfTest) {
        $line = @($obj.Time.ToString($TimeFmt), (CsvNum $obj.Sc5), (CsvNum $obj.Sc4), (CsvNum $obj.Ping), [string]$a.LossN, [string]$a.N) -join ';'
        $ui.Pending.Add(@(('minutes_' + $obj.Time.ToString('yyyy-MM')), $line))
    }
}

function Add-ToMinute($s) {
    $key = $s.Time.ToString('yyyyMMddHHmm')
    if ($ui.MinAcc -and $ui.MinAcc.Key -ne $key) { Flush-Minute }
    if (-not $ui.MinAcc) {
        $mt = New-Object DateTime ($s.Time.Year, $s.Time.Month, $s.Time.Day, $s.Time.Hour, $s.Time.Minute, 30)
        $ui.MinAcc = @{ Key = $key; Time = $mt; Sum = @{}; Cnt = @{}; Loss = $false; LossN = 0; N = 0 }
    }
    foreach ($f in $Fields) {
        if ($null -ne $s.$f) { $ui.MinAcc.Sum[$f] += $s.$f; $ui.MinAcc.Cnt[$f] += 1 }
    }
    $ui.MinAcc.N += 1
    if ($s.Loss) { $ui.MinAcc.Loss = $true; $ui.MinAcc.LossN += 1 }
}

function Write-Csv($s) {
    $pingTxt = CsvNum $s.Ping
    if ($s.Loss) { $pingTxt = 'LOSS' }
    $line = @($s.Time.ToString($TimeFmt), $s.Net, $s.Band, (CsvNum $s.Rsrp5), (CsvNum $s.Sinr5), (CsvNum $s.Rsrp4),
              (CsvNum $s.Sinr4), $pingTxt, (CsvNum $s.Down), (CsvNum $s.Up), ([string]$s.Pos -replace ';', ','), [string]$s.Problem,
              # since 2.4.0-beta.43: router ping and radio details (old files simply have fewer columns)
              $(if ($s.GwLoss) { 'LOSS' } else { CsvNum $s.GwPing }), [string]$s.Target, [string]$s.Pci, [string]$s.Earfcn, [string]$s.NrPci, [string]$s.NrArfcn,
              (CsvNum $s.Rsrq4), (CsvNum $s.Rssi4), (CsvNum $s.Tx), [string]$s.DlBw, [string]$s.NrBw, [string]$s.CellTag,
              # since 2.4.0-beta.47: line values of routers without password (UPnP)
              (CsvNum $s.SyncDown), (CsvNum $s.SyncUp), $(if ($null -eq $s.LinkUp) { '' } elseif ($s.LinkUp) { '1' } else { '0' }), (CsvNum $s.WanUptime), [string]$s.WanTag) -join ';'
    $ui.Pending.Add(@(('signal_' + $s.Time.ToString('yyyy-MM-dd')), $line))
    # written in small batches (every 10 s, during a speed test only afterwards): a slow USB stick no longer makes the display stutter
    if ($sync.SpeedRunning -and $ui.Pending.Count -lt 90) { return }
    if ($ui.Pending.Count -lt 5 -and $ui.LastFlush -and ((Get-Date) - $ui.LastFlush).TotalSeconds -lt 10) { return }
    Flush-Pending; $ui.LastFlush = Get-Date
}

# find the stick again under a new drive letter (same folder path on a removable drive)
function Find-Stick {
    $root = [IO.Path]::GetPathRoot($StickLogDir)
    if (-not $root -or $root.StartsWith('\\')) { return $null }
    $rel = $StickLogDir.Substring($root.Length)
    foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($d.IsReady -and $d.DriveType -eq [IO.DriveType]::Removable) {
                $cand = Join-Path $d.RootDirectory.FullName $rel
                if (Test-Path (Split-Path $cand -Parent)) { return $cand }
            }
        } catch { }
    }
    return $null
}

$CsvHeaders = @{
    signal  = "Time;Network;Band;RSRP5G_dBm;SINR5G_dB;RSRP4G_dBm;SINR4G_dB;Ping_ms;Download_Mbit_s;Upload_Mbit_s;Place;Problem;RouterPing_ms;PingTarget;PCI;EARFCN;NR_PCI;NR_ARFCN;RSRQ4G_dB;RSSI4G_dBm;TxPower_dBm;DL_Bandwidth;NR_Bandwidth;CellTag;SyncDown_kbit;SyncUp_kbit;LinkUp;WanUptime_s;WanIpTag`r`n"
    minutes = "Time;Score5G;Score4G;Ping_ms;LossSamples;Samples`r`n"
}
function Flush-Pending {
    if ($SelfTest -or $ui.Pending.Count -eq 0) { return }
    if (-not $ui.LogOk -and (Get-Date) -lt $ui.NextRetry) { return }
    try {
        if (-not (Test-Path $ui.LogDir)) {
            $parent = Split-Path $ui.LogDir -Parent
            if (-not (Test-Path $parent)) { $alt = Find-Stick; if ($alt) { $ui.LogDir = $alt } }
            New-Item -ItemType Directory -Force -Path $ui.LogDir | Out-Null
        }
        while ($ui.Pending.Count -gt 0) {
            $name = $ui.Pending[0][0]
            $sb = New-Object Text.StringBuilder
            $k = 0
            while ($k -lt $ui.Pending.Count -and $ui.Pending[$k][0] -eq $name) { [void]$sb.Append($ui.Pending[$k][1]).Append("`r`n"); $k++ }
            $file = Join-Path $ui.LogDir ($name + '.csv')
            if (-not (Test-Path $file)) {
                $hd = $CsvHeaders.signal
                if ($name.StartsWith('minutes_')) { $hd = $CsvHeaders.minutes }
                [IO.File]::AppendAllText($file, $hd, (New-Object Text.UTF8Encoding($true)))
            }
            elseif ($name.StartsWith('signal_') -and -not $ui.HeadOk.ContainsKey($file)) {
                # a file from an older version: give it the new header once, so Excel shows the new columns with names
                $ui.HeadOk[$file] = $true
                try {
                    $all = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)
                    $nl0 = $all.IndexOf("`n")
                    if ($nl0 -gt 0 -and $all.StartsWith('Time;') -and $all.Substring(0, $nl0).TrimEnd() -ne $CsvHeaders.signal.TrimEnd()) {
                        [IO.File]::WriteAllText($file, $CsvHeaders.signal + $all.Substring($nl0 + 1), (New-Object Text.UTF8Encoding($true)))
                    }
                } catch { }
            }
            [IO.File]::AppendAllText($file, $sb.ToString(), [Text.Encoding]::UTF8)
            $ui.Pending.RemoveRange(0, $k)
        }
        $ui.LogOk = $true
        $ui.CsvNote = ''
    } catch {
        $ui.LogOk = $false
        $ui.NextRetry = (Get-Date).AddSeconds(10)
        if ($ui.Pending.Count -gt 60000) { $ui.Pending.RemoveRange(0, $ui.Pending.Count - 60000) }
        $ui.CsvNote = '   ' + (TF 'st.stick_gone' $ui.Pending.Count)
    }
}

function Save-Report($res, [string]$why) {
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine('==== ' + (Get-Date).ToString($TimeFmt) + "  ($why)")
    foreach ($r in $res) {
        $sym = '[ERROR]'
        if ($r.L -eq 'ok' -or $r.L -eq 'sum') { $sym = '[OK]   ' } elseif ($r.L -eq 'warn') { $sym = '[NOTE] ' }
        [void]$sb.AppendLine("$sym $($r.T)")
        if ($r.F) { [void]$sb.AppendLine("        -> $($r.F)") }
    }
    [void]$sb.AppendLine()
    try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), $sb.ToString(), [Text.Encoding]::UTF8) } catch { }
}

function Process-Sample($s) {
    $k = Get-Problem $s
    $s | Add-Member -NotePropertyName Problem -NotePropertyValue $k -Force
    $s | Add-Member -NotePropertyName Pos -NotePropertyValue $ui.CurrentPos -Force
    $s | Add-Member -NotePropertyName Sc5 -NotePropertyValue (Score $s.Rsrp5 $s.Sinr5) -Force
    $s | Add-Member -NotePropertyName Sc4 -NotePropertyValue (Score $s.Rsrp4 $s.Sinr4) -Force
    $ev = Update-Events $s $k
    if ($null -ne $s.Rsrp5) { $ui.Had5G = $true }
    $Raw.Add($s)
    $cut = (Get-Date).AddHours(-2)
    while ($Raw.Count -gt 0 -and $Raw[0].Time -lt $cut) { $Raw.RemoveAt(0) }
    Add-ToMinute $s
    Update-Measure $s
    Write-Csv $s
    $ui.Last = $s
    Update-Outage $s $ev
    try { Update-Incidents $s $ev } catch { }
    # check the cause automatically after real outages (at most every 5 minutes)
    if ($ev -and $ev.Kind -match 'down_|lost5g' -and -not $sync.DoctorRequest -and
        (-not $ui.LastAuto -or ((Get-Date) - $ui.LastAuto).TotalMinutes -ge 5)) {
        $ui.LastAuto = Get-Date
        $ui.AutoEvent = $ev
        $sync.DoctorRequest = 'auto'
    }
}

function Update-Measure($s) {
    $m = $ui.Meas
    if (-not $m) { return }
    $el = ($s.Time - $m.Start).TotalSeconds
    if ($el -ge $MeasSettle -and $el -lt $MeasTotal) {
        if (-not $m.SpeedStarted) { $m.SpeedStarted = $true; [void](Start-SpeedTest 'place' 'place') }
        foreach ($f in $Fields) {
            if ($f -eq 'Ping' -and $sync.SpeedRunning) { continue }   # do not count ping during the speed test (line is full then)
            if ($null -ne $s.$f) { $m.Sum[$f] += $s.$f; $m.Cnt[$f] += 1 }
        }
        $m.N += 1
        if ($s.Loss -and -not $sync.SpeedRunning) { $m.Loss += 1 }
    }
    if ($el -ge $MeasTotal -and -not ($m.SpeedStarted -and $sync.SpeedRunning)) { Finish-Measure }
}

# load the last 24 hours from the CSV files on the stick
function Read-SignalRowsPs($files, $cut24) {
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files) {
            $lines = @()
            try { $lines = [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8) } catch { continue }
            foreach ($line in $lines) {
                $cols = $line.Split(';')
                if ($cols.Count -lt 12) { continue }
                $t = PTime $cols[0]
                if ($null -eq $t -or $t -lt $cut24) { continue }
                $loss = ($cols[7] -eq 'LOSS')
                $r5 = PNum $cols[3]; $q5 = PNum $cols[4]; $r4 = PNum $cols[5]; $q4 = PNum $cols[6]
                $pingV = $null
                if (-not $loss) { $pingV = PNum $cols[7] }
                $prob = $null
                if ($cols[11]) { $prob = $cols[11] }
                $out.Add([pscustomobject]@{
                    Time = $t; Net = $cols[1]; Band = $cols[2]; Rsrp5 = $r5; Sinr5 = $q5; Rsrp4 = $r4; Sinr4 = $q4
                    Ping = $pingV; Loss = $loss; Down = (PNum $cols[8]); Up = (PNum $cols[9])
                    RouterOk = ($cols[1] -ne ''); Pos = $cols[10]; Problem = $prob
                    Sc5 = (Score $r5 $q5); Sc4 = (Score $r4 $q4)
                })
            }
    }
    return ,$out
}
function Load-History {
    $files = @()
    foreach ($d in @((Get-Date).AddDays(-1), (Get-Date))) {
        $f = Join-Path $StickLogDir ('signal_' + $d.ToString('yyyy-MM-dd') + '.csv')
        if (Test-Path $f) { $files += $f }
    }
    if ($files.Count -eq 0) { return 0 }
    $cut24 = (Get-Date).AddHours(-24); $cut2 = (Get-Date).AddHours(-2)
    $n = 0
    $ui.LoadingHistory = $true
    try {
        # reading and converting the lines is done in compiled code (much faster start with a long history)
        $rows = $null
        if ($GlutOk) { try { $rows = [PINGdBmUI.SignalRow]::Read([string[]]$files, $TimeFmt, $cut24) } catch { $rows = $null } }
        if ($null -eq $rows) { $rows = Read-SignalRowsPs $files $cut24 }
        foreach ($s in $rows) {
            [void](Update-Events $s $s.Problem)
            if ($null -ne $s.Rsrp5) { $ui.Had5G = $true }
            if ($s.Time -ge $cut2) { $Raw.Add($s) }
            Add-ToMinute $s
            $n++
        }
        Flush-Minute
    } finally { $ui.LoadingHistory = $false }
    $ui.OpenEvent = $null; $ui.PendKind = $null
    return $n
}

# minute files of the last days for the daily profile
function Load-MinuteFiles([int]$days) {
    $list = New-Object System.Collections.Generic.List[object]
    $cut = (Get-Date).Date.AddDays(-$days)
    $months = @((Get-Date).ToString('yyyy-MM'), (Get-Date).AddDays(-$days).ToString('yyyy-MM')) | Select-Object -Unique
    foreach ($mo in $months) {
        $f = Join-Path $StickLogDir ('minutes_' + $mo + '.csv')
        if (-not (Test-Path $f)) { continue }
        foreach ($line in [IO.File]::ReadAllLines($f, [Text.Encoding]::UTF8)) {
            $cols = $line.Split(';')
            if ($cols.Count -lt 6) { continue }
            $t = PTime $cols[0]
            if ($null -eq $t -or $t -lt $cut) { continue }
            $ln = 0; $nn = 0
            [void][int]::TryParse($cols[4], [ref]$ln); [void][int]::TryParse($cols[5], [ref]$nn)
            $list.Add([pscustomobject]@{ Time = $t; Sc5 = (PNum $cols[1]); Sc4 = (PNum $cols[2]); Ping = (PNum $cols[3]); LossN = $ln; N = $nn })
        }
    }
    return ,$list
}

function Set-Awake([bool]$on) {
    try {
        if ($on) { [void][SF.Native]::SetThreadExecutionState([uint32]2147483649) }   # keep the laptop awake (screen may turn off)
        else     { [void][SF.Native]::SetThreadExecutionState([uint32]2147483648) }
    } catch { }
}

# ------------------------------------------------------------------ screen scaling, colors, fonts
$gg  = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$Dpi = [double]$gg.DpiX
$gg.Dispose()
$Sc  = [math]::Max(1.0, $Dpi / 96.0)
# large view: everything about a quarter bigger, but never larger than the screen allows
$FontMul = 1.0
if ($cfg.BigText -eq '1') {
    try { $waH = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height } catch { $waH = 1000 }
    $FontMul = [math]::Max(1.0, [math]::Min(1.3, $waH / (760.0 * $Sc)))
    $Sc = $Sc * $FontMul
}
function S([double]$v) { return [int][math]::Round($v * $Sc) }

# ------------------------------------------------------------------ Glut look (GlutUI.cs, compiled once at start): dark/light, accent colour, logo
$GlutOk = $false; $GlutError = ''
try {
    if (-not ('PINGdBmUI.Glut' -as [type])) {
        Mark-Start 'ui-lib-start'
        Import-CSharp 'glutui' 'PINGdBmUI.Glut' ([IO.File]::ReadAllText((Join-Path $ScriptDir 'GlutUI.cs'), [Text.Encoding]::UTF8)) @('System.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll', 'Accessibility.dll')
    }
    $GlutOk = $true; Mark-Start 'ui-lib'
    try { [PINGdBmUI.Glut]::InstallWheel() } catch { }   # mouse wheel scrolls what is under the pointer
    # menus (tools, choices, accessibility ...) speak the selected entry with the program's own voice; screen readers read them themselves
    try { [PINGdBmUI.Glut]::OnWord = T 'acc.on.short'; [PINGdBmUI.Glut]::PressWord = T 'acc.press'; [PINGdBmUI.Glut]::add_MenuFocus({ param($snd, $e) try { if ($cfg.Speak -eq '1' -and -not (Use-Reader)) { Say ([string]$snd) } } catch { } }) } catch { }
} catch { $GlutError = $_.Exception.Message }
function Get-WindowsLight {
    try { return ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -eq 1) } catch { return $false }
}
# speed gauge: in Germany up to the fastest home connection on offer (10 Gbit/s), elsewhere up to 3 Gbit/s
function Set-GaugeScale {
    if (-not $GlutOk) { return }
    $co = Get-Country
    if ($co -and [string]$co.Code -eq 'DE') { [PINGdBmUI.Glut]::ScaleLabels = [double[]]@(0, 10, 50, 100, 250, 500, 1000, 2500, 5000, 10000) }
    else { [PINGdBmUI.Glut]::ScaleLabels = [double[]]@(0, 5, 10, 25, 50, 100, 250, 500, 1000, 3000) }
}
$ThemeDark = $true
if ($cfg.Theme -eq 'light') { $ThemeDark = $false } elseif ($cfg.Theme -ne 'dark' -and (Get-WindowsLight)) { $ThemeDark = $false }
if ($GlutOk) {
    [PINGdBmUI.Glut]::Dark = $ThemeDark
    [PINGdBmUI.Glut]::HighContrast = ($cfg.BigText -eq '1')
    [PINGdBmUI.Glut]::AccentIndex = [int][math]::Max(0, [math]::Min(3, (Get-Num $cfg.Accent 0)))
    [PINGdBmUI.Glut]::Scale = [single]$Sc
    Set-GaugeScale
    try { $pf = Join-Path $AssetDir 'wm-ping.png'; if (Test-Path $pf) { [PINGdBmUI.Glut]::WmPing = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($pf)))) } } catch { }
    try { $pf = Join-Path $AssetDir 'wm-dbm.png'; if (Test-Path $pf) { [PINGdBmUI.Glut]::WmDbm = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($pf)))) } } catch { }
}

$C = @{
    Best  = [Drawing.Color]::FromArgb(40, 180, 80)
    Good  = [Drawing.Color]::FromArgb(110, 200, 70)
    Mid   = [Drawing.Color]::FromArgb(255, 159, 10)
    Bad   = [Drawing.Color]::FromArgb(255, 110, 30)
    Worst = [Drawing.Color]::FromArgb(255, 59, 48)
    None  = [Drawing.Color]::FromArgb(174, 174, 178)
    Info  = [Drawing.Color]::FromArgb(0, 122, 255)
    Text  = [Drawing.Color]::FromArgb(110, 110, 115)
    Ink   = [Drawing.Color]::FromArgb(29, 29, 31)
    Bg    = [Drawing.Color]::FromArgb(245, 245, 247)
    Line  = [Drawing.Color]::FromArgb(229, 229, 234)
    White = [Drawing.Color]::White
}
$C.Btn = $C.Info; $C.BtnHover = [Drawing.Color]::FromArgb(0, 105, 225); $C.Hover = [Drawing.Color]::FromArgb(242, 242, 247)
$C.Grid = [Drawing.Color]::FromArgb(236, 236, 240); $C.Track = [Drawing.Color]::FromArgb(229, 229, 234); $C.Warn = [Drawing.Color]::FromArgb(255, 225, 190)
$C.Border = [Drawing.Color]::FromArgb(209, 209, 214); $C.Mark = [Drawing.Color]::FromArgb(174, 174, 178)
function Set-Palette {
    if (-not $GlutOk) { return }
    # the whole program follows the chosen look (dark "Glut" or light), not only the start page
    $C.Bg = [PINGdBmUI.Glut]::Bg2; $C.White = [PINGdBmUI.Glut]::Card; $C.Ink = [PINGdBmUI.Glut]::Ink; $C.Text = [PINGdBmUI.Glut]::Muted
    $C.Line = [PINGdBmUI.Glut]::Line; $C.Border = [PINGdBmUI.Glut]::Line; $C.Track = [PINGdBmUI.Glut]::Track; $C.Mark = [PINGdBmUI.Glut]::Tick
    $C.Down = $(if ([PINGdBmUI.Glut]::Dark) { [Drawing.Color]::FromArgb(96, 165, 250) } else { [Drawing.Color]::FromArgb(37, 99, 235) })   # download is blue in every chart
    $C.Info = [PINGdBmUI.Glut]::AccentText; $C.Btn = [PINGdBmUI.Glut]::AccentDeep; $C.BtnHover = [PINGdBmUI.Glut]::Accent
    if ($ThemeDark) {
        $C.Hover = [Drawing.Color]::FromArgb(48, 36, 28); $C.Grid = [Drawing.Color]::FromArgb(50, 39, 31); $C.Warn = [Drawing.Color]::FromArgb(96, 54, 20)
    } else {
        $C.Hover = [Drawing.Color]::FromArgb(250, 240, 230); $C.Grid = [Drawing.Color]::FromArgb(241, 233, 224); $C.Warn = [Drawing.Color]::FromArgb(255, 225, 190)
    }
}
Set-Palette
$RateCols = @($C.Worst, $C.Bad, $C.Mid, $C.Good, $C.Best)      # index = level 0..4

function Light([Drawing.Color]$col) {
    [Drawing.Color]::FromArgb([int](255 - (255 - $col.R) * 0.42), [int](255 - (255 - $col.G) * 0.42), [int](255 - (255 - $col.B) * 0.42))
}
function Dark([Drawing.Color]$col) { [Drawing.Color]::FromArgb([int]($col.R * 0.78), [int]($col.G * 0.78), [int]($col.B * 0.78)) }
function Rate-Color($rate) { if ([int]$rate[2] -lt 0) { return $C.Text } if ($ThemeDark) { return $rate[1] } return (Dark $rate[1]) }

# modern font if available (Windows 11), otherwise Segoe UI (every Windows 10/11); own font for Chinese, Japanese, Korean, Hindi
$FontNames = @((New-Object Drawing.Text.InstalledFontCollection).Families | ForEach-Object { $_.Name })
function Pick-Font([string[]]$names) { foreach ($n in $names) { if ($n -and $FontNames -contains $n) { return $n } } return 'Segoe UI' }
$FF    = Pick-Font @($LangFont, 'Segoe UI Variable Text', 'Segoe UI')
$FFNum = Pick-Font @('Segoe UI Variable Display Semib', 'Segoe UI Semibold', 'Segoe UI')
$FFHd  = Pick-Font @($LangFont, 'Segoe UI Variable Text Semibold', 'Segoe UI Variable Display Semib', 'Segoe UI Semibold', 'Segoe UI')
if ($GlutOk) { [PINGdBmUI.Glut]::FontFamilyName = (Pick-Font @($LangFont, 'Segoe UI')); [PINGdBmUI.Glut]::FontFamilyDisplay = (Pick-Font @($LangFont, 'Segoe UI')) }
$HdStyle = [Drawing.FontStyle]::Regular
if ($LangFont -and $FFHd -eq $LangFont) { $HdStyle = [Drawing.FontStyle]::Bold }
$FFWord = $FFNum
if ($LangFont -and $FF -eq $LangFont) { $FFWord = $FFHd }
function New-Font([string]$fam, [double]$size, $style = [Drawing.FontStyle]::Regular) { return (New-Object Drawing.Font($fam, [single]($size * $FontMul), $style)) }

$FontUi     = New-Font $FF 9
$FontCap    = New-Font $FFHd 8 $HdStyle
$FontNum    = New-Font $FFNum 22
$FontWord   = New-Font $FFWord 20 $HdStyle
$FontRate   = New-Font $FFHd 9.5 $HdStyle
$FontDetail = New-Font $FF 8.5
$FontHead   = New-Font $FFHd 10.5 $HdStyle
$FontTitle  = New-Font $FFHd 15 $HdStyle
$FontCardV  = New-Font $FFNum 12
$FontBold   = New-Font $FFHd 9 $HdStyle
$FontSmall  = New-Font $FF 8
$FontBig    = New-Font $FF 10
$FontHuge   = New-Font $FFNum 44

$tips = New-Object Windows.Forms.ToolTip
$tips.InitialDelay = 250; $tips.AutoPopDelay = 30000; $tips.ReshowDelay = 100
if ($GlutOk) { [PINGdBmUI.Glut]::StyleTip($tips) }

function Set-DoubleBuffer($ctl) {
    try { $ctl.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'NonPublic,Instance').SetValue($ctl, $true, $null) } catch { }
}
function Round-Path([double]$x, [double]$y, [double]$w, [double]$h, [double]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $r = [math]::Max(0.5, [math]::Min($r, [math]::Min($w, $h) / 2.0))
    $d = [single](2 * $r)
    $p.AddArc([single]$x, [single]$y, $d, $d, [single]180, [single]90)
    $p.AddArc([single]($x + $w - 2 * $r), [single]$y, $d, $d, [single]270, [single]90)
    $p.AddArc([single]($x + $w - 2 * $r), [single]($y + $h - 2 * $r), $d, $d, [single]0, [single]90)
    $p.AddArc([single]$x, [single]($y + $h - 2 * $r), $d, $d, [single]90, [single]90)
    $p.CloseFigure()
    return $p
}
# white card with rounded corners and a thin border (optional colored stripe on the left: Tag = color)
function Paint-Card($ctl, $g) {
    $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $path = Round-Path 0.5 0.5 ($ctl.Width - 1.5) ($ctl.Height - 1.5) (S 12)
    $b = New-Object Drawing.SolidBrush ($C.White)
    $pn = New-Object Drawing.Pen $C.Line, ([single]1)
    try {
        $g.FillPath($b, $path); $g.DrawPath($pn, $path)
        if ($ctl.Tag -is [Drawing.Color]) {
            $ab = New-Object Drawing.SolidBrush $ctl.Tag
            $ap = Round-Path (S 6) (S 12) (S 4) ($ctl.Height - (S 24)) (S 2)
            $g.FillPath($ab, $ap); $ab.Dispose(); $ap.Dispose()
        }
    } finally { $b.Dispose(); $pn.Dispose(); $path.Dispose() }
}
function New-Card($parent) {
    $p = New-Object Windows.Forms.Panel
    $p.BackColor = $C.Bg
    Set-DoubleBuffer $p
    $p.Add_Paint({ Paint-Card $this $_.Graphics })
    $p.Add_Resize({ $this.Invalidate() })
    if ($GlutOk) { [PINGdBmUI.Glut]::SetCardSurface($p) }   # buttons and fields on it take the card colour at their corners
    if ($parent) { $parent.Controls.Add($p) }
    return $p
}
function New-Lbl($parent, [string]$text, $font, [Drawing.Color]$color) {
    $lb = New-Object Windows.Forms.Label
    $lb.Text = $text; $lb.Font = $font; $lb.ForeColor = $color; $lb.BackColor = $C.White; $lb.AutoEllipsis = $true
    $lb.UseMnemonic = $false
    $parent.Controls.Add($lb)
    return $lb
}
function Add-Ctl($ctl, [double]$x, [double]$y, [double]$w, [double]$h, $parent) {
    $ctl.SetBounds((S $x), (S $y), (S $w), (S $h))
    if ($ctl -is [Windows.Forms.Label]) { $ctl.UseMnemonic = $false }
    $parent.Controls.Add($ctl)
    return $ctl
}
function Style-Button($b, [bool]$primary) {
    $b.FlatStyle = 'Flat'; $b.Cursor = [Windows.Forms.Cursors]::Hand; $b.UseMnemonic = $false
    if ($primary) {
        $b.BackColor = $C.Btn; $b.ForeColor = [Drawing.Color]::White; $b.FlatAppearance.BorderSize = 0
        $b.FlatAppearance.MouseOverBackColor = $C.BtnHover
    } else {
        $b.BackColor = $C.White; $b.ForeColor = $C.Ink
        $b.FlatAppearance.BorderColor = $C.Border; $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.MouseOverBackColor = $C.Hover
    }
    # one look everywhere: rounded, flat, accent for the main action (drawn by GlutUI)
    if ($GlutOk) { [PINGdBmUI.Glut]::RoundButton($b, $primary) }
}
function New-Button($parent, [string]$text, [double]$x, [double]$y, [double]$w, [double]$h, [bool]$primary) {
    $b = Add-Ctl (New-Object Windows.Forms.Button) $x $y $w $h $parent
    $b.Text = $text
    Style-Button $b $primary
    return $b
}
# the large tool windows (evaluation, storage analysis) share one height: as tall as the screen allows, at most 880
function Get-BigDialogHeight { $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea; return [double][math]::Max(700.0, [math]::Min(880.0, [math]::Floor($wa.Height / $Sc) - 50)) }
# small "is being prepared" window: tools that first collect data (system info, disks) no longer leave you with nothing on screen
function Show-Busy([string]$text) {
    Close-Busy
    try {
        $b = New-Object Windows.Forms.Form; $b.FormBorderStyle = 'None'; $b.ShowInTaskbar = $false; $b.StartPosition = 'Manual'; $b.BackColor = $C.White; $b.AutoScaleMode = 'None'
        $b.ClientSize = New-Object Drawing.Size((S 380), (S 92))
        $own = $form; if ($ui.DialogParent -and $ui.DialogParent.Visible) { $own = $ui.DialogParent }
        $b.Location = New-Object Drawing.Point(($own.Left + [int](($own.Width - $b.Width) / 2)), ($own.Top + [int](($own.Height - $b.Height) / 2)))
        $l = New-Object Windows.Forms.Label; $l.Text = $text; $l.Font = $FontUi; $l.ForeColor = $C.Ink; $l.BackColor = $C.White; $l.SetBounds((S 20), (S 22), (S 340), (S 26)); $b.Controls.Add($l)
        if ($GlutOk) { $bar = New-Object PINGdBmUI.SlimBar; $bar.Maximum = 100; $bar.Value = 35; $bar.SetBounds((S 20), (S 58), (S 340), (S 6)); $b.Controls.Add($bar); $b.Add_HandleCreated({ [PINGdBmUI.Glut]::StyleWindow($this) }) }
        $b.Add_Paint({ $pn = New-Object Drawing.Pen($C.Border); $_.Graphics.DrawRectangle($pn, 0, 0, $this.ClientSize.Width - 1, $this.ClientSize.Height - 1); $pn.Dispose() })
        $b.AccessibleName = $text; $b.Show($own); $b.Refresh(); $ui.Busy = $b
        if ($cfg.Speak -eq '1') { Say $text }
    } catch { }
}
function Close-Busy { if ($ui.Busy) { try { $ui.Busy.Close(); $ui.Busy.Dispose() } catch { }; $ui.Busy = $null } }
function New-Dialog([string]$title, [double]$w, [double]$h) {
    $f = New-Object Windows.Forms.Form
    $f.AutoScaleMode = [Windows.Forms.AutoScaleMode]::None
    $f.Text = $title
    $f.ClientSize = New-Object Drawing.Size((S $w), (S $h))
    # centred over the window it is opened from (not somewhere on the screen)
    $f.StartPosition = 'Manual'
    $f.Add_Load({
        try {
            $own = $this.Owner; if (-not $own -or -not $own.Visible) { $own = $ui.DialogParent }; if (-not $own -or -not $own.Visible -or $own.WindowState -eq 'Minimized') { $own = $form }
            $wa = [Windows.Forms.Screen]::FromControl($own).WorkingArea
            $x = $own.Left + [int](($own.Width - $this.Width) / 2); $y = $own.Top + [int](($own.Height - $this.Height) / 2)
            if ($own.WindowState -eq 'Minimized' -or -not $own.Visible) { $x = $wa.Left + [int](($wa.Width - $this.Width) / 2); $y = $wa.Top + [int](($wa.Height - $this.Height) / 2) }
            $x = [math]::Max($wa.Left, [math]::Min($x, $wa.Right - $this.Width)); $y = [math]::Max($wa.Top, [math]::Min($y, $wa.Bottom - $this.Height))
            $this.Location = New-Object Drawing.Point($x, $y)
        } catch { $this.StartPosition = 'CenterScreen' }
    })
    $f.Add_Activated({ $ui.DialogParent = $this })
    $f.Add_FormClosed({ if ($ui.DialogParent -eq $this) { $ui.DialogParent = $null } })
    $f.Font = $FontUi
    $f.BackColor = $C.Bg
    $f.ForeColor = $C.Ink
    if ($IsRtl) { $f.RightToLeft = [Windows.Forms.RightToLeft]::Yes }
    if ($AppIcon) { $f.Icon = $AppIcon }
    # colours are set before the window becomes visible (no flicker), then it fades in briefly - like the other windows of the program
    $f.Add_Load({ try { Set-ThemeTree $this } catch { }; if ($GlutOk) { $this.Opacity = 0.0 } })
    $f.Add_Shown({
        Close-Busy
        Hook-Dialog $this
        if ($GlutOk) {
            $fade = New-Object Windows.Forms.Timer; $fade.Interval = 15; $fade.Tag = $this
            $fade.Add_Tick({ $fw = $this.Tag; try { if ($fw.IsDisposed) { $this.Stop(); $this.Dispose(); return }; $o = [math]::Min(1.0, $fw.Opacity + 0.2); $fw.Opacity = $o; if ($o -ge 1.0) { $this.Stop(); $this.Dispose() } } catch { $this.Stop() } })
            $fade.Start()
        }
    })
    if ($GlutOk) { $f.Add_HandleCreated({ [PINGdBmUI.Glut]::StyleWindow($this) }) }
    return $f
}
# input fields and check boxes in the chosen look (WinForms default is white with black text)
# message / question in the PINGdBm look (instead of the grey Windows box); returns a DialogResult like MessageBox
function Show-Msg($a) {
    $text = [string]$a[0]; $title = $AppTitle; if ($a.Count -gt 1 -and $a[1]) { $title = [string]$a[1] }
    $btn = 'OK'; if ($a.Count -gt 2 -and $a[2]) { $btn = [string]$a[2] }
    if ($cfg.Speak -eq '1' -and -not (Use-Reader)) { try { Say $text } catch { } }   # with read aloud every message is spoken (a screen reader reads the window itself)
    if (-not $GlutOk) { return [Windows.Forms.MessageBox]::Show($text, $title, $btn) }
    $d = New-Object PINGdBmUI.GlutDialog ($title, (S 520))
    if ($AppIcon) { $d.Icon = $AppIcon }
    $d.View.Kicker = $AppTitle; $d.View.Body = $text
    if ($title -ne $AppTitle) { $d.View.Head = $title }
    if ($btn -eq 'YesNo') { $d.View.Buttons = [string[]]@((T 'btn.yes'), (T 'btn.no')); $d.View.ButtonIds = [string[]]@('yes', 'no') }
    else { $d.View.Buttons = [string[]]@('OK'); $d.View.ButtonIds = [string[]]@('ok') }
    $owner = $form; if (-not $owner -or -not $owner.Visible) { [void]$d.ShowDialog() } else { [void]$d.ShowDialog($owner) }
    $r = $d.Result; $d.Dispose()
    if ($r -eq 'yes') { return [Windows.Forms.DialogResult]::Yes }
    if ($r -eq 'no') { return [Windows.Forms.DialogResult]::No }
    return [Windows.Forms.DialogResult]::OK
}
# ranking of all measured places as a clear list (best place highlighted)
function Show-PlaceSummary($sorted) {
    if (-not $GlutOk) { return }
    $d = New-Object PINGdBmUI.GlutDialog ((T 'find.summary.title'), (S 720))
    if ($AppIcon) { $d.Icon = $AppIcon }
    $v = $d.View; $v.Kicker = T 'find.summary.title'
    $v.Head = TF 'find.best.head' $sorted[0].P.Name
    $v.Body = T 'find.best.body'
    $v.ColHeads = [string[]]@((T 'speed.down'), (T 'speed.up'), 'Ping')
    $maxD = 0.0; foreach ($x in $sorted) { if ($null -ne $x.P.Down -and $x.P.Down -gt $maxD) { $maxD = [double]$x.P.Down } }
    $rows = New-Object System.Collections.Generic.List[PINGdBmUI.RowItem]
    for ($i = 0; $i -lt $sorted.Count; $i++) {
        $pl = $sorted[$i].P; $ri = New-Object PINGdBmUI.RowItem
        $ri.Name = [string]$pl.Name; $ri.Sub = Place-Summary $pl; $ri.Best = ($i -eq 0)
        $dn = '–'; if ($null -ne $pl.Down) { $dn = (Show $pl.Down) + ' Mbit/s'; if ($maxD -gt 0) { $ri.Bar = [double]$pl.Down / $maxD } }
        $upv = '–'; if ($null -ne $pl.Up) { $upv = (Show $pl.Up) + ' Mbit/s' }
        $pg = '–'; if ($null -ne $pl.Ping) { $pg = (Show $pl.Ping) + ' ms' }
        $ri.Cols = [string[]]@($dn, $upv, $pg); $rows.Add($ri)
    }
    $v.Rows = $rows.ToArray(); $v.Buttons = [string[]]@('OK'); $v.ButtonIds = [string[]]@('ok')
    [void]$d.ShowDialog($form); $d.Dispose()
}
# input fields get the text of the label in front of them (or above) as name, so screen readers say what the field is for
function Set-AccessNames($root) {
    $labels = @(); foreach ($ctlX in $root.Controls) { if ($ctlX -is [Windows.Forms.Label] -and $ctlX.Text) { $labels += $ctlX } }
    foreach ($ctlX in $root.Controls) {
        if (($ctlX -is [Windows.Forms.TextBox] -or $ctlX -is [Windows.Forms.ComboBox] -or $ctlX -is [Windows.Forms.NumericUpDown] -or $ctlX -is [Windows.Forms.TrackBar] -or $ctlX -is [Windows.Forms.ListView] -or $ctlX -is [Windows.Forms.ListBox]) -and -not $ctlX.AccessibleName) {
            $best = $null; $bd = 1e9
            foreach ($l in $labels) {
                $sameRow = ($l.Bottom -gt $ctlX.Top - 4) -and ($l.Top -lt $ctlX.Bottom + 4) -and ($l.Right -le $ctlX.Left + 8)
                $above = ($l.Bottom -le $ctlX.Top + 4) -and ($ctlX.Top - $l.Bottom -lt 40) -and ($l.Left -lt $ctlX.Right) -and ($l.Right -gt $ctlX.Left)
                if ($sameRow) { $d = $ctlX.Left - $l.Right } elseif ($above) { $d = 1000 + $ctlX.Top - $l.Bottom } else { continue }
                if ($d -lt $bd) { $bd = $d; $best = $l }
            }
            if ($best -and -not $ctlX.AccessibleName) { $ctlX.AccessibleName = ($best.Text -replace '[:·]\s*$', '').Trim() }
        }
        if ($ctlX.Controls.Count -gt 0) { Set-AccessNames $ctlX }
    }
}
function Set-ThemeTree($root) {
    try { if ($root -is [Windows.Forms.Form]) { Set-AccessNames $root } } catch { }
    if (-not $GlutOk) { return }
    foreach ($ctl in $root.Controls) {
        [PINGdBmUI.Glut]::ModernizeOne($ctl)
        if ($ctl -is [Windows.Forms.TextBox] -or $ctl -is [Windows.Forms.NumericUpDown] -or $ctl -is [Windows.Forms.ComboBox] -or $ctl -is [Windows.Forms.ListView] -or $ctl -is [Windows.Forms.RichTextBox] -or $ctl -is [Windows.Forms.ListBox]) {
            if ($ctl.Tag -ne 'warn') { $ctl.BackColor = $C.White }; $ctl.ForeColor = $C.Ink
            if ($ctl -is [Windows.Forms.ComboBox] -and -not $GlutOk) { $ctl.FlatStyle = 'Flat' }
        } elseif (($ctl -is [Windows.Forms.CheckBox] -or $ctl -is [Windows.Forms.RadioButton]) -and $ctl.Tag -ne 'accent') { $ctl.ForeColor = $C.Ink }
        elseif ($ctl -is [Windows.Forms.TabPage]) { $ctl.BackColor = $C.White; $ctl.ForeColor = $C.Ink }
        elseif ($ctl -is [Windows.Forms.Label] -and $ctl.ForeColor.ToArgb() -eq [Drawing.Color]::Black.ToArgb()) { $ctl.ForeColor = $C.Ink }
        if ($ctl.Controls.Count -gt 0) { Set-ThemeTree $ctl }
    }
}
function Open-Url([string]$url) { if ($url -match '^https?://') { try { Start-Process $url } catch { } } }

# ------------------------------------------------------------------ app icon (signal bars on a blue rounded square)
# ------------------------------------------------------------------ PINGdBm look: small gauge (icon) and start animation
# gauge drawing shared by icon and splash: arc from the left (180 deg) over the top to the right; p = needle position 0..1 (lit part blue)
$GaugeEnd = 322.0   # final needle angle (38 degrees above the right side)
function Draw-Gauge($g, [double]$cx, [double]$cy, [double]$r, [double]$p, [double]$fade, [double]$lw, [bool]$ticks) {
    $a = [int](255 * [math]::Max(0.0, [math]::Min(1.0, $fade)))
    $ang = 180.0 + ($GaugeEnd - 180.0) * $p
    $rect = [Drawing.RectangleF]::new([single]($cx - $r), [single]($cy - $r), [single](2 * $r), [single](2 * $r))
    # silver base arc
    $sb = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new([single]($cx - $r - 1), 0), [Drawing.PointF]::new([single]($cx + $r + 1), 0), [Drawing.Color]::FromArgb($a, 140, 145, 153), [Drawing.Color]::FromArgb($a, 178, 183, 190))
    $bl = New-Object Drawing.Drawing2D.ColorBlend 3
    $bl.Colors = [Drawing.Color[]]@([Drawing.Color]::FromArgb($a, 140, 145, 153), [Drawing.Color]::FromArgb($a, 235, 237, 242), [Drawing.Color]::FromArgb($a, 178, 183, 190))
    $bl.Positions = [single[]]@(0.0, 0.5, 1.0)
    $sb.InterpolationColors = $bl
    $pen = New-Object Drawing.Pen ($sb, [single]$lw); $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawArc($pen, $rect, [single]180, [single]180); $pen.Dispose(); $sb.Dispose()
    # blue part up to the needle, with a soft glow
    $sweep = [math]::Min(180.0, $ang - 180.0)
    if ($p -gt 0.01 -and $sweep -gt 0.5) {
        foreach ($gl in @(@(3.3, 15), @(2.2, 26), @(1.45, 56))) {
            $gp = New-Object Drawing.Pen ([Drawing.Color]::FromArgb([int]($gl[1] * $a / 255), 26, 140, 255)), ([single]($lw * $gl[0]))
            $gp.StartCap = 'Round'; $gp.EndCap = 'Round'
            $g.DrawArc($gp, $rect, [single]180, [single]$sweep); $gp.Dispose()
        }
        $bb = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new([single]($cx - $r - 1), 0), [Drawing.PointF]::new([single]($cx + $r + 1), 0), [Drawing.Color]::FromArgb($a, 0, 92, 204), [Drawing.Color]::FromArgb($a, 92, 190, 255))
        $bp = New-Object Drawing.Pen ($bb, [single]$lw); $bp.StartCap = 'Round'; $bp.EndCap = 'Round'
        $g.DrawArc($bp, $rect, [single]180, [single]$sweep); $bp.Dispose(); $bb.Dispose()
    }
    if ($ticks) {
        for ($k = 0; $k -le 8; $k++) {
            $ta = 180.0 + 22.5 * $k
            $rad = $ta * [math]::PI / 180
            $r1 = $r - $lw * 2.9; if ($k % 2 -eq 1) { $r1 = $r - $lw * 2.45 }
            $r2 = $r - $lw * 1.65
            $tc = [Drawing.Color]::FromArgb([int](0.85 * $a), 200, 202, 209)
            if ($p -gt 0.01 -and $ta -le $ang + 1) { $tc = [Drawing.Color]::FromArgb($a, 90, 184, 255) }
            $tw = $lw * 0.36; if ($k % 2 -eq 1) { $tw = $lw * 0.25 }
            $tp = New-Object Drawing.Pen ($tc, [single]$tw); $tp.StartCap = 'Round'; $tp.EndCap = 'Round'
            $g.DrawLine($tp, [single]($cx + $r1 * [math]::Cos($rad)), [single]($cy + $r1 * [math]::Sin($rad)), [single]($cx + $r2 * [math]::Cos($rad)), [single]($cy + $r2 * [math]::Sin($rad)))
            $tp.Dispose()
        }
    }
    # needle (tapered, silver to white) with a glowing tip and a round hub
    $rad = $ang * [math]::PI / 180
    $len = $r - $lw * 3.3
    if (-not $ticks) { $len = $r - $lw * 1.4 }
    $tx = $cx + $len * [math]::Cos($rad); $ty = $cy + $len * [math]::Sin($rad)
    $nx = -[math]::Sin($rad); $ny = [math]::Cos($rad); $bw = $lw * 0.56
    $pts = [Drawing.PointF[]]@([Drawing.PointF]::new([single]($cx + $nx * $bw), [single]($cy + $ny * $bw)), [Drawing.PointF]::new([single]$tx, [single]$ty), [Drawing.PointF]::new([single]($cx - $nx * $bw), [single]($cy - $ny * $bw)))
    $nb = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new([single]$cx, [single]$cy), [Drawing.PointF]::new([single]($tx + 0.01), [single]($ty + 0.01)), [Drawing.Color]::FromArgb($a, 190, 195, 204), [Drawing.Color]::FromArgb($a, 255, 255, 255))
    $g.FillPolygon($nb, $pts); $nb.Dispose()
    if ($p -gt 0.01 -and $ticks) {
        $gr = $lw * 2.0
        $gpth = New-Object Drawing.Drawing2D.GraphicsPath; $gpth.AddEllipse([single]($tx - $gr), [single]($ty - $gr), [single](2 * $gr), [single](2 * $gr))
        $pg = New-Object Drawing.Drawing2D.PathGradientBrush $gpth
        $pg.CenterColor = [Drawing.Color]::FromArgb([int](90 * $a / 255), 102, 190, 255); $pg.SurroundColors = [Drawing.Color[]]@([Drawing.Color]::FromArgb(0, 102, 190, 255))
        $g.FillPath($pg, $gpth); $pg.Dispose(); $gpth.Dispose()
    }
    $hr = $lw * 1.2
    $hp = New-Object Drawing.Drawing2D.GraphicsPath; $hp.AddEllipse([single]($cx - $hr), [single]($cy - $hr), [single](2 * $hr), [single](2 * $hr))
    $hb = New-Object Drawing.Drawing2D.PathGradientBrush $hp
    $hb.CenterPoint = [Drawing.PointF]::new([single]($cx - $hr * 0.3), [single]($cy - $hr * 0.3))
    $hb.CenterColor = [Drawing.Color]::FromArgb($a, 255, 255, 255); $hb.SurroundColors = [Drawing.Color[]]@([Drawing.Color]::FromArgb($a, 135, 140, 150))
    $g.FillPath($hb, $hp); $hb.Dispose(); $hp.Dispose()
}

function New-AppBitmap([int]$size) {
    $bmp = New-Object Drawing.Bitmap $size, $size
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.Clear([Drawing.Color]::Transparent)
        $path = Round-Path 0 0 ($size - 1) ($size - 1) ($size * 0.23)
        $br = [Drawing.Drawing2D.LinearGradientBrush]::new([Drawing.PointF]::new(0, 0), [Drawing.PointF]::new(0, [single]$size), [Drawing.Color]::FromArgb(40, 44, 52), [Drawing.Color]::FromArgb(10, 11, 14))
        $g.FillPath($br, $path); $br.Dispose(); $path.Dispose()
        Draw-Gauge $g ($size * 0.5) ($size * 0.64) ($size * 0.34) 1.0 1.0 ($size * 0.1) $false
    } finally { $g.Dispose() }
    return $bmp
}
$AppIcon = $null
# the app symbol from assets\pingdbm.ico (gauge from the logo, all sizes from 16 to 256 px); drawn as before if the file is missing
try { $icoFile = Join-Path $ScriptDir 'assets\pingdbm.ico'; if (Test-Path $icoFile) { $AppIcon = New-Object Drawing.Icon($icoFile) } } catch { $AppIcon = $null }
try { if ($AppIcon) { } elseif ($GlutOk) { $AppIcon = [Drawing.Icon]::FromHandle(([PINGdBmUI.Glut]::MakeIcon(64)).GetHicon()) } else { $AppIcon = [Drawing.Icon]::FromHandle((New-AppBitmap 64).GetHicon()) } } catch { }
$Wordmark = $null
try { $wf = Join-Path $AssetDir 'wordmark.png'; if (Test-Path $wf) { $Wordmark = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($wf)))) } } catch { }

# ------------------------------------------------------------------ settings (also the welcome assistant on the first start)
$AutoChoices = @(0, 15, 30, 60, 120, 180, 240, 360, 720, 1440)
function Get-AutoName([int]$m) {
    if ($m -le 0) { return (T 'set.auto.off') }
    if ($m -lt 60) { return (TF 'set.auto.every' $m) }
    if ($m -eq 60) { return (T 'set.auto.hourly') }
    if ($m -eq 1440) { return (T 'set.auto.daily') }
    return (TF 'set.auto.hours' ($m / 60) ([int](1440 / $m)))
}
function Show-Settings([bool]$first) {
    # calm, sorted in sections; every row can show an explanation: what it is, where to find the value, how to enter it
    $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $h = [math]::Min(780.0, [math]::Floor($wa.Height / $Sc) - 60)
    $f = New-Dialog ((T 'set.title') + '  ·  ' + $AppTitle) 720 $h
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f
    $card.SetBounds((S 16), (S 16), (S 688), (S ($h - 86)))
    $y0 = 20.0
    if ($first) {
        $l1 = New-Lbl $card (T 'wiz.title') $FontTitle $C.Ink; $l1.SetBounds((S 24), (S $y0), (S 640), (S 34)); $y0 += 40
        $l2 = New-Lbl $card (T 'wiz.text') $FontDetail $C.Text; $l2.SetBounds((S 24), (S $y0), (S 640), (S 44)); $y0 += 50
    } else {
        $l1 = New-Lbl $card (T 'set.title') $FontTitle $C.Ink; $l1.SetBounds((S 24), (S $y0), (S 640), (S 34)); $y0 += 44
    }
    # explanations off by default (calm list), but the switch stands out in the accent colour
    $ckH = New-Object Windows.Forms.CheckBox; $ckH.Text = ([string][char]0x24D8) + '  ' + (T 'set.helpshow'); $ckH.Checked = $false; $ckH.BackColor = $C.White; $ckH.Font = $FontBold; $ckH.Tag = 'accent'
    $ckH.ForeColor = $(if ($GlutOk) { [PINGdBmUI.Glut]::AccentText } else { $C.Ink }); $ckH.AccessibleName = T 'set.helpshow'
    $ckH.SetBounds((S 24), (S $y0), (S 640), (S 26)); $card.Controls.Add($ckH); $y0 += 36
    $sep = New-Object Windows.Forms.Panel; $sep.BackColor = $C.Line; $sep.SetBounds((S 24), (S ($y0 - 6)), (S 640), 1); $card.Controls.Add($sep)
    $scroll = New-Object Windows.Forms.Panel; $scroll.BackColor = $C.White
    # only up and down: no sideways scroll bar and no white corner
    $scroll.AutoScroll = $false; $scroll.HorizontalScroll.Maximum = 0; $scroll.HorizontalScroll.Visible = $false; $scroll.HorizontalScroll.Enabled = $false; $scroll.VerticalScroll.Visible = $true; $scroll.AutoScroll = $true
    $scroll.SetBounds((S 12), (S $y0), (S 668), (S ($h - 86 - $y0 - 12))); $card.Controls.Add($scroll)

    $rows = New-Object System.Collections.Generic.List[object]
    function Add-Row([string]$label, $ctl, [double]$cw, [string]$helpKey, $extras) {
        $lb = $null
        if ($label) { $lb = New-Lbl $scroll $label $FontUi $C.Ink }
        if ($ctl) { $scroll.Controls.Add($ctl); if ($label) { $ctl.AccessibleName = ($label -replace '[:·]\s*$', '').Trim() } elseif (-not $ctl.AccessibleName -and $ctl.Text) { $ctl.AccessibleName = $ctl.Text } }
        # the explanation of the row: read by the screen reader after the name (not in expert mode)
        if ($ctl -and $helpKey -and -not (Test-Expert)) { $ctl.AccessibleDescription = T $helpKey }
        $hl = $null
        if ($helpKey) { $hl = New-Lbl $scroll (T $helpKey) $FontSmall $C.Text; $hl.AutoEllipsis = $false; $hl.Visible = $false }
        $row = @{ L = $lb; C = $ctl; W = $cw; H = $hl; X = @($extras); Hide = $null; Sec = $false }
        $rows.Add($row); return $row
    }
    # section heading: small accent caps, a little space above
    function Add-Section([string]$title) {
        $lb = New-Lbl $scroll $title.ToUpperInvariant() $FontCap ([PINGdBmUI.Glut]::AccentText); $lb.AccessibleRole = 'Grouping'
        $rows.Add(@{ L = $lb; C = $null; W = 0; H = $null; X = @(); Hide = $null; Sec = $true })
    }
    $relayout = {
        $scroll.SuspendLayout()
        $yy = 6.0
        $off = $scroll.AutoScrollPosition
        $avail = [int](($scroll.ClientSize.Width - [Windows.Forms.SystemInformation]::VerticalScrollBarWidth) / $Sc) - 8
        $cx = 236
        $isFirstRow = $true
        foreach ($r in $rows) {
            $hide = $false; if ($r.Hide) { $hide = [bool](& $r.Hide) }
            foreach ($ctl in @($r.L, $r.C, $r.H)) { if ($ctl) { $ctl.Visible = -not $hide } }
            foreach ($ex in $r.X) { if ($ex) { $ex[0].Visible = -not $hide } }
            if ($hide) { continue }
            if ($r.Sec) {
                if (-not $isFirstRow) { $yy += 14 }
                $r.L.SetBounds((S 16) + $off.X, (S $yy) + $off.Y, (S ($avail - 16)), (S 20)); $yy += 30; $isFirstRow = $false; continue
            }
            $isFirstRow = $false
            if ($r.L) { $r.L.SetBounds((S 16) + $off.X, (S ($yy + 5)) + $off.Y, (S 210), (S 22)) }
            if ($r.C) {
                $x0 = $cx; if (-not $r.L) { $x0 = 16 }
                $w0 = [math]::Min([double]$r.W, [double]($avail - $x0))
                $r.C.SetBounds((S $x0) + $off.X, (S ($yy + 2)) + $off.Y, (S $w0), (S 26))
            }
            foreach ($ex in $r.X) { if ($ex) { $exw = [math]::Min([double]$ex[2], [double]($avail - $ex[1])); $ex[0].SetBounds((S $ex[1]) + $off.X, (S ($yy + 2 + $ex[3])) + $off.Y, (S $exw), (S 26)) } }
            $yy += 42
            if ($r.H) {
                $r.H.Visible = $ckH.Checked
                if ($ckH.Checked) {
                    $wpx = S ($avail - 32)
                    $sz = [Windows.Forms.TextRenderer]::MeasureText($r.H.Text, $r.H.Font, (New-Object Drawing.Size($wpx, 2000)), [Windows.Forms.TextFormatFlags]::WordBreak)
                    $r.H.SetBounds((S 16) + $off.X, (S ($yy - 6)) + $off.Y, $wpx, $sz.Height + (S 4))
                    $yy += [math]::Ceiling(($sz.Height + (S 4)) / $Sc) + 12
                }
            }
        }
        $scroll.AutoScrollMinSize = New-Object Drawing.Size(0, (S ($yy + 10)))
        $scroll.ResumeLayout(); $scroll.Invalidate()
    }

    Add-Section (T 'set.sec.basic')
    # language
    $cbL = New-Object Windows.Forms.ComboBox; $cbL.DropDownStyle = 'DropDownList'
    foreach ($lg in $Languages) { [void]$cbL.Items.Add($lg.Name) }
    for ($i = 0; $i -lt $Languages.Count; $i++) { if ($Languages[$i].Code -eq $cfg.Lang) { $cbL.SelectedIndex = $i } }
    Add-Row (T 'set.lang') $cbL 320 'set.help.lang' $null | Out-Null
    # country
    $sorted = @($Countries | Where-Object { $_.Code -ne 'XX' } | Sort-Object -Property Name) + @($Countries | Where-Object { $_.Code -eq 'XX' })
    $cbC = New-Object Windows.Forms.ComboBox; $cbC.DropDownStyle = 'DropDownList'; $cbC.MaxDropDownItems = 16
    foreach ($co in $sorted) { [void]$cbC.Items.Add($co.Name) }
    for ($i = 0; $i -lt $sorted.Count; $i++) { if ($sorted[$i].Code -eq $cfg.Country) { $cbC.SelectedIndex = $i } }
    if ($cbC.SelectedIndex -lt 0) { $cbC.SelectedIndex = $sorted.Count - 1 }
    Add-Row (T 'set.country') $cbC 320 'set.help.country' $null | Out-Null
    Add-Section (T 'set.sec.router')
    # router
    $cbR = New-Object Windows.Forms.ComboBox; $cbR.DropDownStyle = 'DropDownList'; $cbR.DropDownWidth = (S 520); $cbR.MaxDropDownItems = 16
    foreach ($rm in $RouterModels) { [void]$cbR.Items.Add($rm.Name) }
    $cbR.SelectedIndex = [math]::Max(0, (Get-ModelIdx $cfg.RouterModel))
    Add-Row (T 'set.router') $cbR 420 'set.help.router' $null | Out-Null
    # router address: detected automatically, can be changed
    $tbIp = New-Object Windows.Forms.TextBox; $tbIp.Text = $sync.RouterIp; $tbIp.BorderStyle = 'FixedSingle'
    $gw0 = Get-Gateway
    if (-not $tbIp.Text -or ($cfg.IpAuto -ne '0' -and $gw0)) { if ($gw0) { $tbIp.Text = $gw0 } }
    $bAuto = New-Object Windows.Forms.Button; $bAuto.Text = T 'set.ip.auto'; Style-Button $bAuto $false; $scroll.Controls.Add($bAuto)
    $lDet = New-Lbl $scroll '' $FontSmall $C.Text
    if ($gw0) { $lDet.Text = TF 'set.ip.found' $gw0 } else { $lDet.Text = T 'set.ip.none' }
    Add-Row (T 'set.ip') $tbIp 140 'set.help.ip' @(@($bAuto, 388, 124, 0), @($lDet, 524, 140, 4)) | Out-Null
    # router password (Huawei / ZTE)
    $tbPw = New-Object Windows.Forms.TextBox; $tbPw.UseSystemPasswordChar = $true; $tbPw.BorderStyle = 'FixedSingle'; $tbPw.Text = $txtPw.Text
    $ckPw = New-Object Windows.Forms.CheckBox; $ckPw.Text = T 'lbl.remember'; $ckPw.Checked = $chkRemember.Checked; $ckPw.BackColor = $C.White; $scroll.Controls.Add($ckPw)
    $rowPw = Add-Row (T 'set.pw') $tbPw 200 'set.help.pw' @(, @($ckPw, 452, 160, 2))
    # the password is only needed for Huawei and ZTE routers: for all others the row is not shown at all
    $rowPw.Hide = { $t = $RouterModels[[math]::Max(0, $cbR.SelectedIndex)].Type; -not ($t -eq 'huawei' -or $t -eq 'zte') }
    $pwOn = { $t = $RouterModels[[math]::Max(0, $cbR.SelectedIndex)].Type; $on = ($t -eq 'huawei' -or $t -eq 'zte'); $tbPw.Enabled = $on; $ckPw.Enabled = $on }
    & $pwOn
    # router not in the list / provider: written by hand, used in reports and in the question to the AI
    $tbRn = New-Object Windows.Forms.TextBox; $tbRn.Text = [string]$cfg.RouterName; $tbRn.MaxLength = 80
    Add-Row (T 'set.routername') $tbRn 300 'set.help.routername' $null | Out-Null
    $tbIsp = New-Object Windows.Forms.TextBox; $tbIsp.Text = [string]$cfg.Isp; $tbIsp.MaxLength = 60
    try { $tbIsp.AutoCompleteMode = 'SuggestAppend'; $tbIsp.AutoCompleteSource = 'CustomSource'; $acs = New-Object Windows.Forms.AutoCompleteStringCollection; $acs.AddRange([string[]](Get-IspList)); $tbIsp.AutoCompleteCustomSource = $acs } catch { }
    Add-Row (T 'set.isp') $tbIsp 300 'set.help.isp' $null | Out-Null
    # tariff
    $nD = New-Object Windows.Forms.NumericUpDown; $nD.Minimum = 1; $nD.Maximum = 10000; $nD.Value = [decimal][math]::Round((Tarif-Down))
    $u1 = New-Lbl $scroll 'Mbit/s' $FontUi $C.Text
    Add-Section (T 'set.sec.speed')
    Add-Row (T 'set.tdown') $nD 100 $null @(, @($u1, 346, 70, 4)) | Out-Null
    $nU = New-Object Windows.Forms.NumericUpDown; $nU.Minimum = 1; $nU.Maximum = 10000; $nU.Value = [decimal][math]::Max(1.0, [math]::Round((Tarif-Up)))
    $u2 = New-Lbl $scroll 'Mbit/s' $FontUi $C.Text
    Add-Row (T 'set.tup') $nU 100 'set.help.tariff' @(, @($u2, 346, 70, 4)) | Out-Null
    # data per speed test
    $nM = New-Object Windows.Forms.NumericUpDown; $nM.Minimum = 10; $nM.Maximum = 5000; $nM.Value = [decimal][math]::Round([math]::Max(10.0, (Get-Num $cfg.MaxMB 300)))
    $u3 = New-Lbl $scroll 'MB' $FontUi $C.Text
    Add-Row (T 'set.maxmb') $nM 100 'set.help.maxmb' @(, @($u3, 346, 70, 4)) | Out-Null
    $ckAB = New-Object Windows.Forms.CheckBox; $ckAB.Text = T 'set.autobudget'; $ckAB.Checked = ($cfg.AutoBudget -ne '0'); $ckAB.BackColor = $C.White
    Add-Row '' $ckAB 600 'set.help.autobudget' $null | Out-Null
    $cbDur = New-Object Windows.Forms.ComboBox; $cbDur.DropDownStyle = 'DropDownList'
    foreach ($dd in $SpeedDurs) { [void]$cbDur.Items.Add((Dur-Name $dd)) }
    $cbDur.SelectedIndex = [math]::Max(0, [array]::IndexOf($SpeedDurs, (Get-SpeedDur)))
    Add-Row (T 'set.dur') $cbDur 300 'set.help.dur' $null | Out-Null
    $cbA = New-Object Windows.Forms.ComboBox; $cbA.DropDownStyle = 'DropDownList'
    foreach ($a in $AutoChoices) { [void]$cbA.Items.Add((Get-AutoName $a)) }
    $cbA.SelectedIndex = [math]::Max(0, [array]::IndexOf([int[]]$AutoChoices, [int](Get-Num $cfg.AutoMin 0)))
    $lA = New-Lbl $scroll '' $FontSmall $C.Text
    Add-Row (T 'set.auto') $cbA 180 'set.help.auto' @(, @($lA, 426, 230, 5)) | Out-Null
    $upd = {
        $iv = $AutoChoices[[math]::Max(0, $cbA.SelectedIndex)]
        if ($iv -eq 0) { $lA.Text = T 'set.auto.none' }
        else { $lA.Text = TF 'set.auto.est' ([int][math]::Round((1440 / $iv) * [math]::Min([double]$nM.Value, 30.0))) }
    }
    $ckN = New-Object Windows.Forms.CheckBox; $ckN.Text = T 'set.notify'; $ckN.Checked = ($cfg.Notify -ne '0'); $ckN.BackColor = $C.White
    Add-Section (T 'set.sec.look')
    Add-Row '' $ckN 600 'set.help.notify' $null | Out-Null
    $ckS = New-Object Windows.Forms.CheckBox; $ckS.Text = T 'set.splash'; $ckS.Checked = ($cfg.Splash -ne '0'); $ckS.BackColor = $C.White
    Add-Row '' $ckS 600 'set.help.splash' $null | Out-Null
    $ckKeep = New-Object Windows.Forms.CheckBox; $ckKeep.Text = T 'set.keepres'; $ckKeep.Checked = ($cfg.KeepResults -eq '1'); $ckKeep.BackColor = $C.White
    Add-Row '' $ckKeep 600 'set.help.keepres' $null | Out-Null
    # accessibility: the same switches as in the menu behind the figure symbol
    Add-Section (T 'set.sec.access')
    $ckSp = New-Object Windows.Forms.CheckBox; $ckSp.Text = T 'set.speak'; $ckSp.Checked = ($cfg.Speak -eq '1'); $ckSp.BackColor = $C.White
    Add-Row '' $ckSp 600 'set.help.speak' $null | Out-Null
    $ckEx = New-Object Windows.Forms.CheckBox; $ckEx.Text = T 'acc.menu.expert'; $ckEx.Checked = (Test-Expert); $ckEx.BackColor = $C.White
    Add-Row '' $ckEx 600 'set.help.expert' $null | Out-Null
    $cbRate = New-Object Windows.Forms.ComboBox; $cbRate.DropDownStyle = 'DropDownList'
    for ($k = 0; $k -lt 5; $k++) { [void]$cbRate.Items.Add((T ('acc.rate.name.' + $k))) }; $cbRate.SelectedIndex = Get-SpeakRate
    Add-Row (T 'set.rate') $cbRate 220 $null $null | Out-Null
    $cbOut = New-Object Windows.Forms.ComboBox; $cbOut.DropDownStyle = 'DropDownList'
    foreach ($v in @('auto', 'voice', 'reader')) { [void]$cbOut.Items.Add((T ('acc.out.name.' + $v))) }; $cbOut.SelectedIndex = [math]::Max(0, [array]::IndexOf(@('auto', 'voice', 'reader'), [string]$cfg.SpeakOut))
    Add-Row (T 'acc.menu.out') $cbOut 420 $null $null | Out-Null
    # look: dark / light / like Windows, plus accent colour
    $cbT = New-Object Windows.Forms.ComboBox; $cbT.DropDownStyle = 'DropDownList'
    foreach ($k in @('set.theme.auto', 'set.theme.dark', 'set.theme.light')) { [void]$cbT.Items.Add((T $k)) }
    $cbT.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]@('auto', 'dark', 'light'), [string]$cfg.Theme))
    $cbX = New-Object Windows.Forms.ComboBox; $cbX.DropDownStyle = 'DropDownList'; $scroll.Controls.Add($cbX); $cbX.AccessibleName = T 'set.accent'
    foreach ($k in @('set.accent.orange', 'set.accent.blue', 'set.accent.violet', 'set.accent.green')) { [void]$cbX.Items.Add((T $k)) }
    $cbX.SelectedIndex = [int][math]::Max(0, [math]::Min(3, (Get-Num $cfg.Accent 0)))
    Add-Row (T 'set.look') $cbT 160 'set.help.look' @(, @($cbX, 408, 170, 0)) | Out-Null

    $okText = T 'btn.save'
    if ($first) { $okText = T 'wiz.go' }
    $bCa = New-Button $f (T 'btn.cancel') 470 ($h - 56) 110 38 $false
    $bOk = New-Button $f $okText 590 ($h - 56) 114 38 $true
    $bOk.DialogResult = [Windows.Forms.DialogResult]::OK
    $bCa.DialogResult = [Windows.Forms.DialogResult]::Cancel
    $f.AcceptButton = $bOk; $f.CancelButton = $bCa
    $cbR.Add_SelectedIndexChanged({
        $rm = $RouterModels[$cbR.SelectedIndex]
        $gw = Get-Gateway
        if ($gw -and ($cfg.IpAuto -ne '0' -or $tbIp.Text -eq $gw)) { $tbIp.Text = $gw } elseif ($rm.Ip) { $tbIp.Text = $rm.Ip } elseif ($gw) { $tbIp.Text = $gw }
        & $pwOn; & $relayout
    })
    $bAuto.Add_Click({ $gw = Get-Gateway; if ($gw) { $tbIp.Text = $gw; $lDet.Text = TF 'set.ip.found' $gw } else { $lDet.Text = T 'set.ip.none' } })
    $cbA.Add_SelectedIndexChanged({ & $upd })
    $nM.Add_ValueChanged({ & $upd })
    $ckH.Add_CheckedChanged({ $scroll.AutoScrollPosition = New-Object Drawing.Point(0, 0); & $relayout })
    & $upd
    & $relayout

    $result = 'cancel'
    if ($f.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
        $newLang = $cfg.Lang
        if ($cbL.SelectedIndex -ge 0) { $newLang = $Languages[$cbL.SelectedIndex].Code }
        $result = 'ok'
        if ($newLang -ne $cfg.Lang) { $result = 'restart' }
        $newTheme = @('auto', 'dark', 'light')[[math]::Max(0, $cbT.SelectedIndex)]; $newAccent = [string][math]::Max(0, $cbX.SelectedIndex)
        if ($newAccent -ne [string]$cfg.Accent) { $ui.AccentWant = [int]$newAccent }   # changed live after closing, like light/dark
        if ($newTheme -ne [string]$cfg.Theme) { $ui.ThemeWant = $(if ($newTheme -eq 'light') { $false } elseif ($newTheme -eq 'dark') { $true } else { -not (Get-WindowsLight) }) }   # light/dark: changed live after closing
        $cfg.Theme = $newTheme; $cfg.Accent = $newAccent
        $cfg.Lang = $newLang
        $newCountry = $sorted[[math]::Max(0, $cbC.SelectedIndex)].Code
        if ($newCountry -ne $cfg.Country) { $result = 'restart' }   # the router list depends on the country
        $cfg.Country = $newCountry
        $cfg.RouterName = ($tbRn.Text.Trim() -replace '[\r\n=]', ' '); $cfg.Isp = ($tbIsp.Text.Trim() -replace '[\r\n=]', ' ')
        $cfg.RouterModel = $RouterModels[[math]::Max(0, $cbR.SelectedIndex)].Id
        $ipIn = $tbIp.Text.Trim(); if (-not $ipIn) { $ipIn = Get-Gateway }
        Set-IpChoice $ipIn
        $cfg.RouterIp = $ipIn
        $cfg.TarifDown = [string][int]$nD.Value
        $cfg.TarifUp = [string][int]$nU.Value
        $cfg.MaxMB = [string][int]$nM.Value
        $cfg.AutoBudget = $(if ($ckAB.Checked) { '1' } else { '0' }); $ui.LinkKind = $null
        $cfg.SpeedDur = [string]$SpeedDurs[[math]::Max(0, $cbDur.SelectedIndex)].S
        $cfg.AutoMin = [string]$AutoChoices[[math]::Max(0, $cbA.SelectedIndex)]
        $cfg.Notify = $(if ($ckN.Checked) { '1' } else { '0' })
        $cfg.Splash = $(if ($ckS.Checked) { '1' } else { '0' })
        $cfg.KeepResults = $(if ($ckKeep.Checked) { '1' } else { '0' })
        $spWas = $cfg.Speak
        $cfg.Speak = $(if ($ckSp.Checked) { '1' } else { '0' }); $cfg.SpeakRate = [string]$cbRate.SelectedIndex; $cfg.SpeakOut = @('auto', 'voice', 'reader')[[math]::Max(0, $cbOut.SelectedIndex)]; $cfg.SpeakSet = '1'; $ui.ReaderCheckedAt = $null
        if ((Test-Expert) -ne $ckEx.Checked) { $cfg.SpeakExpert = $(if ($ckEx.Checked) { '1' } else { '0' }); Apply-AccessHelp }
        if ($nav) { $nav.AccessOn = ($cfg.Speak -eq '1' -or $cfg.BigText -eq '1'); $nav.Invalidate() }
        if ($spWas -eq '1' -and $cfg.Speak -ne '1') { Stop-Voice }
        if ($tbPw.Enabled -and ($tbPw.Text -ne $txtPw.Text -or $ckPw.Checked -ne $chkRemember.Checked)) {
            $txtPw.Text = $tbPw.Text; $chkRemember.Checked = $ckPw.Checked
            $cfg.PwPlain = $tbPw.Text; $cfg.RememberPw = $ckPw.Checked; $ui.PwChanged = $true
        }
        $cfg.Setup = '1'
        Save-Config
    } elseif ($first) {
        $cfg.Setup = '1'
        Save-Config
    }
    $f.Dispose()
    return $result
}

function Get-Gateway {
    $f = Get-GatewayFast; if ($f) { return $f }
    try { return [string](@(Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway } | ForEach-Object { [string]$_.IPv4DefaultGateway.NextHop })[0]) } catch { }
    try {
        foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            foreach ($gw in $ni.GetIPProperties().GatewayAddresses) { if ($gw.Address.AddressFamily -eq 'InterNetwork' -and $gw.Address.ToString() -ne '0.0.0.0') { return $gw.Address.ToString() } }
        }
    } catch { }
    return ''
}

# ------------------------------------------------------------------ main window
Mark-Start 'window'
$form = New-Object Windows.Forms.Form
$form.AutoScaleMode = [Windows.Forms.AutoScaleMode]::None
$form.Text = $AppTitle
if ($Demo) { $form.Text = $AppTitle + '   [' + (T 'demo.title') + ']' }
$form.ClientSize = New-Object Drawing.Size((S 1010), (S 700))
$form.MinimumSize = New-Object Drawing.Size((S 940), (S 660))
$form.StartPosition = 'CenterScreen'
$form.BackColor = $C.Bg
$form.ForeColor = $C.Ink
$form.Font = $FontUi
if ($AppIcon) { $form.Icon = $AppIcon }
if ($GlutOk) { $form.Add_HandleCreated({ [PINGdBmUI.Glut]::StyleWindow($this) }) }
if ($IsRtl) { $form.RightToLeft = [Windows.Forms.RightToLeft]::Yes }

# --- row 1: connection to the router (positions are set in Update-Layout, they depend on the language)
function New-AutoLbl([string]$text) {
    $lb = New-Object Windows.Forms.Label
    $lb.Text = $text; $lb.AutoSize = $true; $lb.ForeColor = $C.Text; $lb.UseMnemonic = $false
    $form.Controls.Add($lb)
    return $lb
}
$lblModel = New-AutoLbl (T 'lbl.router')
$cmbModel = New-Object Windows.Forms.ComboBox; $cmbModel.DropDownStyle = 'DropDownList'; $cmbModel.FlatStyle = 'Flat'; $form.Controls.Add($cmbModel)
foreach ($rm in $RouterModels) { [void]$cmbModel.Items.Add($rm.Name) }
$cmbModel.DropDownWidth = (S 470); $cmbModel.MaxDropDownItems = 16
$cmbModel.SelectedIndex = $modelIdx
$lblIp  = New-AutoLbl 'IP:'
$txtIp  = New-Object Windows.Forms.TextBox; $txtIp.Text = $sync.RouterIp; $txtIp.BorderStyle = 'FixedSingle'; $form.Controls.Add($txtIp)
$lblPw  = New-AutoLbl (T 'lbl.password')
$txtPw  = New-Object Windows.Forms.TextBox; $txtPw.UseSystemPasswordChar = $true; $txtPw.Text = $cfg.PwPlain; $txtPw.BorderStyle = 'FixedSingle'; $form.Controls.Add($txtPw)
$chkRemember = New-Object Windows.Forms.CheckBox; $chkRemember.Text = T 'lbl.remember'; $chkRemember.AutoSize = $true; $chkRemember.Checked = [bool]$cfg.RememberPw; $form.Controls.Add($chkRemember)
$btnConnect  = New-Object Windows.Forms.Button; $btnConnect.Text = T 'btn.connect'; Style-Button $btnConnect $false; $form.Controls.Add($btnConnect)
$btnSettings = New-Object Windows.Forms.Button; $btnSettings.Text = [string][char]0x2699; Style-Button $btnSettings $false; $form.Controls.Add($btnSettings)
$btnInfo     = New-Object Windows.Forms.Button; $btnInfo.Text = '?'; Style-Button $btnInfo $false; $btnInfo.Font = $FontBold; $form.Controls.Add($btnInfo)
$chkTop   = New-Object Windows.Forms.CheckBox; $chkTop.Text = T 'lbl.ontop'; $chkTop.AutoSize = $true; $form.Controls.Add($chkTop)
$chkAwake = New-Object Windows.Forms.CheckBox; $chkAwake.Text = T 'lbl.awake'; $chkAwake.AutoSize = $true; $chkAwake.Checked = $true; $form.Controls.Add($chkAwake)
$lblStatus = New-Object Windows.Forms.Label; $lblStatus.ForeColor = $C.Info; $lblStatus.Text = $sync.Status; $lblStatus.AutoEllipsis = $true; $lblStatus.UseMnemonic = $false; $form.Controls.Add($lblStatus)
$tips.SetToolTip($cmbModel, (T 'tip.model'))
$txtIp.Enabled=($RouterModels[$modelIdx].Type -ne 'none');$txtIp.Visible=$txtIp.Enabled;$lblIp.Visible=$txtIp.Enabled
$txtPw.Enabled = ($RouterModels[$modelIdx].Type -eq 'huawei' -or $RouterModels[$modelIdx].Type -eq 'zte'); $chkRemember.Enabled = $txtPw.Enabled
$tips.SetToolTip($txtPw, (TF 'tip.password' $sync.RouterIp))
$tips.SetToolTip($chkAwake, (T 'tip.awake'))
$tips.SetToolTip($btnSettings, (T 'tip.settings'))
$tips.SetToolTip($btnInfo, (T 'tip.info'))

# --- tiles
function New-Bar($parent) {
    $b = New-Object Windows.Forms.Panel
    $b.BackColor = $C.White
    $b.Tag = @{ V = 0.0; Col = $C.None }
    Set-DoubleBuffer $b
    $b.Add_Paint({
        $g = $_.Graphics; $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $w = [double]$this.Width; $h = [double]$this.Height
        $tr = New-Object Drawing.SolidBrush ($C.Track)
        $p1 = Round-Path 0 0 ($w - 1) ($h - 1) (($h - 1) / 2)
        $g.FillPath($tr, $p1); $tr.Dispose(); $p1.Dispose()
        $fw = ($w - 1) * [math]::Max(0.0, [math]::Min(1.0, [double]$this.Tag.V / 100.0))
        if ($fw -ge $h) {
            $fb = New-Object Drawing.SolidBrush $this.Tag.Col
            $p2 = Round-Path 0 0 $fw ($h - 1) (($h - 1) / 2)
            $g.FillPath($fb, $p2); $fb.Dispose(); $p2.Dispose()
        }
    })
    $parent.Controls.Add($b)
    return $b
}
function New-InfoTile([string]$title, [string]$help, $valFont) {
    $p = New-Card $form
    $t = @{ Kind = 'info'; Panel = $p
            Title = (New-Lbl $p $title $FontCap $C.Text); Value = (New-Lbl $p '-' $valFont $C.Ink)
            Rate = (New-Lbl $p '' $FontRate $C.Text); Detail = (New-Lbl $p '' $FontDetail $C.Text) }
    foreach ($ctl in @($p, $t.Title, $t.Value, $t.Rate, $t.Detail)) { $tips.SetToolTip($ctl, $help) }
    return $t
}
function New-NetTile([string]$help) {
    $p = New-Card $form
    $cols = @{}
    foreach ($k in @('5G', '4G')) {
        $cols[$k] = @{ Head = (New-Lbl $p (TF 'tile.net' $k) $FontCap $C.Text); Value = (New-Lbl $p '-' $FontNum $C.Ink); Of = (New-Lbl $p (T 'tile.of100') $FontDetail $C.Text)
                       Rate = (New-Lbl $p '' $FontRate $C.Text); Bar = (New-Bar $p); Detail = (New-Lbl $p '' $FontDetail $C.Text) }
        $cols[$k].Value.AutoSize = $true; $cols[$k].Value.AutoEllipsis = $false
        foreach ($ctl in @($cols[$k].Head, $cols[$k].Value, $cols[$k].Of, $cols[$k].Rate, $cols[$k].Bar, $cols[$k].Detail)) { $tips.SetToolTip($ctl, $help) }
    }
    $div = New-Object Windows.Forms.Panel; $div.BackColor = $C.Line; $p.Controls.Add($div)
    $tips.SetToolTip($p, $help)
    return @{ Kind = 'net'; Panel = $p; Cols = $cols; Div = $div }
}
function Layout-Tile($t, [int]$w, [int]$h) {
    $pad = S 16
    if ($t.Kind -eq 'net') {
        $colW = [int](($w - 3 * $pad) / 2)
        $xs = @($pad, (2 * $pad + $colW))
        $i = 0
        foreach ($k in @('5G', '4G')) {
            $col = $t.Cols[$k]; $x = $xs[$i]
            $col.Head.SetBounds($x, (S 12), $colW, (S 18))
            $col.Value.Location = New-Object Drawing.Point(($x - (S 2)), (S 30))
            $col.Of.SetBounds(($col.Value.Right + (S 2)), (S 50), [int][math]::Max(10.0, [double]($x + $colW - $col.Value.Right - (S 2))), (S 18))
            $col.Rate.SetBounds($x, (S 73), $colW, (S 20))
            $col.Bar.SetBounds($x, (S 96), $colW, (S 6))
            $col.Detail.SetBounds($x, (S 105), $colW, (S 18))
            $i++
        }
        $t.Div.SetBounds([int]($w / 2), (S 16), 1, $h - (S 32))
    } else {
        $iw = $w - 2 * $pad
        $t.Title.SetBounds($pad, (S 12), $iw, (S 18))
        $t.Value.SetBounds($pad - (S 2), (S 30), $iw, (S 42))
        $t.Rate.SetBounds($pad, (S 73), $iw, (S 20))
        $t.Detail.SetBounds($pad, (S 98), $iw, (S 22))
    }
}
$tAll  = New-InfoTile (T 'tile.all') (T 'help.all') $FontWord
$tNet  = New-NetTile (T 'help.sig')
$tPing = New-InfoTile (T 'tile.ping') (T 'help.ping') $FontNum
$tData = New-InfoTile (T 'tile.data') (T 'help.data') $FontNum

# --- toolbar above the chart
$cmbRange  = New-Object Windows.Forms.ComboBox; $cmbRange.DropDownStyle = 'DropDownList'; $cmbRange.FlatStyle = 'Flat'; $form.Controls.Add($cmbRange)
$chkSimple = New-Object Windows.Forms.CheckBox; $chkSimple.Text = T 'lbl.simple'; $chkSimple.AutoSize = $true; $form.Controls.Add($chkSimple)
$btnLegend = New-Object Windows.Forms.Button; $btnLegend.Text = ([string][char]0x24D8) + '  ' + (T 'btn.legend'); Style-Button $btnLegend $false; $form.Controls.Add($btnLegend)
$btnCheck  = New-Object Windows.Forms.Button; $btnCheck.Text = T 'btn.check'; Style-Button $btnCheck $false; $btnCheck.Font = $FontRate; $form.Controls.Add($btnCheck)
$btnTools  = New-Object Windows.Forms.Button; $btnTools.Text = (T 'btn.tools') + '  ' + [string][char]0x25BE; Style-Button $btnTools $false; $form.Controls.Add($btnTools)
$btnCompact = New-Object Windows.Forms.Button; $btnCompact.Text=T 'compact.menu'; Style-Button $btnCompact $false; $form.Controls.Add($btnCompact)
$tips.SetToolTip($btnLegend, (T 'tip.legend'))
$tips.SetToolTip($chkSimple, (T 'tip.simple'))
$tips.SetToolTip($btnCheck, (T 'tip.check'))
$tips.SetToolTip($btnTools, (T 'tip.tools'))

$Ranges = @(
    @{ Name = (TF 'range.min' 5);   Span = [TimeSpan]::FromMinutes(5);  Min = $false; Fmt = 'HH:mm:ss' },
    @{ Name = (TF 'range.min' 30);  Span = [TimeSpan]::FromMinutes(30); Min = $false; Fmt = 'HH:mm' },
    @{ Name = (TF 'range.h' 2);     Span = [TimeSpan]::FromHours(2);    Min = $false; Fmt = 'HH:mm' },
    @{ Name = (TF 'range.h' 12);    Span = [TimeSpan]::FromHours(12);   Min = $true;  Fmt = 'HH:mm' },
    @{ Name = (TF 'range.h' 24);    Span = [TimeSpan]::FromHours(24);   Min = $true;  Fmt = 'HH:mm' }
)
foreach ($r in $Ranges) { [void]$cmbRange.Items.Add($r.Name) }
$cmbRange.SelectedIndex = 0

$pic = New-Object Windows.Forms.PictureBox
$pic.BorderStyle = 'None'; $pic.BackColor = $C.Bg
$form.Controls.Add($pic)

# tools menu
$menuTools = New-Object Windows.Forms.ContextMenuStrip
$menuTools.Font = $FontUi
$MenuItems = @(
    @('mark', (T 'inc.mark')), @('incidents', (T 'inc.title')), @('results', (T 'res.menu')), @('-', ''),
    @('long', (T 'long.title')), @('steps', (T 'steps.menu')), @('compare', (T 'cmp.menu')), @('profile', (T 'menu.profile')), @('plan', (T 'menu.plan')), @('align', (T 'menu.align')), @('cell', (T 'menu.cell')), @('-', ''),
    @('pdf', (T 'menu.pdf')), @('tester', (T 'menu.tester')), @('-', ''),
    @('pro', (T 'menu.pro')), @('delete', (T 'menu.delete')), @('folder', (T 'menu.folder')), @('uninstall', (T 'menu.uninstall')), @('settings', (T 'menu.settings')), @('info', (T 'menu.info'))
)
if ($DonateUrl) { $MenuItems += ,@('-', ''); $MenuItems += ,@('donate', (T 'menu.donate')) }
foreach ($mi in $MenuItems) {
    if ($mi[0] -eq '-') { [void]$menuTools.Items.Add((New-Object Windows.Forms.ToolStripSeparator)); continue }
    $it = New-Object Windows.Forms.ToolStripMenuItem ($mi[1])
    $it.Tag = $mi[0]
    $it.Add_Click({ Invoke-Tool ([string]$this.Tag) })
    [void]$menuTools.Items.Add($it)
}
if ($GlutOk) { [PINGdBmUI.Glut]::StyleMenu($menuTools) }
# tools for mobile routers (floor plan, antenna, cell info) only when the connection is not a fixed line - they would show nothing there
$menuTools.Add_Opening({
    try { $mob = ((Get-ConnKind).Kind -ne 'fixed'); foreach ($it in $menuTools.Items) { if ([string]$it.Tag -in @('plan', 'align', 'cell')) { $it.Visible = $mob } } } catch { }
})

# ------------------------------------------------------------------ chart pens and brushes
$BrText    = New-Object Drawing.SolidBrush $C.Ink
$BrSub     = New-Object Drawing.SolidBrush $C.Text
$BrWhite   = New-Object Drawing.SolidBrush $C.White
$BrLabelBg = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(235, $C.White))
$BrGreen   = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(26, 52, 199, 89))
$BrYellow  = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(30, 255, 159, 10))
$BrRed     = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(24, 255, 59, 48))
$BrEvent   = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(46, 255, 59, 48))
$BrEventTx = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(215, 0, 21))
$BrBlue    = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(0, 122, 255))
$BrPurple  = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(88, 86, 214))
$BrRecv    = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(201, 110, 0))
$Pen5G     = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(0, 122, 255)), ([single](2.4 * $Sc))
$Pen5G.LineJoin = 'Round'
$Pen4G     = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(142, 142, 147)), ([single](1.8 * $Sc))
$Pen4G.DashStyle = [Drawing.Drawing2D.DashStyle]::Dash; $Pen4G.LineJoin = 'Round'
$PenPing   = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(88, 86, 214)), ([single](1.8 * $Sc))
$PenPing.LineJoin = 'Round'
$PenQual   = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(0, 122, 255)), ([single](2.4 * $Sc))
$PenQual.LineJoin = 'Round'
$PenRecv   = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(255, 149, 0)), ([single](2 * $Sc))
$PenRecv.DashStyle = [Drawing.Drawing2D.DashStyle]::Dash; $PenRecv.LineJoin = 'Round'
$PenLoss   = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(200, 255, 59, 48)), ([single](2 * $Sc))
$PenGrid   = New-Object Drawing.Pen ($C.Grid), ([single](1 * $Sc))
$PenMark   = New-Object Drawing.Pen ($C.Mark), ([single](1.2 * $Sc))
$PenMark.DashStyle = [Drawing.Drawing2D.DashStyle]::Dash
$PenPill   = New-Object Drawing.Pen ($C.Border), ([single]1)
$PenCard   = New-Object Drawing.Pen $C.Line, ([single]1)

# legend: white card above the chart, a click closes it again
$Legend = @(
    @{ K = 'title'; T = (T 'leg.title') },
    @{ K = 'line';  P = 'PenPing'; T = (T 'leg.ping') },
    @{ K = 'line';  P = 'PenQual'; T = (T 'leg.qual') },
    @{ K = 'line';  P = 'PenRecv'; T = (T 'leg.recv') },
    @{ K = 'line';  P = 'Pen5G';   T = (T 'leg.5g') },
    @{ K = 'line';  P = 'Pen4G';   T = (T 'leg.4g') },
    @{ K = 'gap' },
    @{ K = 'box';   B = 'BrGreen';  T = (T 'leg.green') },
    @{ K = 'box';   B = 'BrYellow'; T = (T 'leg.yellow') },
    @{ K = 'box';   B = 'BrRed';    T = (T 'leg.red') },
    @{ K = 'gap' },
    @{ K = 'box';   B = 'BrEvent';  T = (T 'leg.event') },
    @{ K = 'vline'; P = 'PenLoss';  T = (T 'leg.loss') },
    @{ K = 'vline'; P = 'PenMark';  T = (T 'leg.mark') },
    @{ K = 'gap' },
    @{ K = 'text';  T = (T 'leg.gap') },
    @{ K = 'text';  T = (T 'leg.hover') },
    @{ K = 'text';  T = (T 'leg.close') }
)
$pnlLegend = New-Object Windows.Forms.Panel
$pnlLegend.Size = New-Object Drawing.Size((S 400), (S 390))
$pnlLegend.BackColor = $C.Bg; $pnlLegend.Visible = $false; $pnlLegend.Cursor = [Windows.Forms.Cursors]::Hand
Set-DoubleBuffer $pnlLegend
$pnlLegend.Add_Paint({
    $g = $_.Graphics
    Paint-Card $this $g
    $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $y = [double](S 14); $x = [double](S 18)
    $tw = [single]($this.Width - $x - (S 50))
    foreach ($it in $Legend) {
        if ($it.K -eq 'title') { $g.DrawString($it.T, $FontBold, $BrText, [single]$x, [single]$y); $y += (S 28); continue }
        if ($it.K -eq 'gap')   { $y += (S 8); continue }
        if ($it.K -eq 'text')  { $g.DrawString($it.T, $FontSmall, $BrSub, [single]$x, [single]$y); $y += (S 19); continue }
        $cy = $y + (S 9)
        if ($it.K -eq 'line') { $pen = Get-Variable -Name $it.P -ValueOnly; $g.DrawLine($pen, [single]$x, [single]$cy, [single]($x + (S 26)), [single]$cy) }
        elseif ($it.K -eq 'box') { $br = Get-Variable -Name $it.B -ValueOnly; $g.FillRectangle($br, [single]$x, [single]($cy - (S 6)), [single](S 26), [single](S 12)) }
        else { $pen = Get-Variable -Name $it.P -ValueOnly; $g.DrawLine($pen, [single]($x + (S 13)), [single]($cy - (S 8)), [single]($x + (S 13)), [single]($cy + (S 8))) }
        $g.DrawString($it.T, $FontSmall, $BrText, [Drawing.RectangleF]::new([single]($x + (S 36)), [single]($y + (S 1)), $tw, [single](S 20)))
        $y += (S 24)
    }
})
$pnlLegend.Add_Click({ $this.Visible = $false })
$form.Controls.Add($pnlLegend)

# --- right side: expandable sections
$flow = New-Object Windows.Forms.FlowLayoutPanel
$flow.FlowDirection = 'TopDown'; $flow.WrapContents = $false; $flow.AutoScroll = $true; $flow.BackColor = $C.Bg
$form.Controls.Add($flow)
function New-FlowCtl($ctl, [double]$w, [double]$h) { $ctl.Size = New-Object Drawing.Size((S $w), (S $h)); $flow.Controls.Add($ctl); return $ctl }
function New-SectionButton([string]$text) {
    $b = New-FlowCtl (New-Object Windows.Forms.Button) 282 30
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.TextAlign = 'MiddleLeft'; $b.Font = $FontRate; $b.BackColor = $C.Bg; $b.UseMnemonic = $false
    $b.Text = $text
    return $b
}
function New-FlowCard([double]$h) {
    $p = New-FlowCtl (New-Object Windows.Forms.Panel) 282 $h
    $p.Visible = $false
    $p.BackColor = $C.Bg
    Set-DoubleBuffer $p
    $p.Add_Paint({ Paint-Card $this $_.Graphics })
    return $p
}
$Arrow = @{ Closed = [string][char]0x25B8; Open = [string][char]0x25BE }

# --- find the best spot
$btnFind = New-FlowCtl (New-Object Windows.Forms.Button) 282 40
$btnFind.Text = (T 'find.open') + '  ' + $Arrow.Closed; $btnFind.Font = $FontHead; Style-Button $btnFind $true
$tips.SetToolTip($btnFind, (T 'find.tip'))
$pnlFind = New-FlowCard 256
$lblFindH   = Add-Ctl (New-Object Windows.Forms.Label) 14 10 254 22 $pnlFind; $lblFindH.Text = T 'find.title'; $lblFindH.Font = $FontHead
$lblStep    = Add-Ctl (New-Object Windows.Forms.Label) 14 36 254 86 $pnlFind; $lblStep.Font = $FontDetail; $lblStep.ForeColor = $C.Text
$lblPlace   = Add-Ctl (New-Object Windows.Forms.Label) 14 122 254 18 $pnlFind; $lblPlace.Text = T 'find.place'; $lblPlace.ForeColor = $C.Text
$txtPlace   = Add-Ctl (New-Object Windows.Forms.TextBox) 14 145 160 24 $pnlFind; $txtPlace.BorderStyle = 'FixedSingle'
$btnMeasure = Add-Ctl (New-Object Windows.Forms.Button) 180 143 88 28 $pnlFind; $btnMeasure.Text = T 'find.measure'; $btnMeasure.Font = $FontRate; Style-Button $btnMeasure $true
$prog       = Add-Ctl $(if ($GlutOk) { New-Object PINGdBmUI.SlimBar } else { New-Object Windows.Forms.ProgressBar }) 14 178 254 8 $pnlFind; $prog.Maximum = $MeasTotal
$chkTone    = Add-Ctl (New-Object Windows.Forms.CheckBox) 14 194 254 22 $pnlFind; $chkTone.Text = T 'find.tone'
$lblTarif   = Add-Ctl (New-Object Windows.Forms.Label) 14 225 150 20 $pnlFind; $lblTarif.Text = T 'find.tariff'; $lblTarif.ForeColor = $C.Text
$numTarif   = Add-Ctl (New-Object Windows.Forms.NumericUpDown) 166 222 60 24 $pnlFind
$numTarif.Minimum = 1; $numTarif.Maximum = 10000; $numTarif.Value = [decimal][math]::Round((Tarif-Down)); $numTarif.BorderStyle = 'FixedSingle'
$lblTarif2  = Add-Ctl (New-Object Windows.Forms.Label) 228 225 46 20 $pnlFind; $lblTarif2.Text = 'Mbit/s'; $lblTarif2.ForeColor = $C.Text
$tips.SetToolTip($numTarif, (T 'set.tariff.tip'))
# the tariff is set in the settings only (a second field here confused): row hidden, result moves up
foreach ($ctl in @($lblTarif, $numTarif, $lblTarif2)) { $ctl.Visible = $false }
$lblRes     = Add-Ctl (New-Object Windows.Forms.Label) 14 224 254 22 $pnlFind; $lblRes.Font = $FontRate
foreach ($ctl in @($lblFindH, $lblStep, $lblPlace, $chkTone, $lblTarif, $lblTarif2, $lblRes)) { $ctl.BackColor = $C.White }
$tips.SetToolTip($chkTone, (T 'find.tone.tip'))
$tips.SetToolTip($btnMeasure, (T 'find.measure.tip'))

$pnlCards = New-Object Windows.Forms.FlowLayoutPanel
$pnlCards.FlowDirection = 'TopDown'; $pnlCards.WrapContents = $false
$pnlCards.AutoSize = $true; $pnlCards.AutoSizeMode = 'GrowAndShrink'
$pnlCards.MinimumSize = New-Object Drawing.Size((S 282), (S 10))
$pnlCards.BackColor = $C.Bg
$pnlCards.Visible = $false
$flow.Controls.Add($pnlCards)
$btnEndFind = New-FlowCtl (New-Object Windows.Forms.Button) 282 32
$btnEndFind.Text = T 'find.close'; $btnEndFind.Visible = $false; Style-Button $btnEndFind $false

$flow.Controls.Remove($btnFind)
$form.Controls.Add($btnFind)

# --- speed test Pro
$btnSpeed = New-FlowCtl (New-Object Windows.Forms.Button) 282 40
$btnSpeed.Text = (T 'speed.open') + '  ' + $Arrow.Closed; $btnSpeed.Font = $FontHead; Style-Button $btnSpeed $false
$btnSpeed.Margin = New-Object Windows.Forms.Padding(0, (S 8), 0, (S 3))
$tips.SetToolTip($btnSpeed, (T 'speed.tip'))
$pnlSpeed = New-FlowCard 632
$lblSpH    = Add-Ctl (New-Object Windows.Forms.Label) 14 10 140 22 $pnlSpeed; $lblSpH.Text = T 'speed.title'; $lblSpH.Font = $FontHead
$lblSpData = Add-Ctl (New-Object Windows.Forms.Label) 140 13 128 18 $pnlSpeed; $lblSpData.Font = $FontSmall; $lblSpData.ForeColor = $C.Text; $lblSpData.TextAlign = 'TopRight'
$lblSpBig  = Add-Ctl (New-Object Windows.Forms.Label) 12 34 160 42 $pnlSpeed; $lblSpBig.Font = $FontNum; $lblSpBig.Text = '-'; $lblSpBig.AutoSize = $true
$lblSpUnit = Add-Ctl (New-Object Windows.Forms.Label) 172 54 96 20 $pnlSpeed; $lblSpUnit.Text = 'Mbit/s'; $lblSpUnit.ForeColor = $C.Text; $lblSpUnit.AutoSize = $true
$lblSpPh   = Add-Ctl (New-Object Windows.Forms.Label) 14 82 254 50 $pnlSpeed; $lblSpPh.Font = $FontDetail; $lblSpPh.ForeColor = $C.Text
$SpCells = @{}; $SpDet = @{}
# one row per value: name, value (big, coloured) and on the right minimum/maximum or explanation
$SpDefs = @(@('down', (T 'speed.down')), @('up', (T 'speed.up')), @('ping', (T 'speed.ping')), @('pingl', (T 'speed.pingl')),
            @('jit', (T 'speed.jitter')), @('loss', (T 'speed.loss')), @('dns', (T 'speed.dns')), @('mb', (T 'speed.mb')))
$ry = 136
foreach ($dd in $SpDefs) {
    $sep = Add-Ctl (New-Object Windows.Forms.Label) 14 ($ry - 4) 254 1 $pnlSpeed; $sep.BackColor = $C.Line; $sep.Tag = 'sep'
    $cap = Add-Ctl (New-Object Windows.Forms.Label) 14 $ry 140 15 $pnlSpeed; $cap.Text = $dd[1]; $cap.Font = $FontCap; $cap.ForeColor = $C.Text; $cap.AutoEllipsis = $true
    $val = Add-Ctl (New-Object Windows.Forms.Label) 13 ($ry + 15) 150 24 $pnlSpeed; $val.Text = '-'; $val.Font = $FontCardV
    $det = Add-Ctl (New-Object Windows.Forms.Label) 140 $ry 128 38 $pnlSpeed; $det.Font = $FontSmall; $det.ForeColor = $C.Text; $det.TextAlign = 'MiddleRight'
    $SpCells[$dd[0]] = $val; $SpDet[$dd[0]] = $det
    foreach ($ctl in @($cap, $val, $det)) { $tips.SetToolTip($ctl, (T ('speed.' + $dd[0] + '.tip'))) }
    $val.BringToFront()
    $ry += 46
}
$lblSpGrade = Add-Ctl (New-Object Windows.Forms.Label) 14 ($ry - 2) 254 38 $pnlSpeed; $lblSpGrade.Font = $FontRate
$tips.SetToolTip($lblSpGrade, (T 'speed.grade.tip'))
$lblSpDur  = Add-Ctl (New-Object Windows.Forms.Label) 14 ($ry + 40) 254 18 $pnlSpeed; $lblSpDur.Text = T 'speed.dur'; $lblSpDur.ForeColor = $C.Text
$cmbSpDur  = Add-Ctl (New-Object Windows.Forms.ComboBox) 14 ($ry + 59) 254 24 $pnlSpeed; $cmbSpDur.DropDownStyle = 'DropDownList'
foreach ($sd in $SpeedDurs) { [void]$cmbSpDur.Items.Add((Dur-Name $sd)) }
$cmbSpDur.SelectedIndex = [math]::Max(0, [array]::IndexOf($SpeedDurs, (Get-SpeedDur)))
$tips.SetToolTip($cmbSpDur, (T 'speed.dur.tip')); $tips.SetToolTip($lblSpDur, (T 'speed.dur.tip'))
$cmbSpDur.Add_SelectedIndexChanged({ $cfg.SpeedDur = [string]$SpeedDurs[[math]::Max(0, $this.SelectedIndex)].S; Save-Config; Update-SpeedUi })
$btnSpRun  = Add-Ctl (New-Object Windows.Forms.Button) 14 ($ry + 92) 254 34 $pnlSpeed; $btnSpRun.Text = T 'speed.start'; $btnSpRun.Font = $FontRate; Style-Button $btnSpRun $true
foreach ($ctl in $pnlSpeed.Controls) { if ($ctl -is [Windows.Forms.Label] -and $ctl.Tag -ne 'sep') { $ctl.BackColor = $C.White } }

# --- events and help
$btnEv = New-SectionButton ''
$btnEv.Margin = New-Object Windows.Forms.Padding(0, (S 8), 0, (S 3))
$lstEv = New-FlowCtl (New-Object Windows.Forms.ListBox) 282 170
$lstEv.Visible = $false; $lstEv.HorizontalScrollbar = $true; $lstEv.BorderStyle = 'None'
$tips.SetToolTip($btnEv, (T 'ev.tip'))
$btnHelp = New-SectionButton ($Arrow.Closed + ' ' + (T 'help.btn'))
$lblHelp = New-Object Windows.Forms.Label
$lblHelp.AutoSize = $true; $lblHelp.MaximumSize = New-Object Drawing.Size((S 276), 0); $lblHelp.Font = $FontDetail; $lblHelp.ForeColor = $C.Text
$lblHelp.Visible = $false; $lblHelp.UseMnemonic = $false
$lblHelp.Text = T 'help.text'
$flow.Controls.Add($lblHelp)

# --- tools right in the overview (instead of a menu that is easy to miss): a card with short buttons in two columns
$pnlTools = New-FlowCard 200; $pnlTools.Visible = $true
$flow.Controls.SetChildIndex($pnlTools, $flow.Controls.GetChildIndex($btnEv))
$lblToolsH = New-Object Windows.Forms.Label; $lblToolsH.Text = (T 'tools.card').ToUpperInvariant(); $lblToolsH.Font = $FontCap; $lblToolsH.ForeColor = $(if ($GlutOk) { [PINGdBmUI.Glut]::AccentText } else { $C.Ink }); $lblToolsH.BackColor = $C.White
$lblToolsH.SetBounds((S 14), (S 10), (S 254), (S 18)); $pnlTools.Controls.Add($lblToolsH)
$ToolCardKeys = @('check', 'mark', 'incidents', 'results', 'pro', 'long', 'steps', 'compare', 'profile', 'pdf', 'plan', 'align', 'cell', 'tester', 'delete', 'folder', 'uninstall')
$ui.ToolBtns = @{}
foreach ($k in $ToolCardKeys) {
    $tb = New-Object Windows.Forms.Button; $tb.Text = T ('tool.short.' + $k); Style-Button $tb ($k -eq 'check'); $tb.Font = $FontDetail; $tb.Tag = $k; $tb.UseMnemonic = $false
    $full = $(if ($k -eq 'check') { T 'tip.check' } else { [string](@($MenuItems | Where-Object { $_[0] -eq $k })[0])[1] })
    $tb.AccessibleName = $(if ($full) { $full } else { $tb.Text }); $tips.SetToolTip($tb, $tb.AccessibleName)
    $tb.Add_Click({ if ([string]$this.Tag -eq 'check') { Show-Check } else { Invoke-Tool ([string]$this.Tag) } })
    $pnlTools.Controls.Add($tb); $ui.ToolBtns[$k] = $tb
}
function Layout-ToolCard {
    $mob = $true; try { $mob = ((Get-ConnKind).Kind -ne 'fixed') } catch { }
    $i = 0; $bw = S 124; $bh = S 30
    foreach ($k in $ToolCardKeys) {
        $tb = $ui.ToolBtns[$k]; $vis = ($mob -or $k -notin @('plan', 'align', 'cell')); $tb.Visible = $vis
        if (-not $vis) { continue }
        $tb.SetBounds((S 14) + ($i % 2) * ($bw + (S 6)), (S 34) + [math]::Floor($i / 2) * ($bh + (S 6)), $bw, $bh); $i++
    }
    $hNeed = (S 34) + [math]::Ceiling($i / 2) * ($bh + (S 6)) + (S 8)
    if ($pnlTools.Height -ne $hNeed) { $pnlTools.Height = [int]$hNeed }
}
Layout-ToolCard
Mark-Start 'tools'

# ------------------------------------------------------------------ update the display
function Set-Info($t, [string]$val, [Drawing.Color]$valColor, [string]$rateTxt, [Drawing.Color]$rateColor, [string]$detail) {
    $t.Value.Text = $val; $t.Value.ForeColor = $valColor
    $t.Rate.Text = $rateTxt; $t.Rate.ForeColor = $rateColor
    $t.Detail.Text = $detail
}
function Set-NetCol($col, $score, $sinr, $rsrp, [string]$net) {
    if ($null -eq $score) {
        $col.Value.Text = '-'; $col.Value.ForeColor = $C.None
        if ($sync.RouterType -in @('generic','none','fritz','upnp') -and -not $sync.Demo) { $col.Rate.Text = T 'tile.notreadable' } else { $col.Rate.Text = TF 'tile.nosignal' $net }
        $col.Rate.ForeColor = $C.Text
        $col.Bar.Tag.V = 0.0
        $col.Detail.Text = ''
        $col.Of.Visible = $false
    } else {
        $r = Rate 'score' $score
        $col.Value.Text = [string][int][math]::Round($score); $col.Value.ForeColor = $C.Ink
        $col.Rate.Text = [string]$r[0] + '  ·  ' + (T 'tile.goodfrom'); $col.Rate.ForeColor = Rate-Color $r
        $col.Bar.Tag.V = [double]$score; $col.Bar.Tag.Col = $r[1]
        $col.Detail.Text = TF 'tile.detail' (Show $sinr) (Show $rsrp)
        $col.Of.Visible = $true
    }
    $col.Of.Left = $col.Value.Right + (S 2)
    $col.Bar.Invalidate()
}

function Update-Tiles {
    $s = $ui.Last
    if (-not $s) { return }
    Set-NetCol $tNet.Cols['5G'] $s.Sc5 $s.Sinr5 $s.Rsrp5 '5G'
    Set-NetCol $tNet.Cols['4G'] $s.Sc4 $s.Sinr4 $s.Rsrp4 '4G'

    if ($s.Loss) { Set-Info $tPing '-' $C.Worst (T 'tile.outage') $C.Worst (T 'tile.noanswer') }
    else { $rp = Rate 'ping' $s.Ping; Set-Info $tPing (Show $s.Ping) $C.Ink ([string]$rp[0]) (Rate-Color $rp) (T 'tile.pingdetail') }

    $upTxt = ''
    if ($null -ne $s.Up) { $upTxt = TF 'tile.upload' (Show $s.Up) }
    Set-Info $tData (Show $s.Down) $C.Ink (T 'tile.download') $C.Text $upTxt

    $words = @((T 'word.0'), (T 'word.1'), (T 'word.2'), (T 'word.3'), (T 'word.4'))
    $netTxt = ''
    if ($s.Net) { $netTxt = $s.Net; if ($s.Band) { $netTxt += '  ·  ' + $s.Band } }
    if ($sync.Plmn -and $netTxt) { $netTxt += '  ·  ' + $sync.Plmn }
    if ($s.Loss) { Set-Info $tAll $words[0] $C.Worst (T 'tile.nointernet') $C.Worst $netTxt }
    elseif ($null -ne $s.Sc5) { $r5 = Rate 'score' $s.Sc5; Set-Info $tAll $words[[int]$r5[2]] (Rate-Color $r5) (T 'tile.by5g') $C.Text $netTxt }
    elseif ($null -ne $s.Sc4) { $r4 = Rate 'score' $s.Sc4; Set-Info $tAll $words[[int]$r4[2]] (Rate-Color $r4) (T 'tile.only4g') $C.Text $netTxt }
    elseif ($null -ne $s.Ping) { $rp2 = Rate 'ping' $s.Ping; Set-Info $tAll $words[[int]$rp2[2]] (Rate-Color $rp2) (T 'tile.byping') $C.Text $netTxt }
    else { Set-Info $tAll '?' $C.None (T 'tile.nodata') $C.Text $netTxt }
}

function Update-Lists {
    $lstEv.BeginUpdate()
    $lstEv.Items.Clear()
    for ($i = $Events.Count - 1; $i -ge [math]::Max(0, $Events.Count - 300); $i--) {
        $ev = $Events[$i]
        $dur = ($ev.End - $ev.Start).TotalSeconds + ($IntervalMs / 1000)
        $line = $ev.Start.ToString('g', $Cul) + '  (' + (Fmt-Dur $dur) + ')  ' + (Problem-Text $ev.Kind)
        if ($ev.Cause) { $line += '  ' + [char]0x2192 + ' ' + $ev.Cause }
        [void]$lstEv.Items.Add($line)
    }
    if ($Events.Count -eq 0) { [void]$lstEv.Items.Add((T 'ev.none')) }
    $lstEv.EndUpdate()
    # only as high as needed (one line when there is nothing), at most 170
    $ih = [math]::Max(14, $lstEv.ItemHeight); $wantH = [int][math]::Min((S 170), $ih * [math]::Max(1, [math]::Min(12, $lstEv.Items.Count)) + (S 8) + $(if ($lstEv.HorizontalScrollbar) { (S 18) } else { 0 }))
    if ($Events.Count -eq 0) { $wantH = $ih + (S 8) }
    if ($lstEv.Height -ne $wantH) { $lstEv.Height = $wantH }
    $arrowTxt = $Arrow.Closed
    if ($lstEv.Visible) { $arrowTxt = $Arrow.Open }
    $btnEv.Text = $arrowTxt + ' ' + (TF 'ev.count' $Events.Count)
    if ($Events.Count -gt 0) { $btnEv.ForeColor = Dark $C.Worst } else { $btnEv.ForeColor = $C.Text }
}

function Update-FinderUi {
    $m = $ui.Meas
    if ($m) {
        $el = [int]((Get-Date) - $m.Start).TotalSeconds
        $prog.Value = [int][math]::Min([double]$MeasTotal, [math]::Max(0.0, [double]$el))
        $rest = [int][math]::Max(0.0, [double]($MeasTotal - $el))
        $a5 = MAvg $m 'Sc5'; $a4 = MAvg $m 'Sc4'
        $avg = T 'find.collect'
        if ($el -lt $MeasSettle) { $avg = T 'find.settle' } elseif ($null -ne $a5) { $avg = TF 'find.sofar' '5G' ([int]$a5) } elseif ($null -ne $a4) { $avg = TF 'find.sofar' '4G' ([int]$a4) }
        $spd = ''
        if ($sync.SpeedRunning -and $ui.SpeedPurpose -eq 'place') {
            $spd = '  ·  ' + (T 'find.speedrun')
            if ($sync.SpeedLive) { $spd += ' ' + (Show $sync.SpeedLive) + ' Mbit/s' }
        } elseif ($m.Speed -and $null -ne $m.Speed.Down) { $spd = '  ·  ' + (Show $m.Speed.Down) + ' Mbit/s' }
        elseif ($m.Speed) { $spd = '  ·  ' + (T 'place.nospeed') }
        if ($el -ge $MeasTotal -and $sync.SpeedRunning) { $rest = 0 }
        $lblStep.Text = (TF 'find.running' $m.Name $rest) + "`n" + $avg + $spd + "`n" + (T 'find.dontmove')
        $btnMeasure.Text = T 'btn.cancel'; $btnMeasure.Enabled = $true
        $txtPlace.Enabled = $false
    } else {
        $prog.Value = 0
        $btnMeasure.Text = T 'find.measure'
        $txtPlace.Enabled = $true
        $btnMeasure.Enabled = ($Places.Count -lt $MaxPlaces)
        if ($Places.Count -ge $MaxPlaces) { $lblStep.Text = TF 'find.full' $MaxPlaces }
        elseif ($ui.LastResult) { $lblStep.Text = $ui.LastResult + "`n" + (T 'find.next') }
        else { $lblStep.Text = T 'find.steps' }
    }
    $lblRes.Text = TF 'find.count' $Places.Count $MaxPlaces
}

function Build-Cards {
    $pnlCards.SuspendLayout()
    foreach ($old in @($pnlCards.Controls)) { $old.Dispose() }
    $pnlCards.Controls.Clear()
    $sorted = @($Places | ForEach-Object { [pscustomobject]@{ P = $_; Score = (Place-Score $_) } } | Sort-Object -Property Score -Descending)
    $rank = 0
    foreach ($e in $sorted) {
        $rank++
        $p = $e.P
        $card = New-Object Windows.Forms.Panel
        $card.Size = New-Object Drawing.Size((S 282), (S 96))
        $card.Margin = New-Object Windows.Forms.Padding(0, 0, 0, (S 8))
        $card.BackColor = $C.Bg
        Set-DoubleBuffer $card
        if ($rank -eq 1 -and $sorted.Count -gt 1) { $card.Tag = $C.Best }      # green stripe = best spot
        $card.Add_Paint({ Paint-Card $this $_.Graphics })
        $prefix = "$rank.  "
        if ($rank -eq 1 -and $sorted.Count -gt 1) { $prefix = [string][char]0x2605 + '  ' }
        $l1 = New-Lbl $card ($prefix + $p.Name) $FontHead $C.Ink
        $l1.SetBounds((S 16), (S 9), (S 226), (S 22))
        # four identical columns -> all cards directly comparable
        $r5 = Rate 'score' $p.Sc5; $r4 = Rate 'score' $p.Sc4
        $rs = @('', $C.None, -1)
        if ($null -ne $p.Down) { $rs = Rate 'score' (Speed-Pct $p.Down) }
        $rp = Rate 'ping' $p.Ping
        $v5 = '-'; if ($null -ne $p.Sc5) { $v5 = [string][int][math]::Round($p.Sc5) }
        $v4 = '-'; if ($null -ne $p.Sc4) { $v4 = [string][int][math]::Round($p.Sc4) }
        $vd = '-'; if ($null -ne $p.Down) { $vd = (Show ([math]::Round($p.Down))) + ' Mbit/s' }
        $vp = '-'; if ($null -ne $p.Ping) { $vp = (Show ([math]::Round($p.Ping))) + ' ms' }
        $cols = @(
            @('5G', $v5, (Rate-Color $r5), 16, 52),
            @('4G', $v4, (Rate-Color $r4), 70, 52),
            @((T 'card.down'), $vd, (Rate-Color $rs), 124, 96),
            @((T 'card.ping'), $vp, (Rate-Color $rp), 222, 56)
        )
        $lbls = @($card, $l1)
        foreach ($colDef in $cols) {
            $cap = New-Lbl $card $colDef[0] $FontCap $C.Text; $cap.SetBounds((S $colDef[3]), (S 34), (S $colDef[4]), (S 16))
            $val = New-Lbl $card $colDef[1] $FontCardV $colDef[2]; $val.SetBounds((S ($colDef[3] - 1)), (S 49), (S $colDef[4]), (S 24))
            $lbls += $cap; $lbls += $val
        }
        $foot = $p.Time.ToString('g', $Cul)
        if ($null -ne $p.Down) { $foot += '  ·  ' + (TF 'card.pct' (Speed-Pct $p.Down)) }
        if ($null -ne $p.Up) { $foot += '  ·  ' + [char]0x2191 + ' ' + (Show $p.Up) }
        if ($p.Loss) { $foot += '  ·  ' + (TF 'card.outages' $p.Loss) }
        $l3 = New-Lbl $card $foot $FontDetail $C.Text; $l3.SetBounds((S 16), (S 74), (S 254), (S 18))
        $lbls += $l3
        $sigTxt = ''
        if ($null -ne $p.Sinr5) { $sigTxt = '5G: ' + (TF 'tile.detail' (Show $p.Sinr5) (Show $p.Rsrp5)) + "`n" }
        if ($null -ne $p.Sinr4) { $sigTxt += '4G: ' + (TF 'tile.detail' (Show $p.Sinr4) (Show $p.Rsrp4)) + "`n" }
        $tipTxt = $sigTxt + (Speed-Text $p) + "`n" + (TF 'card.when' $p.Time.ToString('g', $Cul) $p.N)
        foreach ($ctl in $lbls) { $tips.SetToolTip($ctl, $tipTxt) }
        $del = New-Object Windows.Forms.Button
        $del.SetBounds((S 248), (S 8), (S 24), (S 24))
        $del.Text = [string][char]0x2715; $del.FlatStyle = 'Flat'; $del.FlatAppearance.BorderSize = 0; $del.BackColor = $C.White; $del.ForeColor = $C.Text
        $del.FlatAppearance.MouseOverBackColor = $C.Hover
        $del.Tag = $p
        $card.Controls.Add($del)
        $tips.SetToolTip($del, (T 'card.delete'))
        $del.Add_Click({
            $pl = $this.Tag
            $a = (Show-Msg @((TF 'card.delete.q' $pl.Name), (T 'card.delete'), 'YesNo', 'Question'))
            if ($a -eq [Windows.Forms.DialogResult]::Yes) { [void]$Places.Remove($pl); Save-Places; Remove-PlanPoint $pl.Name; $ui.CardsDirty = $true }
        })
        $pnlCards.Controls.Add($card)
    }
    if ($Places.Count -eq 0) {
        $none = New-Object Windows.Forms.Label
        $none.AutoSize = $true; $none.Font = $FontDetail; $none.ForeColor = $C.Text; $none.Text = T 'find.none'; $none.Margin = New-Object Windows.Forms.Padding((S 14), (S 6), 0, (S 6))
        $pnlCards.Controls.Add($none)
    }
    $pnlCards.ResumeLayout()
    $ui.Best = $null
    if ($sorted.Count -gt 0) { $ui.Best = $sorted[0].P }
    $cnt = ''
    if ($Places.Count) { $cnt = " ($($Places.Count))" }
    $arrowTxt = $Arrow.Closed
    if ($pnlFind.Visible) { $arrowTxt = $Arrow.Open }
    $btnFind.Text = (T 'find.open') + $cnt + '  ' + $arrowTxt
}

function Set-SpCell([string]$k, [string]$txt, $rate, [string]$detail) {
    $SpCells[$k].Text = $txt
    if ($rate) { $SpCells[$k].ForeColor = Rate-Color $rate } else { $SpCells[$k].ForeColor = $C.Ink }
    $SpDet[$k].Text = $detail
}
function Fmt-MinMax($mn, $mx, [string]$unit) {
    if ($null -eq $mn -or $null -eq $mx) { return '' }
    return (TF 'speed.minmax' (Show $mn) (Show $mx)) + ' ' + $unit
}
function Place-BigUnit { $lblSpUnit.Left = $lblSpBig.Right + (S 4); $lblSpUnit.Top = $lblSpBig.Bottom - $lblSpUnit.Height - (S 8) }
. (Join-Path $ScriptDir 'SpeedPresentation.ps1')
. (Join-Path $ScriptDir 'LocalTraffic.ps1')
. (Join-Path $ScriptDir 'CompactView.ps1')
. (Join-Path $ScriptDir 'Incidents.ps1')
. (Join-Path $ScriptDir 'Results.ps1')
Mark-Start 'modules'

function Update-SpeedUi {
    $lblSpData.Text = TF 'speed.today' (Show (Get-DataToday))
    $dd = Get-SpeedDur
    $cmbSpDur.Enabled = -not $sync.SpeedRunning
    if ($sync.SpeedRunning) {
        $btnSpRun.Text = T 'btn.cancel'
        $ph = [string]$sync.SpeedPhase
        $txt = T ('speed.phase.' + $ph)
        $more = @()
        if ($sync.SpeedRound -and $ui.SpeedPurpose -eq 'manual') { $more += (TF 'speed.round' $sync.SpeedRound) }
        $rest = ($sync.SpeedEnd - (Get-Date)).TotalSeconds
        if ($rest -ge 1) { $more += (TF 'speed.remaining' (Fmt-Dur $rest)) }
        if ($more.Count) { $txt += "`n" + ($more -join '  ·  ') }
        $lblSpPh.Text = $txt
        if ($null -ne $sync.SpeedLive -and ($ph -eq 'down' -or $ph -eq 'up')) { $lblSpBig.Text = Show $sync.SpeedLive } else { $lblSpBig.Text = '...' }
        if ($ph -eq 'up') { $lblSpUnit.Text = [char]0x2191 + ' Mbit/s ' + (T 'speed.up') } else { $lblSpUnit.Text = [char]0x2193 + ' Mbit/s ' + (T 'speed.down') }
        Place-BigUnit
        return
    }
    $btnSpRun.Text = T 'speed.start'
    $lblSpUnit.Text = [char]0x2193 + ' Mbit/s ' + (T 'speed.down')
    $r = Protect-SpeedSummary $ui.LastSpeed
    if (-not $r) {
        $lblSpBig.Text = '-'
        $lblSpPh.Text = TF 'speed.never2' (Dur-Name $dd) ([int](Get-SpeedBudget))
        foreach ($k in @($SpCells.Keys)) { Set-SpCell $k '-' $null '' }
        $lblSpGrade.Text = ''
    } else {
        $lblSpBig.Text = Show $r.Down
        $ph = TF 'speed.last' $r.Time.ToString('g', $Cul)
        if ($r.Error -and $null -eq $r.Down) { $ph = T 'speed.failed' }
        if ($r.Error -eq 'CANCELLED') { $ph = T 'speed.cancelled' }
        $lblSpPh.Text = $ph
        # download / upload: value, share of the tariff (not capped, so "more than the tariff" is visible), min/max per second
        $vd = '-'; $rd = $null; $dDet = ''
        if ($null -ne $r.Down) {
            $vd = (Show $r.Down) + ' Mbit/s'; $rd = Rate 'score' (Speed-Pct $r.Down)
            $dDet = TF 'speed.ofplan' (Pct-Raw $r.Down (Tarif-Down)) (Show (Tarif-Down))
            $mm = Fmt-MinMax $r.DownMin $r.DownMax ''
            if ($mm) { $dDet += "`n" + $mm }
        }
        Set-SpCell 'down' $vd $rd $dDet
        $vu = '-'; $ru = $null; $uDet = ''
        if ($null -ne $r.Up) {
            $vu = (Show $r.Up) + ' Mbit/s'; $ru = Rate 'score' (Up-Pct $r.Up)
            $uDet = TF 'speed.ofplan' (Pct-Raw $r.Up (Tarif-Up)) (Show (Tarif-Up))
            $mm = Fmt-MinMax $r.UpMin $r.UpMax ''
            if ($mm) { $uDet += "`n" + $mm }
        }
        Set-SpCell 'up' $vu $ru $uDet
        $vp = '-'; $rpp = $null; if ($null -ne $r.Ping) { $vp = (Show $r.Ping) + ' ms'; $rpp = Rate 'ping' $r.Ping }
        Set-SpCell 'ping' $vp $rpp (Fmt-MinMax $r.PingMin $r.PingMax 'ms')
        $pl = $null
        foreach ($v in @($r.PingDown, $r.PingUp)) { if ($null -ne $v -and ($null -eq $pl -or $v -gt $pl)) { $pl = $v } }
        $vl = '-'; $rl = $null; $lDet = ''
        if ($null -ne $pl) {
            $vl = (Show $pl) + ' ms'; $rl = Rate 'ping' $pl
            if ($null -ne $r.Ping) { $lDet = TF 'speed.pingl.detail' (Show ([math]::Max(0.0, [double]$pl - [double]$r.Ping))) }
        }
        Set-SpCell 'pingl' $vl $rl $lDet
        $vj = '-'; $rj = $null
        if ($null -ne $r.Jitter) { $vj = (Show $r.Jitter) + ' ms'; $jl = 4; if ($r.Jitter -ge 10) { $jl = 2 }; if ($r.Jitter -ge 30) { $jl = 0 }; $rj = @('', $RateCols[$jl], $jl) }
        Set-SpCell 'jit' $vj $rj ''
        $vlo = '-'; $rlo = $null; $loDet = ''
        if ($null -ne $r.Loss) { $vlo = (Show $r.Loss) + ' %'; $lv = 4; if ($r.Loss -gt 0) { $lv = 2 }; if ($r.Loss -ge 2) { $lv = 0 }; $rlo = @('', $RateCols[$lv], $lv) }
        if ($r.Sent) { $loDet = TF 'speed.lossof' $r.Lost $r.Sent }
        Set-SpCell 'loss' $vlo $rlo $loDet
        $vdn = '-'; if ($null -ne $r.Dns) { $vdn = (Show $r.Dns) + ' ms' }
        Set-SpCell 'dns' $vdn $null ''
        $mbDet = ''
        if ($r.Dur -gt 0) { $mbDet = Dur-Name @{ S = [int]$r.Dur; R = [int]$r.Rounds } $false }
        Set-SpCell 'mb' ((Show $r.MB) + ' MB') $null $mbDet
        $gr = Get-BloatGrade $r
        if ($gr) {
            $lblSpGrade.Text = TF 'speed.grade' $gr (T ('grade.' + $gr.Replace('+', 'p')))
            $gi = 4; if ($gr -eq 'B') { $gi = 3 } elseif ($gr -eq 'C') { $gi = 2 } elseif ($gr -eq 'D') { $gi = 1 } elseif ($gr -eq 'F') { $gi = 0 }
            $lblSpGrade.ForeColor = Dark $RateCols[$gi]
        } else { $lblSpGrade.Text = '' }
        if ($null -ne $r.Down -and (Pct-Raw $r.Down (Tarif-Down)) -gt 130) { $lblSpPh.Text += "`n" + (T 'speed.overplan') }
    }
    $iv = [int](Get-Num $cfg.AutoMin 0)
    if ($iv -gt 0 -and $ui.NextAutoTest -lt [datetime]::MaxValue) { $lblSpPh.Text += "`n" + (TF 'speed.auto' $iv $ui.NextAutoTest.ToString('t', $Cul)) }
    if($r -and $r.StatsWarning){$lblSpPh.Text+="`n"+(T 'speed.statslegacy')}
    Place-BigUnit
}

# ------------------------------------------------------------------ chart (calm, light, Apple style)
$PlotScore = @{ Title = (T 'plot.score'); Hint = (T 'plot.score.hint'); Min = 0; Max = 100; Ticks = @(0, 20, 40, 60, 80, 100); Loss = $false
                Bands = @(@{ Lo = 60; Hi = 100; B = $BrGreen }, @{ Lo = 40; Hi = 60; B = $BrYellow }, @{ Lo = 0; Hi = 40; B = $BrRed })
                Series = @(@{ F = 'Sc5'; N = '5G'; P = $Pen5G }, @{ F = 'Sc4'; N = '4G'; P = $Pen4G }) }
# one chart per network: quality (SINR, left scale, solid) and reception (RSRP, right scale, dashed)
function New-NetPlot([string]$net) {
    return @{ Title = (TF 'plot.net' $net); Hint = (T 'plot.net.hint'); Min = -10; Max = 30; Ticks = @(-10, 0, 10, 20, 30); Loss = $false; Net = $net
              R = @{ Min = -125; Max = -65; Ticks = @(-120, -105, -90, -75) }
              Bands = @(@{ Lo = 13; Hi = 30; B = $BrGreen }, @{ Lo = 0; Hi = 13; B = $BrYellow }, @{ Lo = -10; Hi = 0; B = $BrRed })
              Series = @(@{ F = ('Sinr' + $net.Substring(0, 1)); N = (T 'plot.qual'); P = $PenQual }, @{ F = ('Rsrp' + $net.Substring(0, 1)); N = (T 'plot.recv'); P = $PenRecv; Ax = 'R' }) }
}
$Plot5 = New-NetPlot '5G'
$Plot4 = New-NetPlot '4G'
$PlotPing  = @{ Title = (T 'plot.ping'); Hint = (T 'plot.ping.hint') + '  ·  ' + (T 'plot.top.better'); Min = 0; Max = 250; Ticks = @(0, 100, 200); Loss = $true; Inv = $true
                Bands = @(@{ Lo = 0; Hi = 70; B = $BrGreen }, @{ Lo = 70; Hi = 150; B = $BrYellow }, @{ Lo = 150; Hi = 250; B = $BrRed })
                Series = @(@{ F = 'Ping'; N = 'Ping'; P = $PenPing }) }

function XPos([datetime]$t) {
    $x = $cx.L + (($t - $cx.T0).TotalSeconds / $cx.Span) * $cx.W
    return [math]::Max([double]$cx.L, [math]::Min([double]($cx.L + $cx.W), $x))
}
function YPos([double]$v, $pl, [double]$top, [double]$ph) {
    $v = [math]::Max([double]$pl.Min, [math]::Min([double]$pl.Max, $v))
    if ($pl.Inv) { return $top + ($v - $pl.Min) / ($pl.Max - $pl.Min) * $ph }      # ping: small = good = at the top, like all other charts
    return $top + $ph - ($v - $pl.Min) / ($pl.Max - $pl.Min) * $ph
}
# background of a chart: soft colour gradient (green = good always at the top, then yellow, red at the bottom), no hard edges
function Fill-SoftBands($g, $pl, [double]$top, [double]$ph) {
    if ($ph -lt 4) { return }
    $al = 44; if ($ThemeDark) { $al = 30 }
    $cols = @{ Good = [Drawing.Color]::FromArgb($al, 52, 199, 89); Mid = [Drawing.Color]::FromArgb($al, 255, 190, 60); Bad = [Drawing.Color]::FromArgb($al, 255, 90, 80) }
    $stops = New-Object System.Collections.Generic.List[object]
    foreach ($b in $pl.Bands) {
        $k = 'Mid'; if ($b.B -eq $BrGreen) { $k = 'Good' } elseif ($b.B -eq $BrRed) { $k = 'Bad' }
        $yc = ((YPos $b.Hi $pl $top $ph) + (YPos $b.Lo $pl $top $ph)) / 2
        $stops.Add(@{ P = [math]::Max(0.0, [math]::Min(1.0, ($yc - $top) / $ph)); C = $cols[$k] })
    }
    $sorted = @($stops | Sort-Object { $_.P })
    $pos = New-Object System.Collections.Generic.List[single]; $cl = New-Object System.Collections.Generic.List[Drawing.Color]
    $pos.Add([single]0); $cl.Add($sorted[0].C)
    foreach ($st in $sorted) { if ($st.P -gt $pos[$pos.Count - 1] -and $st.P -lt 1) { $pos.Add([single]$st.P); $cl.Add($st.C) } }
    $pos.Add([single]1); $cl.Add($sorted[$sorted.Count - 1].C)
    $rect = New-Object Drawing.RectangleF ([single]$cx.L), ([single]($top - 1)), ([single]$cx.W), ([single]($ph + 2))
    $lb = New-Object Drawing.Drawing2D.LinearGradientBrush $rect, $cl[0], $cl[$cl.Count - 1], ([single]90)
    $bl = New-Object Drawing.Drawing2D.ColorBlend $pos.Count
    $bl.Positions = $pos.ToArray(); $bl.Colors = $cl.ToArray(); $lb.InterpolationColors = $bl
    $g.FillRectangle($lb, [single]$cx.L, [single]$top, [single]$cx.W, [single]$ph); $lb.Dispose()
}
function Flush-Line($g, $pen, $pts) {
    $rr = 2.5 * $Sc
    if ($pts.Count -eq 1) { $p = $pts[0]; $g.FillEllipse($pen.Brush, [single]($p.X - $rr), [single]($p.Y - $rr), [single](2 * $rr), [single](2 * $rr)) }
    elseif ($pts.Count -gt 1) { $g.DrawLines($pen, $pts.ToArray()) }
}
function Draw-Pill($g, [string]$txt, [double]$x, [double]$y, $font, $brush) {
    $sz = $g.MeasureString($txt, $font)
    $pw = $sz.Width + (S 8); $ph = $sz.Height + (S 2)
    $path = Round-Path $x $y $pw $ph ($ph / 2)
    $g.FillPath($BrLabelBg, $path); $g.DrawPath($PenPill, $path); $path.Dispose()
    $g.DrawString($txt, $font, $brush, [single]($x + (S 4)), [single]($y + (S 1)))
    return $pw
}
function Draw-CardBg($g, [double]$w, [double]$h) {
    $card = Round-Path 0.5 0.5 ($w - 1.5) ($h - 1.5) (S 12)
    $g.FillPath($BrWhite, $card); $g.DrawPath($PenCard, $card); $card.Dispose()
}

# draws the chart into a new picture (also used for the PDF report)
function Render-Chart([int]$w, [int]$h, [int]$rangeIdx, [bool]$simple) {
    $bmp = New-Object Drawing.Bitmap $w, $h
    $bmp.SetResolution([single]$Dpi, [single]$Dpi)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear($C.Bg)
        Draw-CardBg $g $w $h
        $plots = @($Plot5, $Plot4, $PlotPing)
        if ($simple) { $plots = @($PlotScore, $PlotPing) }
        if ($sync.RouterType -in @('generic','none','fritz','upnp') -and -not $sync.Demo) { $plots = @($PlotPing) }
        $np = $plots.Count
        $rg = $Ranges[[math]::Max(0, $rangeIdx)]
        $now = Get-Date
        $cx.T0 = $now - $rg.Span; $cx.Span = $rg.Span.TotalSeconds
        $rightAx = $false
        foreach ($pl in $plots) { if ($pl.R) { $rightAx = $true } }
        $cx.L = S 48; $cx.W = $w - (S 18) - $cx.L
        if ($rightAx) { $cx.W = $w - (S 52) - $cx.L }
        $src = $Raw
        $gapSec = 15
        if ($rg.Min) { $src = $Minutes; $gapSec = 150 }
        $vis = New-Object System.Collections.Generic.List[object]
        foreach ($s in $src) { if ($s.Time -ge $cx.T0) { $vis.Add($s) } }
        $ui.Vis = $vis; $ui.VisIsMinutes = $rg.Min; $ui.HoverIdx = -1

        $titleH = S 22; $gap = S 12; $axisH = S 24; $topPad = S 6
        $ph = [int](($h - $axisH - $topPad - $np * ($titleH + $gap)) / $np)
        $tops = @()
        for ($i = 0; $i -lt $np; $i++) {
            $pl = $plots[$i]
            $top = $topPad + $gap + $i * ($ph + $titleH + $gap) + $titleH
            $tops += $top
            $ty = $top - $titleH + (S 1)
            $g.DrawString($pl.Title, $FontBold, $BrText, [single]($cx.L - (S 2)), [single]$ty)
            $tw = $g.MeasureString($pl.Title, $FontBold).Width
            $g.DrawString($pl.Hint, $FontSmall, $BrSub, [single]($cx.L + $tw), [single]($ty + (S 1)))
            Fill-SoftBands $g $pl $top $ph
            foreach ($tk in $pl.Ticks) {
                $y = YPos $tk $pl $top $ph
                $g.DrawLine($PenGrid, [single]$cx.L, [single]$y, [single]($cx.L + $cx.W), [single]$y)
                $txt = [string]$tk
                $sz = $g.MeasureString($txt, $FontSmall)
                $g.DrawString($txt, $FontSmall, $BrSub, [single]($cx.L - (S 4) - $sz.Width), [single]($y - $sz.Height / 2))
            }
            if ($pl.R) {
                foreach ($tk in $pl.R.Ticks) {
                    $y = YPos $tk $pl.R $top $ph
                    $txt = [string]$tk
                    $sz = $g.MeasureString($txt, $FontSmall)
                    $g.DrawString($txt, $FontSmall, $BrRecv, [single]($cx.L + $cx.W + (S 4)), [single]($y - $sz.Height / 2))
                }
            }
            # events: red background, labelled in the top chart
            foreach ($ev in $Events) {
                if ($ev.End -lt $cx.T0) { continue }
                $x1 = XPos $ev.Start
                $x2 = [math]::Max([double](XPos $ev.End), [double]($x1 + (S 3)))
                $g.FillRectangle($BrEvent, [single]$x1, [single]$top, [single]($x2 - $x1), [single]$ph)
                if ($i -eq 0) {
                    $lab = T 'chart.event'
                    $lw = $g.MeasureString($lab, $FontSmall).Width
                    $g.DrawString($lab, $FontSmall, $BrEventTx, [single][math]::Min([double]($x1 + (S 2)), [double]($cx.L + $cx.W - $lw)), [single]($top + (S 2)))
                }
            }
            if ($pl.Loss) {
                foreach ($s in $vis) {
                    if ($s.Loss) { $x = XPos $s.Time; $g.DrawLine($PenLoss, [single]$x, [single]$top, [single]$x, [single]($top + $ph)) }
                }
            }
            # markers (spots, program start) as small labels
            $rowEnd = @(-1.0, -1.0, -1.0)
            foreach ($mk in $Markers) {
                if ($mk.Time -lt $cx.T0) { continue }
                $x = XPos $mk.Time
                $g.DrawLine($PenMark, [single]$x, [single]$top, [single]$x, [single]($top + $ph))
                if ($i -eq 0) {
                    $name = [string]$mk.Name
                    if ($name.Length -gt 22) { $name = $name.Substring(0, 21) + [char]0x2026 }
                    $sz = $g.MeasureString($name, $FontSmall)
                    $pwid = $sz.Width + (S 8)
                    $lx = [math]::Min([double]($x + (S 3)), [double]($cx.L + $cx.W - $pwid))
                    $row = 0
                    while ($row -lt 2 -and $lx -lt $rowEnd[$row] + (S 4)) { $row++ }
                    $rowEnd[$row] = $lx + $pwid
                    $ly = $top + (S 16) + $row * ($sz.Height + (S 4))
                    [void](Draw-Pill $g $name $lx $ly $FontSmall $BrText)
                }
            }
            foreach ($se in $pl.Series) {
                $pts = New-Object 'System.Collections.Generic.List[System.Drawing.PointF]'
                $prevT = $null
                foreach ($s in $vis) {
                    $v = $s.($se.F)
                    $brk = ($null -eq $v) -or (($null -ne $prevT) -and (($s.Time - $prevT).TotalSeconds -gt $gapSec))
                    if ($brk -and $pts.Count -gt 0) { Flush-Line $g $se.P $pts; $pts.Clear() }
                    if ($null -ne $v) {
                        $scale = $pl
                        if ($se.Ax -eq 'R') { $scale = $pl.R }
                        $pts.Add([Drawing.PointF]::new([single](XPos $s.Time), [single](YPos $v $scale $top $ph)))
                        $prevT = $s.Time
                    } else { $prevT = $null }
                }
                Flush-Line $g $se.P $pts
            }
            # no values for this chart: say why, inside the chart
            if ($vis.Count -gt 0 -and $pl.Net) {
                $any = $false
                foreach ($s in $vis) { foreach ($se in $pl.Series) { if ($null -ne $s.($se.F)) { $any = $true; break } }; if ($any) { break } }
                if (-not $any) {
                    $msg = TF 'chart.nonet' $pl.Net
                    if ($ui.Last -and -not $ui.Last.RouterOk -and -not $sync.Demo) { $msg = T 'chart.norouter' }
                    $sz = $g.MeasureString($msg, $FontRate)
                    [void](Draw-Pill $g $msg ($cx.L + ($cx.W - $sz.Width) / 2) ($top + ($ph - $sz.Height) / 2) $FontRate $BrSub)
                }
            }
            # legend chips top right
            $items = @()
            foreach ($se in @($pl.Series)) { $items += @{ N = $se.N; P = $se.P } }
            if ($i -eq 0 -and $Events.Count -gt 0) { $items += @{ N = (T 'chart.event'); B = $BrEvent } }
            if ($pl.Loss) { $items += @{ N = (T 'chart.loss'); P = $PenLoss; V = $true } }
            $lx = $cx.L + $cx.W
            $ly = $top - $titleH / 2 + (S 1)
            for ($j = $items.Count - 1; $j -ge 0; $j--) {
                $it = $items[$j]
                $sz = $g.MeasureString($it.N, $FontSmall)
                $lx -= ($sz.Width + (S 30))
                if ($it.B) { $g.FillRectangle($it.B, [single]$lx, [single]($ly - (S 5)), [single](S 16), [single](S 10)) }
                elseif ($it.V) { $g.DrawLine($it.P, [single]($lx + (S 8)), [single]($ly - (S 6)), [single]($lx + (S 8)), [single]($ly + (S 6))) }
                else { $g.DrawLine($it.P, [single]$lx, [single]$ly, [single]($lx + (S 18)), [single]$ly) }
                $g.DrawString($it.N, $FontSmall, $BrSub, [single]($lx + (S 21)), [single]($ly - $sz.Height / 2))
            }
        }
        $yAx = $tops[$np - 1] + $ph + (S 4)
        for ($k = 0; $k -le 6; $k++) {
            $tt = $cx.T0.AddSeconds($cx.Span * $k / 6)
            $x = XPos $tt
            foreach ($tp in $tops) { $g.DrawLine($PenGrid, [single]$x, [single]$tp, [single]$x, [single]($tp + $ph)) }
            $txt = $tt.ToString($rg.Fmt)
            $sz = $g.MeasureString($txt, $FontSmall)
            $tx = [math]::Min([double]($cx.L + $cx.W - $sz.Width), [math]::Max(0.0, [double]($x - $sz.Width / 2)))
            $g.DrawString($txt, $FontSmall, $BrSub, [single]$tx, [single]$yAx)
        }
        if ($vis.Count -eq 0) {
            $msg = T 'chart.wait'
            if ($rg.Min) { $msg = T 'chart.nodata' }
            $sz = $g.MeasureString($msg, $FontBig)
            $g.DrawString($msg, $FontBig, $BrSub, [single](($w - $sz.Width) / 2), [single]($h / 2 - (S 10)))
        }
    } finally { $g.Dispose() }
    return $bmp
}
function Draw-Chart {
    if((-not $dash.Visible) -or $form.WindowState -eq 'Minimized'){return}
    $w = $pic.ClientSize.Width; $h = $pic.ClientSize.Height
    if ($w -lt 150 -or $h -lt 200) { return }
    $bmp = Render-Chart $w $h $cmbRange.SelectedIndex $chkSimple.Checked
    $old = $pic.Image
    $pic.Image = $bmp
    if ($old) { $old.Dispose() }
}

# values under the mouse pointer
function Hover-Text($s) {
    $first = $s.Time.ToString('g', $Cul)
    if ($ui.VisIsMinutes) { $first += '  ' + (T 'hover.avg') }
    $lines = @($first)
    if ($null -ne $s.Sc5) { $lines += '5G: ' + (TF 'hover.sig' ([int]$s.Sc5) (Show $s.Sinr5) (Show $s.Rsrp5)) } else { $lines += '5G: ' + (T 'hover.nosig') }
    if ($null -ne $s.Sc4) { $lines += '4G: ' + (TF 'hover.sig' ([int]$s.Sc4) (Show $s.Sinr4) (Show $s.Rsrp4)) }
    if ($s.Loss) { $lines += 'Ping: ' + (T 'hover.loss') } elseif ($null -ne $s.Ping) { $lines += 'Ping: ' + (Show $s.Ping) + ' ms' }
    if ($s.Pos) { $lines += (TF 'hover.place' $s.Pos) }
    if ($s.Problem) { $lines += (TF 'hover.event' (Problem-Text $s.Problem)) }
    return ($lines -join "`n")
}
$tipChart = New-Object Windows.Forms.ToolTip
if ($GlutOk) { [PINGdBmUI.Glut]::StyleTip($tipChart) }
$pic.Add_MouseMove({
    try {
        $vis = $ui.Vis
        if (-not $vis -or $vis.Count -eq 0) { return }
        $mx = $_.X
        if ($mx -lt $cx.L -or $mx -gt ($cx.L + $cx.W)) { $tipChart.Hide($pic); $ui.HoverIdx = -1; return }
        $t = $cx.T0.AddSeconds(($mx - $cx.L) / $cx.W * $cx.Span)
        $lo = 0; $up = $vis.Count - 1
        while ($lo -lt $up) {
            $mid = [int][math]::Floor(($lo + $up) / 2)
            if ($vis[$mid].Time -lt $t) { $lo = $mid + 1 } else { $up = $mid }
        }
        if ($lo -gt 0 -and [math]::Abs(($vis[$lo - 1].Time - $t).TotalSeconds) -lt [math]::Abs(($vis[$lo].Time - $t).TotalSeconds)) { $lo-- }
        if ($lo -eq $ui.HoverIdx) { return }
        $ui.HoverIdx = $lo
        $tipChart.Show((Hover-Text $vis[$lo]), $pic, $mx + (S 16), $_.Y + (S 16), 20000)
    } catch { }
})
$pic.Add_MouseLeave({ $tipChart.Hide($pic); $ui.HoverIdx = -1 })

# ------------------------------------------------------------------ problem check window
$FontRt  = New-Font $FF 10
$FontRtB = New-Font $FFHd 10 ([Drawing.FontStyle]::Bold)

function RtAdd([string]$text, [Drawing.Color]$col, [bool]$bold) {
    $rt = $ui.CheckRt
    if (-not $rt -or $rt.IsDisposed) { return }
    $rt.ReadOnly = $false
    $rt.SelectionStart = $rt.TextLength
    $rt.SelectionLength = 0
    $rt.SelectionColor = $col
    if ($bold) { $rt.SelectionFont = $FontRtB } else { $rt.SelectionFont = $FontRt }
    $rt.SelectedText = $text
    $rt.ReadOnly = $true
    $rt.ScrollToCaret()
}
function Start-Check {
    if (-not $ui.CheckRt -or $ui.CheckRt.IsDisposed) { return }
    $ui.CheckRt.Clear()
    RtAdd ((T 'chk.running') + "`r`n") $C.Info $true
    $ui.BtnData.Visible = $false
    $ui.CheckWaiting = $true; $ui.CheckStarted = Get-Date; $sync.DoctorStep = 0; $sync.DoctorLast = ''
    $sync.DoctorRequest = 'manual'
}
function Show-Result($res) {
    $ui.CheckRt.Clear()
    RtAdd ((TF 'chk.result' (Get-Date).ToString('G', $Cul)) + "`r`n`r`n") $C.Text $true
    foreach ($r in $res) {
        if ($r.L -eq 'ok')       { RtAdd ([string][char]0x2714 + '  ' + $r.T + "`r`n") (Dark $C.Best) $false }
        elseif ($r.L -eq 'sum')  { RtAdd ([string][char]0x2714 + '  ' + $r.T + "`r`n") (Dark $C.Best) $true }
        elseif ($r.L -eq 'warn') { RtAdd ([string][char]0x26A0 + '  ' + $r.T + "`r`n") (Dark $C.Bad) $true }
        else                     { RtAdd ([string][char]0x2716 + '  ' + $r.T + "`r`n") $C.Worst $true }
        if ($r.F) { RtAdd ('      ' + [char]0x2192 + ' ' + (T 'chk.howto') + ' ' + $r.F + "`r`n") $C.Text $false }
    }
    RtAdd ("`r`n" + (T 'chk.saved') + "`r`n") $C.None $false
    $ui.BtnData.Visible = (@($sync.DoctorActions) -contains 'dataon')
}
function Show-Check {
    if ($ui.CheckForm -and -not $ui.CheckForm.IsDisposed) { $ui.CheckForm.Activate(); Start-Check; return }
    $f = New-Dialog ((T 'chk.title') + '   ·   ' + $AppTitle) 640 460
    $f.MinimumSize = New-Object Drawing.Size((S 540), (S 380))
    $f.BackColor = $C.White
    $f.TopMost = $form.TopMost
    $rt = New-Object Windows.Forms.RichTextBox
    $rt.SetBounds((S 12), (S 12), (S 616), (S 392)); $rt.Anchor = 'Top,Bottom,Left,Right'
    $rt.ReadOnly = $true; $rt.BackColor = $C.White; $rt.BorderStyle = 'None'; $rt.Font = $FontRt
    if ($IsRtl) { $rt.RightToLeft = [Windows.Forms.RightToLeft]::Yes }
    $b1 = New-Button $f (T 'chk.again') 12 416 130 32 $true;  $b1.Anchor = 'Bottom,Left'
    $b2 = New-Button $f (T 'chk.dataon') 150 416 190 32 $false; $b2.Anchor = 'Bottom,Left'; $b2.Visible = $false
    $b3 = New-Button $f (T 'chk.reboot') 348 416 160 32 $false; $b3.Anchor = 'Bottom,Left'
    $b4 = New-Button $f (T 'btn.close') 516 416 112 32 $false; $b4.Anchor = 'Bottom,Right'
    $f.Controls.Add($rt)
    # only offered where it works (a greyed-out button was hard to read)
    $b3.Visible = ($sync.RouterType -eq 'huawei' -or $sync.Demo)
    # progress while the check runs: which step is done, bar and time
    $pnlRun = New-Object Windows.Forms.Panel; $pnlRun.BackColor = $C.White; $pnlRun.SetBounds((S 12), (S 84), (S 616), (S 90)); $pnlRun.Anchor = 'Top,Left,Right'
    $lRun = New-Object Windows.Forms.Label; $lRun.Font = $FontUi; $lRun.ForeColor = $C.Text; $lRun.BackColor = $C.White; $lRun.SetBounds(0, 0, (S 616), (S 52)); $lRun.Anchor = 'Top,Left,Right'
    $pnlRun.Controls.Add($lRun)
    $bRun = $null
    if ($GlutOk) { $bRun = New-Object PINGdBmUI.SlimBar; $bRun.Maximum = 100; $bRun.SetBounds(0, (S 60), (S 616), (S 8)); $bRun.Anchor = 'Top,Left,Right'; $pnlRun.Controls.Add($bRun) }
    $f.Controls.Add($pnlRun); $pnlRun.BringToFront()
    $tmRun = New-Object Windows.Forms.Timer; $tmRun.Interval = 200
    $tmRun.Tag = @{ P = $pnlRun; L = $lRun; B = $bRun }
    $tmRun.Add_Tick({
        $x = $this.Tag
        if ($x.P.IsDisposed) { $this.Stop(); $this.Dispose(); return }   # window was closed
        if (-not $ui.CheckWaiting) { $x.P.Visible = $false; return }
        $x.P.Visible = $true
        $el = 0.0; if ($ui.CheckStarted) { $el = ((Get-Date) - $ui.CheckStarted).TotalSeconds }
        $n = [int]$sync.DoctorStep
        $pct = [math]::Min(95, [math]::Max(($n / 9.0) * 100, ($el / 18.0) * 90))
        $txt = TF 'chk.progress' ([int]$pct) ([int]$el)
        if ($sync.DoctorLast) { $txt += "`r`n" + (T 'chk.lastok') + ' ' + [string]$sync.DoctorLast }
        $x.L.Text = $txt
        if ($x.B) { $x.B.Value = [int]$pct }
    })
    $tmRun.Start()
    $b1.Add_Click({ Start-Check })
    $b2.Add_Click({ RtAdd ("`r`n" + (T 'chk.dataon.run') + "`r`n") $C.Info $true; $sync.Action = 'dataon' })
    $b3.Add_Click({
        $ans = (Show-Msg @((T 'chk.reboot.q'), (T 'chk.reboot'), 'YesNo', 'Question'))
        if ($ans -eq [Windows.Forms.DialogResult]::Yes) { RtAdd ("`r`n" + (T 'chk.reboot.run') + "`r`n") $C.Info $true; $sync.Action = 'reboot' }
    })
    $b4.Add_Click({ try { $this.FindForm().Close() } catch { try { $ui.CheckForm.Close() } catch { } } })
    $f.CancelButton = $b4
    $ui.CheckForm = $f; $ui.CheckRt = $rt; $ui.BtnData = $b2
    $f.Show($form)
    Start-Check
}

# ------------------------------------------------------------------ helpers for the extra windows
function Heat-Color([double]$v, [int]$alpha) {
    # 0 = red, 50 = yellow/orange, 100 = green (same colors as everywhere in the program)
    $stops = @(@(0.0, $C.Worst), @(30.0, $C.Bad), @(50.0, $C.Mid), @(70.0, $C.Good), @(100.0, $C.Best))
    $v = [math]::Max(0.0, [math]::Min(100.0, $v))
    for ($i = 1; $i -lt $stops.Count; $i++) {
        if ($v -le $stops[$i][0]) {
            $a = $stops[$i - 1]; $b = $stops[$i]
            $q = ($v - $a[0]) / ($b[0] - $a[0])
            return [Drawing.Color]::FromArgb([int]$alpha, [int]($a[1].R + ($b[1].R - $a[1].R) * $q), [int]($a[1].G + ($b[1].G - $a[1].G) * $q), [int]($a[1].B + ($b[1].B - $a[1].B) * $q))
        }
    }
    return [Drawing.Color]::FromArgb([int]$alpha, $C.Best)
}
function New-PicBox($parent) {
    $pb = New-Object Windows.Forms.PictureBox
    $pb.BackColor = $C.Bg
    $parent.Controls.Add($pb)
    return $pb
}
function Set-PicImage($pb, $bmp) {
    $old = $pb.Image
    $pb.Image = $bmp
    if ($old) { $old.Dispose() }
}

# ------------------------------------------------------------------ daily profile: at what time of day does the network get worse?
function Get-ProfileData {
    $mins = Load-MinuteFiles 14
    # today's minutes that are not yet in the file
    $hours = @()
    for ($hh = 0; $hh -lt 24; $hh++) { $hours += @{ SigSum = 0.0; SigN = 0; PingSum = 0.0; PingN = 0; LossN = 0; N = 0; DownSum = 0.0; DownN = 0; Days = @{} } }
    foreach ($m in $mins) {
        $hb = $hours[$m.Time.Hour]
        $sig = $m.Sc5
        if ($null -eq $sig) { $sig = $m.Sc4 }
        if ($null -ne $sig) { $hb.SigSum += $sig; $hb.SigN++ }
        if ($null -ne $m.Ping) { $hb.PingSum += $m.Ping; $hb.PingN++ }
        $hb.LossN += $m.LossN; $hb.N += $m.N
        $hb.Days[$m.Time.ToString('yyyyMMdd')] = 1
    }
    foreach ($sp in $SpeedHist) {
        if ($null -ne $sp.Down -and $sp.Time -ge (Get-Date).AddDays(-14)) { $hb = $hours[$sp.Time.Hour]; $hb.DownSum += $sp.Down; $hb.DownN++ }
    }
    $out = @{ Hours = @(); Days = @{}; Samples = $mins.Count; Speed = 0 }
    for ($hh = 0; $hh -lt 24; $hh++) {
        $hb = $hours[$hh]
        $o = @{ Sig = $null; Ping = $null; Loss = $null; Down = $null }
        if ($hb.SigN) { $o.Sig = $hb.SigSum / $hb.SigN }
        if ($hb.PingN) { $o.Ping = $hb.PingSum / $hb.PingN }
        if ($hb.N) { $o.Loss = 100.0 * $hb.LossN / $hb.N }
        if ($hb.DownN) { $o.Down = $hb.DownSum / $hb.DownN; $out.Speed += $hb.DownN }
        foreach ($d in $hb.Days.Keys) { $out.Days[$d] = 1 }
        $out.Hours += $o
    }
    return $out
}
function Render-Profile([int]$w, [int]$h, $pd) {
    $bmp = New-Object Drawing.Bitmap $w, $h
    $bmp.SetResolution([single]$Dpi, [single]$Dpi)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear($C.Bg)
        Draw-CardBg $g $w $h
        $panels = @(
            @{ Key = 'Sig';  Title = (T 'prof.sig');  Unit = '/100'; Max = 100.0; Hi = $true },
            @{ Key = 'Ping'; Title = (T 'prof.ping'); Unit = ' ms';  Max = 0.0;   Hi = $false },
            @{ Key = 'Loss'; Title = (T 'prof.loss'); Unit = ' %';   Max = 0.0;   Hi = $false }
        )
        if ($pd.Speed -gt 0) { $panels += @{ Key = 'Down'; Title = (T 'prof.down'); Unit = ' Mbit/s'; Max = 0.0; Hi = $true } }
        # only charts that have data (no signal values from a fixed-line router: no empty signal chart)
        $panels = @($panels | Where-Object { $k0 = $_.Key; @($pd.Hours | Where-Object { $null -ne $_[$k0] }).Count -gt 0 })
        if ($panels.Count -eq 0) { $panels = @(@{ Key = 'Ping'; Title = (T 'prof.ping'); Unit = ' ms'; Max = 0.0; Hi = $false }) }
        $left = [double](S 44); $right = [double](S 16); $topPad = [double](S 12)
        $ph = ($h - $topPad - (S 26) - $panels.Count * (S 30)) / $panels.Count
        $bw = ($w - $left - $right) / 24.0
        $y = $topPad
        foreach ($pn in $panels) {
            $vals = New-Object 'object[]' 24
            for ($hh = 0; $hh -lt 24; $hh++) { $vals[$hh] = $pd.Hours[$hh][$pn.Key] }
            $mx = $pn.Max
            foreach ($v in $vals) { if ($null -ne $v -and $v -gt $mx) { $mx = $v } }
            if ($mx -le 0) { $mx = 1.0 }
            if ($pn.Key -eq 'Ping') { $mx = [math]::Max(100.0, $mx * 1.1) }
            if ($pn.Key -eq 'Loss') { $mx = [math]::Max(5.0, $mx * 1.1) }
            if ($pn.Key -eq 'Down') { $mx = [math]::Max((Tarif-Down), $mx * 1.05) }
            # room above the highest bar for its number
            $vmx = 0.0; foreach ($v in $vals) { if ($null -ne $v -and $v -gt $vmx) { $vmx = [double]$v } }; $mx = [math]::Max($mx, $vmx * 1.25)
            $g.DrawString($pn.Title, $FontBold, $BrText, [single]($left - (S 2)), [single]$y)
            $tws = $g.MeasureString($pn.Title, $FontBold); $g.DrawString(('  ·  ' + $pn.Unit.Trim()), $FontSmall, $BrSub, [single]($left - (S 2) + $tws.Width), [single]($y + (S 2)))
            $y += (S 22)
            $g.DrawLine($PenGrid, [single]$left, [single]($y + $ph), [single]($w - $right), [single]($y + $ph))
            $g.DrawString(([string][int]$mx), $FontSmall, $BrSub, [single](S 6), [single]$y)
            # thin guide every 3 hours, so a bar can be matched to its time
            for ($hh = 3; $hh -lt 24; $hh += 3) { $gx = [single]($left + $hh * $bw); $g.DrawLine($PenGrid, $gx, [single]$y, $gx, [single]($y + $ph)) }
            # worst hour gets an outline
            $worst = -1; $wv = $null
            for ($hh = 0; $hh -lt 24; $hh++) {
                $v = $vals[$hh]
                if ($null -eq $v) { continue }
                if ($null -eq $wv -or ($pn.Hi -and $v -lt $wv) -or (-not $pn.Hi -and $v -gt $wv)) { $wv = $v; $worst = $hh }
            }
            for ($hh = 0; $hh -lt 24; $hh++) {
                $v = $vals[$hh]
                if ($null -eq $v) { continue }
                $q = [math]::Max(0.0, [math]::Min(1.0, $v / $mx))
                $bh = [math]::Max(2.0, $q * $ph)
                $x = $left + $hh * $bw + $bw * 0.15
                $level = 50.0
                if ($pn.Key -eq 'Sig')  { $level = $v }
                if ($pn.Key -eq 'Ping') { $level = 100 - [math]::Min(100.0, ($v - 20) / 2.8) }
                if ($pn.Key -eq 'Loss') { $level = 100 - [math]::Min(100.0, $v * 20) }
                if ($pn.Key -eq 'Down') { $level = [double](Speed-Pct $v) }
                $br = New-Object Drawing.SolidBrush (Heat-Color $level 230)
                $bp = Round-Path $x ($y + $ph - $bh) ($bw * 0.7) $bh ([math]::Min($bw * 0.2, (S 3)))
                $g.FillPath($br, $bp); $br.Dispose()
                if ($hh -eq $worst) { $wp = New-Object Drawing.Pen $C.Ink, ([single](1.5 * $Sc)); $g.DrawPath($wp, $bp); $wp.Dispose() }
                $bp.Dispose()
                # the value on top of the bar (when there is room)
                $vt = $(if ($pn.Key -eq 'Loss') { ([math]::Round($v, 1)).ToString('0.#', $Cul) } else { [string][int][math]::Round($v) })
                $vs = $g.MeasureString($vt, $FontSmall)
                if ($vs.Width -le $bw * 1.05) { $g.DrawString($vt, $FontSmall, $BrText, [single]($x + $bw * 0.35 - $vs.Width / 2), [single]([math]::Max([double]$y, $y + $ph - $bh - $vs.Height))) }
            }
            $y += $ph + (S 8)
        }
        for ($hh = 0; $hh -lt 24; $hh += 3) {
            $txt = $hh.ToString('00') + ':00'
            $g.DrawString($txt, $FontSmall, $BrSub, [single]($left + $hh * $bw), [single]($y - (S 4)))
        }
        if ($pd.Samples -eq 0) {
            $msg = T 'prof.nodata'
            $sz = $g.MeasureString($msg, $FontBig)
            $g.DrawString($msg, $FontBig, $BrSub, [single](($w - $sz.Width) / 2), [single]($h / 2 - (S 10)))
        }
    } finally { $g.Dispose() }
    return $bmp
}
function Profile-Summary($pd) {
    if ($pd.Samples -eq 0) { return (T 'prof.nodata') }
    $txt = TF 'prof.base' $pd.Days.Count $pd.Samples
    $worstSig = -1; $ws = $null; $bestSig = -1; $bs = $null; $worstPing = -1; $wp = $null
    for ($hh = 0; $hh -lt 24; $hh++) {
        $o = $pd.Hours[$hh]
        if ($null -ne $o.Sig) {
            if ($null -eq $ws -or $o.Sig -lt $ws) { $ws = $o.Sig; $worstSig = $hh }
            if ($null -eq $bs -or $o.Sig -gt $bs) { $bs = $o.Sig; $bestSig = $hh }
        }
        if ($null -ne $o.Ping -and ($null -eq $wp -or $o.Ping -gt $wp)) { $wp = $o.Ping; $worstPing = $hh }
    }
    if ($worstSig -ge 0) { $txt += "`n" + (TF 'prof.worst' $worstSig.ToString('00') (($worstSig + 1) % 24).ToString('00') ([int]$ws) $bestSig.ToString('00') ([int]$bs)) }
    if ($worstPing -ge 0) { $txt += "`n" + (TF 'prof.worstping' $worstPing.ToString('00') (($worstPing + 1) % 24).ToString('00') ([int]$wp)) }
    if ($pd.Days.Count -lt 3) { $txt += "`n" + (T 'prof.fewdays') }
    if ($pd.Speed -eq 0) { $txt += "`n" + (T 'prof.tipauto') }
    return $txt
}
function Show-Profile {
    if ($ui.ProfileForm -and -not $ui.ProfileForm.IsDisposed) { $ui.ProfileForm.Activate(); return }
    $f = New-Dialog ((T 'prof.title') + '  ·  ' + $AppTitle) 900 640
    $f.MinimumSize = New-Object Drawing.Size((S 640), (S 480))
    $lb = New-Object Windows.Forms.Label; $lb.UseMnemonic = $false; $lb.ForeColor = $C.Text; $lb.Font = $FontDetail
    $f.Controls.Add($lb)
    $pb = New-PicBox $f
    $f.Tag = @{ Lbl = $lb; Pic = $pb; Data = (Get-ProfileData) }
    $lb.Text = Profile-Summary $f.Tag.Data
    $f.Tag.Lay = {
        param($frm)
        $t = $frm.Tag
        $cw = $frm.ClientSize.Width; $ch = $frm.ClientSize.Height
        if ($cw -lt 200 -or $ch -lt 200) { return }
        $t.Lbl.SetBounds((S 14), (S 10), $cw - (S 28), (S 84))
        $t.Pic.SetBounds((S 12), (S 98), $cw - (S 24), $ch - (S 110))
        Set-PicImage $t.Pic (Render-Profile $t.Pic.Width $t.Pic.Height $t.Data)
    }
    $f.Add_Resize({ & $this.Tag.Lay $this })
    $f.Add_Shown({ & $this.Tag.Lay $this })
    $ui.ProfileForm = $f
    $f.Show($form)
}

# ------------------------------------------------------------------ floor plan heatmap
$plan = @{ Dir = (Join-Path $ui.LogDir 'floorplan'); Img = $null; Pts = @{}; Sel = $null; Metric = 0; HeatKey = ''; Heat = $null; Loaded = $false }
$PlanMetrics = @('score', 'down', 'sig5', 'sig4', 'ping')
function Load-Plan {
    if ($plan.Loaded) { return }
    $plan.Loaded = $true
    $img = Join-Path $plan.Dir 'plan.png'
    if (Test-Path $img) {
        try { $tmp = [Drawing.Image]::FromFile($img); $plan.Img = New-Object Drawing.Bitmap $tmp; $tmp.Dispose() } catch { }
    }
    $pf = Join-Path $plan.Dir 'points.csv'
    if (Test-Path $pf) {
        foreach ($line in [IO.File]::ReadAllLines($pf, [Text.Encoding]::UTF8)) {
            $cols = $line.Split(';')
            if ($cols.Count -lt 3 -or $cols[0] -eq 'Name') { continue }
            $x = PNum $cols[1]; $y = PNum $cols[2]
            if ($null -ne $x -and $null -ne $y) { $plan.Pts[$cols[0]] = @($x, $y) }
        }
    }
}
function Save-PlanPoints {
    try {
        New-Item -ItemType Directory -Force -Path $plan.Dir | Out-Null
        $lines = @('Name;X;Y')
        foreach ($k in $plan.Pts.Keys) { $lines += (($k -replace ';', ',') + ';' + $plan.Pts[$k][0].ToString('0.0000', $Inv) + ';' + $plan.Pts[$k][1].ToString('0.0000', $Inv)) }
        [IO.File]::WriteAllLines((Join-Path $plan.Dir 'points.csv'), [string[]]$lines, (New-Object Text.UTF8Encoding($true)))
    } catch { }
    $plan.HeatKey = ''
}
function Remove-PlanPoint([string]$name) {
    Load-Plan
    if ($plan.Pts.ContainsKey($name)) { $plan.Pts.Remove($name); Save-PlanPoints }
}
function Plan-Value($p, [int]$metric) {
    $k = $PlanMetrics[$metric]
    if ($k -eq 'score') { return (Place-Score100 $p) }
    if ($k -eq 'down') { if ($null -ne $p.Down) { return [double](Speed-Pct $p.Down) }; return $null }
    if ($k -eq 'sig5') { return $p.Sc5 }
    if ($k -eq 'sig4') { return $p.Sc4 }
    if ($null -ne $p.Ping) { return (100 - [math]::Min(100.0, [math]::Max(0.0, ($p.Ping - 20) / 2.8))) }
    return $null
}
function Plan-Label($p, [int]$metric) {
    $k = $PlanMetrics[$metric]
    if ($k -eq 'down') { if ($null -ne $p.Down) { return ((Show ([math]::Round($p.Down))) + ' Mbit/s') }; return '-' }
    if ($k -eq 'ping') { if ($null -ne $p.Ping) { return ((Show ([math]::Round($p.Ping))) + ' ms') }; return '-' }
    $v = Plan-Value $p $metric
    if ($null -eq $v) { return '-' }
    return ([string][int][math]::Round($v))
}
# where the plan is drawn inside an area (keeps the aspect ratio)
function Plan-Rect([double]$w, [double]$h) {
    $iw = 1600.0; $ih = 1000.0
    if ($plan.Img) { $iw = [double]$plan.Img.Width; $ih = [double]$plan.Img.Height }
    $q = [math]::Min($w / $iw, $h / $ih)
    $dw = $iw * $q; $dh = $ih * $q
    return [Drawing.RectangleF]::new([single](($w - $dw) / 2), [single](($h - $dh) / 2), [single]$dw, [single]$dh)
}
function Render-Plan([int]$w, [int]$h, [int]$metric, [bool]$heat) {
    $bmp = New-Object Drawing.Bitmap $w, $h
    $bmp.SetResolution([single]$Dpi, [single]$Dpi)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear($C.White)
        $rc = Plan-Rect $w $h
        if ($plan.Img) {
            $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($plan.Img, $rc)
        } else {
            # empty grid like squared paper (1 square = about 1 metre - just as orientation): calm thin lines, a stronger one every 4 squares
            $paper = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.Ink, 8)); $g.FillRectangle($paper, $rc); $paper.Dispose()
            $gp = New-Object Drawing.Pen ([PINGdBmUI.Glut]::Alpha($C.Ink, 22)), ([single]1)
            $gp2 = New-Object Drawing.Pen ([PINGdBmUI.Glut]::Alpha($C.Ink, 48)), ([single]1)
            $step = [double]$rc.Width / 24; $n = 0
            for ($x = [double]$rc.X; $x -le $rc.Right + 1; $x += $step) { $g.DrawLine($(if ($n % 4 -eq 0) { $gp2 } else { $gp }), [single]$x, $rc.Y, [single]$x, $rc.Bottom); $n++ }
            $n = 0
            for ($y = [double]$rc.Y; $y -le $rc.Bottom + 1; $y += $step) { $g.DrawLine($(if ($n % 4 -eq 0) { $gp2 } else { $gp }), $rc.X, [single]$y, $rc.Right, [single]$y); $n++ }
            $gp.Dispose(); $gp2.Dispose()
            $sb = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.Ink, 120)); $g.DrawString((T 'plan.scale'), $FontSmall, $sb, [single]($rc.X + 6), [single]($rc.Bottom - 22)); $sb.Dispose()
        }
        $pts = @()
        foreach ($p in $Places) {
            if (-not $plan.Pts.ContainsKey($p.Name)) { continue }
            $v = Plan-Value $p $metric
            $xy = $plan.Pts[$p.Name]
            $pts += @{ P = $p; X = ($rc.X + $xy[0] * $rc.Width); Y = ($rc.Y + $xy[1] * $rc.Height); V = $v }
        }
        $withV = @($pts | Where-Object { $null -ne $_.V })
        if ($heat -and $withV.Count -gt 0) {
            # heat map: values between the measured spots are estimated (inverse distance weighting), far away it fades out
            $cell = [math]::Max(8.0, $rc.Width / 80.0)
            $cols = [int][math]::Ceiling($rc.Width / $cell); $rows = [int][math]::Ceiling($rc.Height / $cell)
            $small = New-Object Drawing.Bitmap ([math]::Max(1, $cols)), ([math]::Max(1, $rows))
            $reach = [math]::Sqrt([double]$rc.Width * $rc.Width + [double]$rc.Height * $rc.Height) * 0.3
            for ($yy = 0; $yy -lt $rows; $yy++) {
                for ($xx = 0; $xx -lt $cols; $xx++) {
                    $px = $rc.X + ($xx + 0.5) * $cell; $py = $rc.Y + ($yy + 0.5) * $cell
                    $num = 0.0; $den = 0.0; $dmin = 1e9
                    foreach ($pt in $withV) {
                        $dx = $px - $pt.X; $dy = $py - $pt.Y
                        $d2 = $dx * $dx + $dy * $dy + 1.0
                        $wt = 1.0 / $d2
                        $num += $wt * $pt.V; $den += $wt
                        if ($d2 -lt $dmin) { $dmin = $d2 }
                    }
                    $al = [int](140 * [math]::Max(0.0, 1.0 - [math]::Sqrt($dmin) / $reach))
                    $small.SetPixel($xx, $yy, (Heat-Color ($num / $den) $al))
                }
            }
            $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBilinear
            $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
            $g.DrawImage($small, [Drawing.RectangleF]::new($rc.X, $rc.Y, [single]($cols * $cell), [single]($rows * $cell)))
            $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Default
            $small.Dispose()
        }
        # spots with name and value; the best one gets a star
        $best = $null
        foreach ($pt in $withV) { if ($null -eq $best -or $pt.V -gt $best.V) { $best = $pt } }
        foreach ($pt in $pts) {
            $rad = [double](S 9)
            $col = $C.None
            if ($null -ne $pt.V) { $col = Heat-Color $pt.V 255 }
            $br = New-Object Drawing.SolidBrush $col
            $g.FillEllipse($BrWhite, [single]($pt.X - $rad - (S 2)), [single]($pt.Y - $rad - (S 2)), [single](2 * $rad + (S 4)), [single](2 * $rad + (S 4)))
            $g.FillEllipse($br, [single]($pt.X - $rad), [single]($pt.Y - $rad), [single](2 * $rad), [single](2 * $rad)); $br.Dispose()
            $name = $pt.P.Name
            if ($best -and $pt -eq $best -and $withV.Count -gt 1) { $name = [string][char]0x2605 + ' ' + $name }
            [void](Draw-Pill $g ($name + '  ' + (Plan-Label $pt.P $metric)) ($pt.X + $rad + (S 4)) ($pt.Y - (S 9)) $FontSmall $BrText)
        }
        if ($pts.Count -eq 0) {
            $msg = T 'plan.empty'
            $sz = $g.MeasureString($msg, $FontBig)
            [void](Draw-Pill $g $msg (($w - $sz.Width) / 2) ($h / 2 - (S 12)) $FontBig $BrSub)
        }
    } finally { $g.Dispose() }
    return $bmp
}
# no spots measured yet: close the floor plan and open "Empfang vergleichen", where spots are measured
function Invoke-PlanGoMeasure {
    $a = Show-Msg @((T 'plan.none.q'), $AppTitle, 'YesNo', 'Question')
    if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
    try { if ($ui.PlanForm -and -not $ui.PlanForm.IsDisposed) { $ui.PlanForm.Close() } } catch { }
    if ($GlutOk) { Set-NavPage 1 } elseif (-not $pnlFind.Visible) { $btnFind.PerformClick() }
}
# ------------------------------------------------------------------ delete measurements: chosen groups go to the recycle bin (can be restored), then a fresh start
function Get-DataGroups {
    $d = $ui.LogDir
    return [ordered]@{
        speed   = @((Join-Path $d 'speedtests.csv'), (Join-Path $d 'speed-intervals'), (Join-Path $d 'load-steps'))
        history = @(@(Get-ChildItem -Path $d -Filter 'signal_*.csv' -ErrorAction SilentlyContinue) + @(Get-ChildItem -Path $d -Filter 'minutes_*.csv' -ErrorAction SilentlyContinue) | ForEach-Object { $_.FullName }) + @((Join-Path $d 'gaming-checks.csv'), (Join-Path $d 'incidents.csv'), (Join-Path $d 'incidents'))
        places  = @((Join-Path $d 'places.csv'), (Join-Path $d 'floorplan'))
        reports = @(@(Get-ChildItem -Path $d -Filter '*.txt' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) + @((Join-Path $d 'reports')))
    }
}
function Show-DeleteData {
    if ($sync.SpeedRunning) { [void](Show-Msg @((T 'acc.wait'), $AppTitle)); return }
    $f = New-Dialog ((T 'del.title') + '  ·  ' + $AppTitle) 560 430
    $card = New-Card $f; $card.SetBounds((S 12), (S 12), (S 536), (S 340))
    $l1 = New-Lbl $card (T 'del.title') $FontTitle $C.Ink; $l1.SetBounds((S 20), (S 14), (S 496), (S 32))
    $l2 = New-Lbl $card (T 'del.text') $FontDetail $C.Text; $l2.SetBounds((S 20), (S 50), (S 496), (S 60))
    $boxes = [ordered]@{}; $y = 116
    foreach ($k in 'speed', 'history', 'places', 'reports') {
        $ck = New-Object Windows.Forms.CheckBox; $ck.Text = T ('del.g.' + $k); $ck.Checked = ($k -ne 'reports'); $ck.BackColor = $C.White; $ck.ForeColor = $C.Ink; $ck.Font = $FontUi
        $ck.SetBounds((S 20), (S $y), (S 496), (S 26)); $card.Controls.Add($ck); $boxes[$k] = $ck; $y += 32
        $sub = New-Lbl $card (T ('del.g.' + $k + '.sub')) $FontSmall $C.Text; $sub.SetBounds((S 44), (S ($y - 6)), (S 470), (S 20)); $y += 18
    }
    $bCa = New-Button $f (T 'btn.cancel') 300 370 110 38 $false; $bCa.DialogResult = 'Cancel'; $f.CancelButton = $bCa
    $bDel = New-Button $f (T 'del.go') 420 370 128 38 $true
    $f.Tag = $boxes
    $bDel.Add_Click({
        $bx = $this.FindForm().Tag; $sel = @($bx.Keys | Where-Object { $bx[$_].Checked })
        if ($sel.Count -eq 0) { return }
        $a = Show-Msg @((T 'del.q'), $AppTitle, 'YesNo', 'Warning')
        if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
        try { Add-Type -AssemblyName Microsoft.VisualBasic } catch { }
        $groups = Get-DataGroups; $n = 0; $err = 0
        foreach ($k in $sel) {
            foreach ($path in @($groups[$k])) {
                if (-not $path -or -not (Test-Path -LiteralPath $path)) { continue }
                try {
                    if (Test-Path -LiteralPath $path -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin) }
                    else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin) }
                    $n++
                } catch { $err++ }
            }
        }
        $this.FindForm().DialogResult = 'OK'
        [void](Show-Msg @((TF 'del.done' $n $err), $AppTitle))
        # start fresh, so nothing of the deleted data stays in the program's memory
        $ui.Restart = $true; $ui.ForceClose = $true; $form.Close()
    })
    [void]$f.ShowDialog($form); $f.Dispose()
}
function Show-Plan {
    if ($ui.PlanForm -and -not $ui.PlanForm.IsDisposed) { $ui.PlanForm.Activate(); return }
    Load-Plan
    $f = New-Dialog ((T 'plan.title') + '  ·  ' + $AppTitle) 1040 700
    $f.MinimumSize = New-Object Drawing.Size((S 760), (S 520))
    $side = New-Card $f
    $l1 = New-Lbl $side (T 'plan.step1') $FontBold $C.Ink; $l1.SetBounds((S 14), (S 12), (S 212), (S 20))
    $bLoad = New-Button $side (T 'plan.load') 14 36 212 30 $false
    $bGrid = New-Button $side (T 'plan.grid') 14 70 212 30 $false
    $l2 = New-Lbl $side (T 'plan.step2') $FontBold $C.Ink; $l2.SetBounds((S 14), (S 114), (S 212), (S 38))
    $lst = New-Object Windows.Forms.ListBox; $lst.BorderStyle = 'None'; $lst.IntegralHeight = $false; $lst.AccessibleName = (T 'plan.step2')
    $lst.SetBounds((S 14), (S 154), (S 212), (S 170)); $side.Controls.Add($lst)
    $bDel = New-Button $side (T 'plan.remove') 14 330 212 28 $false
    $l3 = New-Lbl $side (T 'plan.step3') $FontBold $C.Ink; $l3.SetBounds((S 14), (S 372), (S 212), (S 20))
    $cbM = New-Object Windows.Forms.ComboBox; $cbM.DropDownStyle = 'DropDownList'
    foreach ($mk in $PlanMetrics) { [void]$cbM.Items.Add((T ('plan.m.' + $mk))) }
    $cbM.SelectedIndex = $plan.Metric
    $cbM.SetBounds((S 14), (S 396), (S 212), (S 24)); $side.Controls.Add($cbM)
    $ckH = New-Object Windows.Forms.CheckBox; $ckH.Text = T 'plan.heat'; $ckH.Checked = $true; $ckH.BackColor = $C.White
    $ckH.SetBounds((S 14), (S 426), (S 212), (S 22)); $side.Controls.Add($ckH)
    $bSave = New-Button $side (T 'plan.export') 14 456 212 30 $true
    $hint = New-Lbl $side (T 'plan.hint') $FontSmall $C.Text; $hint.SetBounds((S 14), (S 494), (S 212), (S 120))
    # without measured spots there is nothing to place: say so clearly and lead to "Empfang vergleichen"
    if ($Places.Count -eq 0) {
        $lst.Visible = $false; $bDel.Visible = $false; $l2.Text = T 'plan.step2.none'
        $nolbl = New-Lbl $side (T 'plan.none.text') $FontDetail $C.Text; $nolbl.SetBounds((S 14), (S 160), (S 212), (S 110))
        $bGo = New-Button $side (T 'plan.none.go') 14 276 212 38 $true
        $bGo.Add_Click({ Invoke-PlanGoMeasure })
    }
    $pb = New-PicBox $f
    $pb.Cursor = [Windows.Forms.Cursors]::Cross
    $f.Tag = @{ Side = $side; Pic = $pb; List = $lst; Metric = $cbM; HeatChk = $ckH }
    function Refresh-PlanList {
        $t = $ui.PlanForm.Tag
        $sel = $t.List.SelectedIndex
        $t.List.Items.Clear()
        foreach ($p in $Places) {
            $mark = '    '
            if ($plan.Pts.ContainsKey($p.Name)) { $mark = [string][char]0x2713 + '  ' }
            [void]$t.List.Items.Add($mark + $p.Name)
        }
        if ($Places.Count -eq 0) { [void]$t.List.Items.Add((T 'plan.noplaces')) }
        if ($sel -ge 0 -and $sel -lt $t.List.Items.Count) { $t.List.SelectedIndex = $sel }
    }
    function Redraw-Plan {
        $t = $ui.PlanForm.Tag
        if ($t.Pic.Width -lt 50 -or $t.Pic.Height -lt 50) { return }
        Set-PicImage $t.Pic (Render-Plan $t.Pic.Width $t.Pic.Height $t.Metric.SelectedIndex $t.HeatChk.Checked)
    }
    $ui.PlanRefresh = ${function:Refresh-PlanList}
    $ui.PlanRedraw = ${function:Redraw-Plan}
    $f.Tag.Lay = {
        param($frm)
        $t = $frm.Tag
        $cw = $frm.ClientSize.Width; $ch = $frm.ClientSize.Height
        if ($cw -lt 300 -or $ch -lt 300) { return }
        $t.Side.SetBounds((S 12), (S 12), (S 240), $ch - (S 24))
        $t.Pic.SetBounds((S 262), (S 12), $cw - (S 274), $ch - (S 24))
        & $ui.PlanRedraw
    }
    $f.Add_Resize({ & $this.Tag.Lay $this })
    $bLoad.Add_Click({
        $dlg = New-Object Windows.Forms.OpenFileDialog
        $dlg.Filter = (T 'plan.filter') + ' (*.png;*.jpg;*.jpeg;*.bmp;*.gif)|*.png;*.jpg;*.jpeg;*.bmp;*.gif'
        if ($dlg.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
            try {
                $src = [Drawing.Image]::FromFile($dlg.FileName)
                $q = [math]::Min(1.0, 1600.0 / [math]::Max($src.Width, $src.Height))
                $nb = New-Object Drawing.Bitmap ([int]($src.Width * $q)), ([int]($src.Height * $q))
                $gx = [Drawing.Graphics]::FromImage($nb)
                $gx.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $gx.Clear([Drawing.Color]::White)
                $gx.DrawImage($src, 0, 0, $nb.Width, $nb.Height); $gx.Dispose(); $src.Dispose()
                New-Item -ItemType Directory -Force -Path $plan.Dir | Out-Null
                $nb.Save((Join-Path $plan.Dir 'plan.png'), [Drawing.Imaging.ImageFormat]::Png)   # a copy stays on the stick
                if ($plan.Img) { $plan.Img.Dispose() }
                $plan.Img = $nb
                & $ui.PlanRedraw
            } catch { [void](Show-Msg @((TF 'plan.loaderr' $_.Exception.Message), $AppTitle)) }
        }
        $dlg.Dispose()
    })
    $bGrid.Add_Click({
        if ($plan.Img) {
            $a = (Show-Msg @((T 'plan.grid.q'), $AppTitle, 'YesNo', 'Question'))
            if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
            $plan.Img.Dispose(); $plan.Img = $null
            try { Remove-Item -LiteralPath (Join-Path $plan.Dir 'plan.png') -ErrorAction SilentlyContinue } catch { }
        }
        & $ui.PlanRedraw
    })
    $bDel.Add_Click({
        $i = $ui.PlanForm.Tag.List.SelectedIndex
        if ($i -ge 0 -and $i -lt $Places.Count) { Remove-PlanPoint $Places[$i].Name; & $ui.PlanRefresh; & $ui.PlanRedraw }
    })
    $cbM.Add_SelectedIndexChanged({ $plan.Metric = $this.SelectedIndex; & $ui.PlanRedraw })
    $ckH.Add_CheckedChanged({ & $ui.PlanRedraw })
    $bSave.Add_Click({
        try {
            New-Item -ItemType Directory -Force -Path $plan.Dir | Out-Null
            $w = 1600; $h = 1000
            if ($plan.Img) { $w = $plan.Img.Width; $h = $plan.Img.Height }
            $img = Render-Plan $w $h $ui.PlanForm.Tag.Metric.SelectedIndex $ui.PlanForm.Tag.HeatChk.Checked
            $out = Join-Path $plan.Dir ('heatmap_' + (Get-Date).ToString('yyyy-MM-dd_HHmm') + '.png')
            $img.Save($out, [Drawing.Imaging.ImageFormat]::Png); $img.Dispose()
            Start-Process explorer.exe ('/select,"' + $out + '"')
        } catch { [void](Show-Msg @($_.Exception.Message, $AppTitle)) }
    })
    $pb.Add_MouseClick({
        $t = $ui.PlanForm.Tag
        $i = $t.List.SelectedIndex
        if ($Places.Count -eq 0) { Invoke-PlanGoMeasure; return }
        if ($i -lt 0 -or $i -ge $Places.Count) { $t.List.SelectedIndex = 0; $i = 0 }
        $rc = Plan-Rect $this.Width $this.Height
        $x = ($_.X - $rc.X) / $rc.Width; $y = ($_.Y - $rc.Y) / $rc.Height
        if ($x -lt 0 -or $x -gt 1 -or $y -lt 0 -or $y -gt 1) { return }
        $plan.Pts[$Places[$i].Name] = @([double]$x, [double]$y)
        Save-PlanPoints
        if ($i + 1 -lt $Places.Count) { $t.List.SelectedIndex = $i + 1 }
        & $ui.PlanRefresh; & $ui.PlanRedraw
    })
    $ui.PlanForm = $f
    Refresh-PlanList
    if ($Places.Count -gt 0) { $lst.SelectedIndex = 0 }
    $f.Add_Shown({ & $this.Tag.Lay $this })
    $f.Show($form)
}

# ------------------------------------------------------------------ antenna alignment: big numbers, best value, faster updates
function Show-Align {
    if ($ui.AlignForm -and -not $ui.AlignForm.IsDisposed) { $ui.AlignForm.Activate(); return }
    $f = New-Dialog ((T 'align.title') + '  ·  ' + $AppTitle) 460 470
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 12), (S 12), (S 436), (S 386))
    $lNet = New-Lbl $card '' $FontCap $C.Text; $lNet.SetBounds((S 20), (S 14), (S 396), (S 18))
    $lSinr = New-Lbl $card '-' $FontHuge $C.Ink; $lSinr.SetBounds((S 16), (S 34), (S 260), (S 76))
    $lSinrU = New-Lbl $card (T 'align.sinr') $FontDetail $C.Text; $lSinrU.SetBounds((S 20), (S 110), (S 396), (S 18))
    $lRsrp = New-Lbl $card '-' $FontNum $C.Ink; $lRsrp.SetBounds((S 18), (S 134), (S 200), (S 44))
    $lRsrpU = New-Lbl $card (T 'align.rsrp') $FontDetail $C.Text; $lRsrpU.SetBounds((S 20), (S 178), (S 396), (S 18))
    $lTrend = New-Lbl $card '' $FontTitle $C.Text; $lTrend.SetBounds((S 290), (S 50), (S 126), (S 40)); $lTrend.TextAlign = 'MiddleRight'
    $bar = New-Bar $card; $bar.SetBounds((S 20), (S 206), (S 396), (S 10))
    $lBest = New-Lbl $card '' $FontRate $C.Ink; $lBest.SetBounds((S 20), (S 228), (S 396), (S 22))
    $lHow = New-Lbl $card (T 'align.how') $FontSmall $C.Text; $lHow.SetBounds((S 20), (S 258), (S 396), (S 120))
    $bReset = New-Button $f (T 'align.reset') 12 410 170 34 $false
    $ckTone = New-Object Windows.Forms.CheckBox; $ckTone.Text = T 'align.tone'; $ckTone.SetBounds((S 192), (S 416), (S 150), (S 24)); $f.Controls.Add($ckTone)
    $bClose = New-Button $f (T 'btn.close') 348 410 100 34 $false
    $f.Tag = @{ Net = $lNet; Sinr = $lSinr; Rsrp = $lRsrp; Trend = $lTrend; Bar = $bar; Best = $lBest; Hist = (New-Object System.Collections.Generic.List[double]); BestQ = $null; BestR = $null; BestT = $null }
    $bReset.Add_Click({ $t = $ui.AlignForm.Tag; $t.BestQ = $null; $t.BestR = $null; $t.Best.Text = ''; $t.Hist.Clear() })
    $ckTone.Add_CheckedChanged({ $sync.Tone = $this.Checked; $chkTone.Checked = $this.Checked })
    $bClose.Add_Click({ $ui.AlignForm.Close() })
    $f.Add_FormClosed({ $sync.IntervalMs = $IntervalMs; $sync.Tone = $chkTone.Checked })
    $sync.IntervalMs = 1000   # faster values while aligning
    $ui.AlignForm = $f
    $f.Show($form)
    Update-Align
}
function Update-Align {
    $f = $ui.AlignForm
    if (-not $f -or $f.IsDisposed -or -not $ui.Last) { return }
    $t = $f.Tag; $s = $ui.Last
    $q = $s.Sinr4; $p = $s.Rsrp4; $scv = $s.Sc4; $net = '4G'
    if ($null -ne $s.Sinr5 -or $null -ne $s.Rsrp5) { $q = $s.Sinr5; $p = $s.Rsrp5; $scv = $s.Sc5; $net = '5G' }
    $t.Net.Text = (TF 'align.net' $net) + $(if ($s.Band) { '  ·  ' + $s.Band } else { '' })
    $t.Sinr.Text = Show $q
    $t.Rsrp.Text = Show $p
    if ($null -ne $scv) { $r = Rate 'score' $scv; $t.Sinr.ForeColor = Rate-Color $r; $t.Bar.Tag.V = [double]$scv; $t.Bar.Tag.Col = $r[1] } else { $t.Bar.Tag.V = 0.0 }
    $t.Bar.Invalidate()
    if ($null -ne $q) {
        $t.Hist.Add([double]$q)
        while ($t.Hist.Count -gt 6) { $t.Hist.RemoveAt(0) }
        if ($t.Hist.Count -ge 4) {
            $a = ($t.Hist[0] + $t.Hist[1]) / 2; $b = ($t.Hist[$t.Hist.Count - 1] + $t.Hist[$t.Hist.Count - 2]) / 2
            if ($b - $a -ge 1.5) { $t.Trend.Text = [string][char]0x2191; $t.Trend.ForeColor = Dark $C.Best }
            elseif ($a - $b -ge 1.5) { $t.Trend.Text = [string][char]0x2193; $t.Trend.ForeColor = $C.Worst }
            else { $t.Trend.Text = [string][char]0x2192; $t.Trend.ForeColor = $C.Text }
        }
        if ($null -eq $t.BestQ -or $q -gt $t.BestQ) { $t.BestQ = $q; $t.BestR = $p; $t.BestT = Get-Date }
        $t.Best.Text = TF 'align.best' (Show $t.BestQ) (Show $t.BestR) $t.BestT.ToString('T', $Cul)
    }
}

# ------------------------------------------------------------------ cell information (band, cell, bandwidth ...)
$BandMHz = @{ B1 = 2100; B2 = 1900; B3 = 1800; B4 = 1700; B5 = 850; B7 = 2600; B8 = 900; B12 = 700; B13 = 700; B14 = 700; B17 = 700; B18 = 800; B19 = 800
              B20 = 800; B21 = 1500; B25 = 1900; B26 = 850; B28 = 700; B29 = 700; B30 = 2300; B32 = 1500; B34 = 2000; B38 = 2600; B39 = 1900; B40 = 2300
              B41 = 2500; B42 = 3500; B43 = 3700; B46 = 5200; B48 = 3600; B66 = 1700; B71 = 600
              n1 = 2100; n2 = 1900; n3 = 1800; n5 = 850; n7 = 2600; n8 = 900; n12 = 700; n20 = 800; n25 = 1900; n28 = 700; n38 = 2600; n40 = 2300
              n41 = 2500; n48 = 3600; n66 = 1700; n71 = 600; n75 = 1500; n77 = 3700; n78 = 3500; n79 = 4700; n257 = 28000; n258 = 26000; n260 = 39000; n261 = 28000 }
function Band-Info([string]$band) {
    $mhz = $null
    foreach ($k in $BandMHz.Keys) { if ($k -ceq $band) { $mhz = $BandMHz[$k] } }
    if ($null -eq $mhz) { return '' }
    $cls = 'band.mid'
    if ($mhz -lt 1000) { $cls = 'band.low' } elseif ($mhz -ge 20000) { $cls = 'band.mmw' } elseif ($mhz -ge 3000) { $cls = 'band.high' }
    $f = "$mhz MHz"
    if ($mhz -ge 20000) { $f = ([math]::Round($mhz / 1000.0)).ToString() + ' GHz' }
    return ($f + '  ·  ' + (T $cls))
}
$CellFields = @(
    @('band', 'LTE band', 'band'), @('nrband', '5G band', 'band'), @('pci', 'PCI (LTE)', 'pci'), @('nrpci', 'PCI (5G)', 'pci'),
    @('cell_id', 'Cell ID', 'id'), @('earfcn', 'EARFCN', 'arfcn'), @('nrearfcn', 'NR-ARFCN', 'arfcn'),
    @('dlbandwidth', 'Bandwidth DL (LTE)', 'bw'), @('ulbandwidth', 'Bandwidth UL (LTE)', 'bw'), @('nrdlbandwidth', 'Bandwidth DL (5G)', 'bw'), @('nrulbandwidth', 'Bandwidth UL (5G)', 'bw'),
    @('rsrp', 'RSRP (LTE)', 'rsrp'), @('nrrsrp', 'RSRP (5G)', 'rsrp'), @('rsrq', 'RSRQ (LTE)', 'rsrq'), @('nrrsrq', 'RSRQ (5G)', 'rsrq'),
    @('sinr', 'SINR (LTE)', 'sinr'), @('nrsinr', 'SINR (5G)', 'sinr'), @('rssi', 'RSSI', 'rssi'),
    @('txpower', 'TX power (LTE)', 'tx'), @('nrtxpower', 'TX power (5G)', 'tx'), @('cqi0', 'CQI (LTE)', 'cqi'), @('nrcqi0', 'CQI (5G)', 'cqi'),
    @('dl_mcs', 'MCS DL', 'mcs'), @('ul_mcs', 'MCS UL', 'mcs'), @('tac', 'TAC', 'tac'), @('lac', 'LAC', 'tac')
)
function Fill-Cell {
    $f = $ui.CellForm
    if (-not $f -or $f.IsDisposed) { return }
    $lv = $f.Tag.List
    $cell = $sync.Cell
    $lv.BeginUpdate()
    $lv.Items.Clear()
    $add = {
        param($a, $b, $d)
        $it = New-Object Windows.Forms.ListViewItem ([string]$a)
        [void]$it.SubItems.Add([string]$b)
        [void]$it.SubItems.Add([string]$d)
        [void]$lv.Items.Add($it)
    }
    if ($sync.Plmn) { & $add (T 'cell.operator') $sync.Plmn '' }
    if ($ui.Last) { & $add (T 'cell.network') $ui.Last.Net '' }
    if (-not $cell) {
        & $add (T 'cell.none') '' ''
    } else {
        $shown = @{}
        foreach ($fd in $CellFields) {
            $v = [string]$cell[$fd[0]]
            if (-not $v) { continue }
            $shown[$fd[0]] = 1
            $desc = T ('cell.d.' + $fd[2])
            if ($fd[2] -eq 'band') {
                $ca = @()
                foreach ($bm in [regex]::Matches($v, '\(([BbNn])(\d+)\)')) {
                    $bp = 'B'; if ($bm.Groups[1].Value -match '[Nn]') { $bp = 'n' }
                    $ca += ($bp + $bm.Groups[2].Value)
                }
                if ($ca.Count -gt 0) {
                    $v = $ca -join ' + '
                    if ($ca.Count -eq 1) { $bi = Band-Info $ca[0]; if ($bi) { $desc = $bi } }
                } else {
                    $bn = 'B' + ($v -replace '\D', '')
                    if ($fd[0] -eq 'nrband') { $bn = 'n' + ($v -replace '\D', '') }
                    $v = $bn
                    $bi = Band-Info $bn
                    if ($bi) { $desc = $bi }
                }
            }
            & $add $fd[1] $v $desc
        }
        foreach ($k in @($cell.Keys | Sort-Object)) {
            if ($shown.ContainsKey($k) -or -not $cell[$k]) { continue }
            & $add $k $cell[$k] ''
        }
    }
    $lv.EndUpdate()
}
function Show-Cell {
    if ($ui.CellForm -and -not $ui.CellForm.IsDisposed) { $ui.CellForm.Activate(); return }
    $f = New-Dialog ((T 'cell.title') + '  ·  ' + $AppTitle) 760 560
    $lb = New-Object Windows.Forms.Label; $lb.Text = T 'cell.intro'; $lb.ForeColor = $C.Text; $lb.UseMnemonic = $false
    $lb.SetBounds((S 12), (S 10), (S 736), (S 36)); $lb.Anchor = 'Top,Left,Right'; $f.Controls.Add($lb)
    $lv = New-Object Windows.Forms.ListView
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $false; $lv.HeaderStyle = 'Nonclickable'
    $lv.SetBounds((S 12), (S 50), (S 736), (S 498)); $lv.Anchor = 'Top,Bottom,Left,Right'
    [void]$lv.Columns.Add((T 'cell.col.name'), (S 170)); [void]$lv.Columns.Add((T 'cell.col.value'), (S 150)); [void]$lv.Columns.Add((T 'cell.col.desc'), (S 400))
    $f.Controls.Add($lv)
    $f.Tag = @{ List = $lv; Next = [datetime]::MinValue }
    $ui.CellForm = $f
    $f.Show($form)
    Fill-Cell
}

# ------------------------------------------------------------------ info window: help, requirements, privacy, your country, about
function Get-CountryText {
    $co = Get-Country
    $lines = @($co.Name, '')
    if ($co.Reg) { $lines += (TF 'country.reg' $co.Reg) + '   ' + $co.RegUrl }
    if ($co.Tool) {
        $lines += (TF 'country.tool' $co.Tool) + '   ' + $co.ToolUrl
        if ($co.Flags -match 'CERT') { $lines += (T 'country.cert') }
    } elseif ($co.Code -ne 'XX') { $lines += (T 'country.notool') }
    $lines += ''
    if ($co.Flags -match 'EU') { $lines += (T 'country.eu'); $lines += '' }
    if ($co.Flags -match 'NOTE') { $lines += (T ('country.note.' + $co.Code.ToLower())); $lines += '' }
    $lines += (T 'country.general')
    return ($lines -join "`n")
}
function Show-Info([int]$tab) {
    if ($ui.InfoForm -and -not $ui.InfoForm.IsDisposed) { $tg = $ui.InfoForm.Tag; if ($tg -is [PINGdBmUI.TabStrip]) { $tg.ShowPage($tab) } else { $tg.SelectedIndex = $tab }; $ui.InfoForm.Activate(); return }
    $f = New-Dialog ((T 'info.title') + '  ·  ' + $AppTitle) 760 600
    $tc = New-Object Windows.Forms.TabControl
    $tc.SetBounds((S 14), (S 62), (S 732), (S 482)); $tc.Anchor = 'Top,Bottom,Left,Right'
    if ($IsRtl) { $tc.RightToLeftLayout = $true }
    $about = (TF 'info.about' $AppVersion) + "`n`n" + (T 'info.license')
    if ($RepoUrl) { $about += "`n`n" + $RepoUrl }
    $pages = @(@((T 'info.tab.help'), (T 'info.help')), @((T 'info.tab.req'), (T 'info.req')), @((T 'info.tab.privacy'), (T 'info.privacy')),
               @((T 'info.tab.country'), (Get-CountryText)), @((T 'info.tab.about'), $about))
    foreach ($pg in $pages) {
        $tp = New-Object Windows.Forms.TabPage ($pg[0])
        $tp.BackColor = $C.White
        $rt = New-Object Windows.Forms.RichTextBox
        $rt.Dock = 'Fill'; $rt.ReadOnly = $true; $rt.BorderStyle = 'None'; $rt.BackColor = $C.White; $rt.DetectUrls = $true
        $rt.Font = $FontBig; $rt.Text = $pg[1]
        if ($IsRtl) { $rt.RightToLeft = [Windows.Forms.RightToLeft]::Yes }
        $rt.Add_LinkClicked({ Open-Url $_.LinkText })
        $pad = New-Object Windows.Forms.Panel; $pad.Dock = 'Fill'; $pad.Padding = New-Object Windows.Forms.Padding((S 20), (S 16), (S 8), (S 8)); $pad.BackColor = $C.White
        $pad.Controls.Add($rt); $tp.Controls.Add($pad)
        $tc.TabPages.Add($tp)
    }
    $f.Controls.Add($tc)
    # page switch like the bar of the main window instead of grey Windows tabs
    if ($GlutOk) {
        $strip = [PINGdBmUI.TabStrip]::For($tc); $strip.SelectedWord = T 'acc.selected'; $strip.AccessibleName = T 'info.title'
        $strip.SetBounds((S 14), (S 8), (S 732), (S 48)); $strip.Anchor = 'Top,Left,Right'; $f.Controls.Add($strip)
        $strip.Add_FocusItemChanged({ if (-not (Use-Reader)) { Say $this.FocusedName } })
        $strip.Add_SelectedChanged({ if ($cfg.Speak -eq '1' -and -not (Use-Reader)) { $pp = $this.PagePanels[$this.Selected]; Say ($pp.AccessibleName + '. ' + $pp.Controls[0].Controls[0].Text) } })
    } else { $tc.SetBounds((S 10), (S 10), (S 740), (S 538)) }
    $b1 = New-Button $f (T 'menu.settings') 14 556 170 36 $false; $b1.Anchor = 'Bottom,Left'
    $b2 = New-Button $f (T 'btn.close') 626 556 120 36 $true; $b2.Anchor = 'Bottom,Right'
    $b1.Add_Click({ $ui.InfoForm.Close(); Invoke-Tool 'settings' })
    $b2.Add_Click({ $ui.InfoForm.Close() })
    if ($GlutOk) { $strip.ShowPage($tab); $f.Tag = $strip } else { $tc.SelectedIndex = $tab; $f.Tag = $tc }
    $ui.InfoForm = $f
    $f.Show($form)
}

# ------------------------------------------------------------------ test report for GitHub (no personal data: no IMEI, no phone number, no cell ID, no WLAN name)
function Get-WinVersion {
    try {
        $k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $name = [string]$k.ProductName
        if ([int]$k.CurrentBuild -ge 22000) { $name = $name -replace 'Windows 10', 'Windows 11' }
        return ($name + ' ' + [string]$k.DisplayVersion + ' (build ' + [string]$k.CurrentBuild + ')')
    } catch { return [Environment]::OSVersion.VersionString }
}
function Build-TesterReport {
    $sb = New-Object Text.StringBuilder
    $co = Get-Country
    [void]$sb.AppendLine('### PINGdBm test report')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('| | |')
    [void]$sb.AppendLine('|---|---|')
    [void]$sb.AppendLine("| App version | $AppVersion |")
    [void]$sb.AppendLine("| Windows | $(Get-WinVersion) |")
    [void]$sb.AppendLine("| PowerShell | $($PSVersionTable.PSVersion) |")
    [void]$sb.AppendLine("| Language / country | $($cfg.Lang) / $($co.Code) |")
    [void]$sb.AppendLine("| Router (selected) | $($RouterModels[$cmbModel.SelectedIndex].Name) |")
    $di = $sync.DevInfo
    if ($di) { [void]$sb.AppendLine("| Router (reported) | $($di.DeviceName) - hardware $($di.Hardware) - firmware $($di.Software) - web UI $($di.WebUi) |") }
    $lm = $sync.LoginMethod
    if (-not $lm) { $lm = 'no login needed / not logged in' }
    [void]$sb.AppendLine("| Login | $lm |")
    $s = $ui.Last
    if ($s) { [void]$sb.AppendLine("| Signal values | 5G: $(if ($null -ne $s.Rsrp5) { 'yes' } else { 'no' }) - 4G: $(if ($null -ne $s.Rsrp4) { 'yes' } else { 'no' }) - band $($s.Band) |") }
    if ($sync.Cell) { [void]$sb.AppendLine("| Signal fields | $((@($sync.Cell.Keys | Sort-Object) -join ', ')) |") }
    $api = @()
    foreach ($k in @($sync.ApiOk.Keys | Sort-Object)) { $api += "$k = $($sync.ApiOk[$k])" }
    if ($api.Count) { [void]$sb.AppendLine("| Interfaces | $($api -join '; ') |") }
    $r = Protect-SpeedSummary $ui.LastSpeed
    if ($r) { [void]$sb.AppendLine("| Last speed test | down $($r.Down) / up $($r.Up) Mbit/s - ping $($r.Ping) ms - under load $($r.PingDown)/$($r.PingUp) ms - grade $(Get-BloatGrade $r) - servers $($r.ServerDown) / $($r.ServerUp) $(if ($r.Error) { '- error: ' + $r.Error }) |") }
    [void]$sb.AppendLine("| Outages (24 h) | $($Events.Count) |")
    if ($ui.LastDoctor.Count) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('**Problem check**')
        [void]$sb.AppendLine('```')
        $first = $true
        foreach ($d in $ui.LastDoctor) {
            if ($first) { $first = $false; continue }   # first line contains the WLAN name -> left out
            $line = "[$($d.L)] $($d.T)"
            $line = [regex]::Replace($line, '\b(?!(10|127|192\.168|172\.(1[6-9]|2\d|3[01]))\.)(\d{1,3}\.){3}\d{1,3}\b', 'x.x.x.x')
            [void]$sb.AppendLine($line)
        }
        [void]$sb.AppendLine('```')
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('**What worked / what did not (please add):**')
    [void]$sb.AppendLine('- ')
    return $sb.ToString()
}
function Show-Tester {
    $txt = Build-TesterReport
    $f = New-Dialog ((T 'tester.title') + '  ·  ' + $AppTitle) 760 580
    $lb = New-Object Windows.Forms.Label; $lb.Text = T 'tester.intro'; $lb.ForeColor = $C.Text; $lb.UseMnemonic = $false
    $lb.SetBounds((S 12), (S 10), (S 736), (S 52)); $f.Controls.Add($lb)
    $tb = New-Object Windows.Forms.TextBox; $tb.Multiline = $true; $tb.ScrollBars = 'Both'; $tb.WordWrap = $false; $tb.ReadOnly = $true
    $tb.Font = New-Object Drawing.Font('Consolas', 9); $tb.Text = $txt.Replace("`n", "`r`n").Replace("`r`r", "`r")
    $tb.SetBounds((S 12), (S 66), (S 736), (S 460)); $f.Controls.Add($tb)
    $b1 = New-Button $f (T 'tester.copy') 12 536 170 34 $true
    $b2 = New-Button $f (T 'tester.save') 190 536 170 34 $false
    $b3 = New-Button $f (T 'tester.github') 368 536 200 34 $false
    $b4 = New-Button $f (T 'btn.close') 638 536 110 34 $false
    $b3.Enabled = [bool]$RepoUrl
    if (-not $RepoUrl) { $tips.SetToolTip($b3, (T 'tester.norepo')) }
    $f.Tag = $txt
    $b1.Add_Click({ try { [Windows.Forms.Clipboard]::SetText($this.FindForm().Tag); $this.Text = T 'tester.copied' } catch { } })
    $b2.Add_Click({
        try {
            $out = Join-Path $ui.LogDir ('tester-report_' + (Get-Date).ToString('yyyy-MM-dd_HHmm') + '.md')
            [IO.File]::WriteAllText($out, $this.FindForm().Tag, (New-Object Text.UTF8Encoding($false)))
            Start-Process explorer.exe ('/select,"' + $out + '"')
        } catch { [void](Show-Msg @($_.Exception.Message, $AppTitle)) }
    })
    $b3.Add_Click({
        try { [Windows.Forms.Clipboard]::SetText($this.FindForm().Tag) } catch { }
        Open-Url ($RepoUrl + '/issues/new?template=router-test.yml')
    })
    $b4.Add_Click({ $this.FindForm().Close() })
    [void]$f.ShowDialog($form)
    $f.Dispose()
}

# ------------------------------------------------------------------ PDF report (pages are drawn as pictures and packed into a PDF - no extra software needed)
# PDF writer: each page is a sharp picture plus an invisible text layer on top (like a scanned and recognised document):
# Ctrl+F, selecting, copying (phone numbers, values) and screen readers work. Text positions come in layout units of 150 dpi.
function Pdf-Str([string]$s) {
    $enc = [Text.Encoding]::GetEncoding(1252, (New-Object Text.EncoderReplacementFallback('?')), (New-Object Text.DecoderReplacementFallback('?')))
    $sb = New-Object Text.StringBuilder; [void]$sb.Append('(')
    foreach ($b in $enc.GetBytes($s)) {
        if ($b -eq 40 -or $b -eq 41 -or $b -eq 92) { [void]$sb.Append('\').Append([char]$b) }
        elseif ($b -lt 32 -or $b -gt 126) { [void]$sb.Append('\').Append([Convert]::ToString([int]$b, 8).PadLeft(3, '0')) }
        else { [void]$sb.Append([char]$b) }
    }
    [void]$sb.Append(')'); return $sb.ToString()
}
function Get-PdfTextLayer($items) {
    if (-not $items) { return '' }
    $k = 72.0 / 150.0; $sb = New-Object Text.StringBuilder
    [void]$sb.Append("BT 3 Tr`n")
    foreach ($it in $items) {
        $txt = ([string]$it.S) -replace "`r", ''
        if (-not $txt.Trim()) { continue }
        $fs = [math]::Max(4.0, [double]$it.H * $k / 1.18); $lh = [double]$it.H
        $maxCh = [int][math]::Max(8, [double]$it.W * $k / ($fs * 0.5))
        $y = [double]$it.Y; $lines = New-Object System.Collections.Generic.List[string]
        foreach ($para in $txt.Split("`n")) {
            $cur = ''
            foreach ($wd in $para.Split(' ')) { if ($cur.Length -gt 0 -and ($cur.Length + 1 + $wd.Length) -gt $maxCh) { $lines.Add($cur); $cur = $wd } elseif ($cur.Length -gt 0) { $cur += ' ' + $wd } else { $cur = $wd } }
            $lines.Add($cur)
        }
        foreach ($ln in $lines) {
            if ($ln.Trim()) {
                $px = ([double]$it.X * $k).ToString('0.##', $Inv); $py = (842.0 - ($y + $lh * 0.8) * $k).ToString('0.##', $Inv)
                [void]$sb.Append('/F1 ' + $fs.ToString('0.##', $Inv) + ' Tf 1 0 0 1 ' + $px + ' ' + $py + ' Tm ' + (Pdf-Str $ln) + " Tj`n")
            }
            $y += $lh
        }
    }
    [void]$sb.Append("ET")
    return $sb.ToString()
}
function Write-ImagePdf($pages, [string]$path, [string]$title = '') {
    $ms = New-Object IO.MemoryStream
    $offsets = New-Object System.Collections.Generic.List[long]
    $put = { param([string]$s) $b = [Text.Encoding]::ASCII.GetBytes($s); $ms.Write($b, 0, $b.Length) }
    & $put "%PDF-1.4`n%"
    $bin = [byte[]](0xE2, 0xE3, 0xCF, 0xD3, 0x0A); $ms.Write($bin, 0, $bin.Length)
    $n = $pages.Count
    if (-not $title) { $title = T 'rep.title' }
    $pdfLang = [string]$cfg.Lang; if (-not $pdfLang) { $pdfLang = 'de' }
    $offsets.Add($ms.Position); & $put ("1 0 obj`n<< /Type /Catalog /Pages 2 0 R /Lang " + (Pdf-Str $pdfLang) + " /ViewerPreferences << /DisplayDocTitle true >> >>`nendobj`n")
    $kids = (@(0..($n - 1) | ForEach-Object { [string](5 + 3 * $_) + ' 0 R' })) -join ' '
    $offsets.Add($ms.Position); & $put "2 0 obj`n<< /Type /Pages /Kids [$kids] /Count $n >>`nendobj`n"
    $offsets.Add($ms.Position); & $put "3 0 obj`n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>`nendobj`n"
    $offsets.Add($ms.Position); & $put ("4 0 obj`n<< /Title " + (Pdf-Str $title) + " /Creator " + (Pdf-Str ($AppTitle + ' ' + $AppVersion)) + " /Producer (PINGdBm) /CreationDate (D:" + (Get-Date).ToString('yyyyMMddHHmmss') + ") >>`nendobj`n")
    for ($i = 0; $i -lt $n; $i++) {
        $pg = $pages[$i]; $po = 5 + 3 * $i
        $offsets.Add($ms.Position); & $put "$po 0 obj`n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /XObject << /Im$i $($po + 1) 0 R >> /Font << /F1 3 0 R >> >> /Contents $($po + 2) 0 R >>`nendobj`n"
        $offsets.Add($ms.Position); & $put "$($po + 1) 0 obj`n<< /Type /XObject /Subtype /Image /Width $($pg.W) /Height $($pg.H) /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length $($pg.Jpg.Length) >>`nstream`n"
        $ms.Write($pg.Jpg, 0, $pg.Jpg.Length)
        & $put "`nendstream`nendobj`n"
        $content = "q 595 0 0 842 0 0 cm /Im$i Do Q`n" + (Get-PdfTextLayer $pg.Txt)
        $offsets.Add($ms.Position); & $put "$($po + 2) 0 obj`n<< /Length $($content.Length) >>`nstream`n$content`nendstream`nendobj`n"
    }
    $xref = $ms.Position
    $total = $offsets.Count + 1
    & $put "xref`n0 $total`n0000000000 65535 f `n"
    foreach ($o in $offsets) { & $put ($o.ToString('0000000000') + " 00000 n `n") }
    & $put "trailer`n<< /Size $total /Root 1 0 R /Info 4 0 R >>`nstartxref`n$xref`n%%EOF`n"
    [IO.File]::WriteAllBytes($path, $ms.ToArray())
}
# the same report as a web page: real text and tables, charts as pictures - searchable, copyable, readable by screen readers
function Html-Esc([string]$s) { return [Net.WebUtility]::HtmlEncode($s) -replace "`r?`n", '<br>' }
function Write-HtmlReport($blocks, [string]$path, [string]$title) {
    $htmLang = [string]$cfg.Lang; if (-not $htmLang) { $htmLang = 'de' }
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append("<!DOCTYPE html>`n<html lang=""$htmLang""><head><meta charset=""utf-8""><meta name=""viewport"" content=""width=device-width,initial-scale=1""><title>" + (Html-Esc $title) + "</title>`n")
    [void]$sb.Append('<style>body{font:15px/1.5 "Segoe UI",system-ui,sans-serif;color:#1c1612;background:#fbf6f1;margin:0}main{max-width:980px;margin:0 auto;padding:32px 28px;background:#fff}h1{font-size:26px;margin:0 0 4px}h2{font-size:18px;margin:32px 0 10px;padding-left:12px;border-left:5px solid #c2410c}p.small{color:#64584f;font-size:13px}table{border-collapse:collapse;width:100%;margin:8px 0 16px}th,td{text-align:left;padding:6px 10px;border-bottom:1px solid #ece4dc;vertical-align:top}thead th{background:#faf6f1;font-size:12px;text-transform:uppercase;color:#64584f}table.kv th{width:32%;font-weight:normal;color:#64584f}img{max-width:100%;height:auto;border-radius:10px;border:1px solid #ece4dc}.tiles{display:flex;gap:12px;flex-wrap:wrap}.tile{flex:1 1 180px;background:#faf6f1;border-radius:12px;padding:12px 14px}.tile b{display:block;font-size:22px}.box{background:#faf6f1;border-left:5px solid #c2410c;border-radius:10px;padding:12px 16px;margin-top:24px}</style></head><body><main>' + "`n")
    foreach ($b in $blocks) {
        switch ($b.K) {
            'h1'   { [void]$sb.Append('<h1>' + (Html-Esc $b.S) + "</h1>`n") }
            'h2'   { [void]$sb.Append('<h2>' + (Html-Esc $b.S) + "</h2>`n") }
            'p'    { [void]$sb.Append('<p>' + (Html-Esc $b.S) + "</p>`n") }
            'small'{ [void]$sb.Append('<p class="small">' + (Html-Esc $b.S) + "</p>`n") }
            'box'  { [void]$sb.Append('<div class="box"><p><b>' + (Html-Esc $b.S) + '</b></p><p>' + (Html-Esc $b.T) + "</p></div>`n") }
            'kv'   { [void]$sb.Append('<table class="kv">'); foreach ($r in $b.Rows) { [void]$sb.Append('<tr><th scope="row">' + (Html-Esc $r[0]) + '</th><td>' + (Html-Esc $r[1]) + '</td></tr>') }; [void]$sb.Append("</table>`n") }
            'tiles'{ [void]$sb.Append('<div class="tiles">'); foreach ($r in $b.Rows) { [void]$sb.Append('<div class="tile">' + (Html-Esc $r[0]) + '<b>' + (Html-Esc $r[1]) + '</b></div>') }; [void]$sb.Append("</div>`n") }
            'table'{
                [void]$sb.Append('<table><thead><tr>'); foreach ($h in $b.Head) { [void]$sb.Append('<th scope="col">' + (Html-Esc ([string]$h)) + '</th>') }; [void]$sb.Append('</tr></thead><tbody>')
                foreach ($r in $b.Rows) { [void]$sb.Append('<tr>'); foreach ($c0 in $r) { [void]$sb.Append('<td>' + (Html-Esc ([string]$c0)) + '</td>') }; [void]$sb.Append('</tr>') }
                [void]$sb.Append("</tbody></table>`n")
            }
            'img'  { [void]$sb.Append('<p><img alt="' + [Net.WebUtility]::HtmlEncode([string]$b.Alt) + '" src="data:image/jpeg;base64,' + $b.Data + """></p>`n") }
        }
    }
    [void]$sb.Append("</main></body></html>`n")
    [IO.File]::WriteAllText($path, $sb.ToString(), (New-Object Text.UTF8Encoding($false)))
}
function Get-HtmlImage($bmp, [int]$maxW = 1600) {
    $w = [math]::Min($maxW, $bmp.Width); $h = [int]($bmp.Height * $w / $bmp.Width)
    $sm = New-Object Drawing.Bitmap $w, $h; $gg = [Drawing.Graphics]::FromImage($sm); $gg.InterpolationMode = 'HighQualityBicubic'; $gg.Clear([Drawing.Color]::White); $gg.DrawImage($bmp, 0, 0, $w, $h); $gg.Dispose()
    $data = [Convert]::ToBase64String((To-Jpeg $sm)); $sm.Dispose(); return $data
}
function To-Jpeg($bmp) {
    $ms = New-Object IO.MemoryStream
    $enc = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
    $ep = New-Object Drawing.Imaging.EncoderParameters 1
    $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]94)
    $bmp.Save($ms, $enc, $ep)
    return ,$ms.ToArray()
}
# printing always uses the light look (white paper), also when the program is dark: colours, brushes and pens are switched
# for the time of the report and restored afterwards
function Enter-PrintTheme {
    $st = @{ Dark = $false; TD = $script:ThemeDark; C = @{}; Br = @() }
    foreach ($k in @($C.Keys)) { $st.C[$k] = $C[$k] }
    if ($GlutOk) { $st.Dark = [PINGdBmUI.Glut]::Dark; [PINGdBmUI.Glut]::Dark = $false; $script:ThemeDark = $false; Set-Palette }
    try {
        $st.Br = @($BrText.Color, $BrSub.Color, $BrWhite.Color, $BrLabelBg.Color, $PenGrid.Color, $PenMark.Color, $PenPill.Color, $PenCard.Color)
        $BrText.Color = $C.Ink; $BrSub.Color = $C.Text; $BrWhite.Color = $C.White; $BrLabelBg.Color = [Drawing.Color]::FromArgb(235, $C.White)
        $PenGrid.Color = $C.Grid; $PenMark.Color = $C.Mark; $PenPill.Color = $C.Border; $PenCard.Color = $C.Line
    } catch { }
    return $st
}
function Exit-PrintTheme($st) {
    if ($GlutOk) { [PINGdBmUI.Glut]::Dark = $st.Dark }
    $script:ThemeDark = $st.TD
    foreach ($k in @($st.C.Keys)) { $C[$k] = $st.C[$k] }
    try {
        $BrText.Color = $st.Br[0]; $BrSub.Color = $st.Br[1]; $BrWhite.Color = $st.Br[2]; $BrLabelBg.Color = $st.Br[3]
        $PenGrid.Color = $st.Br[4]; $PenMark.Color = $st.Br[5]; $PenPill.Color = $st.Br[6]; $PenCard.Color = $st.Br[7]
    } catch { }
}
function Build-Report([string]$path) {
    # layout in units of 150 dpi (A4 = 1240 x 1754), drawn twice as fine (300 dpi) - sharp text and charts
    $PW = 1240; $PH = 1754; $M = 90.0; $K = 2
    $oldSc = $Sc; $oldDpi = $Dpi
    $script:Sc = 300.0 / 96.0; $script:Dpi = 300.0      # charts are rendered at print resolution
    $pt = Enter-PrintTheme
    $pages = New-Object System.Collections.Generic.List[object]
    $fT  = New-Font $FFHd 20 $HdStyle; $fH = New-Font $FFHd 12 $HdStyle; $fN = New-Font $FF 9; $fS = New-Font $FF 8; $fB = New-Font $FFHd 9 $HdStyle; $fV = New-Font $FFNum 18; $fCap = New-Font $FFHd 7 $HdStyle
    $acc = $(if ($GlutOk) { [PINGdBmUI.Glut]::Accent } else { [Drawing.Color]::FromArgb(249, 115, 22) })
    $brAcc = New-Object Drawing.SolidBrush $acc
    $brSoft = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(250, 246, 241))
    $brZebra = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(252, 249, 246))
    $penRule = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(232, 224, 216)), ([single]1.5)
    $bottom = $PH - $M - 70
    try {
        $newPage = {
            $bmp = New-Object Drawing.Bitmap ($PW * $K), ($PH * $K)
            $bmp.SetResolution(150, 150)
            $g = [Drawing.Graphics]::FromImage($bmp)
            $g.ScaleTransform($K, $K)
            $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::AntiAliasGridFit
            $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $g.Clear([Drawing.Color]::White)
            $g.FillRectangle($brAcc, 0, 0, $PW, 10)
            return @{ B = $bmp; G = $g; Y = $M; Txt = (New-Object System.Collections.ArrayList) }
        }
        # invisible text layer (PDF) and the same content as a web page (HTML)
        $html = New-Object System.Collections.ArrayList
        $rec = { param([string]$s, $font, [double]$x, [double]$y, [double]$w) if ($s) { [void]$doc.Pg.Txt.Add(@{ S = $s; X = $x; Y = $y; H = $doc.Pg.G.MeasureString('Ag', $font).Height; W = $w }) } }
        # the document flows over as many pages as needed
        $doc = @{ Pg = (& $newPage) }
        $need = {
            param([double]$h)
            if ($doc.Pg.Y + $h -gt $bottom) {
                $pages.Add($doc.Pg); $doc.Pg = & $newPage
                $doc.Pg.G.DrawString(((T 'rep.title') + '  ·  ' + (Get-Date).ToString('d', $Cul)), $fS, $BrSub, [single]$M, [single]($M - 50))
                & $rec ((T 'rep.title') + '  ·  ' + (Get-Date).ToString('d', $Cul)) $fS $M ($M - 50) ($PW - 2 * $M)
            }
        }
        $text = {
            param([string]$s, $font, $brush, [double]$x, [double]$w)
            $sz = $doc.Pg.G.MeasureString($s, $font, [int]$w); & $need ($sz.Height + 4)
            & $rec $s $font $x $doc.Pg.Y $w
            if (-not $doc.NoHtml) { [void]$html.Add(@{ K = $(if ($font -eq $fS) { 'small' } else { 'p' }); S = $s }) }
            $doc.Pg.G.DrawString($s, $font, $brush, [Drawing.RectangleF]::new([single]$x, [single]$doc.Pg.Y, [single]$w, [single]($sz.Height + 2)))
            $doc.Pg.Y += $sz.Height
        }
        $section = {
            param([string]$s, [double]$keep)
            $doc.LastSection = $s
            & $need (52 + $keep)
            $doc.Pg.Y += 8
            $doc.Pg.G.FillRectangle($brAcc, [single]$M, [single]($doc.Pg.Y + 6), [single]6, [single]26)
            $doc.Pg.G.DrawString($s, $fH, $BrText, [single]($M + 16), [single]$doc.Pg.Y)
            & $rec $s $fH ($M + 16) $doc.Pg.Y ($PW - 2 * $M); [void]$html.Add(@{ K = 'h2'; S = $s })
            $doc.Pg.Y += 44
        }
        $image = {
            param($img, [double]$w, [double]$h)
            & $need ($h + 20)
            $cp = Round-Path $M $doc.Pg.Y $w $h 14; $doc.Pg.G.SetClip($cp)
            $doc.Pg.G.DrawImage($img, [single]$M, [single]$doc.Pg.Y, [single]$w, [single]$h)
            $doc.Pg.G.ResetClip(); $cp.Dispose(); $doc.Pg.Y += $h + 20
            try { [void]$html.Add(@{ K = 'img'; Alt = $doc.LastSection; Data = (Get-HtmlImage $img) }) } catch { }
        }
        $table = {
            param($head, $rows, $widths)
            $drawHead = {
                $hp = Round-Path $M $doc.Pg.Y ($PW - 2 * $M) 40 10; $doc.Pg.G.FillPath($brSoft, $hp); $hp.Dispose()
                $x = $M; for ($i = 0; $i -lt $head.Count; $i++) { $doc.Pg.G.DrawString(([string]$head[$i]).ToUpperInvariant(), $fCap, $BrSub, [single]($x + 10), [single]($doc.Pg.Y + 12)); & $rec ([string]$head[$i]) $fCap ($x + 10) ($doc.Pg.Y + 12) $widths[$i]; $x += $widths[$i] }
                $doc.Pg.Y += 44
            }
            & $need 120; & $drawHead
            [void]$html.Add(@{ K = 'table'; Head = $head; Rows = $rows })
            $ri = 0
            foreach ($row in $rows) {
                if ($doc.Pg.Y + 34 -gt $bottom) { & $need 1000; & $drawHead }   # continue the table on the next page, with its heading
                if ($ri % 2 -eq 1) { $doc.Pg.G.FillRectangle($brZebra, [single]$M, [single]($doc.Pg.Y - 2), [single]($PW - 2 * $M), [single]34) }
                $x = $M
                for ($i = 0; $i -lt $row.Count; $i++) { $doc.Pg.G.DrawString([string]$row[$i], $fN, $BrText, [Drawing.RectangleF]::new([single]($x + 10), [single]($doc.Pg.Y + 4), [single]($widths[$i] - 12), [single]28)); & $rec ([string]$row[$i]) $fN ($x + 10) ($doc.Pg.Y + 4) ($widths[$i] - 12); $x += $widths[$i] }
                $doc.Pg.Y += 34; $ri++
            }
            $doc.Pg.G.DrawLine($penRule, [single]$M, [single]$doc.Pg.Y, [single]($PW - $M), [single]$doc.Pg.Y)
            $doc.Pg.Y += 16
        }
        $co = Get-Country
        $now = Get-Date
        # ---------- header
        $g1 = $doc.Pg.G
        $ic = $null
        try { $ipf = Join-Path $AssetDir 'icon.png'; if (Test-Path $ipf) { $ic = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($ipf)))) } } catch { }
        if (-not $ic) { $ic = New-AppBitmap 192 }
        $g1.DrawImage($ic, [single]$M, [single]($M - 10), [single]96, [single]96); $ic.Dispose()
        $g1.DrawString((T 'rep.title'), $fT, $BrText, [single]($M + 116), [single]($M - 4))
        $crTxt = (TF 'rep.created' $now.ToString('F', $Cul)) + '   ·   ' + $AppTitle + ' ' + $AppVersion
        $g1.DrawString($crTxt, $fN, $BrSub, [single]($M + 118), [single]($M + 50))
        & $rec (T 'rep.title') $fT ($M + 116) ($M - 4) ($PW - 2 * $M - 116); & $rec $crTxt $fN ($M + 118) ($M + 50) ($PW - 2 * $M - 118)
        [void]$html.Add(@{ K = 'h1'; S = (T 'rep.title') }); [void]$html.Add(@{ K = 'small'; S = $crTxt })
        $doc.Pg.Y = $M + 116
        $g1.DrawLine($penRule, [single]$M, [single]$doc.Pg.Y, [single]($PW - $M), [single]$doc.Pg.Y); $doc.Pg.Y += 18
        $tariffTxt = (Show (Tarif-Down)) + ' / ' + (Show (Tarif-Up)) + ' Mbit/s' + $(if ($cfg.Setup -ne '1') { '   ' + (T 'rep.tariff.default') } else { '' })
        $rmName = ([string]$RouterModels[$cmbModel.SelectedIndex].Name) -replace '^.*\|\s*', ''
        if ($cfg.RouterName) { $rmName = [string]$cfg.RouterName + '  (' + $rmName + ')' }
        $info = @(@((T 'rep.country'), $co.Name), @((T 'rep.router'), $rmName), @((T 'rep.tariff'), $tariffTxt))
        if ($cfg.Isp) { $info += ,@((T 'set.isp').TrimEnd(':'), [string]$cfg.Isp) }
        try { $lt = Get-LinkType; if ($lt) { $info += ,@((T 'ask.d.link'), $lt) } } catch { }
        if ($sync.Plmn) { $info += ,@((T 'cell.operator'), $sync.Plmn) }
        [void]$html.Add(@{ K = 'kv'; Rows = $info })
        foreach ($row in $info) {
            $g1.DrawString([string]$row[0], $fN, $BrSub, [single]$M, [single]$doc.Pg.Y)
            $g1.DrawString([string]$row[1], $fB, $BrText, [single]($M + 300), [single]$doc.Pg.Y)
            & $rec ([string]$row[0]) $fN $M $doc.Pg.Y 290; & $rec ([string]$row[1]) $fB ($M + 300) $doc.Pg.Y ($PW - 2 * $M - 300)
            $doc.Pg.Y += 32
        }
        $doc.Pg.Y += 16
        # ---------- summary tiles (over everything measured in the last 24 hours)
        $n = 0; $lossN = 0; $s5 = 0.0; $n5 = 0; $s4 = 0.0; $n4 = 0; $sp = 0.0; $np = 0; $firstT = $null
        foreach ($mn in $Minutes) {
            $n++
            if ($null -eq $firstT) { $firstT = $mn.Time }
            if ($mn.Loss) { $lossN++ }
            if ($null -ne $mn.Sc5) { $s5 += $mn.Sc5; $n5++ }
            if ($null -ne $mn.Sc4) { $s4 += $mn.Sc4; $n4++ }
            if ($null -ne $mn.Ping) { $sp += $mn.Ping; $np++ }
        }
        $up = '-'; if ($n) { $up = ([math]::Round(100.0 * ($n - $lossN) / $n, 1)).ToString('0.#', $Cul) + ' %' }
        $a5 = '-'; if ($n5) { $a5 = [string][int]($s5 / $n5) }
        $a4 = '-'; if ($n4) { $a4 = [string][int]($s4 / $n4) }
        $ap = '-'; if ($np) { $ap = [string][int]($sp / $np) + ' ms' }
        $lastSp = $ui.LastSpeed; $dl = '-'; if ($lastSp -and $null -ne $lastSp.Down) { $dl = (Format-Speed $lastSp.Down) }
        $tiles = @(@((T 'rep.avail'), $up), @((T 'rep.events'), [string]$Events.Count), @((T 'rep.ping'), $ap), @((T 'rep.lastdown'), $dl))
        if ($n5 -or $n4) { $tiles[3] = @((T 'rep.sig'), ($a5 + ' / ' + $a4)) }
        $tw = ($PW - 2 * $M - 3 * 20) / 4
        [void]$html.Add(@{ K = 'tiles'; Rows = $tiles })
        for ($i = 0; $i -lt 4; $i++) {
            $x = $M + $i * ($tw + 20)
            $rp = Round-Path $x $doc.Pg.Y $tw 128 16; $g1.FillPath($brSoft, $rp); $rp.Dispose()
            $g1.FillRectangle($brAcc, [single]($x + 18), [single]($doc.Pg.Y + 18), [single]28, [single]4)
            $g1.DrawString(([string]$tiles[$i][0]).ToUpperInvariant(), $fCap, $BrSub, [Drawing.RectangleF]::new([single]($x + 18), [single]($doc.Pg.Y + 30), [single]($tw - 30), [single]40))
            $g1.DrawString([string]$tiles[$i][1], $fV, $BrText, [single]($x + 16), [single]($doc.Pg.Y + 66))
            & $rec ([string]$tiles[$i][0]) $fCap ($x + 18) ($doc.Pg.Y + 30) ($tw - 30); & $rec ([string]$tiles[$i][1]) $fV ($x + 16) ($doc.Pg.Y + 66) ($tw - 30)
        }
        $doc.Pg.Y += 148
        $period = '-'
        if ($firstT) { $period = $firstT.ToString('g', $Cul) + ' - ' + $now.ToString('g', $Cul) }
        & $text (TF 'rep.period' $period $n) $fS $BrSub $M ($PW - 2 * $M)
        # ---------- history chart: the time that was really measured
        $span = 0.0; if ($firstT) { $span = ($now - $firstT).TotalMinutes }
        $ri0 = $(if ($span -le 5) { 0 } elseif ($span -le 30) { 1 } elseif ($span -le 120) { 2 } elseif ($span -le 720) { 3 } else { 4 })
        & $section ((T 'rep.chart.short') + '  ·  ' + [string]$Ranges[$ri0].Name) 520
        $cw0 = [int]($PW - 2 * $M); $ch0 = 500
        $ch = Render-Chart ($cw0 * $K) ($ch0 * $K) $ri0 $true; & $image $ch $cw0 $ch0; $ch.Dispose()
        # ---------- speed tests: the last ones on page 1, all of the last 30 days further below
        $allSp = @($SpeedHist | Where-Object { $null -ne $_.Down } | Sort-Object -Property Time -Descending)
        $spRow = { param($s) $pl = $null; foreach ($v in @($s.PingDown, $s.PingUp)) { if ($null -ne $v -and ($null -eq $pl -or $v -gt $pl)) { $pl = $v } }; ,@($s.Time.ToString('g', $Cul), (T ('rep.type.' + $s.Type)), (Show $s.Down), (Show $s.Up), (Show $s.Ping), (Show $pl), [string]$s.Grade) }
        $spHead = @((T 'rep.col.time'), (T 'rep.col.type'), 'Down Mbit/s', 'Up Mbit/s', 'Ping ms', (T 'rep.col.load'), (T 'rep.col.grade'))
        $spW = @(220, 200, 150, 130, 110, 150, 100)
        & $section (T 'rep.speed') 160
        if ($allSp.Count -eq 0) { & $text (T 'rep.nospeed') $fN $BrSub $M ($PW - 2 * $M) }
        else {
            # overview of all tests: average, range, how often below the plan
            $dn = @($allSp | ForEach-Object { [double]$_.Down }); $ups = @($allSp | Where-Object { $null -ne $_.Up } | ForEach-Object { [double]$_.Up })
            $dst = $dn | Measure-Object -Average -Minimum -Maximum
            $below = @($dn | Where-Object { $_ -lt (Tarif-Down) * 0.5 }).Count
            $sumTxt = TF 'rep.speed.sum' $allSp.Count (Format-Speed $dst.Average) (Format-Speed $dst.Minimum) (Format-Speed $dst.Maximum) $below
            if ($ups.Count) { $ust = $ups | Measure-Object -Average; $sumTxt += '  ' + (TF 'rep.speed.sumup' (Format-Speed $ust.Average)) }
            & $text $sumTxt $fN $BrText $M ($PW - 2 * $M); $doc.Pg.Y += 10
            $rows = @(); foreach ($s0 in @($allSp | Select-Object -First 40)) { $rows += ,(& $spRow $s0) }
            & $table $spHead $rows $spW
        }
        # ---------- stress test
        $stl = @(Get-RecentSteps 1)
        if ($stl.Count -gt 0) {
            $sr = $stl[0]
            $srT = ''; try { if ($sr.Time) { $srT = '  ·  ' + ([datetime]$sr.Time).ToString('g', $Cul) } } catch { }
            & $section ((T 'steps.title') + $srT) 420
            $dummy = New-Object Windows.Forms.Panel; $dummy.Size = New-Object Drawing.Size(($cw0 * $K), (360 * $K))
            $sb = New-Object Drawing.Bitmap ($cw0 * $K), (360 * $K); $sb.SetResolution(300, 300); $sg = [Drawing.Graphics]::FromImage($sb)
            try { Draw-StepsChart $dummy $sg $sr $null } catch { }
            $sg.Dispose(); $dummy.Dispose()
            & $image $sb $cw0 360; $sb.Dispose()
            & $text ((@(Get-StepsVerdict $sr)) -join "`n") $fN $BrText $M ($PW - 2 * $M); $doc.Pg.Y += 10
        }
        # ---------- daily profile (once there is data from several hours)
        $pd = Get-ProfileData
        $hoursWith = @($pd.Hours | Where-Object { $null -ne $_.Ping }).Count
        if ($hoursWith -ge 2) {
            & $section (T 'prof.title') 540
            & $text ((Profile-Summary $pd) -replace "`n", '   ') $fS $BrSub $M ($PW - 2 * $M); $doc.Pg.Y += 8
            $pimg = Render-Profile ($cw0 * $K) (480 * $K) $pd; & $image $pimg $cw0 480; $pimg.Dispose()
        }
        # ---------- measured spots and floor plan
        if ($Places.Count -gt 0) {
            & $section (T 'rep.places') 160
            $rows = @()
            foreach ($e in @($Places | Sort-Object -Property @{ Expression = { Place-Score $_ } } -Descending)) {
                $sc100 = Place-Score100 $e; $scTxt = '-'; if ($null -ne $sc100) { $scTxt = [string][int]$sc100 }
                $rows += ,@($e.Name, (Show $e.Sc5), (Show $e.Sc4), (Show $e.Down), (Show $e.Up), (Show $e.Ping), $scTxt)
            }
            & $table @((T 'rep.col.place'), '5G', '4G', 'Down Mbit/s', 'Up Mbit/s', 'Ping ms', (T 'rep.col.score')) $rows @(330, 100, 100, 150, 140, 120, 120)
            Load-Plan
            if ($plan.Pts.Count -gt 0) {
                & $section (T 'plan.title') 520
                $pimg = Render-Plan ($cw0 * $K) (500 * $K) 0 $true; & $image $pimg $cw0 500; $pimg.Dispose()
            }
        }
        # ---------- incidents ("it just stuttered"), up to 30
        if (-not $ui.Incidents) { try { Load-Incidents } catch { } }
        if ($ui.Incidents -and $ui.Incidents.Count -gt 0) {
            & $section (T 'inc.title') 160
            $rows = @(); foreach ($ir in @($ui.Incidents | Select-Object -First 30)) { $rows += ,@($ir.Time.ToString('g', $Cul), (T ('inc.short.' + $ir.Code)), $(if ($null -ne $ir.Peak) { [string][int]$ir.Peak } else { '-' }), $(if ($null -ne $ir.GwPeak) { [string][int]$ir.GwPeak } else { '-' }), [string]$ir.Lost) }
            & $table @((T 'rep.col.time'), (T 'inc.col.verdict'), (T 'inc.col.peak'), (T 'inc.col.gw'), (T 'inc.col.lost')) $rows @(220, 400, 150, 150, 140)
        }
        # ---------- outages (up to 60)
        & $section (T 'rep.evlist') 120
        $rows = @()
        for ($i = $Events.Count - 1; $i -ge [math]::Max(0, $Events.Count - 60); $i--) {
            $ev = $Events[$i]
            $rows += ,@($ev.Start.ToString('g', $Cul), (Fmt-Dur (($ev.End - $ev.Start).TotalSeconds + 2)), (Problem-Text $ev.Kind), [string]$ev.Cause)
        }
        if ($rows.Count -eq 0) { & $text (T 'ev.none') $fN $BrSub $M ($PW - 2 * $M) }
        else { & $table @((T 'rep.col.time'), (T 'rep.col.dur'), (T 'rep.col.kind'), (T 'rep.col.cause')) $rows @(220, 130, 300, 410) }
        # ---------- official measurement and rights: a box exactly as high as its text
        $ctx = (Get-CountryText) -replace "`n`n", "`n"
        $bwid = $PW - 2 * $M - 56
        $h1 = $doc.Pg.G.MeasureString((T 'rep.official'), $fB, [int]$bwid).Height; $h2 = $doc.Pg.G.MeasureString($ctx, $fS, [int]$bwid).Height
        $boxH = 28 + $h1 + 8 + $h2 + 28
        & $need ($boxH + 20); $doc.Pg.Y += 10
        $bx = Round-Path $M $doc.Pg.Y ($PW - 2 * $M) $boxH 16; $doc.Pg.G.FillPath($brSoft, $bx); $bx.Dispose()
        $doc.Pg.G.FillRectangle($brAcc, [single]$M, [single]($doc.Pg.Y + 18), [single]6, [single]($boxH - 36))
        $doc.Pg.Y += 28
        $doc.NoHtml = $true
        & $text (T 'rep.official') $fB $BrText ($M + 28) $bwid
        $doc.Pg.Y += 8
        & $text $ctx $fS $BrSub ($M + 28) $bwid
        $doc.NoHtml = $false; [void]$html.Add(@{ K = 'box'; S = (T 'rep.official'); T = $ctx })
        $pages.Add($doc.Pg)
        # ---------- footers + JPEG
        $out = @()
        for ($i = 0; $i -lt $pages.Count; $i++) {
            $pg = $pages[$i]
            $pg.G.DrawLine($penRule, [single]$M, [single]($PH - 72), [single]($PW - $M), [single]($PH - 72))
            $pg.G.DrawString((T 'rep.disclaimer'), $fS, $BrSub, [single]$M, [single]($PH - 62))
            $pgt = TF 'rep.page' ($i + 1) $pages.Count; $pgw = $pg.G.MeasureString($pgt, $fS).Width
            $pg.G.DrawString($pgt, $fS, $BrSub, [single]($PW - $M - $pgw), [single]($PH - 62))
            $doc.Pg = $pg; & $rec (T 'rep.disclaimer') $fS $M ($PH - 62) ($PW - 2 * $M - $pgw - 20); & $rec $pgt $fS ($PW - $M - $pgw) ($PH - 62) ($pgw + 10)
            $pg.G.Dispose()
            $out += @{ W = $PW * $K; H = $PH * $K; Jpg = (To-Jpeg $pg.B); Txt = $pg.Txt }
            $pg.B.Dispose()
        }
        Write-ImagePdf $out $path (T 'rep.title')
        [void]$html.Add(@{ K = 'small'; S = (T 'rep.disclaimer') })
        try { Write-HtmlReport $html ([IO.Path]::ChangeExtension($path, 'html')) (T 'rep.title') } catch { }
    } finally {
        Exit-PrintTheme $pt
        $script:Sc = $oldSc; $script:Dpi = $oldDpi
        foreach ($fo in @($fT, $fH, $fN, $fS, $fB, $fV, $fCap, $brAcc, $brSoft, $brZebra, $penRule)) { try { $fo.Dispose() } catch { } }
    }
}
function Make-Report {
    $dir = Join-Path $ui.LogDir 'reports'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $path = Join-Path $dir ('report_' + (Get-Date).ToString('yyyy-MM-dd_HHmm') + '.pdf')
    $form.Cursor = [Windows.Forms.Cursors]::WaitCursor
    try { Build-Report $path } finally { $form.Cursor = [Windows.Forms.Cursors]::Default; Draw-Chart }
    try { Start-Process $path } catch { Start-Process explorer.exe ('/select,"' + $path + '"') }
    if (Test-Path ([IO.Path]::ChangeExtension($path, 'html'))) { Toast-Info (T 'rep.html.done') }
}

# ------------------------------------------------------------------ notification when the internet goes down / comes back
function Init-Tray {
    try {
        $ni = New-Object Windows.Forms.NotifyIcon
        if ($AppIcon) { $ni.Icon = $AppIcon } else { $ni.Icon = [Drawing.SystemIcons]::Information }
        $ni.Text = $AppTitle
        $ni.Visible = $true
        $ni.Add_MouseClick({ Restore-MainView })
        $ui.Tray = $ni
    } catch { }
}
function Send-Note([string]$title, [string]$text, [string]$kind) {
    if ($cfg.Notify -eq '0' -or -not $ui.Tray) { return }
    try { $ui.Tray.ShowBalloonTip(8000, $title, $text, [Windows.Forms.ToolTipIcon]$kind) } catch { }
}
function Update-Outage($s, $ev) {
    if ($ev -and $ev.Kind -like 'down_*' -and -not $ui.OutageOpen) {
        $ui.OutageOpen = $ev
        Send-Note (T 'note.down.title') (TF 'note.down' $ev.Start.ToString('T', $Cul) (Problem-Text $ev.Kind)) 'Warning'
    } elseif ($ui.OutageOpen -and -not $s.Loss) {
        $dur = ($s.Time - $ui.OutageOpen.Start).TotalSeconds
        $ui.OutageOpen = $null
        Send-Note (T 'note.back.title') (TF 'note.back' (Fmt-Dur $dur)) 'Info'
    }
}

function Invoke-Tool([string]$k) {
    try {
        if     ($k -eq 'compact')  { Show-CompactView }
        elseif ($k -eq 'profile')  { Show-Profile }
        elseif ($k -eq 'long')     { Show-LongRun }
        elseif ($k -eq 'steps')    { Start-LoadSteps }
        elseif ($k -eq 'compare')  { Show-Compare $ui.LastSpeed }
        elseif ($k -eq 'plan')     { Show-Plan }
        elseif ($k -eq 'align')    { Show-Align }
        elseif ($k -eq 'cell')     { Show-Cell }
        elseif ($k -eq 'pdf')      { Make-Report }
        elseif ($k -eq 'tester')   { Show-Tester }
        elseif ($k -eq 'mark')     { Mark-Incident 'manual' }
        elseif ($k -eq 'incidents') { Show-Incidents }
        elseif ($k -eq 'results')  { Open-ResultDir }
        elseif ($k -eq 'delete')   { Show-DeleteData }
        elseif ($k -eq 'pro')      { Show-ProTools }
        elseif ($k -eq 'donate')   { if ($DonateUrl) { Open-Url $DonateUrl } }
        elseif ($k -eq 'uninstall') { Invoke-Uninstall }
        elseif ($k -eq 'folder')   { if (Test-Path $ui.LogDir) { Start-Process explorer.exe ('"' + $ui.LogDir + '"') } else { [void](Show-Msg @((T 'err.folder'), $AppTitle)) } }
        elseif ($k -eq 'info')     { Show-Info 0 }
        elseif ($k -eq 'settings') {
            $ui.ThemeWant = $null; $ui.AccentWant = $null
            $res = Show-Settings $false
            if ($null -ne $ui.ThemeWant -or $null -ne $ui.AccentWant) {
                $tw0 = $(if ($null -ne $ui.ThemeWant) { [bool]$ui.ThemeWant } else { [bool]$ThemeDark }); $aw0 = $(if ($null -ne $ui.AccentWant) { [int]$ui.AccentWant } else { -1 })
                Set-ThemeLive $tw0 $aw0; $ui.ThemeWant = $null; $ui.AccentWant = $null
            }
            if ($res -eq 'restart') {
                $a = (Show-Msg @((T 'set.restart.q'), $AppTitle, 'YesNo', 'Question'))
                if ($a -eq [Windows.Forms.DialogResult]::Yes) { $ui.Restart = $true; $form.Close() }
            } elseif ($res -eq 'ok') { Apply-Settings }
        }
    } catch {
        [void](Show-Msg @(((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')'), $AppTitle, 'OK', 'Warning'))
    }
}

# ------------------------------------------------------------------ resize: everything grows with the window
function Update-Layout {
    $cw = $dash.ClientSize.Width; $ch = $dash.ClientSize.Height
    if ($cw -le 0 -or $ch -le 0) { return }
    $m = S 12; $rightW = S 304; $gap = S 10
    # row 1 (label widths depend on the language)
    $btnInfo.SetBounds(($cw - $m - (S 30)), (S 7), (S 30), (S 27))
    $btnSettings.SetBounds(($btnInfo.Left - (S 36)), (S 7), (S 30), (S 27))
    # settings and help are already in the bar at the top right: no second pair here
    $btnInfo.Visible = (-not $GlutOk); $btnSettings.Visible = (-not $GlutOk)
    $rowRight = $(if ($GlutOk) { $cw - $m } else { $btnSettings.Left })
    $x = $m
    $lblModel.Location = New-Object Drawing.Point($x, (S 12)); $x += $lblModel.PreferredWidth + (S 4)
    $cmbModel.SetBounds($x, (S 8), (S 232), (S 24)); $x += (S 242)
    $lblIp.Location = New-Object Drawing.Point($x, (S 12)); $x += $lblIp.PreferredWidth + (S 2)
    $txtIp.SetBounds($x, (S 9), (S 100), (S 24)); $x += (S 110)
    # the router password only for Huawei and ZTE: otherwise the three parts are not shown at all
    $pwNeed = [bool]$txtPw.Enabled; $lblPw.Visible = $true; $txtPw.Visible = $pwNeed; $chkRemember.Visible = $pwNeed
    $lblPw.Text = $(if ($pwNeed) { T 'lbl.password' } else { T 'lbl.pw.none' })
    $tips.SetToolTip($lblPw, $(if ($pwNeed) { '' } else { T 'lbl.pw.none.tip' }))
    if (-not $pwNeed) { $lblPw.Location = New-Object Drawing.Point($x, (S 12)); $x += $lblPw.PreferredWidth + (S 10) }
    if ($pwNeed) {
        $lblPw.Location = New-Object Drawing.Point($x, (S 12)); $x += $lblPw.PreferredWidth + (S 6)
        $txtPw.SetBounds($x, (S 9), (S 120), (S 24)); $x += (S 132)
        $chkRemember.Location = New-Object Drawing.Point($x, (S 10)); $x += $chkRemember.PreferredSize.Width + (S 4)
    }
    $bw = [int][math]::Max([double](S 90), [double]($btnConnect.PreferredSize.Width + (S 16)))
    $bw = [int][math]::Min([double]$bw, [double]([math]::Max([double](S 60), [double]($rowRight - $x - (S 8)))))
    $btnConnect.SetBounds($x, (S 7), $bw, (S 27))
    # row 2
    $btnCompact.Visible = $false   # the mini view has its own symbol at the top right
    $chkAwake.Location = New-Object Drawing.Point(($cw - $m - $chkAwake.PreferredSize.Width), (S 38))
    $chkTop.Location = New-Object Drawing.Point(($chkAwake.Left - $chkTop.PreferredSize.Width - (S 10)), (S 38))
    $statusLeft=$m
    $lblStatus.SetBounds($statusLeft, (S 40), [int][math]::Max(50.0, [double]($chkTop.Left - $statusLeft - (S 10))), (S 18))
    # tiles: location | 5G and 4G side by side | ping | data rate
    $avail = $cw - 2 * $m - 3 * $gap
    $ws = @([int]($avail * 0.21), [int]($avail * 0.41), [int]($avail * 0.18))
    $ws += ($avail - $ws[0] - $ws[1] - $ws[2])
    $tiles = @($tAll, $tNet, $tPing, $tData)
    $x = $m; $th = S 128
    for ($k = 0; $k -lt $tiles.Count; $k++) {
        $tiles[$k].Panel.SetBounds($x, (S 64), $ws[$k], $th)
        Layout-Tile $tiles[$k] $ws[$k] $th
        $x += $ws[$k] + $gap
    }
    # toolbar
    $ty = S 204
    $x = $m
    $cmbRange.SetBounds($x, ($ty + (S 2)), (S 170), (S 24)); $x += (S 178)
    $chkSimple.Location = New-Object Drawing.Point($x, ($ty + (S 4))); $x += $chkSimple.PreferredSize.Width + (S 6)
    $btnFind.SetBounds(($cw-$m-$rightW),$ty,$rightW,(S 40))
    # Werkzeuge and Problem-Check up in the toolbar row (left of "Empfang vergleichen"); the legend alone at the bottom of the right column.
    # If the window is too narrow for the row, Problem-Check moves down next to the legend.
    $bh2 = S 36; $tw = S 150; $xr = $btnFind.Left - (S 12) - $tw
    $btnTools.SetBounds($xr, ($ty + (S 2)), $tw, $bh2)
    $checkUp = ($xr - (S 10) - $tw -ge $chkSimple.Right + (S 16))
    # with the drawn look the tools are a card in the right column (Problem-Check is its first button)
    if ($GlutOk) { $btnTools.Visible = $false; $btnCheck.Visible = $false; $checkUp = $true; try { Layout-ToolCard } catch { } }
    $btnLegend.SetBounds(($cw - $m - $rightW), ($ch - $m - $bh2), $rightW, $bh2)
    if ($checkUp) { $btnCheck.SetBounds(($xr - (S 10) - $tw), ($ty + (S 2)), $tw, $bh2) }
    else { $btnCheck.SetBounds(($cw - $m - $rightW), ($btnLegend.Top - (S 8) - $bh2), $rightW, $bh2); $btnLegend.BringToFront() }
    $flow.Location = New-Object Drawing.Point(($cw - $m - $rightW), ($ty+(S 48)))
    $flowEnd = $(if ($checkUp) { $btnLegend.Top } else { $btnCheck.Top })
    $flow.Size = New-Object Drawing.Size($rightW, [int][math]::Max([double](S 120), [double]($flowEnd - $ty - (S 48) - (S 12))))
    $pw = [int][math]::Max([double](S 200), [double]($cw - 2 * $m - $gap - $rightW))
    $phh = [int][math]::Max([double](S 200), [double]($ch - (S 240) - $m))
    $pic.Location = New-Object Drawing.Point($m, (S 240))
    $pic.Size = New-Object Drawing.Size($pw, $phh)
    $pnlLegend.Location = New-Object Drawing.Point(($pic.Right - $pnlLegend.Width - (S 14)), ($pic.Top + (S 40)))
    $btnTools.BringToFront(); $btnCheck.BringToFront(); $btnLegend.BringToFront()
    Draw-Chart
}

function Update-AutoSchedule {
    $iv = [int](Get-Num $cfg.AutoMin 0)
    if ($iv -le 0) { $ui.NextAutoTest = [datetime]::MaxValue }
    else { $ui.NextAutoTest = (Get-Date).AddMinutes([math]::Min(2.0, [double]$iv)) }   # first automatic test soon
}
function Apply-Settings {
    $idx = Get-ModelIdx $cfg.RouterModel
    if ($idx -ne $cmbModel.SelectedIndex) { $cmbModel.SelectedIndex = $idx }
    if ($cfg.RouterIp -and $txtIp.Text -ne $cfg.RouterIp) { $txtIp.Text = $cfg.RouterIp; $btnConnect.PerformClick() }
    $numTarif.Value = [decimal][math]::Round((Tarif-Down))
    Set-GaugeScale; if ($homeView) { $homeView.Invalidate() }
    if ($ui.PwChanged) { $ui.PwChanged = $false; $btnConnect.PerformClick() }   # password entered in the settings
    Update-AutoSchedule
    $ui.CardsDirty = $true
    Update-SpeedUi
}
function Restart-App {
    $al = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $PSCommandPath + '"'), '-NoSplash')
    if ($Demo) { $al += '-Demo' }
    $ps = Join-Path $PSHOME 'powershell.exe'
    # without a console window (Windows Terminal ignores -WindowStyle Hidden)
    try { Start-Process -FilePath 'conhost.exe' -ArgumentList (@('--headless', ('"' + $ps + '"')) + $al) -WindowStyle Hidden }
    catch { Start-Process -FilePath $ps -ArgumentList $al }
}


# ------------------------------------------------------------------ new main view (Glut look): navigation bar, start page with speed gauge
# The previous window content (signal tiles, chart, place finder, speed card) moves into $dash; it is shown for "Platz finden", "Verlauf" and "Diagnose".
$dash = New-Object Windows.Forms.Panel; $dash.Dock = 'Fill'; $dash.BackColor = $C.Bg
foreach ($ctl in @($form.Controls)) { $dash.Controls.Add($ctl) }
$form.Controls.Add($dash)
$nav = $null; $homeView = $null
if ($GlutOk) {
    Mark-Start 'nav'
    $nav = New-Object PINGdBmUI.NavBar; $nav.Dock = 'Top'; $nav.Height = S 64
    $nav.Items = [string[]]@((T 'nav.measure'), (T 'nav.place'), (T 'nav.history'), (T 'nav.extras'))
    $nav.SettingsTip = T 'menu.settings'; $nav.HelpTip = T 'menu.info'; $nav.CompactTip = T 'nav.compact.tip'
    $nav.ThemeTip = $(if ($ThemeDark) { T 'nav.theme.light' } else { T 'nav.theme.dark' }); $nav.AccessTip = T 'nav.access.tip'; $nav.AccessOn = ($cfg.Speak -eq '1' -or $cfg.BigText -eq '1')
    $nav.AccessibleName = 'PINGdBm'; $nav.SelectedWord = T 'acc.selected'
    # a screen reader is running and nothing was chosen yet: announcements on - they go to the screen reader, no second voice
    if ($cfg.SpeakSet -ne '1' -and $cfg.Speak -ne '1' -and [PINGdBmUI.Glut]::ScreenReaderActive()) { $cfg.Speak = '1' }
    # keyboard users with the Windows voice hear the button they move to (arrow keys)
    $nav.Add_FocusItemChanged({ if ($ui.HelpMode) { Show-HelpFor $this.FocusedId } elseif (-not (Use-Reader)) { Say $this.FocusedName } })
    $homeView = New-Object PINGdBmUI.HomeView; $homeView.Dock = 'Fill'; $homeView.AccessibleName = 'PINGdBm Speedtest'; $homeView.AccessibleDescription = (T 'acc.keys'); $homeView.Add_FocusItemChanged({ if ($ui.HelpMode) { Show-HelpFor $this.FocusedId } elseif (-not (Use-Reader)) { Say $this.FocusedName } }); $homeView.DecimalSep = $Cul.NumberFormat.NumberDecimalSeparator
    $trust = @((T 'home.trust1'), (T 'home.trust2'), (T 'home.trust3'), (T 'home.trust4'))
    $coT = Get-Country; if ($coT -and [string]$coT.Code -eq 'DE') { $trust += (T 'home.trust5') }   # only where the official map exists
    if ($DonateUrl) { $ui.DonateIdx = $trust.Count; $trust += (T 'home.donate') }
    $homeView.Trust = [string[]]$trust
    $form.Controls.Add($nav); $form.Controls.Add($homeView)
    $dash.BringToFront(); $homeView.BringToFront()
    $dash.Visible = $false
    $nav.Add_ActionClicked({ param($s, $e) Invoke-NavAction $e.Id })
    $homeView.Add_ActionClicked({ param($s, $e) Invoke-HomeAction $e.Id })
}
# window size: large enough for the new look, but never larger than the screen
$wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.ClientSize = New-Object Drawing.Size([int][math]::Min((S 1280), $wa.Width * 0.94), [int][math]::Min((S 800), $wa.Height * 0.92))
$form.MinimumSize = New-Object Drawing.Size([int][math]::Min((S 1000), $wa.Width * 0.9), [int][math]::Min((S 700), $wa.Height * 0.9))

function Set-NavPage([int]$i) {
    if (-not $GlutOk) { if ($i -eq 3) { Show-PcTools }; return }
    # Extras (Gaming-Check and PC tools) open their own window; afterwards the bar marks the page that is still shown
    if ($i -eq 3) {
        Show-PcTools
        $nav.Selected = [int]$ui.NavPage; $nav.Invalidate(); return
    }
    $ui.NavPage = $i
    $nav.Selected = $i; $nav.Invalidate()
    $ui.HomeActive = ($i -eq 0)
    if ($i -eq 0) { $dash.Visible = $false; $homeView.Visible = $true; $homeView.BringToFront(); if ($ui.Splash) { $ui.Splash.BringToFront() } else { [void]$homeView.Focus() }; Update-Home; return }
    $homeView.Visible = $false; $dash.Visible = $true; $dash.BringToFront(); if ($ui.Splash) { $ui.Splash.BringToFront() }; Update-Layout
    if ($i -eq 1 -and -not $pnlFind.Visible) { $btnFind.PerformClick() }
    if ($i -eq 2 -and $pnlFind.Visible) { $btnEndFind.PerformClick() }
}
function Invoke-NavAction([string]$id) {
    if ($id -eq 'help') { Set-HelpMode (-not $ui.HelpMode); return }
    # help mode: pointing explains, a click still does what the button says
    if ($id -like 'nav*') { Set-NavPage ([int]$id.Substring(3)); return }
    if ($id -eq 'settings') { Invoke-Tool 'settings' }
    elseif ($id -eq 'theme') { Toggle-Theme }
    elseif ($id -eq 'access') { Show-AccessMenu }
    elseif ($id -eq 'compact') { Show-CompactView }
    elseif ($id -eq 'status') { Show-Check }
}
function Invoke-HomeAction([string]$id) {
    if ($id -eq 'start' -or $id -eq 'again') {
        if (-not $sync.SpeedRunning) { $homeView.ResetGauge(); $ui.HomeDownAvg = $null; $ui.HomeStarted = Get-Date; $ui.HomeShowResult = $true; $ui.HomeCancelled = $false; [void](Invoke-ManualSpeedTest) }
    }
    elseif ($id -eq 'cancel') { $sync.SpeedCancel = $true }
    elseif ($id -eq 'details' -or $id -like 'tile*') { Show-SpeedDetails }
    elseif ($id -eq 'long') { Show-LongRun; Update-Home }
    elseif ($id -eq 'steps') { if ((Get-RecentSteps 1).Count -gt 0) { Show-Analysis 'steps' } else { Start-LoadSteps } }
    elseif ($id -eq 'profile') { Invoke-Tool 'settings' }
    elseif ($id -eq 'notice') { Run-Setup; Update-Home }
    elseif ($id -eq 'trust3') {
        $co = Get-Country; $u = 'https://www.breitbandmessung.de'
        if ($co -and $co.ToolUrl) { $u = $co.ToolUrl } elseif ($co -and $co.RegUrl) { $u = $co.RegUrl }
        Open-Url $u
    }
    elseif ($null -ne $ui.DonateIdx -and $id -eq ('trust' + $ui.DonateIdx)) { Open-Url $DonateUrl }
    elseif ($id -eq 'trust4') {
        # official maps of the Federal Network Agency (fixed line and mobile); you enter your place there yourself – no location leaves PINGdBm
        Open-Url 'https://www.gigabitgrundbuch.bund.de/breitbandmessung-karten'
    }
    Update-Home
}

# ---- numbers for the start page
function Fmt-Rate($v) {
    if ($null -eq $v) { return @('–', 'Mbit/s') }
    $d = [double]$v
    if ($d -lt 1) { $k = $d * 1000; return @(($k.ToString($(if ($k -ge 100) { '0' } else { '0.0' }), $Cul)), 'kbit/s') }
    return @(($d.ToString($(if ($d -ge 100) { '0' } elseif ($d -ge 10) { '0.0' } else { '0.00' }), $Cul)), 'Mbit/s')
}
# 10th and 90th percentile of the measured 250 ms values: "mostly between X and Y"
function Get-Spread($values) {
    $v = @($values | Where-Object { $null -ne $_ } | Sort-Object)
    if ($v.Count -lt 4) { return $null }
    return @($v[[int][math]::Floor(($v.Count - 1) * 0.1)], $v[[int][math]::Ceiling(($v.Count - 1) * 0.9)])
}
# use cases (own, documented rules; see docs\FAQ.md): 0 very good, 1 good, 2 limited, 3 weak
function Get-UseLevels($r) {
    $down = $r.Down; $up = $r.Up; $ping = $r.Ping; $jit = $r.Jitter; $loss = $r.Loss
    $loaded = $null; foreach ($v in @($r.PingDown, $r.PingUp)) { if ($null -ne $v -and ($null -eq $loaded -or $v -gt $loaded)) { $loaded = $v } }
    $inc = 0.0; if ($null -ne $loaded -and $null -ne $ping) { $inc = [math]::Max(0.0, [double]$loaded - [double]$ping) }
    if ($null -eq $jit) { $jit = 0.0 }; if ($null -eq $loss) { $loss = 0.0 }
    $st = 3; if ($null -ne $down) { if ($down -ge 25) { $st = 0 } elseif ($down -ge 10) { $st = 1 } elseif ($down -ge 5) { $st = 2 } }
    if ($loss -gt 2 -and $st -lt 3) { $st++ }
    $lat = $loaded; if ($null -eq $lat) { $lat = $ping }; if ($null -eq $lat) { $lat = 999 }
    $vc = 3
    if ($null -ne $down -and $null -ne $up) {
        if ($down -ge 10 -and $up -ge 5 -and $lat -le 100 -and $jit -le 30 -and $loss -lt 1) { $vc = 0 }
        elseif ($down -ge 4 -and $up -ge 2 -and $lat -le 150 -and $loss -lt 2) { $vc = 1 }
        elseif ($up -ge 1) { $vc = 2 }
    }
    $gm = 3
    if ($null -ne $ping) {
        if ($ping -le 30 -and $inc -le 30 -and $jit -le 10 -and $loss -lt 0.5) { $gm = 0 }
        elseif ($ping -le 60 -and $inc -le 80 -and $jit -le 20 -and $loss -lt 1) { $gm = 1 }
        elseif ($ping -le 100 -and $loss -lt 2) { $gm = 2 }
    }
    return @($st, $vc, $gm)
}

# ---- remaining test time
# While a test runs, the order and start of its phases is noted. At the end the real length of every phase is kept
# (per kind of test, blended with earlier runs) - the next estimate is based on how this connection really behaves.
function Get-PhaseKey {
    $k = [string]$sync.SpeedPhase
    if ($sync.SpeedReq -and $sync.SpeedReq.Steps -and ($k -eq 'down' -or $k -eq 'up')) { $k += '|' + ([string]$sync.SpeedRound -replace '\s', '') }
    return $k
}
function Track-RunPhase {
    if (-not $sync.SpeedRunning) { return }
    if (-not $ui.RunLog -or $ui.RunLogStart -ne $sync.SpeedStartedAt) { $ui.RunLog = New-Object System.Collections.Generic.List[object]; $ui.RunLogStart = $sync.SpeedStartedAt; $ui.RunPurpose = $ui.SpeedPurpose }
    $k = Get-PhaseKey; if (-not $k -or $k -eq 'done' -or $k -eq 'failed') { return }
    if ($ui.RunLog.Count -eq 0 -or $ui.RunLog[$ui.RunLog.Count - 1].K -ne $k) {
        $st = Get-Date; if (($k -like 'down*' -or $k -like 'up*') -and $sync.SpeedPhaseStarted -is [datetime] -and $sync.SpeedPhaseStarted -le $st) { $st = $sync.SpeedPhaseStarted }
        $ui.RunLog.Add(@{ K = $k; S = $st })
    }
}
function ConvertFrom-RunProfile([string]$txt) {
    $l = New-Object System.Collections.Generic.List[object]
    foreach ($part in ($txt -split ';')) { $i = $part.LastIndexOf('='); if ($i -lt 1) { continue }; $d = 0.0; if ([double]::TryParse($part.Substring($i + 1), [Globalization.NumberStyles]::Float, $Inv, [ref]$d)) { $l.Add(@{ K = $part.Substring(0, $i); D = $d }) } }
    return ,$l
}
function Get-DefaultRunProfile($req) {
    $l = New-Object System.Collections.Generic.List[object]
    $maxD = 15.0; $maxU = 12.0; if ($req) { $maxD = [double]$req.DownSec; $maxU = [double]$req.UpSec }
    foreach ($x in @(@('server', 1.5), @('ping', 1.5))) { $l.Add(@{ K = $x[0]; D = $x[1] }) }
    if ($req -and $req.Steps) {
        $ss = [double](Get-Num $req.StepSec 6)
        foreach ($kind in 'down', 'up') {
            $l.Add(@{ K = ($kind + '|100%'); D = $(if ($kind -eq 'down') { $maxD * 0.75 } else { $maxU * 0.75 }) })
            foreach ($pct in 25, 50, 75) { $l.Add(@{ K = 'wait'; D = 1.5 }); $l.Add(@{ K = ($kind + '|' + $pct + '%'); D = $ss }) }
        }
    } else { $l.Add(@{ K = 'down'; D = $maxD * 0.75 }); $l.Add(@{ K = 'up'; D = $maxU * 0.75 }) }
    return ,$l
}
function Get-RunRemaining {
    $req = $sync.SpeedReq
    if ($req -and [double]$req.Dur -gt 0 -and $sync.SpeedEnd -is [datetime]) { return [math]::Max(0.0, ($sync.SpeedEnd - (Get-Date)).TotalSeconds) + 1.0 }
    $prof = ConvertFrom-RunProfile $(if ($req -and $req.Steps) { [string]$cfg.EstSteps } else { [string]$cfg.EstNormal })
    if ($prof.Count -eq 0) { $prof = Get-DefaultRunProfile $req }
    $log = $ui.RunLog; if (-not $log -or $log.Count -eq 0) { $sum = 0.0; foreach ($x in $prof) { $sum += $x.D }; return $sum }
    $now = Get-Date; $pi = 0; $doneAct = 0.0; $doneExp = 0.0
    for ($j = 0; $j -lt $log.Count - 1; $j++) {
        for ($q = $pi; $q -lt $prof.Count; $q++) { if ($prof[$q].K -eq $log[$j].K) { $doneExp += $prof[$q].D; $doneAct += ($log[$j + 1].S - $log[$j].S).TotalSeconds; $pi = $q + 1; break } }
    }
    $cur = $log[$log.Count - 1]; $age = ($now - $cur.S).TotalSeconds
    $curExp = 2.0; $next = $pi
    for ($q = $pi; $q -lt $prof.Count; $q++) { if ($prof[$q].K -eq $cur.K) { $curExp = $prof[$q].D; $next = $q + 1; break } }
    # this run is faster or slower than usual: scale what is left accordingly (within sensible limits)
    $fac = 1.0; if ($doneExp -gt 3) { $fac = [math]::Max(0.6, [math]::Min(1.6, $doneAct / $doneExp)) }
    $rem = [math]::Max(0.5, $curExp * $fac - $age)
    if ($req -and ($cur.K -eq 'down' -or $cur.K -eq 'down|100%')) { $rem = [math]::Min($rem, [math]::Max(0.5, [double]$req.DownSec - $age)) }
    if ($req -and ($cur.K -eq 'up' -or $cur.K -eq 'up|100%')) { $rem = [math]::Min($rem, [math]::Max(0.5, [double]$req.UpSec - $age)) }
    for ($q = $next; $q -lt $prof.Count; $q++) { $rem += $prof[$q].D * $fac }
    return $rem
}
function Save-RunProfile($res) {
    $log = $ui.RunLog; if (-not $log -or $log.Count -lt 2 -or -not $res -or $res.Error) { return }
    $name = $(if ($ui.RunPurpose -eq 'steps') { 'EstSteps' } elseif ($ui.RunPurpose -eq 'manual') { 'EstNormal' } else { '' })
    if (-not $name -or ($sync.SpeedReq -and [double]$sync.SpeedReq.Dur -gt 0)) { return }
    $end = Get-Date; $new = New-Object System.Collections.Generic.List[object]
    for ($j = 0; $j -lt $log.Count; $j++) { $e = $(if ($j -lt $log.Count - 1) { $log[$j + 1].S } else { $end }); $new.Add(@{ K = $log[$j].K; D = [math]::Max(0.0, ($e - $log[$j].S).TotalSeconds) }) }
    $old = ConvertFrom-RunProfile ([string]$cfg[$name])
    $same = ($old.Count -eq $new.Count); if ($same) { for ($j = 0; $j -lt $new.Count; $j++) { if ($old[$j].K -ne $new[$j].K) { $same = $false; break } } }
    $parts = @(); for ($j = 0; $j -lt $new.Count; $j++) { $d = $new[$j].D; if ($same) { $d = 0.5 * $d + 0.5 * $old[$j].D }; $parts += ($new[$j].K + '=' + $d.ToString('0.0', $Inv)) }
    $cfg[$name] = $parts -join ';'; Save-Config
}
function Update-Home {
    if (-not $GlutOk -or -not $homeView -or -not $ui.HomeActive) { return }
    $ph = [string]$sync.SpeedPhase
    # until the short setup is done: a calm but visible hint above the headline (measuring works without it)
    $homeView.NoticeText = $(if ($cfg.Setup -ne '1' -and -not $Check) { T 'home.setup.notice' } else { '' })
    if ($sync.SpeedRunning) {
        $homeView.Mode = 1
        $idx = 0
        if ($ph -eq 'ping') { $idx = 1 } elseif ($ph -eq 'down') { $idx = 2 } elseif ($ph -eq 'up' -or $ph -eq 'wait') { $idx = 3 }
        if ($ph -eq 'wait' -and $null -eq $ui.HomeDownAvg) { $idx = 1 }
        $age = 0.0; if ($sync.SpeedPhaseStarted) { $age = ((Get-Date) - $sync.SpeedPhaseStarted).TotalSeconds }
        $pp = [double[]]@(0, 0, 0, 0)
        for ($i = 0; $i -lt $idx; $i++) { $pp[$i] = 1 }
        if ($idx -eq 0) { $pp[0] = [math]::Min(0.9, $age / 3.0) }
        elseif ($idx -eq 1) { $pp[1] = [math]::Min(0.95, $age / 2.0) }
        else { $pp[$idx] = [math]::Min(0.99, [double]$sync.SpeedPhaseProgress) }
        $homeView.PhaseProgress = $pp; $homeView.PhaseIndex = $idx
        $homeView.PhaseNames = [string[]]@((T 'home.ph.server'), (T 'home.ph.ping'), (T 'home.ph.down'), (T 'home.ph.up'))
        $homeView.Kicker = TF 'home.step' ($idx + 1) 4
        $key = @('server', 'ping', 'down', 'up')[$idx]; if ($ph -eq 'wait') { $key = 'wait' }
        $homeView.Head = T ('home.run.' + $key); $homeView.Sub = T ('home.run.' + $key + '.sub')
        if ($sync.SpeedHeartbeat -and ((Get-Date) - $sync.SpeedHeartbeat).TotalSeconds -gt 3 -and ($ph -eq 'down' -or $ph -eq 'up')) { $homeView.Sub = T 'home.run.waitserver' }
        # overall progress and the longest possible rest (each phase ends early when the value is stable)
        $req = $sync.SpeedReq; $maxD = 15.0; $maxU = 12.0; if ($req) { $maxD = [double]$req.DownSec; $maxU = [double]$req.UpSec }
        $w = @(0.1, 0.08, 0.42, 0.40); $tot = 0.0; for ($i = 0; $i -lt 4; $i++) { $tot += $w[$i] * $pp[$i] }
        $restMax = @((3.0 * (1 - $pp[0])), (2.0 * (1 - $pp[1])), ($maxD * (1 - $pp[2])), ($maxU * (1 - $pp[3])))
        $rest = 0.0; for ($i = $idx; $i -lt 4; $i++) { $rest += $restMax[$i] }
        # remaining time from real values: learned phase lengths of this connection, corrected by how fast this run goes
        Track-RunPhase
        $runS = 0; if ($sync.SpeedStartedAt) { $runS = [int]((Get-Date) - $sync.SpeedStartedAt).TotalSeconds }
        $remS = [int][math]::Ceiling((Get-RunRemaining))
        $homeView.TotalText = $(if ($remS -le 1) { TF 'home.eta.soon' $runS } else { TF 'home.eta' $runS $remS })
        # load profile: say clearly that it is the extended measurement, which step runs, how long it takes in total - and what it is
        if ($req -and $req.Steps) {
            $stepName = $(if ($ph -eq 'up') { T 'speed.up' } elseif ($ph -eq 'down') { T 'speed.down' } else { '' })
            $homeView.Kicker = (T 'home.steps.kicker') + $(if ($stepName -and $sync.SpeedRound) { ' · ' + $stepName + ' ' + [string]$sync.SpeedRound } else { '' })
            $homeView.Head = T 'home.steps.head'; $homeView.Sub = T 'home.steps.sub'
        }
        $homeView.ButtonText = T 'btn.cancel'
        if (($ph -eq 'down' -or $ph -eq 'up') -and $null -ne $sync.SpeedLive) { $homeView.PushLive([double]$sync.SpeedLive) } else { $homeView.PushLive([double]::NaN) }
        if ($ph -eq 'down' -and $sync.SpeedStats -and $sync.SpeedStats.Kind -eq 'down') { $ui.HomeDownAvg = $sync.SpeedStats.Avg }
        $homeView.GaugeCaption = $(if ($ph -eq 'up') { T 'speed.up' } elseif ($ph -eq 'down') { T 'speed.down' } else { '' })
        $homeView.FixedNumber = $(if ($ph -eq 'down' -or $ph -eq 'up') { $null } else { '…' })
        $dv = Fmt-Rate $ui.HomeDownAvg
        $pNow = $sync.SpeedPingNow
        $homeView.TileValue = [string[]]@($(if ($idx -eq 2) { '…' } elseif ($idx -gt 2) { $dv[0] } else { '–' }), $(if ($idx -eq 3) { '…' } else { '–' }), $(if ($null -ne $pNow) { Show $pNow } else { '–' }))
        $homeView.TileUnit = [string[]]@($dv[1], 'Mbit/s', 'ms')
        $homeView.TileSub = [string[]]@($(if ($idx -eq 2) { T 'home.tile.running' } elseif ($idx -gt 2) { T 'home.tile.measured' } else { T 'home.tile.waiting' }), $(if ($idx -eq 3) { T 'home.tile.running' } else { T 'home.tile.waiting' }), $(if ($null -ne $pNow) { T 'home.tile.idle' } elseif ($idx -ge 1) { T 'home.tile.atend' } else { T 'home.tile.waiting' }))
        $homeView.Invalidate(); return
    }
    $r = $ui.LastSpeed
    $homeView.FixedNumber = $null; $homeView.ButtonText = T 'home.start'
    $lsH = Get-LongState; if ($lsH) { $homeView.LongText = TF 'long.link.running' $(if (($lsH.End - (Get-Date)).TotalHours -gt 20) { $lsH.End.ToString('ddd HH:mm', $Cul) } else { $lsH.End.ToString('t', $Cul) }) } else { $homeView.LongText = T 'long.link' }
    $homeView.ExtraText = T 'steps.link'
    $homeView.Note1 = TF 'home.profile' (Dur-Name (Get-SpeedDur) $false); $lk = Get-ConnKind; $homeView.Note2 = $(if ($cfg.AutoBudget -ne '0' -and $lk.Kind -eq 'fixed') { T 'home.budget.fixed' } elseif ($cfg.AutoBudget -ne '0' -and $lk.Kind -eq 'mobile') { TF 'home.budget.mobile' ([int](Get-SpeedBudget)) } elseif ($cfg.AutoBudget -ne '0') { TF 'home.budget.unknown' ([int](Get-SpeedBudget)) } else { TF 'home.budget' ([int](Get-SpeedBudget)) })
    if ($ph -eq 'failed' -or ($ui.HomeShowResult -and $r -and $null -eq $r.Down -and $r.Error -ne 'CANCELLED')) {
        $homeView.Mode = 3; $homeView.Kicker = T 'home.fail.kicker'; $homeView.Head = T 'home.fail.head'; $homeView.Sub = T 'home.fail.sub'; $homeView.ButtonText = T 'home.again'
        $homeView.ShowIdle(); $homeView.Invalidate(); return
    }
    if ($r -and $null -ne $r.Down) {
        $d = Fmt-Rate $r.Down; $u = Fmt-Rate $r.Up
        $sd = ''; $su = ''
        if ($ui.HomeSpreadDown) { $sd = TF 'home.mostly' ((Fmt-Rate $ui.HomeSpreadDown[0])[0]) ((Fmt-Rate $ui.HomeSpreadDown[1])[0]) } elseif ($null -ne $r.DownMin) { $sd = TF 'home.minmax' ((Fmt-Rate $r.DownMin)[0]) ((Fmt-Rate $r.DownMax)[0]) }
        if ($ui.HomeSpreadUp) { $su = TF 'home.mostly' ((Fmt-Rate $ui.HomeSpreadUp[0])[0]) ((Fmt-Rate $ui.HomeSpreadUp[1])[0]) } elseif ($null -ne $r.UpMin) { $su = TF 'home.minmax' ((Fmt-Rate $r.UpMin)[0]) ((Fmt-Rate $r.UpMax)[0]) }
        $pd = Pct-Raw $r.Down (Tarif-Down); $pu = Pct-Raw $r.Up (Tarif-Up)
        if ($null -ne $pd) { $sd = (@($sd, (TF 'home.ofplan' $pd)) | Where-Object { $_ }) -join ' · ' }
        if ($null -ne $pu) { $su = (@($su, (TF 'home.ofplan' $pu)) | Where-Object { $_ }) -join ' · ' }
        $loaded = $null; foreach ($v in @($r.PingDown, $r.PingUp)) { if ($null -ne $v -and ($null -eq $loaded -or $v -gt $loaded)) { $loaded = $v } }
        $sp = ''; if ($null -ne $loaded) { $sp = TF 'home.pingload' (Show $loaded) }
        $gr = Get-BloatGrade $r; if ($gr) { $sp = (@($sp, (TF 'home.grade' $gr)) | Where-Object { $_ }) -join ' · ' }
        $homeView.TileValue = [string[]]@($d[0], $u[0], (Show $r.Ping)); $homeView.TileUnit = [string[]]@($d[1], $u[1], 'ms'); $homeView.TileSub = [string[]]@($sd, $su, $sp)
        $homeView.GaugeCaption = (T 'speed.down') + ' Ø'
        if ($ui.HomeShowResult) {
            $homeView.Mode = 2
            $lv = Get-UseLevels $r
            $names = @((T 'home.use.stream'), (T 'home.use.video'), (T 'home.use.game'))
            $words = @((T 'home.lvl0'), (T 'home.lvl1'), (T 'home.lvl2'), (T 'home.lvl3'))
            $chips = New-Object System.Collections.Generic.List[PINGdBmUI.Chip]
            for ($i = 0; $i -lt 3; $i++) {
                $cl = @(0, 0, 1, 2)[$lv[$i]]; $mark = @([string][char]0x2713, [string][char]0x2713, [string][char]0x25CF, '!')[$lv[$i]]
                $chips.Add((New-Object PINGdBmUI.Chip (($mark + ' ' + $names[$i] + ': ' + $words[$lv[$i]]), $cl)))
            }
            $homeView.Chips = $chips.ToArray()
            $worst = ($lv | Measure-Object -Maximum).Maximum
            $homeView.Head = T ('home.res.' + $worst)
            $secs = 0; if ($ui.HomeStarted) { $secs = [int][math]::Round(([datetime]$r.Time - [datetime]$ui.HomeStarted).TotalSeconds) }
            $homeView.Kicker = $(if ($secs -gt 0) { TF 'home.done' $secs } else { T 'home.done.short' })
            if ($r.LimitReached) { $homeView.Kicker += ' · ' + (T 'home.limit') }
            $homeView.ButtonText = T 'home.again'; $homeView.SecondText = T 'home.details'
            $homeView.ShowFinal([double]$r.Down)
            $homeView.Invalidate(); return
        }
        $homeView.TileSub = [string[]]@((TF 'home.last' ($r.Time.ToString('g', $Cul))), $su, $sp)
    } else {
        $homeView.TileValue = [string[]]@('–', '–', '–'); $homeView.TileUnit = [string[]]@('Mbit/s', 'Mbit/s', 'ms')
        $homeView.TileSub = [string[]]@((T 'home.tile.none'), (T 'home.tile.none'), (T 'home.tile.none'))
    }
    $homeView.Mode = 0; $homeView.Kicker = $(if ($ui.HomeCancelled) { T 'home.cancelled' } else { T 'home.kicker' }); $homeView.Head = T 'home.head'; $homeView.Sub = T 'home.sub'; $homeView.GaugeCaption = T 'home.ready'
    $homeView.ShowIdle(); $homeView.Invalidate()
}
function Update-NavStatus {
    if (-not $GlutOk -or -not $nav) { return }
    $l = $ui.Last; $txt = T 'nav.st.wait'; $col = [Drawing.Color]::FromArgb(160, 160, 160)
    if ($l) {
        if ($l.Loss) { $txt = T 'nav.st.down'; $col = [Drawing.Color]::FromArgb(239, 68, 68) }
        elseif ($sync.RouterType -ne 'none' -and -not $l.RouterOk -and -not $sync.Demo) { $txt = T 'nav.st.norouter'; $col = [Drawing.Color]::FromArgb(245, 158, 11) }
        else { $txt = T 'nav.st.ok'; $col = [Drawing.Color]::FromArgb(34, 197, 94); if ($null -ne $l.Ping) { $txt += ' · ' + (Show $l.Ping) + ' ms' } }
    }
    if ($cfg.LongEnd) { $txt += ' · ' + (T 'long.badge') }
    if ($nav.Status -ne $txt) { $nav.Status = $txt; $nav.StatusColor = $col; $nav.Invalidate() }
}
$homeTimer = New-Object Windows.Forms.Timer
$homeTimer.Interval = 60
$homeTimer.Add_Tick({ try { if ($sync.SpeedRunning -or $ui.HomeDirty) { $ui.HomeDirty = $false; Update-Home } } catch { } })

# ---- question line: asks the Google search in AI mode in the browser.
# Only technical, non-personal values can be added, and only after the user has seen them and agreed.
# Never sent: names, place names, IP addresses, cell/device/SIM numbers, MAC, WLAN name, location, times.
function Get-LinkType {
    try {
        foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                if ($gw.Address.ToString() -eq [string]$sync.RouterIp) {
                    if ([string]$ni.NetworkInterfaceType -eq 'Wireless80211') { return (T 'ask.link.wlan') }
                    if ([string]$ni.NetworkInterfaceType -like '*Ethernet*') { return (T 'ask.link.lan') }
                }
            }
        }
    } catch { }
    return ''
}
function Get-LinkKind {
    # 'wlan' or 'lan' for the adapter that leads to the router, '' if unknown
    try {
        foreach ($ni in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($ni.OperationalStatus -ne 'Up') { continue }
            foreach ($gw in $ni.GetIPProperties().GatewayAddresses) {
                if ($gw.Address.ToString() -eq [string]$sync.RouterIp) {
                    if ([string]$ni.NetworkInterfaceType -eq 'Wireless80211') { return 'wlan' }
                    if ([string]$ni.NetworkInterfaceType -like '*Ethernet*') { return 'lan' }
                }
            }
        }
    } catch { }
    return ''
}
# "Empfang" only where the position matters: on WLAN, or with a mobile (LTE/5G) router
function Update-NavVisibility {
    if (-not $GlutOk -or -not $nav) { return }
    $i = [int]$cmbModel.SelectedIndex; if ($i -lt 0) { $i = 0 }
    $rm = $RouterModels[$i]
    $mobile = ($rm.Type -in @('huawei', 'zte', 'netgear', 'tmhome')) -or ([string]$rm.Name -like ((T 'router.cat.mobile') + '*'))
    $hide = (-not $mobile) -and ((Get-LinkKind) -eq 'lan')
    $old = ($nav.Hidden.Length -gt 1 -and $nav.Hidden[1])
    if ($hide -ne $old) {
        $nav.Hidden = [bool[]]@($false, $hide, $false, $false); $nav.Invalidate()
        if ($hide -and [int]$ui.NavPage -eq 1) { Set-NavPage 0 }
    }
}
function Get-WindowsName {
    try {
        $k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $n = 'Windows 10'; if ([int]$k.CurrentBuild -ge 22000) { $n = 'Windows 11' }
        if ($k.DisplayVersion) { $n += ' ' + [string]$k.DisplayVersion }
        return $n
    } catch { return 'Windows' }
}
# the visible history chart in words with numbers: range, typical/min/max ping, the clearest spikes with time, outages
function Get-AskChart {
    $vis = @($ui.Vis); if ($vis.Count -lt 2) { return '' }
    $pings = @($vis | Where-Object { -not $_.Loss -and $null -ne $_.Ping })
    $t0 = $vis[0].Time.ToString('HH:mm', $Cul); $t1 = $vis[-1].Time.ToString('HH:mm', $Cul)
    $out = (TF 'ask.c.range' $t0 $t1 $vis.Count)
    if ($pings.Count -gt 0) {
        $st = Get-Stats @($pings | ForEach-Object { $_.Ping })
        $out += '; ' + (TF 'ask.c.ping' ([int]$st.Med) ([int]$st.Min) ([int]$st.Max))
        $lim = [math]::Max(3 * $st.Med, $st.Med + 40)
        $sp = @($pings | Where-Object { [double]$_.Ping -gt $lim } | Sort-Object { -[double]$_.Ping } | Select-Object -First 5)
        if ($sp.Count -gt 0) { $out += '; ' + (TF 'ask.c.spikes' ([string]@($pings | Where-Object { [double]$_.Ping -gt $lim }).Count) (($sp | Sort-Object Time | ForEach-Object { $_.Time.ToString('HH:mm:ss') + ' ' + [int]$_.Ping + ' ms' }) -join ', ')) }
        else { $out += '; ' + (T 'ask.c.nospikes') }
    }
    $loss = @($vis | Where-Object { $_.Loss }).Count; if ($loss -gt 0) { $out += '; ' + (TF 'ask.c.loss' $loss) }
    return $out
}
function Get-AskData {
    # each item is checked on its own: a missing value never stops the question
    $d = New-Object System.Collections.Generic.List[string]
    $items = @(
        @('ask.d.app', { 'PINGdBm ' + $AppVersion }),
        @('ask.d.os', { Get-WindowsName }),
        @('ask.d.router', { $i = [int]$cmbModel.SelectedIndex; if ($i -lt 0) { $i = 0 }; $rn0 = ([string]$RouterModels[$i].Name) -replace '^.*\|\s*', ''; if ($cfg.RouterName) { $rn0 = [string]$cfg.RouterName }; if ($cfg.Isp) { $rn0 += ' · ' + [string]$cfg.Isp }; $rn0 }),
        @('ask.d.link', { Get-LinkType }),
        @('ask.d.operator', { [string]$sync.Plmn }),
        @('ask.d.net', { $l = $ui.Last; if ($l -and $l.Net -and [string]$l.Net -ne '?') { ([string]$l.Net + ' ' + [string]$l.Band).Trim() } else { '' } }),
        @('ask.d.lte', { $l = $ui.Last; if ($l -and $null -ne $l.Rsrp4) { 'RSRP ' + (Show $l.Rsrp4) + ' dBm, SINR ' + (Show $l.Sinr4) + ' dB' } else { '' } }),
        @('ask.d.nr', { $l = $ui.Last; if ($l -and $null -ne $l.Rsrp5) { 'RSRP ' + (Show $l.Rsrp5) + ' dBm, SINR ' + (Show $l.Sinr5) + ' dB' } else { '' } }),
        @('ask.d.ping', { $l = $ui.Last; if ($l -and $null -ne $l.Ping) { (Show $l.Ping) + ' ms' } else { '' } }),
        @('ask.d.speed', { $r = $ui.LastSpeed; if ($r -and $null -ne $r.Down) { $s = (Show $r.Down) + ' / ' + (Show $r.Up) + ' Mbit/s'; if ($null -ne $r.Ping) { $s += ', Ping ' + (Show $r.Ping) + ' ms' }; $s } else { '' } }),
        @('ask.d.tariff', { (Show (Tarif-Down)) + ' / ' + (Show (Tarif-Up)) + ' Mbit/s' + $(if ($cfg.Setup -ne '1') { ' ' + (T 'ask.d.tariff.default') } else { '' }) }),
        # what the chart on the screen shows right now - so a question like "what does this chart say?" can be answered without a picture
        @('ask.d.chart', { Get-AskChart }),
        @('ask.d.load', { $r = $ui.LastSpeed; if ($r -and $null -ne $r.Down) { $p0 = @(); if ($null -ne $r.PingDown) { $p0 += (T 'det.load.down') + ' ' + (Show $r.PingDown) + ' ms' }; if ($null -ne $r.PingUp) { $p0 += (T 'det.load.up') + ' ' + (Show $r.PingUp) + ' ms' }; if ($null -ne $r.Jitter) { $p0 += 'Jitter ' + (Show $r.Jitter) + ' ms' }; if ($null -ne $r.Loss) { $p0 += (T 'det.row.loss') + ' ' + (Show $r.Loss) + ' %' }; $gr = [string](Get-BloatGrade $r); if ($gr) { $p0 += 'Bufferbloat ' + $gr }; $p0 -join ', ' } else { '' } }),
        @('ask.d.steps', { $st = @(Get-RecentSteps 1); if ($st.Count -gt 0) { (@(Get-StepsVerdict $st[0]) -join ' ') } else { '' } }),
        # how PINGdBm measures - so an answer about accuracy is based on the real method, not on guesses
        @('ask.d.method', { $r = $ui.LastSpeed; $srv = ''; $sec = 0; $mb = ''; if ($r) { $srv = [string]$r.ServerDown; $sec = [int](Get-Num $r.ActualDuration 0); if ($null -ne $r.MB) { $mb = Show $r.MB } }; TF 'ask.method' $(if ($srv) { $srv } else { 'Cloudflare' }) $sec $mb }),
        @('ask.d.about', { T 'ask.about' }),
        @('ask.d.events', {
            $since = (Get-Date).AddHours(-24); $cnt = @{}
            foreach ($ev in @($Events)) { try { if ([datetime]$ev.Start -ge $since) { $kk = [string]$ev.Kind; if ($cnt.ContainsKey($kk)) { $cnt[$kk] = [int]$cnt[$kk] + 1 } else { $cnt[$kk] = 1 } } } catch { } }
            $parts = @(); foreach ($kk in @($cnt.Keys)) { $parts += ([string]$cnt[$kk] + 'x ' + (Problem-Text $kk)) }
            if ($parts.Count -gt 0) { $parts -join ', ' } else { T 'ask.d.noevents' } })
    )
    foreach ($it in $items) {
        $val = ''
        try { $val = [string](& $it[1]) } catch { $val = '' }
        if ($val -and $val -ne '-') { $d.Add(((T $it[0]) + ': ' + $val.Trim())) }
    }
    return ,$d
}
# short notice in the lower right corner of the window that goes away by itself (no extra click)
function Toast-Info([string]$msg) {
    if ($cfg.Speak -eq '1') { Say $msg }
    if ($ui.Toast -and -not $ui.Toast.IsDisposed) { $ui.Toast.Dispose() }
    $tl = New-Object Windows.Forms.Label; $tl.Text = $msg; $tl.AutoSize = $false; $tl.Font = $FontDetail; $tl.ForeColor = $C.Ink; $tl.BackColor = $C.White
    $tl.Padding = New-Object Windows.Forms.Padding((S 12)); $tl.BorderStyle = 'FixedSingle'
    $sz = [Windows.Forms.TextRenderer]::MeasureText($msg, $FontDetail, (New-Object Drawing.Size((S 420), 2000)), [Windows.Forms.TextFormatFlags]::WordBreak)
    $tl.Size = New-Object Drawing.Size(((S 444)), ($sz.Height + (S 30)))
    $tl.Location = New-Object Drawing.Point(($form.ClientSize.Width - $tl.Width - (S 20)), ($form.ClientSize.Height - $tl.Height - (S 90)))
    $tl.Anchor = 'Bottom,Right'; $form.Controls.Add($tl); $tl.BringToFront(); $ui.Toast = $tl
    $tt = New-Object Windows.Forms.Timer; $tt.Interval = 9000; $tt.Tag = $tl
    $tt.Add_Tick({ $this.Stop(); try { $this.Tag.Dispose() } catch { }; $this.Dispose() }); $tt.Start()
    $tl.Add_Click({ $this.Dispose() })
}
function Invoke-Ask([string]$q) {
    $q = ([string]$q).Trim()
    if (-not $q) { [void](Show-Msg @((T 'ask.empty'), $AppTitle)); return }
    # the question itself must not carry personal details either
    if ($q -match '[\w.+-]+@[\w-]+\.[\w.]+' -or $q -match '\d[\d \-/]{8,}\d') { [void](Show-Msg @((T 'ask.personal'), $AppTitle, 'OK', 'Warning')); return }
    $data = Get-AskData
    $bullet = [string][char]0x2022
    $lines = @(); foreach ($x in $data) { $lines += ($bullet + ' ' + $x) }
    $choice = 'data'
    if ($GlutOk) {
        $dl = New-Object PINGdBmUI.GlutDialog ((T 'ask.title'), (S 680))
        if ($AppIcon) { $dl.Icon = $AppIcon }
        $v = $dl.View; $v.Kicker = T 'ask.kicker'; $v.Head = T 'ask.head'
        $v.Body = (TF 'ask.body1' $q) + "`n`n" + (T 'ask.body2') + "`n" + ($lines -join "`n") + "`n`n" + (T 'ask.body3')
        $v.Buttons = [string[]]@((T 'ask.btn.data'), (T 'ask.btn.plain'), (T 'btn.cancel')); $v.ButtonIds = [string[]]@('data', 'plain', 'cancel'); $v.Primary = 0
        [void]$dl.ShowDialog($form); $choice = [string]$dl.Result; $dl.Dispose()
    } else {
        $a = [Windows.Forms.MessageBox]::Show(((T 'ask.body2') + "`n" + ($lines -join "`n") + "`n`n" + (T 'ask.body3') + "`n`n" + (T 'ask.yesno')), $AppTitle, 'YesNoCancel', 'Question')
        $choice = $(if ($a -eq 'Yes') { 'data' } elseif ($a -eq 'No') { 'plain' } else { 'cancel' })
    }
    if ($choice -ne 'data' -and $choice -ne 'plain') { return }
    $text = $q
    if ($choice -eq 'data') {
        $text = $q + "`n`n" + (T 'ask.intro') + ' ' + (@($data) -join '; ')
    }
    # the whole text also goes to the clipboard: Google shortens or questions long prefilled searches
    $full = $text; try { [Windows.Forms.Clipboard]::SetText($full) } catch { }
    $cut = $false; if ($text.Length -gt 900) { $text = $text.Substring(0, 900) + ' … ' + (T 'ask.cut'); $cut = $true }
    Open-Url ('https://www.google.com/search?udm=50&q=' + [Uri]::EscapeDataString($text))
    if ($cut -or $choice -eq 'data') { try { Toast-Info (T 'ask.after') } catch { } }
    $txtAsk.Text = ''
}
# the line itself: at the bottom of the window, on every page
$askBar = New-Object Windows.Forms.Panel; $askBar.Dock = 'Bottom'; $askBar.Height = S 50; $askBar.BackColor = $C.Bg
$askBar.Add_Paint({ $p = New-Object Drawing.Pen($C.Border); $_.Graphics.DrawLine($p, 0, 0, $this.Width, 0); $p.Dispose() })
$lblAsk = New-Object Windows.Forms.Label; $lblAsk.Text = T 'ask.label'; $lblAsk.Font = $FontUi; $lblAsk.ForeColor = $C.Text; $lblAsk.BackColor = $C.Bg; $lblAsk.AutoSize = $true
$txtAsk = New-Object Windows.Forms.TextBox; $txtAsk.Font = $FontUi; $txtAsk.BorderStyle = 'FixedSingle'; $txtAsk.BackColor = $C.White; $txtAsk.ForeColor = $C.Ink
$btnAsk = New-Object Windows.Forms.Button; $btnAsk.Text = T 'ask.button'; Style-Button $btnAsk $true
# bottom right: what the PC is sending and receiving right now; a click opens the details
$lblNet = New-Object Windows.Forms.Label; $lblNet.Font = $FontUi; $lblNet.ForeColor = $C.Text; $lblNet.BackColor = $C.Bg; $lblNet.TextAlign = 'MiddleRight'
$lblNet.Text = ([string][char]0x2193) + ' –   ' + ([string][char]0x2191) + ' –'; $lblNet.Cursor = [Windows.Forms.Cursors]::Hand
$lblNet.Add_Click({ try { Show-Traffic } catch { [void](Show-Msg @(((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')'), $AppTitle, 'OK', 'Warning')) } })
$lblNet.Add_MouseEnter({ $this.ForeColor = $C.Ink }); $lblNet.Add_MouseLeave({ $this.ForeColor = $C.Text })
# the live counter is no longer shown here: it counts all traffic of the PC including protocol overhead and so differed from the
# speed test; the current traffic stays available in the mini view and under PC -> data traffic
$lblNet.Visible = $false
$askBar.Controls.AddRange(@($lblAsk, $txtAsk, $btnAsk, $lblNet))
$tips.SetToolTip($lblNet, (T 'net.tip'))
$tips.SetToolTip($txtAsk, (T 'ask.tip')); $tips.SetToolTip($btnAsk, (T 'ask.tip'))
function Layout-AskBar {
    $m = S 40; $lblAsk.Location = New-Object Drawing.Point($m, [int](($askBar.Height - $lblAsk.Height) / 2))
    $nw = S 230; $lblNet.SetBounds($askBar.Width - $m - $nw, 0, $nw, $askBar.Height)
    $bw = S 130; $btnAsk.SetBounds($(if ($lblNet.Visible) { $lblNet.Left - (S 16) } else { $askBar.Width - $m }) - $bw, [int](($askBar.Height - (S 32)) / 2), $bw, (S 32))
    $tx = $lblAsk.Right + (S 12); $txtAsk.SetBounds($tx, [int](($askBar.Height - $txtAsk.Height) / 2), [math]::Max((S 120), $btnAsk.Left - (S 10) - $tx), $txtAsk.Height)
}
$askBar.Add_Resize({ Layout-AskBar })
$btnAsk.Add_Click({ try { Invoke-Ask $txtAsk.Text } catch { [void](Show-Msg @(((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')'), $AppTitle, 'OK', 'Warning')) } })
$txtAsk.Add_KeyDown({ if ($_.KeyCode -eq [Windows.Forms.Keys]::Enter) { $_.SuppressKeyPress = $true; $btnAsk.PerformClick() } })
$form.Controls.Add($askBar)

# ---- help mode: click "?" in the bar, then point at anything – a short explanation appears, with the current values where useful
$helpTip = New-Object Windows.Forms.ToolTip; if ($GlutOk) { [PINGdBmUI.Glut]::StyleTip($helpTip) }
$ui.HelpMap = @{}
# ---- accessibility: read aloud (Windows' own voice, nothing installed) and keyboard keys, for blind people and people who see poorly
function Get-SpeakText([string]$t) {
    $t = $t -replace 'PINGdBm', 'Ping D B M' -replace 'Ø', (T 'acc.avg') -replace '→', ' '
    $t = $t -replace 'Gbit/s', (T 'acc.gbits') -replace 'Mbit/s', (T 'acc.mbits') -replace 'kbit/s', (T 'acc.kbits') -replace '\bms\b', (T 'acc.ms') -replace 'dBm', (T 'acc.dbm')
    $t = $t -replace '[·•|]', ', ' -replace '[↓↑↗›▾✓×–—◐⤢✕●]', ' ' -replace '\s+', ' '
    return $t.Trim()
}
# speaking tempo: five steps, from calm to the maximum of the Windows voice (about three times normal)
$SpeakRates = @(-3, 0, 3, 6, 10)
function Get-SpeakRate { $i = [int](Get-Num $cfg.SpeakRate 1); return [math]::Max(0, [math]::Min(4, $i)) }
# where speech goes: a running screen reader (NVDA, JAWS, Narrator) speaks it in the user's own voice and tempo,
# so nothing overlaps; without a screen reader the Windows voice speaks
function Use-Reader {
    if ($cfg.SpeakOut -eq 'reader') { return $true }
    if ($cfg.SpeakOut -eq 'voice' -or -not $GlutOk) { return $false }
    if (-not $ui.ReaderCheckedAt -or ((Get-Date) - $ui.ReaderCheckedAt).TotalSeconds -gt 5) { $ui.ReaderCheckedAt = Get-Date; $ui.ReaderOn = [PINGdBmUI.Glut]::ScreenReaderActive() }
    return [bool]$ui.ReaderOn
}
# ---- Windows voice
# First choice: the newer Windows voices (Windows.Media.SpeechSynthesis, "OneCore": Katja, Hedda, Stefan, Aria ...) - they sound
# clearly more natural than the old desktop voices. They are produced as a short sound and played; several announcements queue up.
# If they are not available, the classic voice (System.Speech) speaks as before.
$RtRates = @(0.85, 1.0, 1.35, 1.8, 2.6)
function Get-RtSpeech {
    if ($null -ne $ui.RtOk) { return $ui.RtOk }
    $ui.RtOk = $false
    if ($cfg.Voice -eq 'sapi') { $ui.RtOk = $null; return $false }
    try {
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $null = [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
        $ui.RtAsTask = @([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
        $syn = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
        $v = Get-RtVoice; if ($v) { $syn.Voice = $v }
        $ui.RtSynth = $syn; $ui.RtOk = $true; $ui.VoiceBusyUntil = Get-Date
        $ui.VoiceQueue = New-Object System.Collections.Generic.Queue[string]
        $ui.VoiceTimer = New-Object Windows.Forms.Timer; $ui.VoiceTimer.Interval = 80
        $ui.VoiceTimer.Add_Tick({ try { if ($ui.VoiceQueue.Count -gt 0 -and (Get-Date) -ge $ui.VoiceBusyUntil) { Play-RtText ($ui.VoiceQueue.Dequeue()) } elseif ($ui.VoiceQueue.Count -eq 0) { $ui.VoiceTimer.Stop() } } catch { $ui.VoiceTimer.Stop() } })
    } catch { $ui.RtOk = $false; $ui.SpeechError = $_.Exception.Message }
    return $ui.RtOk
}
# the voice chosen in the menu, otherwise the first one for the program language
function Get-RtVoices {
    try { $null = [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]; return @([Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices) } catch { return @() }
}
function Get-RtVoice {
    $all = Get-RtVoices
    if ($cfg.Voice -and $cfg.Voice -ne 'sapi') { $v = @($all | Where-Object { $_.Id -eq $cfg.Voice })[0]; if ($v) { return $v } }
    $v = @($all | Where-Object { ([string]$_.Language).StartsWith([string]$cfg.Lang + '-') -or [string]$_.Language -eq [string]$cfg.Lang })[0]
    return $v
}
function Play-RtText([string]$text) {
    try { $ui.RtSynth.Options.SpeakingRate = $RtRates[(Get-SpeakRate)] } catch { }
    $op = $ui.RtSynth.SynthesizeTextToStreamAsync($text)
    $task = $ui.RtAsTask.MakeGenericMethod([Windows.Media.SpeechSynthesis.SpeechSynthesisStream]).Invoke($null, @($op))
    if (-not $task.Wait(8000)) { return }
    $st = $task.Result
    $in = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($st)
    $ms = New-Object IO.MemoryStream; $in.CopyTo($ms); $in.Dispose(); $ms.Position = 0
    # length of the sound from the WAV header (bytes per second at offset 28), so the next announcement waits for the end
    $bytes = $ms.ToArray(); $bps = [BitConverter]::ToInt32($bytes, 28); $secs = 0.5; if ($bps -gt 0) { $secs = ($bytes.Length - 44) / [double]$bps }
    if ($ui.VoicePlayer) { try { $ui.VoicePlayer.Stop(); $ui.VoicePlayer.Dispose() } catch { } }
    $ui.VoicePlayer = New-Object System.Media.SoundPlayer $ms
    $ui.VoicePlayer.Play()
    $ui.VoiceBusyUntil = (Get-Date).AddSeconds($secs + 0.15)
}
function Stop-Voice {
    try { if ($ui.VoiceQueue) { $ui.VoiceQueue.Clear() }; if ($ui.VoicePlayer) { $ui.VoicePlayer.Stop() }; $ui.VoiceBusyUntil = Get-Date } catch { }
    if ($ui.Speech) { try { $ui.Speech.SpeakAsyncCancelAll() } catch { } }
}
function Say([string]$text, [switch]$Queue) {
    if ($cfg.Speak -ne '1' -or -not $text) { return }
    $clean = Get-SpeakText $text
    if (Use-Reader) {
        $target = [Windows.Forms.Form]::ActiveForm; if (-not $target) { $target = $form }
        if ($GlutOk -and [PINGdBmUI.Glut]::Announce($target, $clean)) { return }
        if ($cfg.SpeakOut -eq 'reader') { return }   # never a second voice over the screen reader
    }
    if (Get-RtSpeech) {
        try {
            if ($Queue -and (Get-Date) -lt $ui.VoiceBusyUntil) { $ui.VoiceQueue.Enqueue($clean); $ui.VoiceTimer.Start(); return }
            $ui.VoiceQueue.Clear(); Play-RtText $clean; return
        } catch { $ui.SpeechError = $_.Exception.Message }
    }
    try {
        if (-not $ui.Speech) {
            Add-Type -AssemblyName System.Speech
            $sp = New-Object System.Speech.Synthesis.SpeechSynthesizer
            $sp.SetOutputToDefaultAudioDevice()
            foreach ($v in $sp.GetInstalledVoices()) { if ($v.Enabled -and $v.VoiceInfo.Culture.TwoLetterISOLanguageName -eq [string]$cfg.Lang) { $sp.SelectVoice($v.VoiceInfo.Name); break } }
            $ui.Speech = $sp
        }
        $ui.Speech.Rate = $SpeakRates[(Get-SpeakRate)]
        if (-not $Queue) { $ui.Speech.SpeakAsyncCancelAll() }
        [void]$ui.Speech.SpeakAsync($clean)
    } catch { $ui.SpeechError = $_.Exception.Message }
}
function Set-Voice([string]$id) {
    Stop-Voice
    $cfg.Voice = $id; Save-Config
    $ui.RtOk = $null; $ui.RtSynth = $null
    if ($ui.Speech) { try { $ui.Speech.Dispose() } catch { }; $ui.Speech = $null }
    Say (T 'acc.voice.test')
}
# expert mode for screen reader users: every control is still named, but the long explanations are left out
function Test-Expert { return ($cfg.SpeakExpert -eq '1') }
function Set-Expert([bool]$on) {
    $cfg.SpeakExpert = $(if ($on) { '1' } else { '0' }); Save-Config
    Apply-AccessHelp
    Say (T $(if ($on) { 'acc.expert.on' } else { 'acc.expert.off' }))
}
# explanations as accessible description (read by the screen reader after the name) - not in expert mode
function Apply-AccessHelp {
    foreach ($kv in @($ui.HelpMap.GetEnumerator())) {
        $ctlX = $kv.Key; $hmKey = 'hm.' + [string]$kv.Value; $hmTxt = T $hmKey
        try {
            if ($hmTxt -ne $hmKey) { $ctlX.AccessibleDescription = $(if (Test-Expert) { $null } else { $hmTxt }) }
            if (-not $ctlX.AccessibleName) { if ($ctlX -is [Windows.Forms.ButtonBase] -or $ctlX -is [Windows.Forms.CheckBox]) { $ctlX.AccessibleName = $ctlX.Text } }
        } catch { }
    }
}
function Set-SpeakRate([int]$i) {
    $i = [math]::Max(0, [math]::Min(4, $i)); $cfg.SpeakRate = [string]$i; $cfg.SpeakSet = '1'; Save-Config
    Say (T ('acc.rate.' + $i))
}
function Set-SpeakOut([string]$v) {
    $cfg.SpeakOut = $v; $cfg.SpeakSet = '1'; $ui.ReaderCheckedAt = $null; Save-Config
    if ($v -ne 'reader') { Stop-Voice }
    Say (T ('acc.out.' + $v))
}
function Get-ResultSpeech($r) {
    if (-not $r) { return (T 'acc.noresult') }
    if ($null -eq $r.Down -and $null -eq $r.Up) { return (T 'acc.failed') }
    $t = TF 'acc.result' (Format-Speed $r.Down) (Format-Speed $r.Up) (Show $r.Ping)
    if (Test-Expert) { try { $gr = [string](Get-BloatGrade $r); if ($gr) { $t += ' ' + (TF 'acc.result.grade' $gr) } } catch { }; return $t }
    $pct = Pct-Raw $r.Down (Tarif-Down); if ($null -ne $pct) { $t += ' ' + (TF 'acc.result.pct' $pct) }
    try { $gr = [string](Get-BloatGrade $r); if ($gr) { $t += ' ' + (TF 'acc.result.grade' $gr) } } catch { }
    try { if ($r.Time) { $t += ' ' + (TF 'acc.result.time' ([datetime]$r.Time).ToString('HH:mm')) } } catch { }
    return $t
}
# what the history chart shows right now, in words (for help mode and screen readers)
function Get-ChartSpeech {
    $vis = @($ui.Vis); if ($vis.Count -lt 2) { return (T 'acc.chart.empty') }
    $pings = @($vis | Where-Object { -not $_.Loss -and $null -ne $_.Ping } | ForEach-Object { [double]$_.Ping })
    $loss = @($vis | Where-Object { $_.Loss }).Count; $probs = @($vis | Where-Object { $_.Problem }).Count
    $t0 = $vis[0].Time.ToString('t', $Cul); $t1 = $vis[-1].Time.ToString('t', $Cul)
    $txt = TF 'acc.chart.range' $t0 $t1
    if ($pings.Count) { $m = $pings | Measure-Object -Average -Minimum -Maximum; $txt += ' ' + (TF 'acc.chart.ping' ([int]$m.Average) ([int]$m.Minimum) ([int]$m.Maximum)) }
    $sc5 = @($vis | Where-Object { $null -ne $_.Sc5 } | ForEach-Object { [double]$_.Sc5 }); if ($sc5.Count) { $txt += ' ' + (TF 'acc.chart.sig' '5G' ([int]($sc5 | Measure-Object -Average).Average)) }
    $sc4 = @($vis | Where-Object { $null -ne $_.Sc4 } | ForEach-Object { [double]$_.Sc4 }); if ($sc4.Count) { $txt += ' ' + (TF 'acc.chart.sig' '4G' ([int]($sc4 | Measure-Object -Average).Average)) }
    if ($loss -gt 0) { $txt += ' ' + (TF 'acc.chart.loss' $loss) } else { $txt += ' ' + (T 'acc.chart.noloss') }
    if ($probs -gt 0) { $txt += ' ' + (TF 'acc.chart.probs' $probs) }
    return $txt
}
function Get-StatusSpeech {
    $t = ''
    if ($ui.Last -and $null -ne $ui.Last.Ping -and -not $ui.Last.Loss) { $t = TF 'acc.status' (Show $ui.Last.Ping) } else { $t = T 'acc.status.none' }
    if ($ui.NetRate -and $null -ne $ui.NetRate.Down) { $t += ' ' + (TF 'acc.status.net' (Format-Speed $ui.NetRate.Down) (Format-Speed $ui.NetRate.Up)) }
    if ($sync.SpeedRunning) { $t += ' ' + (T 'acc.status.testing') }
    if ($cfg.LongEnd) { $t += ' ' + (T 'acc.status.long') }
    return $t
}
# announce the phases of a speed test and its result (only when reading aloud is on)
function Step-Speech {
    if ($cfg.Speak -ne '1') { $ui.SaidPhase = $null; return }
    if (-not $ui.SaidHello -and -not $ui.Splash) { $ui.SaidHello = $true; Say (T 'acc.welcome'); return }
    $ph = if ($sync.SpeedRunning) { [string]$sync.SpeedPhase } else { '' }
    if ($ph -ne $ui.SaidPhase) {
        $ui.SaidPhase = $ph
        if ($ph) { $k = 'acc.phase.' + $ph; $txt = T $k; if ($txt -ne $k) { Say $txt } }
    }
}
function Toggle-Speak {
    $cfg.Speak = $(if ($cfg.Speak -eq '1') { '0' } else { '1' }); $cfg.SpeakSet = '1'; Save-Config
    if ($nav) { $nav.AccessOn = ($cfg.Speak -eq '1' -or $cfg.BigText -eq '1'); $nav.Invalidate() }
    if ($cfg.Speak -eq '1') { $ui.SaidHello = $true; Say ((T 'acc.on') + ' ' + (T 'acc.keys')) }
    else { Stop-Voice }
}
function Toggle-BigText {
    if ($sync.SpeedRunning) { [void](Show-Msg @((T 'acc.wait'), $AppTitle)); return }
    $cfg.BigText = $(if ($cfg.BigText -eq '1') { '0' } else { '1' }); Save-Config
    $ui.Restart = $true; $ui.ForceClose = $true; $form.Close()
}
# light / dark at the click of a button, immediately and without restarting
# light/dark and the accent colour change live: every colour in use is mapped from old to new, no restart
function Set-ThemeLive([bool]$dark, [int]$accent = -1) {
    if (-not $GlutOk) { return }
    if ($dark -eq $script:ThemeDark -and ($accent -lt 0 -or $accent -eq [PINGdBmUI.Glut]::AccentIndex)) { return }
    $glutKeys = @('Bg2', 'Card', 'Line', 'Ink', 'Muted', 'Track', 'Tick', 'AccentText', 'Accent', 'AccentDeep', 'AccentLight')
    $old = @{}; foreach ($k in @($C.Keys)) { $old['c' + $k] = $C[$k] }
    foreach ($k in $glutKeys) { $old['g' + $k] = [PINGdBmUI.Glut]::$k }
    $script:ThemeDark = $dark; [PINGdBmUI.Glut]::Dark = $dark
    if ($accent -ge 0) { [PINGdBmUI.Glut]::AccentIndex = $accent }
    Set-Palette
    try { $BrText.Color = $C.Ink; $BrSub.Color = $C.Text; $BrWhite.Color = $C.White; $BrLabelBg.Color = [Drawing.Color]::FromArgb(235, $C.White) } catch { }
    $map = New-Object 'System.Collections.Generic.Dictionary[int,System.Drawing.Color]'
    foreach ($k in $old.Keys) {
        $o = $old[$k]; if ($o -isnot [Drawing.Color]) { continue }
        $n = if ($k.StartsWith('c')) { $C[$k.Substring(1)] } else { [PINGdBmUI.Glut]::($k.Substring(1)) }
        if ($o.ToArgb() -ne $n.ToArgb() -and -not $map.ContainsKey($o.ToArgb())) { $map[$o.ToArgb()] = $n }
    }
    $forms = @(); foreach ($fm in [Windows.Forms.Application]::OpenForms) { $forms += $fm }
    if ($forms -notcontains $form) { $forms += $form }
    foreach ($fm in $forms) { try { $fm.SuspendLayout(); [PINGdBmUI.Glut]::Retheme($fm, $map); $fm.ResumeLayout() } catch { } }
    foreach ($fm in $forms) { try { $fm.Refresh() } catch { } }
    if ($nav) { $nav.ThemeTip = $(if ($ThemeDark) { T 'nav.theme.light' } else { T 'nav.theme.dark' }) }
}
function Toggle-Theme {
    $want = -not $ThemeDark
    $cfg.Theme = $(if ($want) { 'dark' } else { 'light' }); Save-Config
    Set-ThemeLive $want
}
function Show-AccessMenu {
    $m = New-Object Windows.Forms.ContextMenuStrip; $m.Font = $FontUi; $m.AccessibleName = T 'nav.access.tip'
    $i1 = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.speak')); $i1.Checked = ($cfg.Speak -eq '1'); $i1.Add_Click({ Toggle-Speak })
    $iR = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.rate'))
    for ($k = 0; $k -lt 5; $k++) { $it = New-Object Windows.Forms.ToolStripMenuItem((T ('acc.rate.name.' + $k))); $it.Tag = $k; $it.Checked = ((Get-SpeakRate) -eq $k); $it.Add_Click({ Set-SpeakRate ([int]$this.Tag) }); [void]$iR.DropDownItems.Add($it) }
    $iO = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.out'))
    foreach ($v in @('auto', 'voice', 'reader')) { $it = New-Object Windows.Forms.ToolStripMenuItem((T ('acc.out.name.' + $v))); $it.Tag = $v; $it.Checked = ([string]$cfg.SpeakOut -eq $v); $it.Add_Click({ Set-SpeakOut ([string]$this.Tag) }); [void]$iO.DropDownItems.Add($it) }
    $iE = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.expert')); $iE.Checked = (Test-Expert); $iE.Add_Click({ Set-Expert (-not (Test-Expert)) })
    $iV = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.voice'))
    $vAuto = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.voice.auto')); $vAuto.Tag = ''; $vAuto.Checked = (-not $cfg.Voice); $vAuto.Add_Click({ Set-Voice ([string]$this.Tag) }); [void]$iV.DropDownItems.Add($vAuto)
    foreach ($vv in @(Get-RtVoices | Sort-Object { -not ([string]$_.Language).StartsWith([string]$cfg.Lang) }, DisplayName)) {
        $it = New-Object Windows.Forms.ToolStripMenuItem(([string]$vv.DisplayName + '  (' + [string]$vv.Language + ')')); $it.Tag = [string]$vv.Id; $it.Checked = ($cfg.Voice -eq [string]$vv.Id)
        $it.Add_Click({ Set-Voice ([string]$this.Tag) }); [void]$iV.DropDownItems.Add($it)
    }
    $vS = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.voice.sapi')); $vS.Tag = 'sapi'; $vS.Checked = ($cfg.Voice -eq 'sapi'); $vS.Add_Click({ Set-Voice ([string]$this.Tag) }); [void]$iV.DropDownItems.Add($vS)
    $i2 = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.big')); $i2.Checked = ($cfg.BigText -eq '1'); $i2.Add_Click({ Toggle-BigText })
    $i3 = New-Object Windows.Forms.ToolStripMenuItem((T 'acc.menu.keys')); $i3.Add_Click({ Say (T 'acc.keys'); [void](Show-Msg @((T 'acc.keys.list'), $AppTitle)) })
    foreach ($x in @($i1, $iR, $iO, $iV, $iE, (New-Object Windows.Forms.ToolStripSeparator), $i2, (New-Object Windows.Forms.ToolStripSeparator), $i3)) { [void]$m.Items.Add($x) }
    if ($GlutOk) { [PINGdBmUI.Glut]::StyleMenu($m) }
    # below the symbol in the bar (also when opened with F9 or the keyboard)
    $p = New-Object Drawing.Point(($form.ClientSize.Width - (S 320)), (S 60))
    $m.Show($form, $p); $m.Focus() | Out-Null
}
# keys that work everywhere in the main window (also without a mouse)
function Invoke-AccessKey($e) {
    switch ([string]$e.KeyCode) {
        'F1' { Say (T 'acc.keys'); if ($cfg.Speak -ne '1') { [void](Show-Msg @((T 'acc.keys.list'), $AppTitle)) }; return $true }
        'F2' {
            if ($sync.SpeedRunning) { $sync.SpeedCancel = $true; Say (T 'acc.cancelled'); return $true }
            if ($ui.HelpMode) { Set-HelpMode $false }
            if ($GlutOk) { Set-NavPage 0; Invoke-HomeAction 'start' } else { [void](Invoke-ManualSpeedTest) }
            Say (T 'acc.started'); return $true
        }
        'F3' { $r = $ui.LastSpeed; Say (Get-ResultSpeech $r); return $true }
        'F4' { Say (Get-StatusSpeech); return $true }
        'F6' { Toggle-Speak; return $true }
        'F7' { Set-SpeakRate ((Get-SpeakRate) - 1); return $true }
        'F8' { Set-SpeakRate ((Get-SpeakRate) + 1); return $true }
        'F9' { Show-AccessMenu; return $true }
        'F5' { Set-HelpMode (-not $ui.HelpMode); return $true }
    }
    # Ctrl+1 ... Ctrl+4: switch area (Messen, Empfang, Verlauf, Extras)
    if ($e.Control -and $GlutOk -and [string]$e.KeyCode -match '^D([1-4])$') {
        $ix = [int]$matches[1] - 1
        if ($ix -lt $nav.Hidden.Length -and $nav.Hidden[$ix]) { return $true }
        Set-NavPage $ix; Say $nav.Items[$ix]; return $true
    }
    return $false
}

function Get-HelpText([string]$id) {
    if (-not $id) { return '' }
    $key = $id -replace '^i:', ''
    $base = $key -replace '^chip\d+$', 'chip'
    $txt = T ('hm.' + $base); if ($txt -eq ('hm.' + $base)) { return '' }
    $r = $ui.LastSpeed; $l = $ui.Last
    $live = ''
    try {
    switch -regex ($key) {
        '^tile0$' { if ($r -and $null -ne $r.Down) { $live = TF 'hm.live.down' (Format-Speed $r.Down) (Show (Pct-Raw $r.Down (Tarif-Down))) (Show (Tarif-Down)) } }
        '^tile1$' { if ($r -and $null -ne $r.Up) { $live = TF 'hm.live.up' (Format-Speed $r.Up) (Show (Pct-Raw $r.Up (Tarif-Up))) (Show (Tarif-Up)) } }
        '^tile2$' { if ($r -and $null -ne $r.Ping) { $live = TF 'hm.live.ping' (Show $r.Ping) (Show $r.PingDown) (Show $r.PingUp) ([string](Get-BloatGrade $r)) } }
        '^status$' { if ($l) { $live = TF 'hm.live.status' (Show $l.Ping) $sync.RouterIp } }
        '^net$' { if ($ui.NetRate -and $null -ne $ui.NetRate.Down) { $live = TF 'hm.live.net' (Format-Speed $ui.NetRate.Down) (Format-Speed $ui.NetRate.Up) } }
        '^ip$' { $live = TF 'hm.live.ip' $sync.RouterIp $(if ($cfg.IpAuto -ne '0') { T 'hm.ip.auto' } else { T 'hm.ip.manual' }) }
        '^(start|again)$' { $live = TF 'hm.live.budget' ([int](Get-SpeedBudget)) }
        '^gauge$' {
            $live = TF 'hm.live.scale' ([string]([PINGdBmUI.Glut]::ScaleLabels[-1] / 1000) + ' Gbit/s')
            if ($sync.SpeedRunning -and $null -ne $sync.SpeedLive) { $live = (TF 'hm.live.now' (Format-Speed $sync.SpeedLive)) + "`n" + $live }
            elseif ($r) { $live = (Get-ResultSpeech $r) + "`n" + $live }
        }
        '^(details|again)$' { if ($r) { $live = Get-ResultSpeech $r } }
        '^chart$' { $live = Get-ChartSpeech }
        '^chip(\d+)$' { $ci = [int]$matches[1]; if ($homeView -and $ci -lt $homeView.Chips.Length) { $ch = $homeView.Chips[$ci]; $live = (TF 'hm.live.chip' $ch.Text) + ' ' + (T ('hm.chip.lvl' + [math]::Min(2, [int]$ch.Level))) } }
    }
    } catch { }
    if ($live) { $txt += "`n`n" + $live }
    return $txt
}
function Show-HelpFor([string]$id) {
    if (-not $ui.HelpMode) { return }
    $txt = Get-HelpText $id
    Show-HelpText $txt
}
# shows (and with announcements on: speaks) an explanation next to the mouse, in whichever window is in front
function Show-HelpText([string]$txt) {
    $win = [Windows.Forms.Form]::ActiveForm; if (-not $win) { $win = $form }
    if (-not $txt) { try { $helpTip.Hide($win) } catch { }; return }
    if ($txt -eq $ui.LastHelpText -and $ui.LastHelpAt -and ((Get-Date) - $ui.LastHelpAt).TotalSeconds -lt 2) { return }
    $ui.LastHelpText = $txt; $ui.LastHelpAt = Get-Date
    Say $txt
    $p = $win.PointToClient([Windows.Forms.Cursor]::Position)
    if ($GlutOk) { [PINGdBmUI.Glut]::ShowTip($helpTip, $txt, $win, (New-Object Drawing.Point(($p.X + (S 12)), ($p.Y + (S 34)))), 25000) } else { $helpTip.Show($txt, $win, ($p.X + 12), ($p.Y + 34), 25000) }
}
# what a control says about itself: its own text, its field name, the hint shown on hover; in a card all values of the card
function Get-CtlSpeech($ctlX) {
    if (-not $ctlX) { return '' }
    $parts = New-Object System.Collections.Generic.List[string]
    $tip = ''; try { $tip = [string]$tips.GetToolTip($ctlX) } catch { }
    if ($ctlX -is [Windows.Forms.Label] -and $ctlX.Parent -and @($ctlX.Parent.Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Visible -and $_.Text }).Count -ge 2 -and $ctlX.Parent -ne $form) {
        foreach ($l in @($ctlX.Parent.Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Visible -and $_.Text } | Sort-Object Top, Left)) { $parts.Add($l.Text) }
        if (-not $tip) { try { $tip = [string]$tips.GetToolTip($ctlX.Parent) } catch { } }
    } elseif ($ctlX -is [Windows.Forms.CheckBox]) { $parts.Add($ctlX.Text + ': ' + $(if ($ctlX.Checked) { T 'acc.on.short' } else { T 'acc.off.short' })) }
    elseif ($ctlX -is [Windows.Forms.ComboBox]) { $parts.Add(([string]$ctlX.AccessibleName + ': ' + [string]$ctlX.Text).TrimStart(': ')) }
    elseif ($ctlX -is [Windows.Forms.NumericUpDown]) { $parts.Add(([string]$ctlX.AccessibleName + ': ' + [string]$ctlX.Value).TrimStart(': ')) }
    elseif ($ctlX -is [Windows.Forms.TextBox]) { if ($ctlX.UseSystemPasswordChar) { $parts.Add([string]$ctlX.AccessibleName) } else { $parts.Add(([string]$ctlX.AccessibleName + ': ' + $ctlX.Text).TrimStart(': ')) } }
    elseif ($ctlX -is [Windows.Forms.ListView]) { $parts.Add((TF 'acc.list' $ctlX.Items.Count)); foreach ($it in @($ctlX.Items | Select-Object -First 3)) { $parts.Add((@($it.SubItems | ForEach-Object { $_.Text }) -join ', ')) } }
    elseif ($ctlX -is [Windows.Forms.RichTextBox]) { $t = [string]$ctlX.Text; if ($t.Length -gt 1500) { $t = $t.Substring(0, 1500) }; $parts.Add($t) }
    elseif ($ctlX.Text -and -not ($ctlX -is [Windows.Forms.Form])) { $parts.Add($ctlX.Text) }
    elseif ($ctlX.AccessibleName) { $parts.Add([string]$ctlX.AccessibleName) }
    if (-not (Test-Expert)) {
        if ($ctlX.AccessibleDescription) { $parts.Add([string]$ctlX.AccessibleDescription) }
        if ($tip -and -not ($parts -contains $tip)) { $parts.Add($tip) }
    }
    return (($parts | Where-Object { $_ }) -join '. ')
}
# the whole window, top to bottom (F1 in every window)
function Get-FormSpeech($root) {
    $out = New-Object System.Collections.Generic.List[string]
    if ($root -is [Windows.Forms.Form]) { $out.Add(($root.Text -replace '\s*·\s*PINGdBm$', '')) }
    foreach ($ctlX in @($root.Controls | Where-Object { $_.Visible } | Sort-Object Top, Left)) {
        if ($ctlX -is [PINGdBmUI.DrawnControl]) { foreach ($t in $ctlX.AccessTexts()) { $out.Add($t) }; foreach ($a in $ctlX.Actionable()) { $out.Add($ctlX.NameOf($a.Value)) }; continue }
        if ($ctlX -is [Windows.Forms.Label] -or $ctlX -is [Windows.Forms.ButtonBase] -or $ctlX -is [Windows.Forms.ComboBox] -or $ctlX -is [Windows.Forms.TextBox] -or $ctlX -is [Windows.Forms.NumericUpDown] -or $ctlX -is [Windows.Forms.ListView] -or $ctlX -is [Windows.Forms.RichTextBox]) {
            $t = if ($ctlX -is [Windows.Forms.Label]) { $ctlX.Text } else { Get-CtlSpeech $ctlX }; if ($t) { $out.Add($t) }
        }
        if ($ctlX.Controls.Count -gt 0 -and -not ($ctlX -is [Windows.Forms.ComboBox]) -and -not ($ctlX -is [Windows.Forms.NumericUpDown])) { $sub = Get-FormSpeech $ctlX; if ($sub) { $out.Add($sub) } }
    }
    return (($out | Where-Object { $_ }) -join '. ')
}
# hover in help mode and keyboard focus with announcements: every control explains itself, in every window
function Hook-Help($root) {
    if (-not $ui.HelpHooked) { $ui.HelpHooked = New-Object 'System.Collections.Generic.HashSet[object]' }
    foreach ($ctlX in $root.Controls) {
        if ($ui.HelpHooked.Add($ctlX)) {
            if ($ctlX -is [PINGdBmUI.DrawnControl]) {
                if ($ctlX -ne $nav -and $ctlX -ne $homeView) {
                    $ctlX.Add_HoverChanged({ if ($ui.HelpMode -and $this.HoverId) { $n = $this.NameOf($this.HoverId); if (-not $n) { $n = ($this.AccessTexts() -join '. ') }; Say $n } })
                    $ctlX.Add_FocusItemChanged({ if ($ui.HelpMode) { Show-HelpText $this.FocusedName } elseif (-not (Use-Reader)) { Say $this.FocusedName } })
                }
            } elseif (-not $ui.HelpMap.ContainsKey($ctlX)) {
                $ctlX.Add_MouseEnter({ if ($ui.HelpMode) { Show-HelpText (Get-CtlSpeech $this) } })
            }
            # selection lists (router, language, ...): opening, every entry moved to, and the choice are announced
            if ($ctlX -is [Windows.Forms.ComboBox]) {
                if ($GlutOk) { [PINGdBmUI.Glut]::WatchCombo($ctlX) }
                $ctlX.Add_DropDown({ if ($cfg.Speak -eq '1' -and -not (Use-Reader)) { Say ((([string]$this.AccessibleName + ': ').TrimStart(': ')) + (TF 'acc.list.open' $this.Items.Count)) } })
                $ctlX.Add_SelectedIndexChanged({ if ($cfg.Speak -eq '1' -and -not (Use-Reader) -and ($this.Focused -or $this.DroppedDown)) { $t0 = [string]$this.Text; if ($t0 -ne $ui.LastComboSay -or -not $ui.LastComboAt -or ((Get-Date) - $ui.LastComboAt).TotalSeconds -gt 1.5) { $ui.LastComboSay = $t0; $ui.LastComboAt = Get-Date; Say ((T 'acc.chosen') + ' ' + $t0) } } })
            }
            if (-not ($ctlX -is [PINGdBmUI.DrawnControl])) { $ctlX.Add_GotFocus({ if ($cfg.Speak -eq '1' -and -not (Use-Reader) -and [Windows.Forms.Control]::MouseButtons -eq 'None') { Say (Get-CtlSpeech $this) } }) }
        }
        if ($ctlX.Controls.Count -gt 0 -and -not ($ctlX -is [Windows.Forms.NumericUpDown])) { Hook-Help $ctlX }
    }
}
# every extra window: same keys, help mode and announcements as the main window
function Hook-Dialog($f) {
    try {
        if (-not $f.Modal -and -not $f.Tag.CloseHooked) {
            $stack = New-Object System.Collections.Stack; $stack.Push($f)
            while ($stack.Count) { $c0 = $stack.Pop(); foreach ($ch in $c0.Controls) { $stack.Push($ch); if ($ch -is [Windows.Forms.Button] -and $ch.DialogResult -ne 'None') { $ch.Add_Click({ try { $fm = $this.FindForm(); if ($fm -and -not $fm.Modal) { $fm.Close() } } catch { } }) } } }
        }
        Hook-Help $f
        $f.KeyPreview = $true
        $f.Add_KeyDown({
            $k = [string]$_.KeyCode
            if ($k -eq 'F1') { $t = Get-FormSpeech $this; if ($cfg.Speak -eq '1') { Say $t } else { Show-HelpText (T 'acc.dialog.keys') }; $_.Handled = $true }
            elseif ($k -eq 'F5') { Set-HelpMode (-not $ui.HelpMode); $_.Handled = $true }
            elseif ($k -eq 'Escape' -and $ui.HelpMode) { Set-HelpMode $false; $_.Handled = $true; $_.SuppressKeyPress = $true }
            elseif ($k -in @('F3', 'F4', 'F6', 'F7', 'F8')) { try { [void](Invoke-AccessKey $_) } catch { }; $_.Handled = $true }
        })
        if ($cfg.Speak -eq '1' -and -not (Use-Reader) -and -not ($f -is [PINGdBmUI.GlutDialog])) { Say (($f.Text -replace '\s*·\s*PINGdBm$', '') + '. ' + (T 'acc.dialog.open')) }
    } catch { }
}
function Set-HelpMode([bool]$on) {
    $ui.HelpMode = $on
    if ($on) { foreach ($fm in @([Windows.Forms.Application]::OpenForms)) { try { Hook-Help $fm } catch { } } }
    if ($nav) { $nav.HelpMode = $on; $nav.Invalidate() }
    if ($homeView) { $homeView.HelpMode = $on }
    $lblAsk.Text = $(if ($on) { T 'hm.bar' } else { T 'ask.label' }); $lblAsk.ForeColor = $(if ($on) { [PINGdBmUI.Glut]::AccentText } else { $C.Text })
    Layout-AskBar
    if ($on) { $form.Cursor = [Windows.Forms.Cursors]::Help; Show-HelpFor 'intro' } else { $form.Cursor = [Windows.Forms.Cursors]::Default; foreach ($fm in @([Windows.Forms.Application]::OpenForms)) { try { $helpTip.Hide($fm) } catch { } } }
}
function Add-Help($ctl, [string]$key) {
    if (-not $ctl) { return }
    $ui.HelpMap[$ctl] = $key
    $ctl.Add_MouseEnter({ if ($ui.HelpMode) { Show-HelpFor ([string]$ui.HelpMap[$this]) } })
}
if ($GlutOk) { try { [PINGdBmUI.GlutDialog]::add_AnyShown({ param($snd, $ev) Hook-Dialog $snd }) } catch { } }
if ($GlutOk) {
    $nav.Add_HoverChanged({ Show-HelpFor ([string]$this.HoverId) })
    $homeView.Add_HoverChanged({ Show-HelpFor ([string]$this.HoverId) })
}
foreach ($hp in @(@($cmbModel, 'router'), @($txtIp, 'ip'), @($txtPw, 'pw'), @($chkRemember, 'remember'), @($btnConnect, 'connect'), @($chkAwake, 'awake'), @($chkTop, 'ontop'),
                  @($btnTools, 'tools'), @($btnCheck, 'check'), @($btnLegend, 'legend'), @($pic, 'chart'), @($btnFind, 'find'), @($txtPlace, 'place'), @($btnMeasure, 'measure'),
                  @($chkTone, 'tone'), @($numTarif, 'tariff'), @($txtAsk, 'ask'), @($btnAsk, 'ask'), @($lblNet, 'net'), @($lblAsk, 'ask'))) { Add-Help $hp[0] $hp[1] }
try {
    Hook-Help $form; Set-AccessNames $form
    # every control with a help text: name and explanation also for screen readers and keyboard users
    Apply-AccessHelp
    $cmbModel.AccessibleName = $lblModel.Text.TrimEnd(':'); $txtIp.AccessibleName = $lblIp.Text.TrimEnd(':'); $txtPw.AccessibleName = $lblPw.Text.TrimEnd(':')
    $txtPlace.AccessibleName = (T 'find.place').TrimEnd(':')
} catch { }
$form.KeyPreview = $true
$form.Add_KeyDown({
    if ($_.KeyCode -eq [Windows.Forms.Keys]::Escape -and $ui.HelpMode) { Set-HelpMode $false; $_.Handled = $true; return }
    try { if (Invoke-AccessKey $_) { $_.Handled = $true; $_.SuppressKeyPress = $true } } catch { }
})

# ---- system information (Windows only, nothing installed): processor, graphics, memory, drives, network, battery, devices with problems
function Show-SystemInfo {
    $f = New-Dialog ((T 'sys.title') + '  ·  ' + $AppTitle) 760 600
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 14), (S 14), (S 732), (S 520)); $lv.Font = $FontUi
    [void]$lv.Columns.Add((T 'sys.col.item'), (S 230)); [void]$lv.Columns.Add((T 'sys.col.value'), (S 480))
    $f.Controls.Add($lv)
    $bCopy = New-Button $f (T 'tester.copy') 14 548 180 34 $false
    $bSave = New-Button $f (T 'tester.save') 204 548 180 34 $false
    $bClose = New-Button $f (T 'btn.close') 626 548 120 34 $true; $bClose.DialogResult = 'OK'; $f.AcceptButton = $bClose
    # visible right away: what is being read and how far it is (reading Windows takes a few seconds)
    $lLoad = New-Object Windows.Forms.Label; $lLoad.Font = $FontTitle; $lLoad.ForeColor = $C.Ink; $lLoad.BackColor = $C.White
    $lLoad.TextAlign = 'MiddleCenter'; $lLoad.SetBounds((S 14), (S 14), (S 732), (S 520)); $lLoad.Text = T 'sys.loading'
    $lv.Visible = $false   # the list appears only when it is complete (no empty table lines while loading)
    $f.Controls.Add($lLoad); $lLoad.BringToFront()
    $pLoad = $null
    if ($GlutOk) { $pLoad = New-Object PINGdBmUI.SlimBar; $pLoad.Maximum = 9; $pLoad.Value = 0; $pLoad.SetBounds((S 230), (S 340), (S 300), (S 6)); $f.Controls.Add($pLoad); $pLoad.BringToFront() }
    $ui.SysLoad = @{ L = $lLoad; P = $pLoad; N = 0 }
    $f.Cursor = [Windows.Forms.Cursors]::WaitCursor
    $f.Add_Shown({
        $this.Refresh()
        try { Fill-SystemInfo $lv } finally {
            $this.Cursor = [Windows.Forms.Cursors]::Default
            $sl = $ui.SysLoad; $ui.SysLoad = $null
            if ($sl) { $sl.L.Visible = $false; if ($sl.P) { $sl.P.Visible = $false } }
            $lv.Visible = $true
        }
    })
    $bCopy.Tag = $lv; $bSave.Tag = $lv
    $bCopy.Add_Click({ try { [Windows.Forms.Clipboard]::SetText((Get-ListText $this.Tag)); $this.Text = T 'tester.copied' } catch { } })
    $bSave.Add_Click({ try { $pth = Join-Path $ui.LogDir ('system-info_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm') + '.txt'); [IO.File]::WriteAllText($pth, (Get-ListText $this.Tag), [Text.Encoding]::UTF8); $this.Text = [char]0x2713 + ' ' + (Split-Path $pth -Leaf) } catch { } })
    [void]$f.ShowDialog($form); $f.Dispose()
}
# ---- Gaming-Check: one minute of pings (10 per second) like game traffic: lag, jitter, packet loss and spikes, judged per type of game
function Get-GameStats($list) {
    $all = @($list); $n = $all.Count
    $ok = @($all | Where-Object { -not [double]::IsNaN($_) })
    $st = @{ N = $n; Lost = $n - $ok.Count; Loss = 0.0; Avg = $null; Med = $null; Jit = $null; P95 = $null; Max = $null; Spikes = 0 }
    if ($n -gt 0) { $st.Loss = 100.0 * $st.Lost / $n }
    if ($ok.Count -eq 0) { return $st }
    $sorted = @($ok | Sort-Object)
    $st.Avg = ($ok | Measure-Object -Average).Average
    $st.Med = $sorted[[int][math]::Floor(($sorted.Count - 1) / 2)]
    $st.P95 = $sorted[[int][math]::Floor(($sorted.Count - 1) * 0.95)]
    $st.Max = $sorted[$sorted.Count - 1]
    $d = 0.0; $dn = 0; $prev = $null
    foreach ($v in $all) { if ([double]::IsNaN($v)) { $prev = $null; continue }; if ($null -ne $prev) { $d += [math]::Abs($v - $prev); $dn++ }; $prev = $v }
    if ($dn -gt 0) { $st.Jit = $d / $dn } else { $st.Jit = 0.0 }
    foreach ($v in $ok) { if ($v -ge 100 -or $v -ge $st.Med + 50) { $st.Spikes++ } }
    return $st
}
function Get-GameLevel($st, [string]$kind) {
    # limits per level (very good, good, playable): average ping, jitter, loss %, spikes per minute
    $lim = @{
        shooter  = @(@(30, 5, 0.1, 0), @(50, 10, 0.5, 2), @(80, 20, 1.5, 5))
        moba     = @(@(50, 8, 0.3, 1), @(80, 15, 1.0, 3), @(120, 30, 2.0, 8))
        strategy = @(@(80, 15, 0.5, 2), @(150, 30, 2.0, 6), @(250, 60, 4.0, 12))
    }[$kind]
    if ($null -eq $st.Avg) { return 3 }
    $mins = [math]::Max(1.0, $st.N / 600.0)
    for ($i = 0; $i -lt 3; $i++) {
        $l = $lim[$i]
        if ($st.Avg -le $l[0] -and $st.Jit -le $l[1] -and $st.Loss -le $l[2] -and ($st.Spikes / $mins) -le $l[3]) { return $i }
    }
    return 3
}
function Draw-GameChart($pb, $g) {
    $gm = $ui.Game; if (-not $gm) { return }
    $g.SmoothingMode = 'AntiAlias'
    $w = $pb.ClientSize.Width; $h = $pb.ClientSize.Height; $pad = S 34
    $g.Clear($C.White)
    $vals = @($gm.Pings.ToArray()); $max = 120.0
    foreach ($v in $vals) { if (-not [double]::IsNaN($v) -and $v -gt $max) { $max = [math]::Min(1000.0, $v * 1.1) } }
    $fnt = $FontSmall; $br = New-Object Drawing.SolidBrush($C.Text); $pen = New-Object Drawing.Pen($C.Border)
    # top = better: low ping at the top
    foreach ($lv in @(0, 50, 100)) { if ($lv -le $max) { $y = [single](S 6) + ($h - (S 12)) * $lv / $max; $g.DrawLine($pen, [single]$pad, [single]$y, [single]$w, [single]$y); $g.DrawString(([string]$lv + ' ms'), $fnt, $br, [single]0, [single]($y - (S 7))) } }
    $n = [math]::Max(600, $vals.Count); $dx = ($w - $pad) / $n
    $pl = New-Object Drawing.Pen($C.Info, [single][math]::Max(1.0, (S 1.5)))
    $bad = New-Object Drawing.SolidBrush($C.Worst)
    $prev = $null
    for ($i = 0; $i -lt $vals.Count; $i++) {
        $x = [single]($pad + $i * $dx); $v = $vals[$i]
        if ([double]::IsNaN($v)) { $g.FillEllipse($bad, [single]($x - (S 2)), [single]($h - (S 8)), [single](S 4), [single](S 4)); $prev = $null; continue }
        $y = [single]((S 6) + ($h - (S 12)) * [math]::Min($v, $max) / $max)
        if ($null -ne $prev) { $g.DrawLine($pl, $prev.X, $prev.Y, $x, $y) }
        $prev = New-Object Drawing.PointF($x, $y)
    }
    $pl.Dispose(); $bad.Dispose(); $br.Dispose(); $pen.Dispose()
}
function Show-GameResult($gm) {
    $st = Get-GameStats $gm.Pings
    $fmt = { param($v) if ($null -eq $v) { '–' } else { ([double]$v).ToString('0', $Cul) } }
    $words = @((T 'home.lvl0'), (T 'home.lvl1'), (T 'game.lvl2'), (T 'game.lvl3'))
    $ls = Get-GameLevel $st 'shooter'; $lm = Get-GameLevel $st 'moba'; $lt = Get-GameLevel $st 'strategy'
    $t = (TF 'game.sum' (& $fmt $st.Avg) (& $fmt $st.Jit) ($st.Loss.ToString('0.0', $Cul)) $st.Spikes (& $fmt $st.Max)) + "`r`n`r`n"
    $t += (T 'game.kind.shooter') + ':  ' + $words[$ls] + "`r`n"
    $t += (T 'game.kind.moba') + ':  ' + $words[$lm] + "`r`n"
    $t += (T 'game.kind.strategy') + ':  ' + $words[$lt] + "`r`n`r`n"
    $tips = @()
    if ($st.Loss -gt 0.5) { $tips += T 'game.tip.loss' }
    if ($null -ne $st.Jit -and ($st.Jit -gt 10 -or $st.Spikes -gt 3)) { $tips += T 'game.tip.jitter' }
    if ($null -ne $st.Avg -and $st.Avg -gt 60) { $tips += T 'game.tip.ping' }
    if ($tips.Count -eq 0) { $tips += T 'game.tip.ok' }
    $t += ($tips -join "`r`n") + "`r`n`r`n" + (T 'game.fps')
    $gm.Res.Text = $t
    try {
        $file = Join-Path $ui.LogDir 'gaming-checks.csv'
        if (-not (Test-Path $file)) { [IO.File]::AppendAllText($file, "Zeit;Ping_ms;Jitter_ms;Verlust_Prozent;Aussetzer;Max_ms;Shooter;MOBA;Strategie`r`n", [Text.Encoding]::UTF8) }
        $row = @((Get-Date).ToString('dd.MM.yyyy HH:mm:ss'), (& $fmt $st.Avg), (& $fmt $st.Jit), $st.Loss.ToString('0.0', $Cul), $st.Spikes, (& $fmt $st.Max), $words[$ls], $words[$lm], $words[$lt]) -join ';'
        [IO.File]::AppendAllText($file, $row + "`r`n", [Text.Encoding]::UTF8)
    } catch { }
}
function Step-Game {
    $gm = $ui.Game; if (-not $gm -or -not $gm.Run) { return }
    $now = Get-Date
    if ($gm.Task) {
        if ($gm.Task.IsCompleted) {
            $ok = $false
            try { $r = $gm.Task.Result; if ($r.Status -eq [Net.NetworkInformation.IPStatus]::Success) { $gm.Pings.Add([double]$r.RoundtripTime); $ok = $true } } catch { }
            if (-not $ok) { $gm.Pings.Add([double]::NaN) }
            $gm.Task = $null
        } elseif (($now - $gm.SentAt).TotalMilliseconds -gt 1500) {
            $gm.Pings.Add([double]::NaN); $gm.Task = $null; $gm.Ping = New-Object Net.NetworkInformation.Ping
        }
    }
    $el = ($now - $gm.T0).TotalSeconds
    if (-not $gm.Task -and $el -lt $gm.Dur -and $now -ge $gm.Next) {
        $gm.SentAt = $now; $gm.Next = $now.AddMilliseconds(100)
        try { $gm.Task = $gm.Ping.SendPingAsync($gm.Target, 1000) } catch { $gm.Pings.Add([double]::NaN) }
    }
    if ($gm.Bar) { $gm.Bar.Value = [int][math]::Min(100, $el / $gm.Dur * 100) }
    if (($now - $gm.LastUi).TotalMilliseconds -ge 250) {
        $gm.LastUi = $now; $st = Get-GameStats $gm.Pings
        $a = '–'; if ($null -ne $st.Avg) { $a = ([double]$st.Avg).ToString('0', $Cul) }
        $j = '–'; if ($null -ne $st.Jit) { $j = ([double]$st.Jit).ToString('0', $Cul) }
        $gm.Live.Text = TF 'game.live' ([int][math]::Max(0, $gm.Dur - $el)) $a $j ($st.Loss.ToString('0.0', $Cul)) $st.Spikes
        $gm.Chart.Invalidate()
    }
    if ($el -ge $gm.Dur -and -not $gm.Task) {
        $gm.Run = $false; $gm.Btn.Text = T 'game.again'; $gm.Chart.Invalidate()
        $gm.Live.Text = T 'game.done'
        Show-GameResult $gm
        try { Save-GameResult $gm } catch { }
    }
}
function Show-GamingCheck {
    $f = New-Dialog ((T 'game.title') + '  ·  ' + $AppTitle) 720 600
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 14), (S 14), (S 692), (S 524))
    $lH = New-Lbl $card (T 'game.head') $FontTitle $C.Ink; $lH.SetBounds((S 20), (S 16), (S 650), (S 30))
    $lD = New-Lbl $card (T 'game.desc') $FontDetail $C.Text; $lD.AutoEllipsis = $false; $lD.SetBounds((S 20), (S 50), (S 650), (S 58))
    $pb = New-Object Windows.Forms.Panel; $pb.SetBounds((S 20), (S 112), (S 650), (S 150)); $pb.BackColor = $C.White; Set-DoubleBuffer $pb; $card.Controls.Add($pb)
    $pb.Add_Paint({ try { Draw-GameChart $this $_.Graphics } catch { } })
    $bar = $null
    if ($GlutOk) { $bar = New-Object PINGdBmUI.SlimBar; $bar.Maximum = 100; $bar.SetBounds((S 20), (S 272), (S 650), (S 8)); $card.Controls.Add($bar) }
    $lLive = New-Lbl $card (T 'game.ready') $FontUi $C.Ink; $lLive.SetBounds((S 20), (S 288), (S 650), (S 24))
    $lRes = New-Lbl $card '' $FontUi $C.Ink; $lRes.AutoEllipsis = $false; $lRes.SetBounds((S 20), (S 320), (S 650), (S 196))
    $bStart = New-Button $f (T 'game.start') 14 552 200 34 $true
    $bClose = New-Button $f (T 'btn.close') 586 552 120 34 $false; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 25
    $ui.Game = @{ Run = $false; Pings = (New-Object System.Collections.Generic.List[double]); Task = $null; Ping = (New-Object Net.NetworkInformation.Ping)
                  Target = '1.1.1.1'; Dur = 60.0; T0 = (Get-Date); Next = (Get-Date); SentAt = (Get-Date); LastUi = (Get-Date)
                  Bar = $bar; Live = $lLive; Res = $lRes; Chart = $pb; Btn = $bStart; Timer = $tm }
    $tm.Add_Tick({ try { Step-Game } catch { } })
    $bStart.Add_Click({
        $gm = $ui.Game
        if ($gm.Run) { $gm.Run = $false; $gm.Btn.Text = T 'game.start'; $gm.Live.Text = T 'game.stopped'; return }
        if ($sync.SpeedRunning) { [void](Show-Msg @((T 'find.busy'), $AppTitle)); return }
        $gm.Pings.Clear(); $gm.Res.Text = ''; $gm.Task = $null; $gm.T0 = Get-Date; $gm.Next = $gm.T0; $gm.LastUi = $gm.T0.AddSeconds(-1)
        $gm.Run = $true; $gm.Btn.Text = T 'game.stop'; $gm.Timer.Start()
    })
    [void]$f.ShowDialog($form)
    $tm.Stop(); $tm.Dispose(); $ui.Game.Run = $false; try { $ui.Game.Ping.Dispose() } catch { }
    $f.Dispose()
}

# ================================================================== PC tools (extra, independent of the internet measurement)
function Format-Bytes([double]$b) {
    if ($b -ge 1e12) { return ($b / 1e12).ToString('0.0', $Cul) + ' TB' }
    if ($b -ge 1e9)  { return ($b / 1e9).ToString('0.0', $Cul) + ' GB' }
    if ($b -ge 1e6)  { return ($b / 1e6).ToString('0', $Cul) + ' MB' }
    if ($b -ge 1e3)  { return ($b / 1e3).ToString('0', $Cul) + ' KB' }
    return ([int]$b).ToString() + ' B'
}
function Show-PcTools {
    if (-not $GlutOk) { Show-SystemInfo; return }
    # after each tool you come back to this overview, until "Schließen"
    while ($true) {
        $d = New-Object PINGdBmUI.GlutDialog ((T 'pc.title'), (S 880))
        if ($AppIcon) { $d.Icon = $AppIcon }
        $v = $d.View; $v.Kicker = T 'pc.kicker'; $v.Head = T 'pc.head'; $v.Body = T 'pc.body'
        $v.Buttons = [string[]]@((T 'pc.game'), (T 'pc.sys'), (T 'pc.disk'), (T 'pc.store'), (T 'pc.traffic'), (T 'btn.close'))
        $v.ButtonIds = [string[]]@('game', 'sys', 'disk', 'store', 'traffic', 'close'); $v.Primary = 0
        [void]$d.ShowDialog($form); $r = [string]$d.Result; $d.Dispose()
        try {
            if ($r -in @('disk', 'store', 'traffic')) { Show-Busy (T 'pc.loading') }
            if ($r -eq 'game') { Show-GamingCheck } elseif ($r -eq 'sys') { Show-SystemInfo } elseif ($r -eq 'disk') { Show-DiskCheck } elseif ($r -eq 'store') { Show-StorageScan } elseif ($r -eq 'traffic') { Show-Traffic } else { return }
            Close-Busy
        } catch { Close-Busy; [void](Show-Msg @(((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')'), $AppTitle, 'OK', 'Warning')) }
    }
}

# ---- disk check: Windows' own health values (SMART / NVMe log as Windows passes them on). Details often only with administrator rights.
function Get-DiskHealthData {
    $out = @()
    foreach ($pd in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $rc = $null; try { $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
        $out += [pscustomobject]@{
            Name = [string]$pd.FriendlyName; Media = [string]$pd.MediaType; Bus = [string]$pd.BusType; Size = [double]$pd.Size
            Health = [string]$pd.HealthStatus; Temp = $rc.Temperature; TempMax = $rc.TemperatureMax; Wear = $rc.Wear; Hours = $rc.PowerOnHours
            ReadErr = $rc.ReadErrorsTotal; ReadUnc = $rc.ReadErrorsUncorrected; WriteErr = $rc.WriteErrorsTotal; WriteUnc = $rc.WriteErrorsUncorrected }
    }
    return $out
}
function Get-DiskHealthAdmin {
    # a second PowerShell with administrator rights reads the values and writes them into pingdbm\cache (on the stick); Windows asks first
    $dir = Join-Path $ScriptDir 'cache'; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $file = Join-Path $dir 'disk-health.json'; if (Test-Path $file) { Remove-Item $file -Force }
    $src = @'
$o = @(); foreach ($pd in @(Get-PhysicalDisk)) { $rc = $null; try { $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
$o += [pscustomobject]@{ Name = [string]$pd.FriendlyName; Media = [string]$pd.MediaType; Bus = [string]$pd.BusType; Size = [double]$pd.Size; Health = [string]$pd.HealthStatus
Temp = $rc.Temperature; TempMax = $rc.TemperatureMax; Wear = $rc.Wear; Hours = $rc.PowerOnHours; ReadErr = $rc.ReadErrorsTotal; ReadUnc = $rc.ReadErrorsUncorrected; WriteErr = $rc.WriteErrorsTotal; WriteUnc = $rc.WriteErrorsUncorrected } }
[IO.File]::WriteAllText('FILE', (ConvertTo-Json -InputObject $o -Depth 3), [Text.Encoding]::UTF8)
'@
    $src = $src.Replace('FILE', $file.Replace("'", "''"))
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($src))
    $p = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand', $enc) -Verb RunAs -WindowStyle Hidden -PassThru -Wait
    if (-not (Test-Path $file)) { return $null }
    $j = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8); Remove-Item $file -Force -ErrorAction SilentlyContinue
    return @(ConvertFrom-Json $j)
}
function Get-DiskVerdict($x) {
    # 0 good · 1 keep an eye on it · 2 back up your data now · 3 unknown
    $h = [string]$x.Health
    if ($h -match 'Unhealthy|^2$') { return @(2, (T 'disk.why.unhealthy')) }
    if (($null -ne $x.ReadUnc -and [double]$x.ReadUnc -gt 0) -or ($null -ne $x.WriteUnc -and [double]$x.WriteUnc -gt 0)) { return @(2, (T 'disk.why.uncorrected')) }
    if ($null -ne $x.Wear -and [double]$x.Wear -ge 90) { return @(2, (T 'disk.why.worn')) }
    if ($h -match 'Warning|^1$') { return @(1, (T 'disk.why.warning')) }
    if ($null -ne $x.Wear -and [double]$x.Wear -ge 70) { return @(1, (T 'disk.why.wear')) }
    if (($null -ne $x.ReadErr -and [double]$x.ReadErr -gt 0) -or ($null -ne $x.WriteErr -and [double]$x.WriteErr -gt 0)) { return @(1, (T 'disk.why.errors')) }
    if ($null -ne $x.Temp -and [double]$x.Temp -gt 0 -and (([double]$x.Temp -ge 70) -or ($null -ne $x.TempMax -and [double]$x.TempMax -gt 0 -and [double]$x.Temp -ge [double]$x.TempMax - 5))) { return @(1, (T 'disk.why.hot')) }
    if ($h -match 'Healthy|^0$') { return @(0, (T 'disk.why.ok')) }
    return @(3, (T 'disk.why.unknown'))
}
function Show-DiskCheck([switch]$Admin) {
    $form.Cursor = [Windows.Forms.Cursors]::WaitCursor
    $data = $null; $err = ''
    try { if ($Admin) { $data = Get-DiskHealthAdmin } else { $data = Get-DiskHealthData } } catch { $err = $_.Exception.Message }
    $form.Cursor = [Windows.Forms.Cursors]::Default
    if ($Admin -and $null -eq $data) { [void](Show-Msg @((T 'disk.admin.no'), (T 'disk.title'))); return }
    $d = New-Object PINGdBmUI.GlutDialog ((T 'disk.title'), (S 820)); if ($AppIcon) { $d.Icon = $AppIcon }; $d.Add_Shown({ Close-Busy })
    $v = $d.View; $v.Kicker = T 'disk.kicker'; $v.Slim = $true
    $v.ColHeads = [string[]]@((T 'disk.col.state'), (T 'disk.col.wear'), (T 'disk.col.temp'))
    $rows = New-Object System.Collections.Generic.List[PINGdBmUI.RowItem]; $worst = 0; $haveDetails = $false; $why = @()
    $words = @((T 'disk.lvl0'), (T 'disk.lvl1'), (T 'disk.lvl2'), (T 'disk.lvl3'))
    foreach ($x in @($data)) {
        if (-not $x) { continue }
        $vd = Get-DiskVerdict $x; if ($vd[0] -lt 3 -and $vd[0] -gt $worst) { $worst = $vd[0] }
        if ($null -ne $x.Wear -or $null -ne $x.Temp -or $null -ne $x.Hours) { $haveDetails = $true }
        $ri = New-Object PINGdBmUI.RowItem; $ri.Name = ([string]$x.Name).Trim()
        $kindTxt = ''; if ([string]$x.Media -match 'HDD|^3$') { $kindTxt = T 'disk.kind.hdd' } elseif ([string]$x.Media -match 'SSD|^4$') { $kindTxt = T 'disk.kind.ssd' }
        $sub = @(); if ($kindTxt) { $sub += $kindTxt }; if ($x.Bus) { $sub += [string]$x.Bus }; $sub += $vd[1]
        if ($x.Size) { $sub += (Format-Bytes ([double]$x.Size)) }
        if ($null -ne $x.Hours -and [double]$x.Hours -gt 0) { $sub += (TF 'disk.hours' ([double]$x.Hours).ToString('N0', $Cul)) }
        $ri.Sub = $sub -join ' · '
        $wear = '–'; if ($null -ne $x.Wear -and ($x.Media -match 'SSD|^4$' -or [double]$x.Wear -gt 0)) { $wear = ([int]$x.Wear).ToString() + ' %'; $ri.Bar = [math]::Max(0.0, (100.0 - [double]$x.Wear) / 100.0) } else { $ri.Bar = 0 }
        $tmp = '–'; if ($null -ne $x.Temp -and [double]$x.Temp -gt 0) { $tmp = ([int]$x.Temp).ToString() + ' °C' }
        $ri.Cols = [string[]]@($words[$vd[0]], $wear, $tmp); $ri.Best = $false
        if ($vd[0] -lt 3) { $ri.Level = $vd[0] }
        if ([string]$x.Bus -match 'USB|^7$') { $ri.Icon = 'usb' } elseif ([string]$x.Media -match 'HDD|^3$') { $ri.Icon = 'hdd' } elseif ([string]$x.Bus -match 'NVMe|^17$') { $ri.Icon = 'nvme' } elseif ([string]$x.Media -match 'SSD|^4$') { $ri.Icon = 'ssd' } else { $ri.Icon = 'hdd' }
        $rows.Add($ri)
    }
    if ($rows.Count -eq 0) { $v.Head = T 'disk.none'; $v.Body = $err }
    else {
        $v.Head = T ('disk.head.' + $worst)
        $v.Body = (T ('disk.body.' + $worst)) + "`n`n" + (T 'disk.explain')
        if (-not $haveDetails -and -not $Admin) { $v.Body += "`n`n" + (T 'disk.needadmin') }
    }
    $v.Rows = $rows.ToArray()
    if (-not $Admin) { $v.Buttons = [string[]]@((T 'disk.admin'), (T 'btn.close')); $v.ButtonIds = [string[]]@('admin', 'ok'); $v.Primary = 1 }
    else { $v.Buttons = [string[]]@((T 'btn.close')); $v.ButtonIds = [string[]]@('ok'); $v.Primary = 0 }
    [void]$d.ShowDialog($form); $r = [string]$d.Result; $d.Dispose()
    if ($r -eq 'admin') { Show-DiskCheck -Admin }
}

# ---- storage analysis (extra): which kinds of files take how much space; largest and duplicate files; what could be tidied up. Nothing is deleted.
$StoreCatColors = @(
    [Drawing.Color]::FromArgb(239, 68, 68), [Drawing.Color]::FromArgb(59, 130, 246), [Drawing.Color]::FromArgb(168, 85, 247), [Drawing.Color]::FromArgb(234, 88, 12),
    [Drawing.Color]::FromArgb(34, 197, 94), [Drawing.Color]::FromArgb(234, 179, 8), [Drawing.Color]::FromArgb(20, 184, 166), [Drawing.Color]::FromArgb(99, 102, 241),
    [Drawing.Color]::FromArgb(236, 72, 153), [Drawing.Color]::FromArgb(120, 113, 108), [Drawing.Color]::FromArgb(87, 83, 78), [Drawing.Color]::FromArgb(161, 161, 170))
function Draw-StoreChart($pb, $g) {
    $sc2 = $ui.Store; if (-not $sc2 -or -not $sc2.Scan) { return }
    $s = $sc2.Scan; $g.SmoothingMode = 'AntiAlias'; $g.Clear($C.White)
    $w = $pb.ClientSize.Width; $total = [double]$s.Bytes; if ($total -le 0) { return }
    # one slim bar with all kinds, below it the list sorted by size
    $x = 0.0; $bh = S 14
    $order = @(0..11 | Sort-Object -Property @{ Expression = { [double]$s.CatBytes[$_] } } -Descending)
    foreach ($i in $order) {
        $cw = $w * [double]$s.CatBytes[$i] / $total; if ($cw -le 0) { continue }
        $b = New-Object Drawing.SolidBrush($StoreCatColors[$i]); $g.FillRectangle($b, [single]$x, [single]0, [single][math]::Max(1.0, $cw), [single]$bh); $b.Dispose(); $x += $cw
    }
    $y = $bh + (S 14); $col = 0; $colW = $w / 2.0
    $sc2.LegendHits = New-Object System.Collections.Generic.List[object]
    $fB = $FontUi; $fS = $FontDetail; $ink = New-Object Drawing.SolidBrush($C.Ink); $mut = New-Object Drawing.SolidBrush($C.Text)
    foreach ($i in $order) {
        if ([double]$s.CatBytes[$i] -le 0) { continue }
        $xx = [single]($col * $colW)
        $b = New-Object Drawing.SolidBrush($StoreCatColors[$i]); $g.FillEllipse($b, $xx, [single]($y + (S 5)), [single](S 9), [single](S 9)); $b.Dispose()
        $pct = 100.0 * [double]$s.CatBytes[$i] / $total
        $num = $pct.ToString('0.0', $Cul) + ' %  ·  ' + (Format-Bytes ([double]$s.CatBytes[$i])) + '  ·  ' + ([double]$s.CatCount[$i]).ToString('N0', $Cul) + ' ' + (T 'store.files')
        $nw = $g.MeasureString($num, $fS).Width; $nx = $xx + $colW - (S 16) - $nw
        $sfN = New-Object Drawing.StringFormat; $sfN.Trimming = 'EllipsisCharacter'; $sfN.FormatFlags = 'NoWrap'
        $g.DrawString((T ('store.cat.' + [PINGdBmUI.StorageScan]::Cats[$i])), $fB, $ink, (New-Object Drawing.RectangleF(($xx + (S 16)), $y, [math]::Max(10.0, $nx - $xx - (S 26)), (S 22))), $sfN)
        $g.DrawString($num, $fS, $mut, [single]$nx, [single]($y + (S 2)))
        $sc2.LegendHits.Add(@{ R = (New-Object Drawing.RectangleF([single]$xx, [single]$y, [single]$colW, [single](S 24))); Cat = $i })
        $col++; if ($col -ge 2) { $col = 0; $y += (S 24) }
    }
    $ink.Dispose(); $mut.Dispose()
}
# statistics page: four small bar charts (folders, file endings, age, size classes); folders can be clicked
function New-StatRow([string]$name, [double]$val, [string]$tag) { return @{ N = $name; V = $val; Tag = $tag } }
function Draw-StoreStats($pb, $g) {
    $st = $ui.Store; $sc3 = $st.Scan; $g.SmoothingMode = 'AntiAlias'; $g.Clear($C.White)
    $st.StatHits = New-Object System.Collections.Generic.List[object]
    if (-not $sc3 -or -not $sc3.Done) { $b0 = New-Object Drawing.SolidBrush($C.Text); $g.DrawString((T 'store.wait'), $FontUi, $b0, [single](S 4), [single](S 4)); $b0.Dispose(); return }
    $w = [double]$pb.ClientSize.Width; $h = [double]$pb.ClientSize.Height; $gap = [double](S 28)
    $bw = ($w - $gap) / 2.0; $bh = ($h - $gap) / 2.0
    $tot = [math]::Max(1.0, [double]$sc3.Bytes)
    $folders = New-Object System.Collections.Generic.List[object]
    foreach ($kv in $sc3.Children($sc3.RootPath)) { if ($folders.Count -ge 6) { break }; $folders.Add((New-StatRow ([IO.Path]::GetFileName([string]$kv.Key)) ([double]$kv.Value) ('dir:' + [string]$kv.Key))) }
    $own = [double]$sc3.FolderOwnFiles($sc3.RootPath); if ($own -gt 0 -and $folders.Count -lt 6) { $folders.Add((New-StatRow (T 'store.st.root') $own ('dir:' + $sc3.RootPath))) }
    $exts = New-Object System.Collections.Generic.List[object]
    foreach ($e in $sc3.TopExtensions(6)) { $exts.Add((New-StatRow ('.' + [string]$e[0] + '   ' + ([double]::Parse([string]$e[2], $Inv)).ToString('N0', $Cul) + ' ' + (T 'store.files')) ([double]::Parse([string]$e[1], $Inv)) '')) }
    $ages = New-Object System.Collections.Generic.List[object]; for ($q = 0; $q -lt 4; $q++) { $ages.Add((New-StatRow (T ('store.st.age' + $q)) ([double]$sc3.AgeBytes[$q]) '')) }
    $sizes = New-Object System.Collections.Generic.List[object]; for ($q = 0; $q -lt 4; $q++) { $sizes.Add((New-StatRow (T ('store.st.size' + $q)) ([double]$sc3.SizeBytes[$q]) '')) }
    $boxes = @(
        @{ T = (T 'store.st.folders'); R = $folders; X = 0.0; Y = 0.0 },
        @{ T = (T 'store.st.ext'); R = $exts; X = $bw + $gap; Y = 0.0 },
        @{ T = (T 'store.st.age'); R = $ages; X = 0.0; Y = $bh + $gap },
        @{ T = (T 'store.st.size'); R = $sizes; X = $bw + $gap; Y = $bh + $gap })
    $ink = New-Object Drawing.SolidBrush($C.Ink); $mut = New-Object Drawing.SolidBrush($C.Text); $track = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Track)
    $acc = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Accent); $lnk = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::AccentText)
    $sf = New-Object Drawing.StringFormat; $sf.Trimming = [Drawing.StringTrimming]::EllipsisCharacter; $sf.FormatFlags = [Drawing.StringFormatFlags]::NoWrap
    try {
        foreach ($bx in $boxes) {
            $x0 = [double]$bx.X; $y0 = [double]$bx.Y
            $g.DrawString([string]$bx.T, $FontBold, $ink, [single]$x0, [single]$y0)
            $rows = $bx.R; if ($rows.Count -eq 0) { continue }
            $max = 1.0; foreach ($rw in $rows) { if ($rw.V -gt $max) { $max = $rw.V } }
            $rh = [math]::Min([double](S 30), ($bh - [double](S 30)) / [math]::Max(1, $rows.Count))
            $yy = $y0 + [double](S 30); $lw = $bw * 0.36; $vw = $bw * 0.22
            foreach ($rw in $rows) {
                $isLink = [bool]$rw.Tag
                $g.DrawString([string]$rw.N, $FontDetail, $(if ($isLink) { $lnk } else { $ink }), (New-Object Drawing.RectangleF([single]$x0, [single]$yy, [single]($lw - (S 8)), [single]$rh)), $sf)
                $bx0 = $x0 + $lw; $bl = $bw - $lw - $vw; $bhh = [math]::Max([double](S 6), $rh * 0.34); $bt = $yy + ($rh - $bhh) / 2.0 - (S 4)
                $p1 = [PINGdBmUI.Glut]::Round((New-Object Drawing.RectangleF([single]$bx0, [single]$bt, [single]$bl, [single]$bhh)), [single]($bhh / 2)); $g.FillPath($track, $p1); $p1.Dispose()
                $fw = [math]::Max($bhh, $bl * $rw.V / $max)
                $p2 = [PINGdBmUI.Glut]::Round((New-Object Drawing.RectangleF([single]$bx0, [single]$bt, [single]$fw, [single]$bhh)), [single]($bhh / 2)); $g.FillPath($acc, $p2); $p2.Dispose()
                $val = (Format-Bytes $rw.V) + '  ' + ((100.0 * $rw.V / $tot).ToString('0', $Cul)) + ' %'
                $g.DrawString($val, $FontDetail, $mut, [single]($bx0 + $bl + (S 8)), [single]$yy)
                if ($isLink) { $st.StatHits.Add(@{ R = (New-Object Drawing.RectangleF([single]$x0, [single]$yy, [single]$bw, [single]$rh)); Tag = $rw.Tag }) }
                $yy += $rh
            }
        }
    } catch {
        if (-not $st.StatErr) { $st.StatErr = $true; try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  storage charts: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))`r`n", [Text.Encoding]::UTF8) } catch { } }
    } finally { foreach ($o in @($ink, $mut, $track, $acc, $lnk, $sf)) { $o.Dispose() } }
}
# the statistics in words (help mode, screen readers)
function Get-StoreStatsSpeech($s) {
    if (-not $s -or -not $s.Done) { return '' }
    $p = @()
    $f = @($s.Children($s.RootPath) | Select-Object -First 3); if ($f.Count) { $p += (T 'store.st.folders') + ': ' + (($f | ForEach-Object { [IO.Path]::GetFileName([string]$_.Key) + ' ' + (Format-Bytes ([double]$_.Value)) }) -join ', ') }
    $p += (T 'store.st.age') + ': ' + ((0..3 | ForEach-Object { (T ('store.st.age' + $_)) + ' ' + (Format-Bytes ([double]$s.AgeBytes[$_])) }) -join ', ')
    $p += (T 'store.st.size') + ': ' + ((0..3 | ForEach-Object { (T ('store.st.size' + $_)) + ' ' + (Format-Bytes ([double]$s.SizeBytes[$_])) }) -join ', ')
    return ($p -join '. ')
}
# ---- what a big file probably is (in plain words); only a hint from name and place
$FileWhatRules = @(
    @('\\\.ollama\\models\\', 'store.what.ollama'), @('\\lm studio\\|\\\.lmstudio\\|\.gguf$|\.safetensors$', 'store.what.aimodel'),
    @('\\(NVIDIA|AMD|D3DSCache)\\.*cache\\|\\DXCache\\|\\GLCache\\|\\NV_Cache\\', 'store.what.gpucache'),
    @('\\Temp\\|\\INetCache\\|\\Cache\\|\\cache2\\|\\Code Cache\\', 'store.what.cache'),
    @('\\Docker\\|docker_data|\.vhdx$|\.vhd$|\.vmdk$|\.vdi$|ext4\.vhdx$', 'store.what.vdisk'),
    @('\.iso$|\.img$', 'store.what.iso'), @('\.(msi|exe|msix|appx)$', 'store.what.installer'),
    @('\.(zip|7z|rar|tar|gz)$', 'store.what.archive'), @('\.(bak|tib|tibx|wim|esd)$', 'store.what.backup'),
    @('\.(mp4|mkv|mov|avi|wmv|m4v)$', 'store.what.video'), @('\.(jpg|jpeg|png|heic|raw|cr2|nef|arw|dng)$', 'store.what.photo'),
    @('\.(pst|ost)$', 'store.what.mail'), @('\\Steam\\|\\Epic Games\\|\\Origin Games\\|\.pak$|\.vpk$', 'store.what.game'),
    @('\\OneDrive', 'store.what.onedrive'), @('\.(log|etl|dmp)$', 'store.what.log'))
function Get-FileWhat([string]$path) {
    foreach ($r0 in $FileWhatRules) { if ($path -match $r0[0]) { return (T $r0[1]) } }
    $e = [IO.Path]::GetExtension($path).TrimStart('.').ToLowerInvariant(); if ($e) { return (TF 'store.what.ext' $e) }
    return ''
}
# ---- removing files: only into the recycle bin, only in the user's own folders, only after confirmation, re-checked right before
$StoreReasons = @{ outside = 'store.why.outside'; appfolder = 'store.why.app'; system = 'store.why.system'; readonly = 'store.why.readonly'; link = 'store.why.system'; type = 'store.why.type'; recent = 'store.why.recent'; missing = 'store.why.missing'; error = 'store.why.error' }
function Get-StoreWhy([string]$code) { if (-not $code) { return '' }; $k = $StoreReasons[$code]; if (-not $k) { $k = 'store.why.error' }; return (T $k) }
# which copy of a group stays: one in Documents/Pictures/Videos/Music/Desktop before Downloads, without "(1)" in the name, the oldest
function Get-DupKeeper([string[]]$paths) {
    $best = $null; $bestK = $null
    foreach ($p in $paths) {
        $k = 0; if ($p -match '\\Downloads\\') { $k += 100 }; if ([IO.Path]::GetFileNameWithoutExtension($p) -match '\(\d+\)$|[-_ ](copy|kopie)$') { $k += 10 }
        $t = [datetime]::MaxValue; try { $t = [IO.File]::GetLastWriteTime($p) } catch { }
        if ($null -eq $best -or $k -lt $bestK[0] -or ($k -eq $bestK[0] -and $t -lt $bestK[1])) { $best = $p; $bestK = @($k, $t) }
    }
    return $best
}
function Update-StoreDelete {
    $st = $ui.Store; if (-not $st.Del) { return }
    $n = 0; $sum = 0.0
    foreach ($it in $st.List.CheckedItems) { $d = $st.Deletable[[string]$it.Tag]; if ($d) { $n++; $sum += $d.Size } }
    $st.Del.Visible = ($st.Tab -eq 'dup' -or $st.Tab -eq 'clean') -and $st.Scan -and $st.Scan.Done
    $st.DelNote.Visible = $st.Del.Visible
    $st.Del.Enabled = ($n -gt 0)
    $st.Del.Text = $(if ($n -gt 0) { TF 'store.del.n' $n (Format-Bytes $sum) } else { T 'store.del' })
}
function Invoke-StoreDelete {
    $st = $ui.Store; $sel = @()
    foreach ($it in $st.List.CheckedItems) { $d = $st.Deletable[[string]$it.Tag]; if ($d) { $sel += $d } }
    if ($sel.Count -eq 0) { return }
    $sum = 0.0; foreach ($d in $sel) { $sum += $d.Size }
    $names = (($sel | Select-Object -First 8 | ForEach-Object { '•  ' + $_.Path }) -join "`n"); if ($sel.Count -gt 8) { $names += "`n…" }
    $q = (TF 'store.del.q' $sel.Count (Format-Bytes $sum)) + "`n`n" + $names + "`n`n" + (T 'store.del.q2')
    $a = Show-Msg @($q, (T 'store.del.title'), 'YesNo', 'Question')
    if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
    try { Add-Type -AssemblyName Microsoft.VisualBasic } catch { }
    $ok = 0; $skip = @(); $freed = 0.0
    foreach ($d in $sel) {
        # checked again right now: still the same file, still allowed, and for copies: the copy that stays is still there
        $why = [PINGdBmUI.StorageScan]::SafeToRemove($d.Path)
        if (-not $why) { try { if ((New-Object IO.FileInfo $d.Path).Length -ne [long]$d.Size) { $why = 'changed' } } catch { $why = 'missing' } }
        if (-not $why -and $d.Keep -and -not (Test-Path -LiteralPath $d.Keep -PathType Leaf)) { $why = 'nokeep' }
        if ($why) { $skip += $d.Path; continue }
        try {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($d.Path, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
            $ok++; $freed += $d.Size; $st.Deletable.Remove($d.Path)
            try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'recycled-files.txt'), "$((Get-Date).ToString($TimeFmt))`t$($d.Size)`t$($d.Path)`r`n", [Text.Encoding]::UTF8) } catch { }
        } catch { $skip += $d.Path }
    }
    $st.List.BeginUpdate()
    foreach ($it in @($st.List.Items)) { if ($it.Checked -and -not $st.Deletable.ContainsKey([string]$it.Tag) -and -not ($skip -contains [string]$it.Tag)) { $it.Checked = $false; $it.ForeColor = $C.Text; $it.SubItems[1].Text = (T 'store.del.done') + '  ' + [string]$it.Tag; $it.Tag = '' } }
    $st.List.EndUpdate()
    $msg = TF 'store.del.result' $ok (Format-Bytes $freed); if ($skip.Count) { $msg += "`n`n" + (TF 'store.del.skipped' $skip.Count) }
    [void](Show-Msg @($msg, (T 'store.del.title')))
    Update-StoreDelete
}
# folder or kind view inside the list (no tab button of its own; the tabs stay as they are)
function Show-StoreView([string]$what) {
    $st = $ui.Store; $st.Tab = $what; $st.UserTab = $true
    foreach ($o in $st.Tabs) { Style-Button $o $false }
    Fill-StoreList $what
}
function Fill-StoreList([string]$what) {
    $st = $ui.Store; $lv = $st.List; $s = $st.Scan; if (-not $s) { return }
    $isStats = ($what -eq 'stats'); $st.Stats.Visible = $isStats; $lv.Visible = -not $isStats
    if ($st.Back) { $st.Back.Visible = ($what -eq 'tree' -or $what -eq 'cat') }
    $lv.CheckBoxes = ($what -eq 'dup' -or $what -eq 'clean'); Update-StoreDelete
    if ($isStats) { $st.Stats.AccessibleDescription = Get-StoreStatsSpeech $s; $st.Stats.Invalidate(); return }
    if (-not $s.Done -and $what -ne 'large') {
        # duplicates and cleanup need the whole analysis: say so instead of doing nothing
        $lv.BeginUpdate(); $lv.Items.Clear(); $lv.Columns.Clear(); [void]$lv.Columns.Add('', (S 760))
        $it = $lv.Items.Add((T 'store.wait')); $it.ForeColor = $C.Text; $lv.EndUpdate(); return
    }
    $lv.BeginUpdate()
    try { Fill-StoreListCore $what $st $lv $s; if ($lv.CheckBoxes -and $st.Deletable.Count -eq 0) { $lv.CheckBoxes = $false }; $lv.EndUpdate(); if ($lv.CheckBoxes -and $GlutOk) { foreach ($ix in $st.NoCheck) { [PINGdBmUI.Glut]::HideCheck($lv, $ix) } }; $lv.BeginUpdate() } catch { try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  storage list: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))`r`n", [Text.Encoding]::UTF8) } catch { } }
    finally { $lv.EndUpdate() }
}
function Fill-StoreListCore([string]$what, $st, $lv, $s) {
    $lv.Items.Clear(); $lv.Columns.Clear(); $lv.Groups.Clear(); $lv.ShowGroups = $false; $st.Deletable = @{}; $st.NoCheck = New-Object System.Collections.Generic.List[int]; if ($GlutOk) { [PINGdBmUI.Glut]::ClearHidden($lv) }
    if ($what -eq 'large') {
        [void]$lv.Columns.Add((T 'store.col.size'), (S 100)); [void]$lv.Columns.Add((T 'store.col.whatis'), (S 300)); [void]$lv.Columns.Add((T 'store.col.file'), (S 460))
        $big = $s.LargestCopy()
        for ($j = 0; $j -lt $big.Length; $j++) { $kv = $big[$j]; $it = $lv.Items.Add((Format-Bytes ([double]$kv.Key))); [void]$it.SubItems.Add((Get-FileWhat ([string]$kv.Value))); [void]$it.SubItems.Add([string]$kv.Value); $it.Tag = [string]$kv.Value }
    } elseif ($what -eq 'tree' -or $what -eq 'cat') {
        # folder view: like Explorer, but every folder with its size; double-click opens it
        [void]$lv.Columns.Add((T 'store.col.size'), (S 100)); [void]$lv.Columns.Add((T 'store.col.share'), (S 80)); [void]$lv.Columns.Add((T 'store.col.folder'), (S 680))
        $tot = [math]::Max(1.0, [double]$s.Bytes)
        if ($what -eq 'cat') {
            $ci = [int]$st.CatIdx
            $it = $lv.Items.Add(''); [void]$it.SubItems.Add(''); [void]$it.SubItems.Add((TF 'store.cat.where' (T ('store.cat.' + [PINGdBmUI.StorageScan]::Cats[$ci])))); $it.ForeColor = [PINGdBmUI.Glut]::AccentText
            foreach ($kv in $s.CategoryFolders($ci, 200)) { $it = $lv.Items.Add((Format-Bytes ([double]$kv.Value))); [void]$it.SubItems.Add(((100.0 * [double]$kv.Value / $tot).ToString('0.0', $Cul) + ' %')); [void]$it.SubItems.Add([string]$kv.Key); $it.Tag = 'dir:' + [string]$kv.Key }
        } else {
            $dir = [string]$st.TreeDir; if (-not $dir) { $dir = $s.RootPath }
            $it = $lv.Items.Add((Format-Bytes ([double]$s.FolderSize($dir)))); [void]$it.SubItems.Add(''); [void]$it.SubItems.Add($dir); $it.ForeColor = [PINGdBmUI.Glut]::AccentText; $it.Tag = 'open:' + $dir
            if ($dir.TrimEnd('\') -ne $s.RootPath.TrimEnd('\')) { $it = $lv.Items.Add(''); [void]$it.SubItems.Add(''); [void]$it.SubItems.Add((T 'store.up')); $it.Tag = 'up:' }
            foreach ($kv in $s.Children($dir)) { $it = $lv.Items.Add((Format-Bytes ([double]$kv.Value))); [void]$it.SubItems.Add(((100.0 * [double]$kv.Value / $tot).ToString('0.0', $Cul) + ' %')); [void]$it.SubItems.Add(([string][char]0x25B8 + '  ' + [IO.Path]::GetFileName([string]$kv.Key))); $it.Tag = 'dir:' + [string]$kv.Key }
            $own = [double]$s.FolderOwnFiles($dir); if ($own -gt 0) { $it = $lv.Items.Add((Format-Bytes $own)); [void]$it.SubItems.Add(((100.0 * $own / $tot).ToString('0.0', $Cul) + ' %')); [void]$it.SubItems.Add((T 'store.st.root')); $it.Tag = 'open:' + $dir; $it.ForeColor = $C.Text }
        }
    } elseif ($what -eq 'dup') {
        [void]$lv.Columns.Add((T 'store.col.state'), (S 150)); [void]$lv.Columns.Add((T 'store.col.copies'), (S 680))
        $lv.ShowGroups = $true
        # sorted in C# and read by index: a group of file names is never split up by PowerShell
        $groups = $s.TopDuplicates(200)
        if ($groups.Length -eq 0) { $it = $lv.Items.Add('–'); [void]$it.SubItems.Add((T 'store.dup.none')) }
        for ($j = 0; $j -lt $groups.Length; $j++) {
            $grp = [string[]]$groups[$j]; $size = [double]::Parse($grp[0], $Inv)
            $paths = [string[]]$grp[1..($grp.Length - 1)]; $keep = [PINGdBmUI.StorageScan]::Keeper($paths)
            $whys = [PINGdBmUI.StorageScan]::SafeBatch($paths)   # all checks of a group in one quick call
            # every set of identical files is one group with a heading: "Gruppe 3 · 6,5 GB · 2 gleiche Dateien"
            $lg = New-Object Windows.Forms.ListViewGroup((TF 'store.dup.grp' ($j + 1) (Format-Bytes $size) $paths.Length (Format-Bytes ($size * ($paths.Length - 1)))))
            [void]$lv.Groups.Add($lg)
            for ($k = 0; $k -lt $paths.Length; $k++) {
                $p = $paths[$k]
                $why = [string]$whys[$k]
                if ($p -eq $keep) { $it = $lv.Items.Add(([string][char]0x2713 + ' ' + (T 'store.st.keep'))); $it.ForeColor = [PINGdBmUI.Glut]::AccentText; $st.NoCheck.Add($lv.Items.Count - 1) }
                elseif ($why) { $it = $lv.Items.Add((T 'store.st.locked')); $it.ForeColor = $C.Text; $it.ToolTipText = Get-StoreWhy $why; $st.NoCheck.Add($lv.Items.Count - 1) }
                else { $it = $lv.Items.Add((T 'store.st.free')); $st.Deletable[$p] = @{ Path = $p; Size = $size; Keep = $keep } }
                [void]$it.SubItems.Add($p); $it.Tag = $p; $it.Group = $lg
                if ($why -and $p -ne $keep) { $it.SubItems[1].Text = $p + '   (' + (Get-StoreWhy $why) + ')' }
            }
        }
    } else {
        [void]$lv.Columns.Add((T 'store.col.size'), (S 110)); [void]$lv.Columns.Add((T 'store.col.what'), (S 680))
        $add = { param($b, $t, $p) $it = $lv.Items.Add((Format-Bytes ([double]$b))); [void]$it.SubItems.Add($t); $it.Tag = $p; $it.ForeColor = [PINGdBmUI.Glut]::AccentText; $it }
        for ($q = 0; $q -lt 4; $q++) { $st.NoCheck.Add($q) }
        [void](& $add $s.TempBytes (T 'store.clean.temp') 'act:cleanmgr')
        [void](& $add $st.Recycle (T 'store.clean.bin') 'act:recycle')
        [void](& $add $s.DupWaste (TF 'store.clean.dup' $s.DupGroups) 'act:dup')
        [void](& $add $s.OldDlBytes (TF 'store.clean.dl' ([double]$s.OldDlCount).ToString('N0', $Cul)) $s.DownloadsRoot)
        # every old download on its own line: tick what may go
        foreach ($kv in $s.OldDownloads(300)) {
            $p = [string]$kv.Value; $it = $lv.Items.Add('    ' + (Format-Bytes ([double]$kv.Key))); $it.Tag = $p
            $why = [PINGdBmUI.StorageScan]::SafeToRemove($p)
            if ($why) { [void]$it.SubItems.Add('(' + (Get-StoreWhy $why) + ')  ' + $p); $it.ForeColor = $C.Text; $st.NoCheck.Add($lv.Items.Count - 1) }
            else { [void]$it.SubItems.Add($p); $st.Deletable[$p] = @{ Path = $p; Size = [double]$kv.Key; Keep = $null } }
        }
        if ($st.Deletable.Count -eq 0) { $it = $lv.Items.Add(''); [void]$it.SubItems.Add((T 'store.clean.nothing')); $it.ForeColor = $C.Text }
    }
}
function Show-StorageScan {
    $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $H = Get-BigDialogHeight
    $f = New-Dialog ((T 'store.title') + '  ·  ' + $AppTitle) 940 $H
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 14), (S 14), (S 912), (S ($H - 76)))
    $lK = New-Lbl $card (T 'store.kicker') $FontBold $C.Info; $lK.SetBounds((S 20), (S 14), (S 870), (S 20))
    $lH = New-Lbl $card (T 'store.head') $FontTitle $C.Ink; $lH.SetBounds((S 20), (S 36), (S 870), (S 30))
    $lD = New-Lbl $card (T 'store.desc') $FontDetail $C.Text; $lD.AutoEllipsis = $false; $lD.SetBounds((S 20), (S 70), (S 870), (S 40))
    $cb = New-Object Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.SetBounds((S 20), (S 116), (S 440), (S 26)); $card.Controls.Add($cb)
    $roots = @(); [void]$cb.Items.Add((T 'store.scope.user')); $roots += ,@($env:USERPROFILE)
    $cb.SelectedIndex = 0
    $bGo = New-Object Windows.Forms.Button; $bGo.Text = T 'store.start'; Style-Button $bGo $true; $bGo.SetBounds((S 472), (S 114), (S 170), (S 30)); $card.Controls.Add($bGo)
    $bar = $null; if ($GlutOk) { $bar = New-Object PINGdBmUI.SlimBar; $bar.Maximum = 1000; $bar.SetBounds((S 20), (S 154), (S 870), (S 6)); $card.Controls.Add($bar) }
    $lP = New-Lbl $card '' $FontDetail $C.Text; $lP.SetBounds((S 20), (S 164), (S 870), (S 20))
    $pb = New-Object Windows.Forms.Panel; $pb.SetBounds((S 20), (S 194), (S 870), (S 176)); $pb.BackColor = $C.White; Set-DoubleBuffer $pb; $card.Controls.Add($pb)
    $pb.Add_Paint({ try { Draw-StoreChart $this $_.Graphics } catch { } })
    $pb.AccessibleName = T 'store.head'
    $tips.SetToolTip($pb, (T 'store.chart.tip'))
    # a click on a kind of file (e.g. pictures): which folders hold them
    $pb.Add_MouseClick({ $st = $ui.Store; if (-not $st.Scan -or -not $st.Scan.Done -or -not $st.LegendHits) { return }; foreach ($hh in $st.LegendHits) { if ($hh.R.Contains([single]$_.X, [single]$_.Y)) { $st.CatIdx = [int]$hh.Cat; Show-StoreView 'cat'; return } } })
    $pb.Add_MouseMove({ $st = $ui.Store; $hand = $false; if ($st.LegendHits -and $st.Scan -and $st.Scan.Done) { foreach ($hh in $st.LegendHits) { if ($hh.R.Contains([single]$_.X, [single]$_.Y)) { $hand = $true } } }; $this.Cursor = $(if ($hand) { [Windows.Forms.Cursors]::Hand } else { [Windows.Forms.Cursors]::Default }) })
    $tabs = @(); $tx = 20
    foreach ($k in @('stats', 'large', 'dup', 'clean')) {
        $b = New-Object Windows.Forms.Button; $b.Text = T ('store.tab.' + $k); Style-Button $b $false; $b.SetBounds((S $tx), (S 380), (S 210), (S 34)); $b.Tag = $k
        $b.Add_Click({ $ui.Store.Tab = [string]$this.Tag; $ui.Store.UserTab = $true; Fill-StoreList ([string]$this.Tag); foreach ($o in $ui.Store.Tabs) { Style-Button $o ($o -eq $this) } })
        $card.Controls.Add($b); $tabs += $b; $tx += 218
    }
    $listH = $H - 76 - 424 - 54
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 20), (S 424), (S 870), (S $listH)); $lv.Font = $FontUi; $card.Controls.Add($lv)
    $stp = New-Object Windows.Forms.Panel; $stp.SetBounds((S 20), (S 424), (S 870), (S $listH)); $stp.BackColor = $C.White; Set-DoubleBuffer $stp; $stp.Visible = $false; $card.Controls.Add($stp)
    $stp.Add_Paint({ try { Draw-StoreStats $this $_.Graphics } catch { } }); $stp.AccessibleName = T 'store.tab.stats'
    $tips.SetToolTip($stp, (T 'store.stats.tip'))
    $stp.Add_MouseClick({ $st = $ui.Store; if (-not $st.StatHits) { return }; foreach ($hh in $st.StatHits) { if ($hh.R.Contains([single]$_.X, [single]$_.Y)) { $st.TreeDir = ([string]$hh.Tag).Substring(4); Show-StoreView 'tree'; return } } })
    $stp.Add_MouseMove({ $st = $ui.Store; $hand = $false; if ($st.StatHits) { foreach ($hh in $st.StatHits) { if ($hh.R.Contains([single]$_.X, [single]$_.Y)) { $hand = $true } } }; $this.Cursor = $(if ($hand) { [Windows.Forms.Cursors]::Hand } else { [Windows.Forms.Cursors]::Default }) })
    # double-click: show the file, or do the suggested step (Windows clean-up, recycle bin, duplicates)
    $lv.Add_DoubleClick({
        $it = $this.SelectedItems; if ($it.Count -eq 0 -or -not $it[0].Tag) { return }
        $p = [string]$it[0].Tag
        if ($p -eq 'act:cleanmgr') { try { Start-Process cleanmgr.exe } catch { }; return }
        if ($p -eq 'act:recycle') { try { Start-Process explorer.exe 'shell:RecycleBinFolder' } catch { }; return }
        if ($p -eq 'act:dup') { foreach ($o in $ui.Store.Tabs) { if ([string]$o.Tag -eq 'dup') { $o.PerformClick() } }; return }
        $ui.Store.ClickTimer.Stop(); $ui.Store.ClickTag = $null
        if ($p -eq 'up:') { return }
        if ($p.StartsWith('dir:')) { $p = $p.Substring(4) }
        if ($p.StartsWith('open:')) { $p = $p.Substring(5) }
        if (Test-Path -LiteralPath $p -PathType Leaf) { Start-Process explorer.exe ('/select,"' + $p + '"') } elseif (Test-Path -LiteralPath $p) { Start-Process explorer.exe ('"' + $p + '"') }
    })
    # folder view: a single click opens the folder in the list (after the double-click time, so a double-click can still open Explorer)
    $tmC = New-Object Windows.Forms.Timer; $tmC.Interval = [math]::Max(200, [Windows.Forms.SystemInformation]::DoubleClickTime)
    $tmC.Add_Tick({ $this.Stop(); $tag = [string]$ui.Store.ClickTag; $ui.Store.ClickTag = $null; if (-not $tag) { return }
        if ($tag -eq 'up:') { $d = [IO.Path]::GetDirectoryName($ui.Store.TreeDir.TrimEnd('\')); if ($d) { $ui.Store.TreeDir = $d } } else { $ui.Store.TreeDir = $tag.Substring(4) }
        Show-StoreView 'tree' })
    $lv.Add_MouseClick({ if ($_.Button -ne 'Left') { return }; $hit = $this.HitTest($_.Location); if (-not $hit.Item) { return }; $tag = [string]$hit.Item.Tag
        if ($tag -eq 'up:' -or $tag.StartsWith('dir:')) { $ui.Store.ClickTag = $tag; $ui.Store.ClickTimer.Stop(); $ui.Store.ClickTimer.Start() } })
    # only files that passed every safety rule can be ticked
    $lv.Add_ItemCheck({ $tg = [string]$this.Items[$_.Index].Tag; if (-not $ui.Store.Deletable -or -not $ui.Store.Deletable.ContainsKey($tg)) { $_.NewValue = 'Unchecked' } })
    $lv.Add_ItemChecked({ Update-StoreDelete })
    $tips.SetToolTip($lv, (T 'store.dbl'))
    $bDel = New-Button $card (T 'store.del') 20 (424 + $listH + 12) 300 36 $true; $bDel.Visible = $false
    $bDel.Add_Click({ Invoke-StoreDelete })
    # back: in the folder view one level up, from the top level (or a category) back to the overview
    $bBack = New-Button $card ([string][char]0x2190 + '  ' + (T 'store.back')) 20 (424 + $listH + 12) 220 36 $false; $bBack.Visible = $false
    $bBack.Add_Click({
        $st = $ui.Store; $root = $st.Scan.RootPath.TrimEnd('\')
        if ($st.Tab -eq 'tree' -and $st.TreeDir -and $st.TreeDir.TrimEnd('\') -ne $root) { $d = [IO.Path]::GetDirectoryName($st.TreeDir.TrimEnd('\')); if ($d -and $d.Length -ge $root.Length) { $st.TreeDir = $d } else { $st.TreeDir = $null }; Show-StoreView 'tree' }
        else { $st.TreeDir = $null; Show-StoreView 'stats' }
    })
    $lDel = New-Lbl $card (T 'store.del.note') $FontSmall $C.Text; $lDel.AutoEllipsis = $false; $lDel.SetBounds((S 334), (S (424 + $listH + 10)), (S 556), (S 40)); $lDel.Visible = $false
    $bClose = New-Button $f (T 'btn.close') 806 ($H - 52) 120 36 $false; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $lNote = New-Lbl $f (T 'store.note') $FontSmall $C.Text; $lNote.SetBounds((S 14), (S ($H - 46)), (S 780), (S 22))
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 60   # smooth loading bar
    $ui.Store = @{ Scan = $null; Roots = $roots; Combo = $cb; Go = $bGo; Bar = $bar; Prog = $lP; Chart = $pb; List = $lv; Tabs = $tabs; Timer = $tm; Recycle = 0.0; Hints = @(0.0); DriveTimer = $null; Stats = $stp; Del = $bDel; Back = $bBack; DelNote = $lDel; Deletable = @{}; Tab = 'large'; ClickTimer = $tmC; ClickTag = $null; NoCheck = (New-Object System.Collections.Generic.List[int]) }
    $bGo.Add_Click({
        $st = $ui.Store
        if ($st.Scan -and -not $st.Scan.Done) { $st.Scan.Cancel = $true; return }
        $s = New-Object PINGdBmUI.StorageScan
        try { $s.TempRoot = [IO.Path]::GetTempPath().TrimEnd('\') + '\' } catch { }
        try { $s.DownloadsRoot = (Join-Path $env:USERPROFILE 'Downloads') + '\' } catch { }
        $root = [string]$st.Roots[$st.Combo.SelectedIndex][0]
        try { $s.TotalHint = [long]$st.Hints[$st.Combo.SelectedIndex] } catch { }
        $st.Scan = $s; $st.Started = Get-Date; $st.List.Items.Clear(); $st.LiveSig = ''; $st.NextLive = Get-Date; $st.NextList = Get-Date; $st.Tab = 'large'; $st.UserTab = $false; $st.Stats.Visible = $false; $st.List.Visible = $true; $st.List.CheckBoxes = $false; $st.Deletable = @{}; Update-StoreDelete; foreach ($o in $st.Tabs) { Style-Button $o ([string]$o.Tag -eq 'large') }
        if ($st.Bar) { $st.Bar.Value = 0; $st.Bar.Marquee = ($s.TotalHint -le 0) }
        $st.Prog.Text = T 'store.step1'
        $st.Go.Text = T 'btn.cancel'; $st.Combo.Enabled = $false
        $s.Start([string[]]@($root)); $st.Timer.Start()
    })
    $tm.Add_Tick({ try { Step-StoreScan $this } catch { $this.Stop(); try { $ui.Store.Prog.Text = (TF 'err.tool' $_.Exception.Message); $ui.Store.Go.Text = T 'store.again'; $ui.Store.Combo.Enabled = $true } catch { } } })
    # starts right away with the selected area; "Abbrechen" stops, then another drive can be chosen
    # the drives are asked in the background (a sleeping disk or a lost network drive can take many seconds); they appear in the list when ready
    $tmD = New-Object Windows.Forms.Timer; $tmD.Interval = 300
    $tmD.Add_Tick({
        $dl = [PINGdBmUI.StorageScan]::Drives; if ($null -eq $dl) { return }
        $this.Stop()
        try { foreach ($d in $dl) { [void]$ui.Store.Combo.Items.Add((TF 'store.scope.drive' $d[0] (Format-Bytes ([double]::Parse($d[2], $Inv))))); $ui.Store.Roots += ,@($d[1]); $ui.Store.Hints += [double]::Parse($d[2], $Inv) } } catch { }
    })
    $f.Add_Shown({ try { [PINGdBmUI.StorageScan]::LoadDrives(); $ui.Store.DriveTimer.Start(); $ui.Store.Go.PerformClick() } catch { } })
    $ui.Store.DriveTimer = $tmD
    [void]$f.ShowDialog($form)
    $tm.Stop(); $tm.Dispose(); $tmD.Stop(); $tmD.Dispose(); $tmC.Stop(); $tmC.Dispose(); if ($ui.Store.Scan) { $ui.Store.Scan.Cancel = $true }
    $f.Dispose()
}
function Step-StoreScan($tm) {
    $st = $ui.Store; $s = $st.Scan; if (-not $s) { return }
    if ($st.Prog.IsDisposed) { $tm.Stop(); return }
    $el = [int]((Get-Date) - $st.Started).TotalSeconds
    $pr = $s.Progress
    if ($st.Bar) {
        if ($pr -ge 0) { if ($st.Bar.Marquee) { $st.Bar.Marquee = $false }; if ($st.Bar.Value -ne $pr) { $st.Bar.Value = $pr } } else { $st.Bar.Invalidate() }
    }
    if ((Get-Date) -lt $st.NextLive -and -not $s.Done) { return }   # texts, chart and list four times a second
    $st.NextLive = (Get-Date).AddMilliseconds(250)
    $cur = [string]$s.Current; if ($cur.Length -gt 70) { $cur = '…' + $cur.Substring($cur.Length - 69) }
    if ($s.Phase -eq 'dup') {
        $pct = [int][math]::Max(0, [math]::Min(99, ($pr - 800) / 2))
        $st.Prog.Text = (TF 'store.step2' $pct) + '   ' + $cur
    } else {
        $txt = (T 'store.step1') + ':  ' + (TF 'store.progress' ([double]$s.Files).ToString('N0', $Cul) (Format-Bytes ([double]$s.Bytes)) $el)
        if ($pr -ge 0) { $txt += ' · ' + [string][int]($pr / 8) + ' %' }
        $st.Prog.Text = $txt + '   ' + $cur
    }
    $st.Chart.Invalidate()
    if (-not $s.Done) {
        # the largest files found so far appear in the list right away
        $big = $s.LargestCopy(); $sig = if ($big.Length) { [string]$big.Length + ':' + [string]$big[$big.Length - 1].Key + ':' + [string]$big[0].Key } else { '' }
        if ($sig -ne $st.LiveSig -and $st.Tab -eq 'large' -and (Get-Date) -ge $st.NextList) { $st.LiveSig = $sig; $st.NextList = (Get-Date).AddMilliseconds(1500); Fill-StoreList 'large' }
        return
    }
    $tm.Stop(); $st.Go.Text = T 'store.again'; $st.Combo.Enabled = $true; if ($st.Bar) { $st.Bar.Marquee = $false; $st.Bar.Value = 1000 }
    $st.Recycle = $s.RecycleSize   # measured by the analysis thread (one quick Windows call)
    $msg = TF 'store.done' ([double]$s.Files).ToString('N0', $Cul) (Format-Bytes ([double]$s.Bytes)) $el
    if ($s.Skipped -gt 0) { $msg += ' · ' + (TF 'store.skipped' ([double]$s.Skipped).ToString('N0', $Cul)) }
    if ($s.Cancel) { $msg = T 'store.cancelled' }
    $st.Prog.Text = $msg
    if (-not $st.Tab) { $st.Tab = 'large' }
    if (-not $st.UserTab -and -not $s.Cancel) { $st.Tab = 'stats' }   # finished: show the charts first
    Fill-StoreList $st.Tab; foreach ($o in $st.Tabs) { Style-Button $o ([string]$o.Tag -eq $st.Tab) }
    if ($cfg.Speak -eq '1') { Say $msg }
}

# ---- data traffic: what the PC sends and receives right now, which programs are connected, and the state of the virus protection.
# Warnings only for what Windows' virus protection itself reports (a detected threat, protection switched off) – never guessed from traffic.
function Test-PrivateIp([string]$a) {
    return ($a -match '^(10\.|127\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|0\.0\.0\.0|::1$|fe80:|fc|fd)' -or $a -eq '::')
}
function Get-ProcTrust([string]$path) {
    if (-not $ui.TrustCache) { $ui.TrustCache = @{} }
    if (-not $path) { return @{ Pub = (T 'net.sys'); Lvl = 0 } }
    if ($ui.TrustCache.ContainsKey($path)) { return $ui.TrustCache[$path] }
    $r = @{ Pub = ''; Lvl = 1 }
    try {
        $sig = Get-AuthenticodeSignature -FilePath $path -ErrorAction Stop
        if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate) {
            $cn = ''; if ($sig.SignerCertificate.Subject -match 'O="?([^,"]+)') { $cn = $matches[1] } elseif ($sig.SignerCertificate.Subject -match 'CN="?([^,"]+)') { $cn = $matches[1] }
            $r.Pub = $cn; $r.Lvl = 0
        } else { $r.Pub = T 'net.unsigned' }
    } catch { $r.Pub = T 'net.unsigned' }
    if ($path -match '\\AppData\\Local\\Temp\\|\\Downloads\\|\\Windows\\Temp\\') { $r.Lvl = 2; $r.Pub += ' · ' + (T 'net.oddplace') }
    $ui.TrustCache[$path] = $r
    return $r
}
function Get-ConnectedPrograms {
    $rows = @{}
    foreach ($tc in @(Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue)) {
        if (Test-PrivateIp ([string]$tc.RemoteAddress)) { continue }
        $id = [int]$tc.OwningProcess
        if (-not $rows.ContainsKey($id)) { $rows[$id] = @{ Id = $id; N = 0; Remote = @{} } }
        $rows[$id].N++; $rows[$id].Remote[[string]$tc.RemoteAddress] = 1
    }
    $out = @()
    foreach ($r in $rows.Values) {
        $name = '?'; $path = ''
        try { $p = Get-Process -Id $r.Id -ErrorAction Stop; $name = $p.ProcessName; try { $path = $p.Path } catch { } } catch { }
        $t = Get-ProcTrust $path
        $out += [pscustomobject]@{ Name = $name; Path = $path; N = $r.N; Hosts = $r.Remote.Count; Pub = $t.Pub; Lvl = $t.Lvl }
    }
    return @($out | Sort-Object -Property Lvl, N -Descending)
}
function Get-ProtectionState {
    $st = @{ Name = ''; On = $null; Age = $null; Threats = @(); Ok = $true; Text = '' }
    try {
        foreach ($av in @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop)) {
            $on = ((([int]$av.productState) -shr 12) -band 0xF) -eq 1
            if ($on -or -not $st.Name) { $st.Name = [string]$av.displayName; $st.On = $on }
        }
    } catch { }
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $st.Name -or $st.Name -match 'Defender') { $st.Name = 'Microsoft Defender'; $st.On = [bool]($mp.AntivirusEnabled -and $mp.RealTimeProtectionEnabled) }
        if ($mp.AntivirusSignatureLastUpdated) { $st.Age = ((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalDays }
    } catch { }
    try { $st.Threats = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -ge (Get-Date).AddDays(-7) }) } catch { }
    return $st
}
function Show-Traffic {
    $f = New-Dialog ((T 'net.title') + '  ·  ' + $AppTitle) 820 700
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 14), (S 14), (S 792), (S 624))
    $lH = New-Lbl $card (T 'net.head') $FontTitle $C.Ink; $lH.SetBounds((S 20), (S 14), (S 750), (S 30))
    $lNow = New-Lbl $card '' $FontTitle $C.Info; $lNow.SetBounds((S 20), (S 50), (S 750), (S 30))
    $pb = New-Object Windows.Forms.Panel; $pb.SetBounds((S 20), (S 86), (S 750), (S 110)); $pb.BackColor = $C.White; Set-DoubleBuffer $pb; $card.Controls.Add($pb)
    $pb.Add_Paint({
        try {
            $g = $_.Graphics; $g.SmoothingMode = 'AntiAlias'; $g.Clear($C.White); $h = @($ui.Net.Hist); if ($h.Count -lt 2) { return }
            $w = $this.ClientSize.Width; $hh = $this.ClientSize.Height - (S 4); $max = 1.0
            foreach ($p in $h) { $max = [math]::Max($max, [math]::Max([double]$p[0], [double]$p[1])) }
            $dx = $w / 119.0
            foreach ($k in 0, 1) {
                $pen = New-Object Drawing.Pen($(if ($k -eq 0) { $C.Info } else { [PINGdBmUI.Glut]::Accent }), [single](S 1.6))
                for ($i = 1; $i -lt $h.Count; $i++) {
                    $x0 = [single]($w - ($h.Count - $i) * $dx); $x1 = [single]($x0 + $dx)
                    $g.DrawLine($pen, $x0, [single]((S 2) + $hh * (1 - [double]$h[$i - 1][$k] / $max)), $x1, [single]((S 2) + $hh * (1 - [double]$h[$i][$k] / $max)))
                }
                $pen.Dispose()
            }
        } catch { }
    })
    $lP = New-Lbl $card (T 'net.programs') $FontBold $C.Ink; $lP.SetBounds((S 20), (S 206), (S 750), (S 22))
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 20), (S 230), (S 750), (S 220)); $lv.Font = $FontUi; $card.Controls.Add($lv)
    foreach ($ch in @(@('net.col.prog', 170), @('net.col.pub', 330), @('net.col.conn', 110), @('net.col.hosts', 110))) { [void]$lv.Columns.Add((T $ch[0]), (S $ch[1])) }
    $lS = New-Lbl $card '' $FontUi $C.Ink; $lS.AutoEllipsis = $false; $lS.SetBounds((S 20), (S 460), (S 750), (S 80))
    $ck = New-Object Windows.Forms.CheckBox; $ck.Text = T 'net.warn'; $ck.Checked = ($cfg.SecWarn -ne '0'); $ck.BackColor = $C.White; $ck.SetBounds((S 20), (S 546), (S 750), (S 24)); $card.Controls.Add($ck)
    $ck.Add_CheckedChanged({ $cfg.SecWarn = $(if ($this.Checked) { '1' } else { '0' }); Save-Config })
    $lN = New-Lbl $card (T 'net.note') $FontSmall $C.Text; $lN.AutoEllipsis = $false; $lN.SetBounds((S 20), (S 574), (S 750), (S 44))
    $bRe = New-Button $f (T 'net.refresh') 14 652 200 34 $false
    $bClose = New-Button $f (T 'btn.close') 686 652 120 34 $true; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $fill = {
        $f.Cursor = [Windows.Forms.Cursors]::WaitCursor
        try {
            $lv.BeginUpdate(); $lv.Items.Clear()
            foreach ($r in (Get-ConnectedPrograms)) {
                $it = $lv.Items.Add([string]$r.Name); [void]$it.SubItems.Add([string]$r.Pub); [void]$it.SubItems.Add([string]$r.N); [void]$it.SubItems.Add([string]$r.Hosts)
                if ($r.Lvl -eq 2) { $it.ForeColor = $C.Bad } elseif ($r.Lvl -eq 1) { $it.ForeColor = $C.Mid }
                $it.ToolTipText = [string]$r.Path
            }
            $lv.EndUpdate()
            $ps = Get-ProtectionState
            $t = ''
            if ($ps.Name) { $t = TF 'net.av' $ps.Name $(if ($ps.On) { T 'net.av.on' } elseif ($null -eq $ps.On) { '?' } else { T 'net.av.off' }) } else { $t = T 'net.av.unknown' }
            if ($null -ne $ps.Age) { $t += '  ·  ' + (TF 'net.av.age' ([int][math]::Floor($ps.Age))) }
            if (@($ps.Threats).Count -gt 0) { $t += "`r`n" + (TF 'net.threats' @($ps.Threats).Count) } else { $t += "`r`n" + (T 'net.nothreats') }
            $lS.Text = $t; $lS.ForeColor = $(if ($ps.On -eq $false -or @($ps.Threats).Count -gt 0) { $C.Worst } else { $C.Ink })
        } catch { $lS.Text = $_.Exception.Message }
        $f.Cursor = [Windows.Forms.Cursors]::Default
    }
    $bRe.Add_Click({ & $fill })
    $lv.ShowItemToolTips = $true
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 1000
    $tm.Add_Tick({
        try {
            $n = $ui.NetRate
            if ($n -and $null -ne $n.Down) { $lNow.Text = TF 'net.now' (Format-Speed $n.Down) (Format-Speed $n.Up) } else { $lNow.Text = T 'net.wait' }
            $pb.Invalidate()
        } catch { }
    })
    $f.Add_Shown({ $this.Refresh(); & $fill; $tm.Start() })
    [void]$f.ShowDialog($form)
    $tm.Stop(); $tm.Dispose(); $f.Dispose()
}
# live counters for the bottom-right display and the traffic window (passive: only Windows' byte counters)
function Update-NetRate {
    try {
        $cur = Get-LocalTrafficCounters
        $r = Measure-LocalTraffic $ui.NetCounters $cur 'all'; $ui.NetCounters = $cur
        if ($null -ne $r.Down) {
            $ui.NetRate = $r
            if (-not $ui.Net) { $ui.Net = @{ Hist = (New-Object System.Collections.Generic.List[object]) } }
            $ui.Net.Hist.Add(@([double]$r.Down, [double]$r.Up)); while ($ui.Net.Hist.Count -gt 120) { $ui.Net.Hist.RemoveAt(0) }
            if ($lblNet) { $lblNet.Text = ([string][char]0x2193) + ' ' + (Format-Speed $r.Down) + '   ' + ([string][char]0x2191) + ' ' + (Format-Speed $r.Up) }
        }
    } catch { }
}
function Send-SecNote([string]$text) {
    # independent of the outage messages: shown as long as the security warning is switched on
    try { if ($ui.Tray) { $ui.Tray.ShowBalloonTip(15000, (T 'net.alert.title'), $text, [Windows.Forms.ToolTipIcon]::Warning) } } catch { }
}
# warning only for what the virus protection itself has found or when it is switched off (checked every 5 minutes)
function Check-Security {
    if ($cfg.SecWarn -eq '0') { return }
    try {
        $ps = Get-ProtectionState
        foreach ($th in @($ps.Threats)) {
            $key = [string]$th.ThreatID + '|' + [string]$th.InitialDetectionTime
            if (-not $ui.SecSeen) { $ui.SecSeen = @{} }
            if (-not $ui.SecSeen.ContainsKey($key)) { $ui.SecSeen[$key] = 1; if ($ui.SecChecked) { Send-SecNote (T 'net.alert.threat') } }
        }
        if ($ps.On -eq $false -and $ui.SecWasOn -ne $false) { Send-SecNote (TF 'net.alert.off' $ps.Name) }
        $ui.SecWasOn = $ps.On; $ui.SecChecked = $true
    } catch { }
}

# ================================================================== details of a speed test (button "Details ansehen"): charts, statistics, hints
function Get-LastTrace {
    if ($ui.LastTrace -and @($ui.LastTrace).Count -gt 0) { return @($ui.LastTrace) }
    try {
        $dir = Join-Path $ui.LogDir 'speed-intervals'
        $all = @(Get-ChildItem -Path $dir -Filter '*.json' -ErrorAction Stop | Sort-Object Name -Descending)
        # the file that belongs to the last speed test (name starts with its time); otherwise the newest
        $f = $null; if ($ui.LastSpeed -and $ui.LastSpeed.Time) { $pre = ([datetime]$ui.LastSpeed.Time).ToString('yyyyMMdd-HHmmss'); $f = @($all | Where-Object { $_.Name.StartsWith($pre) })[0] }
        if (-not $f) { $f = $all[0] }
        if ($f) { $j = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json; return @($j.Intervals) }
    } catch { }
    return @()
}
function Get-Stats($vals) {
    $v = @($vals | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ } | Sort-Object)
    if ($v.Count -eq 0) { return $null }
    $sum = 0.0; foreach ($x in $v) { $sum += $x }; $avg = $sum / $v.Count
    $sq = 0.0; foreach ($x in $v) { $sq += ($x - $avg) * ($x - $avg) }
    return @{ N = $v.Count; Avg = $avg; Med = $v[[int][math]::Floor(($v.Count - 1) / 2)]; Min = $v[0]; Max = $v[$v.Count - 1]
              P10 = $v[[int][math]::Floor(($v.Count - 1) * 0.1)]; P90 = $v[[int][math]::Ceiling(($v.Count - 1) * 0.9)]; Cv = $(if ($avg -gt 0) { [math]::Sqrt($sq / $v.Count) / $avg } else { 0 }) }
}
# older measurements stored the upload intervals in seconds of the upload phase: move them onto the time of the whole test
function Repair-Trace($tr) {
    $tr = @($tr); if ($tr.Count -eq 0) { return $tr }
    $uc = @($tr | Where-Object { $_.Kind -eq 'up-confirmed' -and [string]$_.TimeBasis -ne 'test-seconds' })
    $up = @($tr | Where-Object { $_.Kind -eq 'up' })
    if ($uc.Count -eq 0 -or $up.Count -eq 0) { return $tr }
    $off = ([double](($up | Measure-Object -Property Time -Minimum).Minimum) - [double]$up[0].Seconds) - [double](($uc | Measure-Object -Property Time -Minimum).Minimum) + [double]$uc[0].Seconds
    if ($off -le 0) { return $tr }
    return @($tr | ForEach-Object { if ($_.Kind -eq 'up-confirmed' -and [string]$_.TimeBasis -ne 'test-seconds') { [pscustomobject]@{ Kind = 'up-confirmed'; Time = [double]$_.Time + $off; Value = $_.Value; Seconds = $_.Seconds; TimeBasis = 'test-seconds' } } else { $_ } })
}

# ================================================================== load profile: how much does the delay grow at 25 / 50 / 75 / 100 % load?
# number of load steps in a result (0 for a normal speed test)
function Get-StepCount($r) { if (-not $r -or $null -eq $r.Steps) { return 0 }; return @($r.Steps | Where-Object { $_ -and $_.Kind }).Count }
function Get-StepsBudget {
    $d = $null; $u = $null
    if ($ui.LastSpeed -and $null -ne $ui.LastSpeed.Down) { $d = [double]$ui.LastSpeed.Down; $u = [double](Get-Num $ui.LastSpeed.Up 0) }
    if ($null -eq $d) { $d = Tarif-Down; $u = Tarif-Up }
    # every direction: 100 + 25 + 50 + 75 % for 6 s each, plus a margin
    return [math]::Min(4000.0, [math]::Ceiling(($d + $u) * 2.5 * 6.0 / 8.0 * 1.3))
}
function Start-LoadSteps {
    if ($sync.SpeedRunning) { [void](Show-Msg @((T 'acc.wait'), $AppTitle)); return }
    $mb = Get-StepsBudget
    $a = Show-Msg @((TF 'steps.q' ([int]$mb)), (T 'steps.title'), 'YesNo', 'Question')
    if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
    if ($GlutOk) { Set-NavPage 0 }
    [void](Start-SpeedTest 'steps' 'steps')
}
function Save-Steps($res) {
    try {
        $dir = Join-Path $ui.LogDir 'load-steps'; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $o = ConvertTo-PlainResult $res
        $o | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $dir (([datetime]$res.Time).ToString('yyyyMMdd-HHmmss', $Inv) + '.json')) -Encoding UTF8
    } catch { }
}
# a result as plain values (for saving and comparing)
function ConvertTo-PlainResult($r) {
    $o = [ordered]@{ Time = ([datetime]$r.Time).ToString('s', $Inv) }
    foreach ($k in @('Down', 'Up', 'Ping', 'Jitter', 'Loss', 'PingDown', 'PingUp', 'DownMin', 'DownMax', 'UpMin', 'UpMax', 'Dns', 'MB')) { $o[$k] = $(if ($null -ne $r.$k) { [double]$r.$k } else { $null }) }
    $o.Grade = [string](Get-BloatGrade $r); $o.ActualDuration = [double](Get-Num $r.ActualDuration 0); $o.StepNote = [string]$r.StepNote
    $o.Steps = @(@($r.Steps) | Where-Object { $_ } | ForEach-Object { [ordered]@{ Kind = [string]$_.Kind; Pct = [int]$_.Pct; Target = $_.Target; Actual = $_.Actual; LatMed = $_.LatMed; LatP90 = $_.LatP90; Lost = [int]$_.Lost; Sent = [int]$_.Sent } })
    return $o
}
function ConvertFrom-PlainResult($j) {
    $r = @{ Time = [datetime]::ParseExact([string]$j.Time, 's', $Inv) }
    foreach ($k in @('Down', 'Up', 'Ping', 'Jitter', 'Loss', 'PingDown', 'PingUp', 'DownMin', 'DownMax', 'UpMin', 'UpMax', 'Dns', 'MB')) { $r[$k] = $(if ($null -ne $j.$k) { [double]$j.$k } else { $null }) }
    $r.Steps = @(@($j.Steps) | Where-Object { $_ } | ForEach-Object { @{ Kind = [string]$_.Kind; Pct = [int]$_.Pct; Target = $_.Target; Actual = $_.Actual; LatMed = $_.LatMed; LatP90 = $_.LatP90; Lost = [int]$_.Lost; Sent = [int]$_.Sent } })
    $r.Label = [string]$j.Label; $r.ActualDuration = [double](Get-Num $j.ActualDuration 0); $r.StepNote = [string]$j.StepNote
    return $r
}
# extra delay per step: ping median under this load minus ping at rest
function Get-StepPoints($r, [string]$kind) {
    # returns a list of @{ Load; Extra; Step } (a list object, so PowerShell never unrolls or nests it)
    $pts = New-Object System.Collections.Generic.List[object]
    if ((Get-StepCount $r) -eq 0) { return ,$pts }
    $idle = [double](Get-Num $r.Ping 0); $cap = $null
    $st = @($r.Steps | Where-Object { $_ -and $_.Kind -eq $kind } | Sort-Object { [int]$_.Pct })
    foreach ($x in $st) { if ([int]$x.Pct -eq 100 -and $null -ne $x.Actual) { $cap = [double]$x.Actual } }
    foreach ($x in $st) {
        if ($null -eq $x.LatMed) { continue }
        $load = [double]$x.Pct; if ($cap -and $null -ne $x.Actual) { $load = [math]::Min(110.0, 100.0 * [double]$x.Actual / $cap) }
        $pts.Add(@{ Load = $load; Extra = [math]::Max(0.0, [double]$x.LatMed - $idle); Step = $x })
    }
    return ,$pts
}
function Draw-StepsChart($pb, $g, $r, $before) {
    $g.SmoothingMode = 'AntiAlias'; $g.Clear($C.White)
    $w = $pb.ClientSize.Width; $h = $pb.ClientSize.Height; $L = S 54; $T = S 10; $B = S 30; $ph = $h - $T - $B; $pw = $w - $L - (S 16)
    $sets = New-Object System.Collections.Generic.List[object]; $sets.Add(@{ R = $r; Old = $false }); if ($before) { $sets.Add(@{ R = $before; Old = $true }) }
    $ymax = 40.0
    foreach ($st in $sets) { foreach ($k in 'down', 'up') { foreach ($p in (Get-StepPoints $st.R $k)) { if ($p.Extra -gt $ymax) { $ymax = $p.Extra } } } }
    $ymax = [math]::Ceiling($ymax * 1.15 / 10) * 10
    $fnt = $FontSmall; $mut = New-Object Drawing.SolidBrush($C.Text); $grid = New-Object Drawing.Pen($C.Border)
    # comfort zones: up to +30 ms hardly noticeable, up to +100 ms noticeable, above that it stutters
    foreach ($z in @(@(0, 30, [PINGdBmUI.Glut]::Alpha([Drawing.Color]::FromArgb(34, 197, 94), 22)), @(30, 100, [PINGdBmUI.Glut]::Alpha([Drawing.Color]::FromArgb(234, 179, 8), 18)), @(100, 1e9, [PINGdBmUI.Glut]::Alpha([Drawing.Color]::FromArgb(239, 68, 68), 16)))) {
        $y0 = [math]::Max(0.0, [double]$z[0]); $y1 = [math]::Min($ymax, [double]$z[1]); if ($y1 -le $y0) { continue }
        $zb = New-Object Drawing.SolidBrush($z[2]); $g.FillRectangle($zb, [single]$L, [single]($T + $ph * (1 - $y1 / $ymax)), [single]$pw, [single]($ph * ($y1 - $y0) / $ymax)); $zb.Dispose()
    }
    foreach ($q in 0, 0.25, 0.5, 0.75, 1) {
        $y = [single]($T + $ph * (1 - $q)); $g.DrawLine($grid, [single]$L, $y, [single]($L + $pw), $y)
        $g.DrawString(('+' + ([int]($ymax * $q)).ToString() + ' ms'), $fnt, $mut, [single]0, [single]($y - (S 8)))
    }
    foreach ($q in 0, 25, 50, 75, 100) { $x = [single]($L + $pw * $q / 100.0); $g.DrawLine($grid, $x, [single]$T, $x, [single]($T + $ph)); $g.DrawString(([string]$q + ' %'), $fnt, $mut, [single]($x - (S 12)), [single]($T + $ph + (S 4))) }
    foreach ($st in $sets) {
        foreach ($k in 'down', 'up') {
            $col = $(if ($k -eq 'down') { $C.Down } else { [PINGdBmUI.Glut]::Accent })
            $pen = New-Object Drawing.Pen($col, [single](S $(if ($st.Old) { 1.2 } else { 2.0 }))); if ($st.Old) { $pen.DashStyle = 'Dash' }
            $br = New-Object Drawing.SolidBrush($col); $prev = $null
            $sp = Get-StepPoints $st.R $k; $pts = New-Object System.Collections.Generic.List[object]
            foreach ($p in $sp) {
                $pt = New-Object Drawing.PointF([single]($L + $pw * [math]::Min(100.0, $p.Load) / 100.0), [single]($T + $ph * (1 - [math]::Min($ymax, $p.Extra) / $ymax)))
                if ($prev) { $g.DrawLine($pen, $prev, $pt) }; $prev = $pt; $pts.Add($pt)
            }
            if (-not $st.Old) {
                for ($pi = 0; $pi -lt $pts.Count; $pi++) {
                    $pt = $pts[$pi]
                    $g.FillEllipse($br, [single]($pt.X - (S 5)), [single]($pt.Y - (S 5)), [single](S 10), [single](S 10))
                    # value at every point ("+17 ms") on the side where the line is not: rising line -> above left / below right,
                    # falling line -> above right / below left; download above, upload below; always inside the chart
                    $ptA = $(if ($pi -gt 0) { $pts[$pi - 1] } else { $pt }); $ptB = $(if ($pi -lt $pts.Count - 1) { $pts[$pi + 1] } else { $pt })
                    $rising = (($ptB.Y - $ptA.Y) -lt 0)   # screen y grows downwards
                    $lt = '+' + [string][int]$sp[$pi].Extra + ' ms'; $ls = $g.MeasureString($lt, $FontSmall)
                    $above = ($k -eq 'down')
                    $left = $(if ($above) { $rising } else { -not $rising })
                    $lx = $(if ($left) { $pt.X - (S 8) - $ls.Width } else { $pt.X + (S 8) })
                    $ly = $(if ($above) { $pt.Y - $ls.Height - (S 6) } else { $pt.Y + (S 6) })
                    $lx = [math]::Max([double]$L + 2, [math]::Min([double]($L + $pw - $ls.Width - 2), [double]$lx))
                    $ly = [math]::Max([double]$T, [math]::Min([double]($T + $ph - $ls.Height), [double]$ly))
                    $lbg = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(225, $C.White)); $g.FillRectangle($lbg, [single]($lx - 2), [single]$ly, [single]($ls.Width + 4), [single]$ls.Height); $lbg.Dispose()
                    $g.DrawString($lt, $FontSmall, $br, [single]$lx, [single]$ly)
                }
            }
            $pen.Dispose(); $br.Dispose()
        }
    }
    $g.DrawString((T 'steps.axis'), $fnt, $mut, [single]($L + $pw - $g.MeasureString((T 'steps.axis'), $fnt).Width), [single]($h - (S 14)))
    Draw-ChartLegend $g ($L + $pw) ($T + (S 4)) @(@((T 'steps.dir.down'), $C.Down, 'line'), @((T 'steps.dir.up'), [PINGdBmUI.Glut]::Accent, 'line'))
    $mut.Dispose(); $grid.Dispose()
}
# legend drawn inside a chart (top right): coloured line or dot + word, on a calm background
function Draw-ChartLegend($g, [double]$right, [double]$top, $items) {
    $fnt = $FontSmall; $x = $right
    $ws = @(); foreach ($it in $items) { $ws += [double]$g.MeasureString([string]$it[0], $fnt).Width + (S 26) }
    $tw = 0.0; foreach ($w0 in $ws) { $tw += $w0 }
    $bg = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.White, 225)); $g.FillRectangle($bg, [single]($right - $tw - (S 8)), [single]($top - (S 2)), [single]($tw + (S 8)), [single](S 20)); $bg.Dispose()
    $x = $right - $tw; $ink = New-Object Drawing.SolidBrush($C.Ink)
    for ($i = 0; $i -lt $items.Count; $i++) {
        $it = $items[$i]; $col = $it[1]
        if ($it[2] -eq 'dot') { $b = New-Object Drawing.SolidBrush($col); $g.FillEllipse($b, [single]($x + (S 4)), [single]($top + (S 4)), [single](S 9), [single](S 9)); $b.Dispose() }
        elseif ($it[2] -eq 'bar') { $b = New-Object Drawing.SolidBrush($col); $g.FillRectangle($b, [single]($x + (S 6)), [single]($top + (S 2)), [single](S 3), [single](S 12)); $b.Dispose() }
        else { $pn = New-Object Drawing.Pen($col, [single](S 3)); $g.DrawLine($pn, [single]$x, [single]($top + (S 8)), [single]($x + (S 16)), [single]($top + (S 8))); $pn.Dispose() }
        $g.DrawString([string]$it[0], $fnt, $ink, [single]($x + (S 20)), [single]$top)
        $x += $ws[$i]
    }
    $ink.Dispose()
}
# plain-language verdict per direction: from which load on does it stutter?
function Get-StepsVerdict($r) {
    $out = @()
    foreach ($k in 'down', 'up') {
        $pts = Get-StepPoints $r $k; if ($pts.Count -eq 0) { continue }
        $name = T ('steps.dir.' + $k)
        # first step (lowest load) with clearly noticeable extra delay; plain loop: the points are small arrays
        $first = $null; foreach ($pt in $pts) { if ($pt.Extra -ge 30) { $first = $pt; break } }
        $full = $pts[$pts.Count - 1]
        if ($null -eq $first) { $out += TF 'steps.v.ok' $name ([int]$full.Extra) }
        else {
            $out += TF 'steps.v.bad' $name ([int]$first.Load) (Format-Speed $first.Step.Actual) ([int]$first.Extra)
        }
    }
    if (-not $out.Count) { return (T 'steps.v.none') }
    return ($out -join "`n")
}
function Get-StepsSpeech($r) {
    $t = @()
    foreach ($k in 'down', 'up') { foreach ($p in (Get-StepPoints $r $k)) { $t += TF 'steps.speak' (T ('steps.dir.' + $k)) ([int]$p.Load) ([int]$p.Extra) } }
    return (($t + (Get-StepsVerdict $r)) -join '. ')
}
# a round top value for an axis (100, 200, 250, 500 ...), so the grid lines carry simple numbers
function Get-NiceMax([double]$v) {
    if ($v -le 0) { return 1.0 }
    $e = [math]::Pow(10, [math]::Floor([math]::Log10($v)))
    foreach ($f in 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0) { if ($v -le $f * $e) { return $f * $e } }
    return 10 * $e
}
# one test in two calm charts: speed over time (area under a thin line) and reaction time (dots, lower = better)
# The phases (rest - download - upload) are soft bands named in their own colour - that is the legend, nothing lies on top of the data.
function Draw-DetailChart($pb, $g, [string]$mode) {
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'ClearTypeGridFit'; $g.Clear($C.White)
    $tr = @($ui.Detail.Trace); if ($tr.Count -eq 0) { return }
    $w = $pb.ClientSize.Width; $h = $pb.ClientSize.Height; $L = S 58; $T = S 26; $B = S 22; $ph = $h - $T - $B; $pw = $w - $L - (S 14)
    $tmax = 1.0; foreach ($p in $tr) { if ([double]$p.Time -gt $tmax) { $tmax = [double]$p.Time } }
    $fnt = $FontSmall; $mut = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.Text, 200)); $grid = New-Object Drawing.Pen([PINGdBmUI.Glut]::Alpha($C.Ink, 18))
    $phCol = @{ 'lat-idle' = [PINGdBmUI.Glut]::Alpha($C.Text, 255); 'down' = $C.Down; 'up' = [PINGdBmUI.Glut]::Accent }
    # phases as soft bands, the word at the top inside the band
    $phases = @(@('lat-idle', 'det.ph.idle'), @('down', 'det.ph.down'), @('up', 'det.ph.up'))
    $labEnd = 0.0
    foreach ($ph0 in $phases) {
        $pts = @($tr | Where-Object { $_.Kind -eq $ph0[0] -or ($ph0[0] -eq 'down' -and $_.Kind -eq 'lat-down') -or ($ph0[0] -eq 'up' -and ($_.Kind -eq 'lat-up' -or $_.Kind -eq 'up-confirmed')) })
        if ($pts.Count -eq 0) { continue }
        $t0 = [double](($pts | Measure-Object -Property Time -Minimum).Minimum); $t1 = [double](($pts | Measure-Object -Property Time -Maximum).Maximum)
        if ($ph0[0] -ne 'lat-idle') { $t0 = [math]::Max(0.0, $t0 - 0.5) }
        $x0 = $L + $pw * $t0 / $tmax; $x1 = $L + $pw * $t1 / $tmax; if ($x1 - $x0 -lt (S 20)) { $x1 = $x0 + (S 20) }
        $col = $phCol[$ph0[0]]
        $bb = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($col, 14)); $g.FillRectangle($bb, [single]$x0, [single]$T, [single]($x1 - $x0), [single]$ph); $bb.Dispose()
        $lx = [math]::Max([double]($x0 + (S 4)), $labEnd + (S 10)); $lw = [double]$g.MeasureString((T $ph0[1]), $FontSmall).Width
        $tb = New-Object Drawing.SolidBrush($col); $g.DrawString((T $ph0[1]), $FontSmall, $tb, [single]$lx, [single]($T - (S 20))); $tb.Dispose(); $labEnd = $lx + $lw
    }
    if ($mode -eq 'speed') {
        $series = @(@('down', $C.Down), @('up-confirmed', [PINGdBmUI.Glut]::Accent))
        if (@($tr | Where-Object { $_.Kind -eq 'up-confirmed' }).Count -eq 0) { $series[1][0] = 'up' }
        $vmax = 1.0; foreach ($p in $tr) { if (($p.Kind -eq 'down' -or $p.Kind -like 'up*') -and [double]$p.Value -gt $vmax) { $vmax = [double]$p.Value } }
        $vmax = Get-NiceMax ($vmax * 1.08)
        foreach ($q in 0, 0.25, 0.5, 0.75, 1) {
            $y = [single]($T + $ph * (1 - $q)); $g.DrawLine($grid, [single]$L, $y, [single]($L + $pw), $y)
            $lab = ([string][math]::Round($vmax * $q)); if ($q -eq 1) { $lab += ' Mbit/s' }
            $g.DrawString($lab, $fnt, $mut, [single]0, [single]($y - (S 8)))
        }
        foreach ($s0 in $series) {
            $list = @($tr | Where-Object { $_.Kind -eq $s0[0] } | Sort-Object { [double]$_.Time }); if ($list.Count -lt 2) { continue }
            $ptsF = New-Object System.Collections.Generic.List[Drawing.PointF]
            foreach ($p in $list) { $ptsF.Add((New-Object Drawing.PointF([single]($L + $pw * [double]$p.Time / $tmax), [single]($T + $ph * (1 - [double]$p.Value / $vmax))))) }
            # soft area under the line, then the line itself (thin)
            $area = New-Object System.Collections.Generic.List[Drawing.PointF]; $area.AddRange($ptsF)
            $area.Add((New-Object Drawing.PointF($ptsF[$ptsF.Count - 1].X, [single]($T + $ph)))); $area.Add((New-Object Drawing.PointF($ptsF[0].X, [single]($T + $ph))))
            $ab = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.PointF(0, [single]$T)), (New-Object Drawing.PointF(0, [single]($T + $ph + 1))), ([PINGdBmUI.Glut]::Alpha($s0[1], 70)), ([PINGdBmUI.Glut]::Alpha($s0[1], 6)))
            $g.FillPolygon($ab, $area.ToArray()); $ab.Dispose()
            $pen = New-Object Drawing.Pen($s0[1], [single](S 1.6)); $pen.LineJoin = 'Round'; $g.DrawLines($pen, $ptsF.ToArray()); $pen.Dispose()
            # the typical value of this phase, written once above the line
            $st0 = Get-Stats @($list | ForEach-Object { $_.Value })
            if ($st0) {
                $mt = (T 'det.typical') + ' ' + (Format-Speed $st0.Med); $ms = $g.MeasureString($mt, $FontSmall)
                $mx = [double]$ptsF[[int]($ptsF.Count / 2)].X - $ms.Width / 2; $mx = [math]::Max([double]$L + 2, [math]::Min([double]($L + $pw - $ms.Width - 2), $mx))
                $my = [double]($T + $ph * (1 - [double]$st0.Med / $vmax)) - $ms.Height - (S 6); $my = [math]::Max([double]$T + 2, $my)
                $lbg = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.White, 220)); $g.FillRectangle($lbg, [single]($mx - 3), [single]$my, [single]($ms.Width + 6), [single]$ms.Height); $lbg.Dispose()
                $tb = New-Object Drawing.SolidBrush($s0[1]); $g.DrawString($mt, $FontSmall, $tb, [single]$mx, [single]$my); $tb.Dispose()
            }
        }
    } else {
        # reaction time: 0 at the bottom, higher = slower (like every everyday chart); background colours = how it feels
        $vmax = 60.0; foreach ($p in $tr) { if ($p.Kind -like 'lat-*' -and [double]$p.Value -gt $vmax) { $vmax = [double]$p.Value } }
        $vmax = Get-NiceMax ([math]::Min(2000.0, $vmax * 1.1))
        foreach ($z in @(@(0, 30, [Drawing.Color]::FromArgb(34, 197, 94)), @(30, 100, [Drawing.Color]::FromArgb(234, 179, 8)), @(100, 1e9, [Drawing.Color]::FromArgb(239, 68, 68)))) {
            $y0 = [math]::Max(0.0, [double]$z[0]); $y1 = [math]::Min($vmax, [double]$z[1]); if ($y1 -le $y0) { continue }
            $zb = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($z[2], 16)); $g.FillRectangle($zb, [single]$L, [single]($T + $ph * (1 - $y1 / $vmax)), [single]$pw, [single]($ph * ($y1 - $y0) / $vmax)); $zb.Dispose()
        }
        foreach ($q in 0, 0.25, 0.5, 0.75, 1) {
            $y = [single]($T + $ph * (1 - $q)); $g.DrawLine($grid, [single]$L, $y, [single]($L + $pw), $y)
            $g.DrawString(([string][int]($vmax * $q) + ' ms'), $fnt, $mut, [single]0, [single]($y - (S 8)))
        }
        $cols = @{ 'lat-idle' = $C.Text; 'lat-down' = $C.Down; 'lat-up' = [PINGdBmUI.Glut]::Accent }
        foreach ($p in $tr) {
            $x = [single]($L + $pw * [double]$p.Time / $tmax)
            if ($p.Kind -like 'lost-*') { $b = New-Object Drawing.SolidBrush($C.Worst); $g.FillRectangle($b, [single]($x - (S 1)), [single]$T, [single](S 2.5), [single](S 9)); $b.Dispose(); continue }
            if (-not $cols.ContainsKey([string]$p.Kind)) { continue }
            $b = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($cols[[string]$p.Kind], 210)); $y = [single]($T + $ph * (1 - [math]::Min(1.0, [double]$p.Value / $vmax)))
            $g.FillEllipse($b, [single]($x - (S 2.5)), [single]($y - (S 2.5)), [single](S 5), [single](S 5)); $b.Dispose()
        }
        # typical value per phase: thin dashed line with its number at the right end, above the line
        foreach ($k in 'lat-idle', 'lat-down', 'lat-up') {
            $v = @($tr | Where-Object { $_.Kind -eq $k }); if ($v.Count -lt 2) { continue }
            $st0 = Get-Stats @($v | ForEach-Object { $_.Value }); $t0 = [double](($v | Measure-Object -Property Time -Minimum).Minimum); $t1 = [double](($v | Measure-Object -Property Time -Maximum).Maximum)
            $y = [single]($T + $ph * (1 - [math]::Min(1.0, $st0.Med / $vmax))); $xa = [single]($L + $pw * $t0 / $tmax); $xb = [single]($L + $pw * $t1 / $tmax)
            $pn = New-Object Drawing.Pen($cols[$k], [single](S 1)); $pn.DashStyle = 'Dash'; $g.DrawLine($pn, $xa, $y, $xb, $y); $pn.Dispose()
            $mt = (T 'det.typical') + ' ' + [string][int]$st0.Med + ' ms'; $ms = $g.MeasureString($mt, $FontSmall)
            $mx = [math]::Max([double]$L + 2, [math]::Min([double]($L + $pw - $ms.Width - 2), [double]$xb - $ms.Width)); $my = [math]::Max([double]$T + (S 10), [double]$y - $ms.Height - 1)
            $lbg = New-Object Drawing.SolidBrush([PINGdBmUI.Glut]::Alpha($C.White, 225)); $g.FillRectangle($lbg, [single]($mx - 3), [single]$my, [single]($ms.Width + 6), [single]$ms.Height); $lbg.Dispose()
            $tb = New-Object Drawing.SolidBrush($cols[$k]); $g.DrawString($mt, $FontSmall, $tb, [single]$mx, [single]$my); $tb.Dispose()
        }
    }
    # time axis (loop variable $sec: $t would overwrite the top margin $T - PowerShell does not tell upper and lower case apart)
    $stepT = $(if ($tmax -gt 40) { 10 } elseif ($tmax -gt 16) { 5 } else { 2 })
    for ($sec = 0; $sec -le $tmax; $sec += $stepT) { $x = [single]($L + $pw * $sec / $tmax); $g.DrawString(([string]$sec + ' s'), $fnt, $mut, [single]($x - (S 8)), [single]($T + $ph + (S 4))) }
    $mut.Dispose(); $grid.Dispose()
}
# ================================================================== evaluation: one window with three pages (details · ping under load · before/after)
# where the router setting against delay under load is found - for the router chosen above
function Get-QosHint {
    $rm = $RouterModels[[math]::Max(0, $cmbModel.SelectedIndex)]
    $d = Get-Num $ui.LastSpeed.Down 0; $u = Get-Num $ui.LastSpeed.Up 0
    $vals = $(if ($d -gt 0) { ' ' + (TF 'qos.values' ([int]($d * 0.9)) ([int]([math]::Max(1.0, $u * 0.9)))) } else { '' })
    $id = [string]$rm.Id; $ty = [string]$rm.Type
    $k = $(if ($ty -eq 'fritz') { 'qos.fritz' } elseif ($ty -eq 'huawei' -or $ty -eq 'zte' -or $ty -eq 'netgear') { 'qos.mobile' } elseif ($id -eq 'tplink') { 'qos.tplink' } elseif ($id -eq 'glinet') { 'qos.glinet' } elseif ($id -eq 'telt') { 'qos.teltonika' } elseif ($id -eq 'zyxel') { 'qos.zyxel' } else { 'qos.generic' })
    $name = ([string]$rm.Name -split ' \| ')[-1] -replace ' · .*$', ''
    return ((TF 'qos.head' $name) + "`n" + (TF $k $sync.RouterIp) + $vals + "`n" + (T 'qos.note'))
}
# list of the last speed tests (for choosing what to compare)
function Get-RecentTests([int]$max) {
    $l = @($SpeedHist | Where-Object { $null -ne $_.Down } | Sort-Object -Property Time -Descending | Select-Object -First $max)
    if ($ui.LastSpeed -and $null -ne $ui.LastSpeed.Down -and -not @($l | Where-Object { [datetime]$_.Time -eq [datetime]$ui.LastSpeed.Time }).Count) { $l = @($ui.LastSpeed) + $l }
    return @($l | Select-Object -First $max)
}
function Get-TestLabel($r) { return (([datetime]$r.Time).ToString('ddd dd.MM. HH:mm', $Cul) + '   ↓ ' + (Format-Speed $r.Down) + '  ↑ ' + (Format-Speed $r.Up) + '  · ' + (Show $r.Ping) + ' ms') }
# the last load profiles (saved in measurements\load-steps)
function Get-RecentSteps([int]$max) {
    $l = New-Object System.Collections.Generic.List[object]
    try {
        $dir = Join-Path $ui.LogDir 'load-steps'
        if (Test-Path $dir) { foreach ($f in @(Get-ChildItem -Path $dir -Filter '*.json' | Sort-Object Name -Descending | Select-Object -First $max)) { try { $r = ConvertFrom-PlainResult ([IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json); if ((Get-StepCount $r) -gt 0) { $l.Add($r) } } catch { } } }
    } catch { }
    if ($ui.LastSteps -and $ui.LastSteps.Time -and (Get-StepCount $ui.LastSteps) -gt 0 -and -not @($l | Where-Object { $_.Time -and ([datetime]$_.Time).ToString('s') -eq ([datetime]$ui.LastSteps.Time).ToString('s') }).Count) { $l.Insert(0, $ui.LastSteps) }
    return ,$l
}
function New-PageLabel($parent, [string]$text, $font, $color, [double]$x, [double]$y, [double]$w, [double]$h) {
    $l = New-Lbl $parent $text $font $color; $l.AutoEllipsis = $false; $l.SetBounds((S $x), (S $y), (S $w), (S $h)); return $l
}
function New-PageCombo($parent, [double]$x, [double]$y, [double]$w, [string]$name) {
    $cb = New-Object Windows.Forms.ComboBox; $cb.DropDownStyle = 'DropDownList'; $cb.SetBounds((S $x), (S $y), (S $w), (S 28)); $cb.AccessibleName = $name; $parent.Controls.Add($cb)
    if ($GlutOk) { [PINGdBmUI.Glut]::ModernizeOne($cb) }
    return $cb
}

# page 1: one speed test in detail
function Build-DetailPage($pg) {
    $r = $ui.LastSpeed
    if (-not $r -or $null -eq $r.Down) {
        [void](New-PageLabel $pg (T 'det.none') $FontUi $C.Ink 120 140 720 60)
        $bGo = New-Object Windows.Forms.Button; $bGo.Text = T 'ana.speednow'; Style-Button $bGo $true; $bGo.SetBounds((S 330), (S 220), (S 300), (S 44)); $pg.Controls.Add($bGo)
        $bGo.Add_Click({ $ui.AnalysisStartSpeed = $true; $this.FindForm().Close() })
        return
    }
    $tr = Repair-Trace (Get-LastTrace); $ui.Detail = @{ Trace = $tr }
    $dS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'down' } | ForEach-Object { $_.Value })
    $uS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'up-confirmed' } | ForEach-Object { $_.Value }); if (-not $uS) { $uS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'up' } | ForEach-Object { $_.Value }) }
    $iS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'lat-idle' } | ForEach-Object { $_.Value })
    $ldS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'lat-down' } | ForEach-Object { $_.Value })
    $luS = Get-Stats @($tr | Where-Object { $_.Kind -eq 'lat-up' } | ForEach-Object { $_.Value })
    $lostLoad = @($tr | Where-Object { $_.Kind -like 'lost-*' }).Count
    $durS = [int](Get-Num $r.ActualDuration 0)
    if ($durS -le 0 -and $tr.Count) { $durS = [int][math]::Ceiling([double](($tr | Measure-Object -Property Time -Maximum).Maximum)) }
    if ($durS -le 0) { $durS = [int]$r.Dur }
    [void](New-PageLabel $pg (TF 'det.head' ([datetime]$r.Time).ToString('g', $Cul)) $FontTitle $C.Ink 20 8 900 30)
    $l1 = New-PageLabel $pg (T 'det.chart.speed') $FontBold $C.Ink 20 44 900 20
    $p1 = New-Object Windows.Forms.Panel; $p1.SetBounds((S 20), (S 66), (S 920), (S 190)); $p1.BackColor = $C.White; Set-DoubleBuffer $p1; $pg.Controls.Add($p1)
    $p1.Add_Paint({ try { Draw-DetailChart $this $_.Graphics 'speed' } catch { } })
    # how to read it, in plain words, right under each chart
    [void](New-PageLabel $pg (T 'det.read.speed') $FontSmall $C.Text 20 260 920 34)
    [void](New-PageLabel $pg (T 'det.chart.ping') $FontBold $C.Ink 20 302 900 20)
    $p2 = New-Object Windows.Forms.Panel; $p2.SetBounds((S 20), (S 324), (S 920), (S 180)); $p2.BackColor = $C.White; Set-DoubleBuffer $p2; $pg.Controls.Add($p2)
    [void](New-PageLabel $pg (T 'det.read.ping') $FontSmall $C.Text 20 508 920 52)
    $p2.Add_Paint({ try { Draw-DetailChart $this $_.Graphics 'ping' } catch { } })
    if ($tr.Count -eq 0) { $l1.Text += '  ·  ' + (T 'det.notrace') }
    $p1.AccessibleName = T 'det.chart.speed'; $p2.AccessibleName = T 'det.chart.ping'
    $fmtS = { param($st) if (-not $st) { '–' } else { (TF 'det.stat.speed' (Format-Speed $st.Avg) (Format-Speed $st.Med) (Format-Speed $st.P10) (Format-Speed $st.P90) (Format-Speed $st.Min) (Format-Speed $st.Max)) } }
    $stab = { param($st) if (-not $st) { '' } elseif ($st.Cv -le 0.1) { T 'det.stab.0' } elseif ($st.Cv -le 0.25) { T 'det.stab.1' } else { T 'det.stab.2' } }
    $fmtP = { param($st) if (-not $st) { '–' } else { TF 'det.stat.ping' ([int]$st.Med) ([int]$st.Min) ([int]$st.Max) ([int]$st.P90) } }
    try { $p1.AccessibleDescription = (T 'det.row.down') + ': ' + (& $fmtS $dS) + '. ' + (T 'det.row.up') + ': ' + (& $fmtS $uS); $p2.AccessibleDescription = (T 'det.row.ping') + ': ' + (& $fmtP $iS) + '. ' + (T 'det.load.down') + ' ' + (& $fmtP $ldS) + '. ' + (T 'det.load.up') + ' ' + (& $fmtP $luS) } catch { }
    $rows = @(
        @((T 'det.row.down'), ((& $fmtS $dS) + '  ' + (& $stab $dS))),
        @((T 'det.row.up'), ((& $fmtS $uS) + '  ' + (& $stab $uS))),
        @((T 'det.row.tariff'), (TF 'det.tariff' ((Show (Pct-Raw $r.Down (Tarif-Down))) + ' %') ((Show (Pct-Raw $r.Up (Tarif-Up))) + ' %') (Show (Tarif-Down)) (Show (Tarif-Up)))),
        @((T 'det.row.ping'), ((& $fmtP $iS) + '  ·  Jitter ' + (Show $r.Jitter) + ' ms')),
        @((T 'det.row.load'), ((T 'det.load.down') + ' ' + (& $fmtP $ldS) + '   ' + (T 'det.load.up') + ' ' + (& $fmtP $luS))),
        @((T 'det.row.bloat'), ((TF 'det.bloat' ([string](Get-BloatGrade $r))) )),
        @((T 'det.row.loss'), ((Show $r.Loss) + ' %  ·  ' + (TF 'det.lostload' $lostLoad))),
        @((T 'det.row.more'), (TF 'det.more' (Show $r.Dns) (Show $r.MB) ([string]$r.ServerDown) $durS ([int]$r.Rounds)))
    )
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'None'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 20), (S 566), (S 920), (S 168)); $lv.Font = $FontUi; $pg.Controls.Add($lv)
    [void]$lv.Columns.Add('', (S 210)); [void]$lv.Columns.Add('', (S 700))
    foreach ($rw in $rows) { $it = $lv.Items.Add([string]$rw[0]); [void]$it.SubItems.Add([string]$rw[1]); $it.ToolTipText = [string]$rw[1] }
    $lv.ShowItemToolTips = $true
    $hints = @()
    $pd = Pct-Raw $r.Down (Tarif-Down)
    if ($null -ne $pd -and $pd -lt 50) { $hints += T 'det.h.slow' } elseif ($null -ne $pd -and $pd -lt 90) { $hints += T 'det.h.below' }
    if ($dS -and $dS.Cv -gt 0.25) { $hints += T 'det.h.unstable' }
    if ($iS -and $iS.Med -gt 60) { $hints += T 'det.h.pinghigh' }
    $grade = [string](Get-BloatGrade $r); $bloat = ($grade -match '^[CDF]'); if ($bloat) { $hints += T 'det.h.bloat' }
    if (($null -ne $r.Loss -and [double]$r.Loss -gt 1) -or $lostLoad -gt 2) { $hints += T 'det.h.loss' }
    if ((Get-LinkKind) -eq 'wlan') { $hints += T 'det.h.wlan' }
    if ($hints.Count -eq 0) { $hints += T 'det.h.ok' }
    $txt = (T 'det.findings') + "`r`n" + (($hints | ForEach-Object { [string][char]0x2022 + ' ' + $_ }) -join "`r`n")
    if ($bloat) { $txt += "`r`n`r`n" + (Get-QosHint) }
    $rt = New-Object Windows.Forms.RichTextBox; $rt.ReadOnly = $true; $rt.BorderStyle = 'None'; $rt.BackColor = $C.White; $rt.ForeColor = $C.Ink; $rt.Font = $FontDetail; $rt.DetectUrls = $false
    $rt.SetBounds((S 20), (S 740), (S 920), (S 150)); $rt.Text = $txt; $rt.ScrollBars = 'Vertical'; $pg.Controls.Add($rt)
}

# page 2: ping under load (load profile), with an earlier profile to compare
function Build-StepsPage($pg) {
    $list = Get-RecentSteps 10
    [void](New-PageLabel $pg (T 'steps.title') $FontTitle $C.Ink 20 8 600 30)
    $bNew = New-Object Windows.Forms.Button; $bNew.Text = T 'steps.new'; Style-Button $bNew $true; $bNew.SetBounds((S 700), (S 8), (S 240), (S 34)); $pg.Controls.Add($bNew)
    $bNew.Add_Click({ $ui.AnalysisStartSteps = $true; $this.FindForm().Close() })
    if ($list.Count -eq 0) {
        $bNew.Visible = $false
        [void](New-PageLabel $pg (T 'steps.none2') $FontUi $C.Ink 120 140 720 100)
        $bGo = New-Object Windows.Forms.Button; $bGo.Text = T 'steps.new'; Style-Button $bGo $true; $bGo.SetBounds((S 330), (S 260), (S 300), (S 44)); $pg.Controls.Add($bGo)
        $bGo.Add_Click({ $ui.AnalysisStartSteps = $true; $this.FindForm().Close() })
        return
    }
    [void](New-PageLabel $pg (T 'steps.desc') $FontDetail $C.Text 20 46 920 40)
    [void](New-PageLabel $pg (T 'steps.pick') $FontUi $C.Text 20 96 120 24)
    $cbA = New-PageCombo $pg 140 92 340 (T 'steps.pick')
    [void](New-PageLabel $pg (T 'steps.pickcmp') $FontUi $C.Text 500 96 140 24)
    $cbB = New-PageCombo $pg 640 92 300 (T 'steps.pickcmp')
    [void]$cbB.Items.Add((T 'steps.nocmp'))
    foreach ($x in $list) { $lab = ([datetime]$x.Time).ToString('ddd dd.MM. HH:mm', $Cul); [void]$cbA.Items.Add($lab); [void]$cbB.Items.Add($lab) }
    $lInfo = New-PageLabel $pg '' $FontDetail $C.Text 20 130 920 20
    $pb = New-Object Windows.Forms.Panel; $pb.SetBounds((S 20), (S 154), (S 920), (S 270)); $pb.BackColor = $C.White; Set-DoubleBuffer $pb; $pg.Controls.Add($pb)
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 20), (S 432), (S 920), (S 214)); $lv.Font = $FontUi; $pg.Controls.Add($lv)
    foreach ($c2 in @(@('steps.col.dir', 110), @('steps.col.load', 80), @('steps.col.rate', 140), @('steps.col.ping', 130), @('steps.col.extra', 110), @('steps.col.p90', 110), @('steps.col.lost', 100))) { [void]$lv.Columns.Add((T $c2[0]), (S $c2[1])) }
    $rt = New-Object Windows.Forms.RichTextBox; $rt.ReadOnly = $true; $rt.BorderStyle = 'None'; $rt.BackColor = $C.White; $rt.ForeColor = $C.Ink; $rt.Font = $FontDetail
    $rt.SetBounds((S 20), (S 652), (S 920), (S 144)); $rt.ScrollBars = 'Vertical'; $pg.Controls.Add($rt)
    $ui.StepsPage = @{ List = $list; A = $cbA; B = $cbB; Chart = $pb; Lv = $lv; Text = $rt; Info = $lInfo }
    $pb.Add_Paint({ try { $sp = $ui.StepsPage; $r = $sp.List[[math]::Max(0, $sp.A.SelectedIndex)]; $b = $(if ($sp.B.SelectedIndex -gt 0) { $sp.List[$sp.B.SelectedIndex - 1] } else { $null }); Draw-StepsChart $this $_.Graphics $r $b } catch { } })
    $cbA.Add_SelectedIndexChanged({ Update-StepsPage }); $cbB.Add_SelectedIndexChanged({ Update-StepsPage })
    $cbA.SelectedIndex = 0; $cbB.SelectedIndex = $(if ($list.Count -gt 1) { 2 } else { 0 })
    Update-StepsPage
}
function Update-StepsPage {
    $sp = $ui.StepsPage; if (-not $sp) { return }
    $r = $sp.List[[math]::Max(0, $sp.A.SelectedIndex)]
    $idle = [double](Get-Num $r.Ping 0)
    $sp.Info.Text = TF 'steps.info' ([datetime]$r.Time).ToString('g', $Cul) (Show $r.Ping) ([string][int](Get-Num $r.ActualDuration 0)) (Show $r.MB)
    $lv = $sp.Lv; $lv.BeginUpdate(); $lv.Items.Clear()
    foreach ($x in @($r.Steps | Where-Object { $_ -and $_.Kind })) {
        $it = $lv.Items.Add((T ('steps.dir.' + $x.Kind)))
        [void]$it.SubItems.Add([string]$x.Pct + ' %')
        [void]$it.SubItems.Add($(if ($null -ne $x.Actual) { Format-Speed $x.Actual } else { '–' }))
        [void]$it.SubItems.Add($(if ($null -ne $x.LatMed) { [string][int]$x.LatMed + ' ms' } else { '–' }))
        $ex = $(if ($null -ne $x.LatMed) { [math]::Max(0.0, [double]$x.LatMed - $idle) } else { $null })
        [void]$it.SubItems.Add($(if ($null -ne $ex) { '+' + [string][int]$ex + ' ms' } else { '–' }))
        [void]$it.SubItems.Add($(if ($null -ne $x.LatP90) { [string][int]$x.LatP90 + ' ms' } else { '–' }))
        [void]$it.SubItems.Add([string]$x.Lost + ' / ' + [string]$x.Sent)
        $it.ForeColor = $(if ($x.Kind -eq 'down') { $C.Down } else { [PINGdBmUI.Glut]::AccentText })
        if ($null -ne $ex -and $ex -ge 100) { $it.ForeColor = $C.Worst }
    }
    $lv.EndUpdate()
    $txt = Get-StepsVerdict $r
    if ($r.StepNote) { $txt += "`n" + (TF 'steps.note' ([string]$r.StepNote)) }
    $bad = $false; foreach ($k in 'down', 'up') { foreach ($p in (Get-StepPoints $r $k)) { if ($p.Extra -ge 30) { $bad = $true } } }
    if ($bad) { $txt += "`n`n" + (Get-QosHint) }
    $sp.Text.Text = $txt
    $sp.Chart.AccessibleDescription = Get-StepsSpeech $r
    $sp.Chart.Invalidate()
}

# page 3: before / after - any two of the last 10 tests
function Build-ComparePage($pg) {
    $list = @(Get-RecentTests 10)
    [void](New-PageLabel $pg (T 'cmp.title') $FontTitle $C.Ink 20 8 900 30)
    if ($list.Count -lt 2) {
        [void](New-PageLabel $pg (T 'cmp.need2') $FontUi $C.Ink 120 140 720 80)
        $bGo = New-Object Windows.Forms.Button; $bGo.Text = T 'ana.speednow'; Style-Button $bGo $true; $bGo.SetBounds((S 330), (S 240), (S 300), (S 44)); $pg.Controls.Add($bGo)
        $bGo.Add_Click({ $ui.AnalysisStartSpeed = $true; $this.FindForm().Close() })
        return
    }
    [void](New-PageLabel $pg (T 'cmp.how') $FontDetail $C.Text 20 46 920 40)
    [void](New-PageLabel $pg (T 'cmp.col.before') $FontUi $C.Text 20 96 80 24)
    $cbB = New-PageCombo $pg 100 92 380 (T 'cmp.col.before')
    [void](New-PageLabel $pg (T 'cmp.col.after') $FontUi $C.Text 500 96 80 24)
    $cbA = New-PageCombo $pg 580 92 360 (T 'cmp.col.after')
    foreach ($x in $list) { $lab = Get-TestLabel $x; [void]$cbB.Items.Add($lab); [void]$cbA.Items.Add($lab) }
    $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.BorderStyle = 'None'
    $lv.SetBounds((S 20), (S 136), (S 920), (S 300)); $lv.Font = $FontUi; $pg.Controls.Add($lv)
    foreach ($c2 in @(@('cmp.col.what', 220), @('cmp.col.before', 220), @('cmp.col.after', 220), @('cmp.col.diff', 240))) { [void]$lv.Columns.Add((T $c2[0]), (S $c2[1])) }
    $lS = New-PageLabel $pg '' $FontUi $C.Ink 20 444 920 70
    $ui.CmpPage = @{ List = $list; A = $cbA; B = $cbB; Lv = $lv; Sum = $lS }
    $cbA.Add_SelectedIndexChanged({ Update-ComparePage }); $cbB.Add_SelectedIndexChanged({ Update-ComparePage })
    $cbA.SelectedIndex = 0; $cbB.SelectedIndex = 1
    Update-ComparePage
}
function Update-ComparePage {
    $cp = $ui.CmpPage; if (-not $cp) { return }
    $after = $cp.List[[math]::Max(0, $cp.A.SelectedIndex)]; $b = $cp.List[[math]::Max(0, $cp.B.SelectedIndex)]
    $lv = $cp.Lv; $lv.BeginUpdate(); $lv.Items.Clear()
    # the times stand in the column heads
    $lv.Columns[1].Text = (T 'cmp.col.before') + '  ' + ([datetime]$b.Time).ToString('dd.MM. HH:mm', $Cul)
    $lv.Columns[2].Text = (T 'cmp.col.after') + '  ' + ([datetime]$after.Time).ToString('dd.MM. HH:mm', $Cul)
    $rows = @(@('det.row.down', 'Down', 'speed', 1), @('det.row.up', 'Up', 'speed', 1), @('cmp.ping', 'Ping', 'ms', -1), @('cmp.pingdown', 'PingDown', 'ms', -1), @('cmp.pingup', 'PingUp', 'ms', -1), @('cmp.jitter', 'Jitter', 'ms', -1), @('det.row.loss', 'Loss', 'pct', -1))
    $better = 0; $worse = 0
    $fmt = { param($v, $kind) if ($null -eq $v) { '–' } elseif ($kind -eq 'speed') { Format-Speed $v } elseif ($kind -eq 'pct') { ([double]$v).ToString('0.0', $Cul) + ' %' } else { [string][math]::Round([double]$v, 0) + ' ms' } }
    foreach ($rw in $rows) {
        $vb = $b.($rw[1]); $va = $after.($rw[1])
        $it = $lv.Items.Add((T $rw[0])); [void]$it.SubItems.Add((& $fmt $vb $rw[2])); [void]$it.SubItems.Add((& $fmt $va $rw[2]))
        $txt = '–'
        if ($null -ne $vb -and $null -ne $va) {
            $d = [double]$va - [double]$vb; $rel = $(if ([math]::Abs([double]$vb) -gt 0.001) { 100.0 * $d / [double]$vb } else { 0 })
            $sig = $(if ($rw[2] -eq 'speed') { [math]::Abs($rel) -ge 5 } elseif ($rw[2] -eq 'pct') { [math]::Abs($d) -ge 0.5 } else { [math]::Abs($d) -ge 3 -and [math]::Abs($rel) -ge 10 })
            $num = $(if ($rw[2] -eq 'speed') { ($(if ($rel -ge 0) { '+' } else { '' })) + ([int]$rel).ToString() + ' %' } elseif ($rw[2] -eq 'pct') { ($(if ($d -ge 0) { '+' } else { '' })) + $d.ToString('0.0', $Cul) + ' %' } else { ($(if ($d -ge 0) { '+' } else { '' })) + ([int]$d).ToString() + ' ms' })
            if (-not $sig) { $txt = $num + '  ' + (T 'cmp.same') }
            elseif (($d * $rw[3]) -gt 0) { $txt = $num + '  ' + (T 'cmp.better'); $it.ForeColor = [Drawing.Color]::FromArgb(34, 197, 94); $better++ }
            else { $txt = $num + '  ' + (T 'cmp.worse'); $it.ForeColor = $C.Worst; $worse++ }
        }
        [void]$it.SubItems.Add($txt)
    }
    $gb = [string](Get-BloatGrade $b); $ga = [string](Get-BloatGrade $after)
    $it = $lv.Items.Add((T 'det.row.bloat')); [void]$it.SubItems.Add($gb); [void]$it.SubItems.Add($ga); [void]$it.SubItems.Add($(if ($gb -eq $ga) { T 'cmp.same' } else { '' }))
    $lv.EndUpdate()
    $sum = $(if ($cp.A.SelectedIndex -eq $cp.B.SelectedIndex) { T 'cmp.samesel' } elseif ($better -gt 0 -and $worse -eq 0) { T 'cmp.sum.better' } elseif ($worse -gt 0 -and $better -eq 0) { T 'cmp.sum.worse' } elseif ($better -eq 0 -and $worse -eq 0) { T 'cmp.sum.same' } else { T 'cmp.sum.mixed' })
    $cp.Sum.Text = $sum + "`n" + (T 'cmp.note'); $lv.AccessibleDescription = $sum
}

function Show-Analysis([string]$tab) {
    if ($ui.AnalysisForm -and -not $ui.AnalysisForm.IsDisposed) { $ui.AnalysisForm.Close() }
    $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $H = Get-BigDialogHeight
    $f = New-Dialog ((T 'ana.title') + '  ·  ' + $AppTitle) 1000 $H
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $tc = New-Object Windows.Forms.TabControl; $tc.SetBounds((S 14), (S 62), (S 972), (S ($H - 128))); $f.Controls.Add($tc)
    $keys = @('details', 'steps', 'compare')
    foreach ($k in $keys) {
        $tp = New-Object Windows.Forms.TabPage (T ('ana.tab.' + $k)); $tp.BackColor = $C.White; $tp.AutoScroll = $true
        $tc.TabPages.Add($tp)
        try { if ($k -eq 'details') { Build-DetailPage $tp } elseif ($k -eq 'steps') { Build-StepsPage $tp } else { Build-ComparePage $tp } } catch { [void](New-PageLabel $tp ((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')') $FontUi $C.Ink 20 20 900 60) }
    }
    $startIdx = [math]::Max(0, [array]::IndexOf($keys, $tab))
    if ($GlutOk) { $strip = [PINGdBmUI.TabStrip]::For($tc); $strip.SelectedWord = T 'acc.selected'; $strip.AccessibleName = T 'ana.title'; $strip.SetBounds((S 14), (S 8), (S 972), (S 48)); $f.Controls.Add($strip); $strip.ShowPage($startIdx) }
    else { $tc.SelectedIndex = $startIdx }
    $bFolder = New-Button $f (T 'menu.folder') 14 ($H - 54) 230 38 $false
    $bFolder.Add_Click({ Start-Process explorer.exe ('"' + $ui.LogDir + '"') })
    $bHist = New-Button $f (T 'det.history') 254 ($H - 54) 230 38 $false
    $bHist.Add_Click({ $ui.DetailGoHistory = $true; $this.FindForm().Close() })
    $bClose = New-Button $f (T 'btn.close') 866 ($H - 54) 120 38 $true; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $ui.DetailGoHistory = $false; $ui.AnalysisStartSteps = $false; $ui.AnalysisStartSpeed = $false; $ui.AnalysisForm = $f
    [void]$f.ShowDialog($form); $f.Dispose(); $ui.AnalysisForm = $null; $ui.StepsPage = $null; $ui.CmpPage = $null
    if ($ui.DetailGoHistory) { Set-NavPage 2; try { $flow.ScrollControlIntoView($pnlSpeed) } catch { } }
    if ($ui.AnalysisStartSteps) { Start-LoadSteps }
    if ($ui.AnalysisStartSpeed -and $GlutOk) { Set-NavPage 0; Invoke-HomeAction 'start' }
}
# ================================================================== tools for professionals: route analysis (MTR), DNS comparison, IPv4 / IPv6
function Show-ProTools {
    if (-not $GlutOk) { return }
    $H = Get-BigDialogHeight
    $f = New-Dialog ((T 'pro.title') + '  ·  ' + $AppTitle) 1000 $H
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $tc = New-Object Windows.Forms.TabControl; $tc.SetBounds((S 14), (S 62), (S 972), (S ($H - 128))); $f.Controls.Add($tc)
    $pg = @{}
    foreach ($k in 'mtr', 'dns', 'ip') {
        $tp = New-Object Windows.Forms.TabPage (T ('pro.tab.' + $k)); $tp.BackColor = $C.White; $tc.TabPages.Add($tp)
        [void](New-PageLabel $tp (T ('pro.' + $k + '.head')) $FontTitle $C.Ink 24 16 700 32)
        [void](New-PageLabel $tp (T ('pro.' + $k + '.text')) $FontDetail $C.Text 24 52 920 66)
        $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.HeaderStyle = 'Nonclickable'; $lv.SetBounds((S 24), (S 168), (S 920), (S ($H - 400))); $lv.Font = $FontUi
        $tp.Controls.Add($lv); [PINGdBmUI.Glut]::StyleList($lv)
        $sum = New-PageLabel $tp '' $FontDetail $C.Ink 24 ($H - 224) 920 60
        $go = New-Button $tp (T 'pro.start') 24 122 200 38 $true; $go.Tag = $k
        $cp = New-Button $tp (T 'pro.copy') 234 122 200 38 $false; $cp.Tag = $k
        $pg[$k] = @{ Lv = $lv; Sum = $sum; Go = $go; Job = $null }
        $go.Add_Click({ Start-ProJob ([string]$this.Tag) })
        $cp.Add_Click({ $t = Get-ProText ([string]$this.Tag); if ($t) { try { [Windows.Forms.Clipboard]::SetText($t); Toast-Info (T 'pro.copied') } catch { } } })
        $sv = New-Button $tp (T 'pro.file') 444 122 200 38 $false; $sv.Tag = $k
        $sv.Add_Click({ $k0 = [string]$this.Tag; $fl = $ui.Pro[$k0].File; if (-not $fl -or -not (Test-Path $fl)) { try { $fl = Save-ProResult $k0 } catch { } }; if ($fl -and (Test-Path $fl)) { try { Start-Process $fl } catch { Open-ResultDir } } })
    }
    foreach ($c0 in @(@('#', 40), (@((T 'pro.c.addr'), 300)), @((T 'pro.c.loss'), 90), @((T 'pro.c.sent'), 80), @((T 'pro.c.last'), 90), @((T 'pro.c.avg'), 90), @((T 'pro.c.best'), 90), @((T 'pro.c.worst'), 90))) { [void]$pg.mtr.Lv.Columns.Add($c0[0], (S $c0[1])) }
    foreach ($c0 in @(@((T 'pro.c.server'), 300), @('IP', 160), @((T 'pro.c.median'), 140), @((T 'pro.c.fail'), 120), @((T 'pro.c.rating'), 190))) { [void]$pg.dns.Lv.Columns.Add($c0[0], (S $c0[1])) }
    foreach ($c0 in @(@((T 'pro.c.proto'), 160), @((T 'pro.c.target'), 300), @((T 'pro.c.median'), 140), @((T 'pro.c.loss'), 120), @((T 'pro.c.state'), 200))) { [void]$pg.ip.Lv.Columns.Add($c0[0], (S $c0[1])) }
    $ui.Pro = $pg
    $strip = [PINGdBmUI.TabStrip]::For($tc); $strip.SelectedWord = T 'acc.selected'; $strip.AccessibleName = T 'pro.title'; $strip.SetBounds((S 14), (S 8), (S 972), (S 48)); $f.Controls.Add($strip); $strip.ShowPage(0)
    $bClose = New-Button $f (T 'btn.close') 866 ($H - 54) 120 38 $true; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    # refresh the lists while a measurement runs
    $tm = New-Object Windows.Forms.Timer; $tm.Interval = 400
    $tm.Add_Tick({ try { foreach ($k in 'mtr', 'dns', 'ip') { if ($ui.Pro[$k].Job) { Update-ProPage $k } } } catch { } })
    $tm.Start()
    [void]$f.ShowDialog($form)
    $tm.Stop(); $tm.Dispose()
    foreach ($k in 'mtr', 'dns', 'ip') { if ($ui.Pro[$k].Job) { $ui.Pro[$k].Job.Cancel = $true } }
    $f.Dispose(); $ui.Pro = $null
}
function Start-ProJob([string]$k) {
    $p = $ui.Pro[$k]; if ($p.Job -and -not $p.Job.Done) { return }
    $p.Lv.Items.Clear(); $p.Sum.Text = T 'pro.running'; $p.Go.Enabled = $false; $p.Reported = $false
    if ($k -eq 'mtr') { $j = New-Object PINGdBmUI.Mtr('1.1.1.1', 30) }
    elseif ($k -eq 'dns') {
        $j = New-Object PINGdBmUI.DnsBench
        foreach ($d in [PINGdBmUI.DnsBench]::SystemDns()) { $j.Add((T 'pro.dns.system'), $d) }
        $gw = Get-Gateway; if ($gw) { $j.Add((T 'pro.dns.router'), $gw) }
        foreach ($x in @(@('Cloudflare', '1.1.1.1'), @('Google', '8.8.8.8'), @('Quad9', '9.9.9.9'), @('DNS4EU', '86.54.11.100'), @('AdGuard', '94.140.14.14'))) { $j.Add($x[0], $x[1]) }
    } else { $j = New-Object PINGdBmUI.IpCompare }
    $p.Job = $j; $j.Start()
    if ($cfg.Speak -eq '1') { Say (T 'pro.running') }
}
function Update-ProPage([string]$k) {
    $p = $ui.Pro[$k]; $j = $p.Job; $lv = $p.Lv
    $ms = { param($v) if ($v -lt 0) { '–' } else { ([math]::Round($v, 1)).ToString('0.#', $Cul) } }
    $lv.BeginUpdate(); $lv.Items.Clear()
    if ($k -eq 'mtr') {
        foreach ($h in $j.Snapshot()) {
            $addr = $(if ($h.Address) { $h.Address + $(if ($h.Host -and $h.Host -ne $h.Address) { '  (' + $h.Host + ')' } else { '' }) } else { T 'pro.noanswer' })
            $it = New-Object Windows.Forms.ListViewItem([string]$h.Ttl)
            foreach ($v in @($addr, ([math]::Round($h.LossPct)).ToString() + ' %', [string]$h.Sent, (& $ms $h.Last), (& $ms $h.Avg), (& $ms $h.Best), (& $ms $h.Worst))) { [void]$it.SubItems.Add([string]$v) }
            if ($h.LossPct -ge 20 -and $h.Address) { $it.ForeColor = $C.Bad }
            [void]$lv.Items.Add($it)
        }
        $p.Sum.Text = $(if ($j.Done) { Get-MtrVerdict $j } else { TF 'pro.mtr.prog' $j.Round $j.Rounds })
    } elseif ($k -eq 'dns') {
        $best = $null; foreach ($sv in $j.Servers) { $m = $sv.Median; if ($m -ge 0 -and ($null -eq $best -or $m -lt $best)) { $best = $m } }
        foreach ($sv in @($j.Servers | Sort-Object { $m = $_.Median; if ($m -lt 0) { 99999 } else { $m } })) {
            $m = $sv.Median
            $rate = $(if ($m -lt 0) { T 'pro.r.none' } elseif ($m -le 15) { T 'pro.r.great' } elseif ($m -le 40) { T 'pro.r.good' } elseif ($m -le 80) { T 'pro.r.ok' } else { T 'pro.r.slow' })
            $it = New-Object Windows.Forms.ListViewItem($sv.Name)
            foreach ($v in @($sv.Ip, $(if ($m -ge 0) { (& $ms $m) + ' ms' } else { '–' }), [string]$sv.Fail, $rate)) { [void]$it.SubItems.Add([string]$v) }
            [void]$lv.Items.Add($it)
        }
        $p.Sum.Text = $(if ($j.Done) { Get-DnsVerdict $j } else { TF 'pro.prog' $j.Progress })
    } else {
        $m4 = [PINGdBmUI.IpCompare]::Median($j.V4); $m6 = [PINGdBmUI.IpCompare]::Median($j.V6)
        foreach ($row in @(@('IPv4', $j.V4Target, $m4, $j.V4Lost, $j.V4.Count), @('IPv6', $j.V6Target, $m6, $j.V6Lost, $j.V6.Count))) {
            $n0 = $row[3] + $row[4]; $loss = $(if ($n0 -gt 0) { [string][int](100 * $row[3] / $n0) + ' %' } else { '–' })
            $state = $(if ($row[0] -eq 'IPv6' -and -not $j.V6Address) { T 'pro.ip.nov6' } elseif ($row[2] -ge 0) { T 'pro.ip.works' } else { T 'pro.ip.fails' })
            $it = New-Object Windows.Forms.ListViewItem($row[0])
            foreach ($v in @($row[1], $(if ($row[2] -ge 0) { (& $ms $row[2]) + ' ms' } else { '–' }), $loss, $state)) { [void]$it.SubItems.Add([string]$v) }
            [void]$lv.Items.Add($it)
        }
        $p.Sum.Text = $(if ($j.Done) { Get-IpVerdict $j } else { TF 'pro.prog' $j.Progress })
    }
    $lv.EndUpdate()
    if ($j.Done) {
        $p.Go.Enabled = $true; $p.Go.Text = T 'pro.again'
        if (-not $p.Reported) { $p.Reported = $true; if ($cfg.Speak -eq '1') { Say $p.Sum.Text }; $p.Done = $j; $p.Job = $null; try { $p.File = Save-ProResult $k } catch { }; $p.Job = $j }
        $p.Job = $j   # keep the result for "copy"; refreshing stops below
        $p.Done = $j; $p.Job = $null
    }
}
# verdicts in plain words
function Get-MtrVerdict($j) {
    if ($j.Error) { return TF 'pro.err' $j.Error }
    $hops = @($j.Snapshot()); if ($hops.Count -eq 0) { return T 'pro.mtr.none' }
    $last = $hops[-1]
    # loss that continues up to the target is real; loss at a single hop only is usually just a router that answers pings slowly
    $firstReal = $null
    for ($i = 0; $i -lt $hops.Count; $i++) {
        if ($hops[$i].LossPct -ge 10 -and $hops[$i].Address) {
            $after = @($hops | Select-Object -Skip $i | Where-Object { $_.Address }); $min = ($after | Measure-Object -Property LossPct -Minimum).Minimum
            if ($min -ge 5) { $firstReal = $hops[$i]; break }
        }
    }
    $t = TF 'pro.mtr.sum' $hops.Count ([math]::Round($last.Avg, 1)).ToString('0.#', $Cul) ([math]::Round($last.LossPct))
    if ($firstReal) { $t += ' ' + (TF 'pro.mtr.lossat' $firstReal.Ttl $firstReal.Address $(if ($firstReal.Ttl -le 1) { T 'pro.mtr.home' } elseif ($firstReal.Ttl -le 4) { T 'pro.mtr.isp' } else { T 'pro.mtr.far' })) }
    else { $t += ' ' + (T 'pro.mtr.ok') }
    # the biggest jump in delay between two neighbouring hops
    $jump = 0.0; $at = $null; for ($i = 1; $i -lt $hops.Count; $i++) { if ($hops[$i].Avg -ge 0 -and $hops[$i - 1].Avg -ge 0) { $d = $hops[$i].Avg - $hops[$i - 1].Avg; if ($d -gt $jump) { $jump = $d; $at = $hops[$i] } } }
    if ($at -and $jump -ge 15) { $t += ' ' + (TF 'pro.mtr.jump' ([int]$jump) $at.Ttl) }
    return $t
}
function Get-DnsVerdict($j) {
    $sys = @($j.Servers | Where-Object { $_.Name -eq (T 'pro.dns.system') -and $_.Median -ge 0 })
    $best = @($j.Servers | Where-Object { $_.Median -ge 0 } | Sort-Object { $_.Median })
    if ($best.Count -eq 0) { return T 'pro.dns.none' }
    if ($sys.Count -eq 0) { return TF 'pro.dns.best' $best[0].Name ([math]::Round($best[0].Median)) }
    $d = $sys[0].Median - $best[0].Median
    if ($d -le 5) { return TF 'pro.dns.fine' ([math]::Round($sys[0].Median)) }
    return TF 'pro.dns.better' ([math]::Round($sys[0].Median)) $best[0].Name ([math]::Round($best[0].Median))
}
function Get-IpVerdict($j) {
    $m4 = [PINGdBmUI.IpCompare]::Median($j.V4); $m6 = [PINGdBmUI.IpCompare]::Median($j.V6)
    if (-not $j.V6Address) { return T 'pro.ip.only4' }
    if ($m6 -lt 0) { return T 'pro.ip.v6broken' }
    if ($m4 -lt 0) { return T 'pro.ip.only6' }
    # one target, one moment: only a clear difference counts, and it is a hint, not a proof (the two protocols can simply take different routes)
    if ($m4 - $m6 -ge [math]::Max(10.0, 0.25 * $m6)) { return TF 'pro.ip.dslite' ([math]::Round($m4)) ([math]::Round($m6)) }
    return TF 'pro.ip.same' ([math]::Round($m4)) ([math]::Round($m6))
}
# the result as plain text (for forums, the provider's hotline or a ticket)
function Get-ProText([string]$k) {
    $p = $ui.Pro[$k]; if ($p.Job -and -not $p.Job.Done) { return '' }
    $lines = @('PINGdBm ' + $AppVersion + ' · ' + (T ('pro.tab.' + $k)) + ' · ' + (Get-Date).ToString('g', $Cul))
    # aligned columns (spaces, no tabs): reads the same in a forum, a mail or a ticket
    $rows = @(,@($p.Lv.Columns | ForEach-Object { [string]$_.Text })); foreach ($it in $p.Lv.Items) { $rows += ,@($it.SubItems | ForEach-Object { ([string]$_.Text) -replace '\s+', ' ' }) }
    $wid = @(); foreach ($r in $rows) { for ($c0 = 0; $c0 -lt $r.Count; $c0++) { if ($wid.Count -le $c0) { $wid += 0 }; if ($r[$c0].Length -gt $wid[$c0]) { $wid[$c0] = $r[$c0].Length } } }
    foreach ($r in $rows) { $lines += ((@(for ($c0 = 0; $c0 -lt $r.Count; $c0++) { $r[$c0].PadRight($wid[$c0]) }) -join '  ').TrimEnd()) }
    $lines += $p.Sum.Text
    return ($lines -join "`r`n")
}

# ================================================================== remove PINGdBm: installed version via its uninstaller, portable version deletes itself
function Invoke-Uninstall {
    $appDir = $ScriptDir; $base = Split-Path $appDir -Parent
    $uninst = Join-Path $base 'PINGdBm-Deinstallieren.exe'
    if (Test-Path $uninst) {
        $a = Show-Msg @((T 'unin.q.installed'), $AppTitle, 'YesNo', 'Question')
        if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
        Start-Process -FilePath $uninst -ArgumentList '/uninstall', '/fromapp'
        $ui.ForceClose = $true; $form.Close(); return
    }
    # portable: the folder "PINGdBm-App" next to PINGdBm.exe (or the folder of the script) and the .exe itself
    $exe = Join-Path $base 'PINGdBm.exe'; $portable = ((Split-Path $appDir -Leaf) -eq 'PINGdBm-App' -and (Test-Path $exe))
    $what = $(if ($portable) { $appDir + "`n" + $exe } else { $appDir })
    $a = Show-Msg @((TF 'unin.q.portable' $what), $AppTitle, 'YesNo', 'Warning')
    if ($a -ne [Windows.Forms.DialogResult]::Yes) { return }
    # a small helper in the temp folder waits until PINGdBm has ended, deletes, and then deletes itself
    $cmd = Join-Path $env:TEMP ('pingdbm-remove-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.cmd')
    $body = "@echo off`r`nset n=0`r`n:loop`r`ntimeout /t 1 /nobreak >nul`r`nrmdir /s /q `"$appDir`" 2>nul`r`nif not exist `"$appDir`" goto done`r`nset /a n+=1`r`nif %n% lss 30 goto loop`r`n:done`r`n"
    if ($portable) { $body += "del /f /q `"$exe`" 2>nul`r`n" }
    $body += "(goto) 2>nul & del `"%~f0`"`r`n"
    [IO.File]::WriteAllText($cmd, $body, [Text.Encoding]::Default)
    Start-Process -FilePath $env:ComSpec -ArgumentList '/c', ('"' + $cmd + '"') -WindowStyle Hidden
    $ui.ForceClose = $true; $form.Close()
}
function Show-SpeedDetails { Show-Analysis 'details' }
function Show-LoadSteps($r) { Show-Analysis 'steps' }
function Show-Compare($after) { Show-Analysis 'compare' }

# ================================================================== long-term test: many speed tests over up to 24 hours, then an evaluation with PDF protocol
$LongDurations = @(1, 3, 6, 12, 24, 48, 72, 168)        # hours (up to 7 days)
$LongIntervals = @(5, 10, 15, 30, 60)      # minutes
function Get-LongState {
    if (-not $cfg.LongEnd) { return $null }
    try {
        $st = [datetime]::ParseExact([string]$cfg.LongStart, 's', $Inv); $en = [datetime]::ParseExact([string]$cfg.LongEnd, 's', $Inv)
        return @{ Start = $st; End = $en; Iv = [int](Get-Num $cfg.LongIv 15) }
    } catch { return $null }
}
function Start-LongRun([double]$hours, [int]$iv) {
    $now = Get-Date
    $cfg.LongStart = $now.ToString('s', $Inv); $cfg.LongEnd = $now.AddHours($hours).ToString('s', $Inv); $cfg.LongIv = [string]$iv
    $cfg.LongLastStart = $cfg.LongStart; $cfg.LongLastEnd = $cfg.LongEnd
    Save-Config
    $ui.LongNext = $now.AddSeconds(5); $ui.LongAwakeBefore = $chkAwake.Checked
    Set-Awake $true
}
function Stop-LongRun([bool]$show) {
    $cfg.LongLastEnd = (Get-Date).ToString('s', $Inv)
    $cfg.LongStart = ''; $cfg.LongEnd = ''; Save-Config
    Set-Awake ([bool]$chkAwake.Checked)
    # the measurement protocol goes straight into the results folder (newest replaces the older one, unless kept)
    try {
        $from0 = [datetime]::ParseExact([string]$cfg.LongLastStart, 's', $Inv); $to0 = [datetime]::ParseExact([string]$cfg.LongLastEnd, 's', $Inv)
        $tests0 = Get-LongTests $from0 $to0
        if ($tests0.Count -gt 0) { $sum0 = Get-LongSummary $tests0 $tests0[0].Time.AddMinutes(-1) $to0; Build-LongPdf $tests0 $sum0 (Get-ResultFile 'long' '.pdf') }
    } catch { }
    if ($show) { Send-Note (T 'long.title') (T 'long.finished') 'Info' }
}
function Step-LongRun {
    $ls = Get-LongState; if (-not $ls) { return }
    $now = Get-Date
    if ($now -ge $ls.End) { Stop-LongRun $true; try { Show-LongReport ([datetime]::ParseExact([string]$cfg.LongLastStart, 's', $Inv)) ([datetime]::ParseExact([string]$cfg.LongLastEnd, 's', $Inv)) } catch { }; return }
    if (-not $ui.LongNext) { $ui.LongNext = $now.AddSeconds(20); Set-Awake $true }
    if ($now -ge $ui.LongNext) {
        if ($sync.SpeedRunning -or $ui.Meas) { $ui.LongNext = $now.AddMinutes(1); return }
        [void](Start-SpeedTest 'quick' 'long'); $ui.LongNext = $now.AddMinutes($ls.Iv)
    }
}
function Get-LongTests([datetime]$from, [datetime]$to) {
    return @($SpeedHist | Where-Object { $_.Time -ge $from -and $_.Time -le $to -and $null -ne $_.Down } | Sort-Object Time)
}
function Get-LongSummary($tests, [datetime]$from, [datetime]$to) {
    $td = Tarif-Down; $tu = Tarif-Up
    $d = Get-Stats @($tests | ForEach-Object { $_.Down }); $u = Get-Stats @($tests | ForEach-Object { $_.Up }); $p = Get-Stats @($tests | ForEach-Object { $_.Ping })
    $n = @($tests).Count
    $s = @{ N = $n; D = $d; U = $u; P = $p; Td = $td; Tu = $tu; From = $from; To = $to }
    $s.D90 = @($tests | Where-Object { $_.Down -ge 0.9 * $td }).Count
    $s.D50 = @($tests | Where-Object { $_.Down -lt 0.5 * $td }).Count
    $s.U50 = @($tests | Where-Object { $null -ne $_.Up -and $_.Up -lt 0.5 * $tu }).Count
    $ev = @($Events | Where-Object { $_.Start -ge $from -and $_.Start -le $to -and $_.Kind -like 'down_*' })
    # the continuous ping of the whole period, straight from the files (all days, also across restarts of PINGdBm)
    $s.Disk = $null
    if ($GlutOk) {
        try {
            $files = @(); for ($dd0 = $from.Date; $dd0 -le $to.Date; $dd0 = $dd0.AddDays(1)) { $f0 = Join-Path $StickLogDir ('signal_' + $dd0.ToString('yyyy-MM-dd') + '.csv'); if (Test-Path $f0) { $files += $f0 } }
            if ($files.Count -gt 0) { $s.Disk = [PINGdBmUI.LongStats]::Compute([string[]]$files, $TimeFmt, $from, $to) }
        } catch { $s.Disk = $null }
    }
    if ($s.Disk -and $s.Disk.Rows -gt 0) { $ev = @($s.Disk.Outages | ForEach-Object { @{ Start = $_[0]; End = $_[1] } }) }
    $s.Outages = $ev; $sec = 0.0; foreach ($e in $ev) { $sec += [math]::Max(4.0, ($e.End - $e.Start).TotalSeconds) }; $s.OutSec = $sec
    # by hour of day
    $h = @{}; foreach ($t in $tests) { $k = $t.Time.Hour; if (-not $h.ContainsKey($k)) { $h[$k] = New-Object System.Collections.Generic.List[double] }; $h[$k].Add([double]$t.Down) }
    $s.Hours = $h
    $worst = $null; foreach ($k in $h.Keys) { $a = ($h[$k] | Measure-Object -Average).Average; if ($null -eq $worst -or $a -lt $worst[1]) { $worst = @($k, $a) } }
    if ($h.Keys.Count -lt 3) { $worst = $null }   # a "weakest hour" needs tests at several times of day
    $s.WorstHour = $worst
    return $s
}
# charts, shared by the window and the PDF (colours passed in, so the PDF stays light)
function Draw-LongChart($g, [Drawing.RectangleF]$r, $tests, $sum, [string]$mode, $col) {
    $g.SmoothingMode = 'AntiAlias'
    $f = New-Object Drawing.Font('Segoe UI', [single]($r.Height * 0.055), [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $mut = New-Object Drawing.SolidBrush($col.Muted); $grid = New-Object Drawing.Pen($col.Grid)
    $L = $r.X + $r.Height * 0.2; $T = $r.Y + 4; $W = $r.Right - $L - 4; $H = $r.Height - $r.Height * 0.14 - 4
    $vmax = [math]::Max([double]$sum.Td * 1.15, 1.0); foreach ($tst in $tests) { if ($tst.Down -gt $vmax) { $vmax = [double]$tst.Down * 1.1 } }
    foreach ($q in 0, 0.5, 1) { $y = [single]($T + $H * (1 - $q)); $g.DrawLine($grid, [single]$L, $y, [single]($L + $W), $y); $g.DrawString((([int]($vmax * $q)).ToString() + ' Mbit/s'), $f, $mut, [single]$r.X, [single]($y - $f.Height / 2)) }
    # tariff lines: 100 %, 90 %, 50 %
    foreach ($lv in @(@(1.0, $col.Ok), @(0.9, $col.Mid), @(0.5, $col.Bad))) {
        $y = [single]($T + $H * (1 - [double]$sum.Td * $lv[0] / $vmax)); $pen = New-Object Drawing.Pen($lv[1], [single]1.5); $pen.DashStyle = 'Dash'; $g.DrawLine($pen, [single]$L, $y, [single]($L + $W), $y); $pen.Dispose()
    }
    if ($mode -eq 'time') {
        $span = [math]::Max(60.0, ($sum.To - $sum.From).TotalSeconds)
        $b = New-Object Drawing.SolidBrush($col.Down); $bu = New-Object Drawing.SolidBrush($col.Up)
        foreach ($e in @($sum.Outages)) {
            $x = [single]($L + $W * ($e.Start - $sum.From).TotalSeconds / $span); $ob = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(70, $col.Bad)); $g.FillRectangle($ob, $x, [single]$T, [single][math]::Max(2.0, $W * [math]::Max(4.0, ($e.End - $e.Start).TotalSeconds) / $span), [single]$H); $ob.Dispose()
        }
        $rad = [single][math]::Max(2.5, $r.Height * 0.018)
        foreach ($tst in $tests) {
            $x = [single]($L + $W * ($tst.Time - $sum.From).TotalSeconds / $span)
            if ($null -ne $tst.Up) { $g.FillEllipse($bu, [single]($x - $rad * 0.7), [single]($T + $H * (1 - [double]$tst.Up / $vmax) - $rad * 0.7), [single]($rad * 1.4), [single]($rad * 1.4)) }
            $g.FillEllipse($b, [single]($x - $rad), [single]($T + $H * (1 - [double]$tst.Down / $vmax) - $rad), [single]($rad * 2), [single]($rad * 2))
        }
        $g.DrawString($sum.From.ToString('g', $Cul), $f, $mut, [single]$L, [single]($T + $H + 2)); $txt = $sum.To.ToString('g', $Cul); $sz = $g.MeasureString($txt, $f); $g.DrawString($txt, $f, $mut, [single]($L + $W - $sz.Width), [single]($T + $H + 2))
        $b.Dispose(); $bu.Dispose()
    } elseif ($mode -eq 'ping' -and $sum.Disk) {
        # continuous ping: typical value per hour of day (bars) and lost pings in this hour (red number)
        $wb0 = New-Object Drawing.SolidBrush([Drawing.Color]::White); $g.FillRectangle($wb0, [single]($r.X - 2), [single]($r.Y - 2), [single]($r.Width + 4), [single]($r.Height + 4)); $wb0.Dispose(); $dk = $sum.Disk
        $pm = 20.0; for ($hh = 0; $hh -lt 24; $hh++) { $p0 = $dk.HourPing($hh); if ($p0 -gt $pm) { $pm = $p0 } }; $pm = $pm * 1.25
        foreach ($q in 0, 0.5, 1) { $y = [single]($T + $H * (1 - $q)); $g.DrawLine($grid, [single]$L, $y, [single]($L + $W), $y); $g.DrawString((([int]($pm * $q)).ToString() + ' ms'), $f, $mut, [single]$r.X, [single]($y - $f.Height / 2)) }
        $bw = $W / 24.0
        for ($hh = 0; $hh -lt 24; $hh++) {
            $p0 = $dk.HourPing($hh)
            if ($p0 -ge 0) {
                $c2 = $col.Ok; if ($p0 -ge 100) { $c2 = $col.Bad } elseif ($p0 -ge 30) { $c2 = $col.Mid }
                $bb = New-Object Drawing.SolidBrush($c2); $y = [single]($T + $H * (1 - $p0 / $pm)); $g.FillRectangle($bb, [single]($L + $hh * $bw + $bw * 0.15), $y, [single]($bw * 0.7), [single]($T + $H - $y)); $bb.Dispose()
                $vt = [string][int]$p0; $vs = $g.MeasureString($vt, $f); $g.DrawString($vt, $f, $mut, [single]($L + $hh * $bw + $bw / 2 - $vs.Width / 2), [single]($y - $vs.Height))
                $lp = $dk.HourLossPct($hh); if ($lp -ge 0.5) { $rb = New-Object Drawing.SolidBrush($col.Bad); $lt = $lp.ToString('0.#', $Cul) + '%'; $ls = $g.MeasureString($lt, $f); $g.DrawString($lt, $f, $rb, [single]($L + $hh * $bw + $bw / 2 - $ls.Width / 2), [single]($T + $H - $ls.Height - 2)); $rb.Dispose() }
            }
            if ($hh % 3 -eq 0) { $g.DrawString(([string]$hh + ' h'), $f, $mut, [single]($L + $hh * $bw), [single]($T + $H + 2)) }
        }
    } elseif ($mode -eq 'days' -and $sum.Disk) {
        # one row per day, one field per hour: colour = typical ping, red frame = outages in that hour
        $wb0 = New-Object Drawing.SolidBrush([Drawing.Color]::White); $g.FillRectangle($wb0, [single]($r.X - 2), [single]($r.Y - 2), [single]($r.Width + 4), [single]($r.Height + 4)); $wb0.Dispose(); $dk = $sum.Disk
        $days = @(); for ($d = $sum.From.Date; $d -le $sum.To.Date; $d = $d.AddDays(1)) { $days += $d }
        $rowH = [math]::Min(34.0, $H / [math]::Max(1, $days.Count)); $bw = $W / 24.0
        for ($i = 0; $i -lt $days.Count; $i++) {
            $yy = $T + $i * $rowH
            $g.DrawString($days[$i].ToString('ddd dd.MM.', $Cul), $f, $mut, [single]$r.X, [single]($yy + ($rowH - $f.Height) / 2))
            for ($hh = 0; $hh -lt 24; $hh++) {
                $sv = $null; $key = $days[$i].AddHours($hh)
                if ($dk.Slots.ContainsKey($key)) { $sv = $dk.Slots[$key] }
                $rc = [Drawing.RectangleF]::new([single]($L + $hh * $bw + 1), [single]($yy + 1), [single]($bw - 2), [single]($rowH - 2))
                if (-not $sv -or $sv[3] -eq 0) { $eb = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(244, 244, 246)); $g.FillRectangle($eb, $rc); $eb.Dispose(); continue }
                $pv = $(if ($sv[1] -gt 0) { $sv[0] / $sv[1] } else { 999 })
                $c2 = $col.Ok; if ($pv -ge 100) { $c2 = $col.Bad } elseif ($pv -ge 30) { $c2 = $col.Mid }
                $fb = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(200, $c2)); $g.FillRectangle($fb, $rc); $fb.Dispose()
                if ($sv[2] / $sv[3] -ge 0.005) { $op = New-Object Drawing.Pen($col.Bad, [single]2.5); $g.DrawRectangle($op, $rc.X, $rc.Y, $rc.Width, $rc.Height); $op.Dispose() }
            }
        }
        for ($hh = 0; $hh -lt 24; $hh += 3) { $g.DrawString(([string]$hh + ' h'), $f, $mut, [single]($L + $hh * $bw), [single]($T + $days.Count * $rowH + 2)) }
    } else {
        $bw = $W / 24.0
        for ($hh = 0; $hh -lt 24; $hh++) {
            if ($sum.Hours.ContainsKey($hh)) {
                $a = ($sum.Hours[$hh] | Measure-Object -Average).Average; $pc = $a / [math]::Max(0.5, [double]$sum.Td)
                $c2 = $col.Ok; if ($pc -lt 0.5) { $c2 = $col.Bad } elseif ($pc -lt 0.9) { $c2 = $col.Mid }
                $bb = New-Object Drawing.SolidBrush($c2); $y = [single]($T + $H * (1 - $a / $vmax)); $g.FillRectangle($bb, [single]($L + $hh * $bw + $bw * 0.15), $y, [single]($bw * 0.7), [single]($T + $H - $y)); $bb.Dispose()
            }
            if ($hh % 3 -eq 0) { $g.DrawString(([string]$hh + ' h'), $f, $mut, [single]($L + $hh * $bw), [single]($T + $H + 2)) }
        }
    }
    $f.Dispose(); $mut.Dispose(); $grid.Dispose()
}
function Get-LongColors([bool]$print) {
    if ($print) { return @{ Muted = [Drawing.Color]::FromArgb(100, 100, 110); Grid = [Drawing.Color]::FromArgb(225, 225, 230); Ok = [Drawing.Color]::FromArgb(22, 163, 74); Mid = [Drawing.Color]::FromArgb(202, 138, 4); Bad = [Drawing.Color]::FromArgb(220, 38, 38); Down = [Drawing.Color]::FromArgb(37, 99, 235); Up = [Drawing.Color]::FromArgb(234, 88, 12) } }
    return @{ Muted = $C.Text; Grid = $C.Border; Ok = [Drawing.Color]::FromArgb(34, 197, 94); Mid = [Drawing.Color]::FromArgb(234, 179, 8); Bad = [Drawing.Color]::FromArgb(239, 68, 68); Down = $(if ($ThemeDark) { [Drawing.Color]::FromArgb(96, 165, 250) } else { [Drawing.Color]::FromArgb(37, 99, 235) }); Up = [PINGdBmUI.Glut]::Accent }
}
function Get-LongSummaryLines($sum) {
    $l = @()
    $l += TF 'long.sum.period' $sum.From.ToString('g', $Cul) $sum.To.ToString('g', $Cul) $sum.N
    $l += TF 'long.sum.tariff' (Show $sum.Td) (Show $sum.Tu)
    if ($sum.D) {
        $l += TF 'long.sum.down' (Format-Speed $sum.D.Avg) (Format-Speed $sum.D.Med) (Format-Speed $sum.D.Min) (Format-Speed $sum.D.Max)
        $l += TF 'long.sum.share' $sum.D90 $sum.N $sum.D50
    }
    if ($sum.U) { $l += TF 'long.sum.up' (Format-Speed $sum.U.Avg) (Format-Speed $sum.U.Med) (Format-Speed $sum.U.Min) (Format-Speed $sum.U.Max) $sum.U50 }
    if ($sum.P) { $l += TF 'long.sum.ping' ([int]$sum.P.Med) ([int]$sum.P.Max) }
    $l += TF 'long.sum.out' @($sum.Outages).Count (Fmt-Dur $sum.OutSec)
    $dk = $sum.Disk
    if ($dk -and $dk.Rows -gt 0) {
        # coverage first: "100 % available" means little if only 2 of 24 hours were measured
        $end0 = $sum.To; if ($end0 -gt (Get-Date)) { $end0 = Get-Date }
        $spanH = [math]::Max(0.0, ($end0 - $sum.From).TotalHours); $covH = $dk.CoveredSeconds / 3600.0
        $covPct = if ($spanH -gt 0) { [math]::Min(100.0, 100.0 * $covH / $spanH) } else { 0.0 }
        $l += TF 'long.sum.cover' ($covH.ToString('0.#', $Cul)) ($spanH.ToString('0.#', $Cul)) ([int]$covPct) @($dk.Gaps).Count
        $l += TF 'long.sum.avail' ($dk.Availability.ToString('0.00', $Cul)) ([string]$dk.Rows)
        $wh = -1; $wp = -1.0; for ($hh = 0; $hh -lt 24; $hh++) { $p0 = $dk.HourPing($hh); if ($p0 -gt $wp) { $wp = $p0; $wh = $hh } }
        $bh = -1; $bp = 1e9; for ($hh = 0; $hh -lt 24; $hh++) { $p0 = $dk.HourPing($hh); if ($p0 -ge 0 -and $p0 -lt $bp) { $bp = $p0; $bh = $hh } }
        if ($wh -ge 0 -and $bh -ge 0 -and $wp - $bp -ge 5) { $l += TF 'long.sum.pinghour' $wh ([int]$wp) $bh ([int]$bp) }
    }
    if ($sum.WorstHour) { $l += TF 'long.sum.worst' $sum.WorstHour[0] (Format-Speed $sum.WorstHour[1]) }
    return $l
}
function Build-LongPdf($tests, $sum, [string]$path) {
    $PW = 1240; $PH = 1754; $M = 90.0
    $col = Get-LongColors $true
    $fT = New-Object Drawing.Font('Segoe UI Semibold', [single]40, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $fH = New-Object Drawing.Font('Segoe UI Semibold', [single]24, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $fN = New-Object Drawing.Font('Segoe UI', [single]20, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $fS = New-Object Drawing.Font('Segoe UI', [single]16, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    $ink = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(24, 24, 27)); $mut = New-Object Drawing.SolidBrush($col.Muted)
    $acc = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(234, 88, 12))
    $pages = New-Object System.Collections.Generic.List[object]
    $newPage = { $b = New-Object Drawing.Bitmap $PW, $PH; $b.SetResolution(150, 150); $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'; $g.Clear([Drawing.Color]::White); $pages.Add(@{ B = $b; G = $g }); return @{ B = $b; G = $g; Y = $M } }
    # data checksum: anyone can recompute it from the CSV rows printed in the table
    $rowsTxt = @($tests | ForEach-Object { $_.Time.ToString('s', $Inv) + ';' + (CsvNum $_.Down) + ';' + (CsvNum $_.Up) + ';' + (CsvNum $_.Ping) }) -join "`n"
    $sha = [Security.Cryptography.SHA256]::Create(); $hash = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($rowsTxt)) | ForEach-Object { $_.ToString('X2') }) -join ''); $sha.Dispose()
    $pg = & $newPage; $g = $pg.G
    # seal of PINGdBm (our own mark – not an official certificate)
    $sealR = [Drawing.RectangleF]::new([single]($PW - $M - 170), [single]$M, [single]170, [single]170)
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(234, 88, 12), [single]5); $g.DrawEllipse($pen, $sealR); $pen.Width = 2; $g.DrawEllipse($pen, [single]($sealR.X + 12), [single]($sealR.Y + 12), [single]146, [single]146); $pen.Dispose()
    $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
    $g.DrawString(("PINGdBm`n" + (T 'long.pdf.seal')), $fH, $acc, $sealR, $sf)
    try { if ([PINGdBmUI.Glut]::WmPing) { $d0 = [PINGdBmUI.Glut]::Dark; [PINGdBmUI.Glut]::Dark = $false; [PINGdBmUI.Glut]::DrawLogo($g, [single]$M, [single]$M, [single]48, [single]1); [PINGdBmUI.Glut]::Dark = $d0 } } catch { }
    $y = $M + 70
    $g.DrawString((T 'long.pdf.title'), $fT, $ink, [single]$M, [single]$y); $y += 60
    $g.DrawString((TF 'long.pdf.sub' (Get-Date).ToString('g', $Cul) $AppVersion), $fS, $mut, [single]$M, [single]$y); $y += 70
    $meta = @((TF 'long.pdf.conn' ((([string]$RouterModels[[math]::Max(0, $cmbModel.SelectedIndex)].Name) -replace '^.*\|\s*', '')) (Get-LinkType)), (TF 'long.pdf.os' (Get-WindowsName)))
    foreach ($mline in $meta) { $g.DrawString($mline, $fN, $ink, [single]$M, [single]$y); $y += 32 }
    $y += 10
    foreach ($line in (Get-LongSummaryLines $sum)) { $rr = [Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]60); $sz = $g.MeasureString($line, $fN, [int]($PW - 2 * $M)); $g.DrawString($line, $fN, $ink, $rr); $y += $sz.Height + 6 }
    $y += 16
    $g.DrawString((T 'long.chart.time'), $fH, $ink, [single]$M, [single]$y); $y += 40
    Draw-LongChart $g ([Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]360)) $tests $sum 'time' $col; $y += 380
    $g.DrawString((T 'long.legend'), $fS, $mut, [single]$M, [single]$y); $y += 40
    $g.DrawString((T 'long.chart.hour'), $fH, $ink, [single]$M, [single]$y); $y += 40
    Draw-LongChart $g ([Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]300)) $tests $sum 'hour' $col; $y += 320
    # continuous ping over the whole period (from the files): by hour of day, and day by day
    if ($sum.Disk -and $sum.Disk.Rows -gt 0) {
        $pg = & $newPage; $g = $pg.G; $y = $M
        $g.DrawString((T 'long.chart.ping'), $fH, $ink, [single]$M, [single]$y); $y += 40
        $g.DrawString((T 'long.chart.ping.sub'), $fS, $mut, [single]$M, [single]$y); $y += 34
        Draw-LongChart $g ([Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]420)) $tests $sum 'ping' $col; $y += 450
        $g.DrawString((T 'long.chart.days'), $fH, $ink, [single]$M, [single]$y); $y += 40
        $g.DrawString((T 'long.chart.days.sub'), $fS, $mut, [single]$M, [single]$y); $y += 34
        $nd = [math]::Max(1, [int](($sum.To.Date - $sum.From.Date).TotalDays) + 1)
        Draw-LongChart $g ([Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]([math]::Min(560.0, 34.0 * $nd + 40)))) $tests $sum 'days' $col
    }
    # table of all tests
    $pg = & $newPage; $g = $pg.G; $y = $M
    $g.DrawString((T 'long.pdf.table'), $fH, $ink, [single]$M, [single]$y); $y += 44
    $cols = @(@((T 'long.col.time'), 0), @('Download', 300), @('Upload', 520), @('Ping', 720), @((T 'long.col.tariff'), 860))
    foreach ($c2 in $cols) { $g.DrawString([string]$c2[0], $fS, $mut, [single]($M + $c2[1]), [single]$y) }; $y += 30
    foreach ($t in $tests) {
        if ($y -gt $PH - $M - 120) { $pg = & $newPage; $g = $pg.G; $y = $M }
        $pc = Pct-Raw $t.Down (Tarif-Down)
        $vals = @($t.Time.ToString('g', $Cul), (Format-Speed $t.Down), (Format-Speed $t.Up), ((Show $t.Ping) + ' ms'), ([string]$pc + ' %'))
        $br = $ink; if ($null -ne $pc -and $pc -lt 50) { $br = New-Object Drawing.SolidBrush($col.Bad) }
        for ($i = 0; $i -lt $cols.Count; $i++) { $g.DrawString([string]$vals[$i], $fS, $br, [single]($M + $cols[$i][1]), [single]$y) }
        $y += 26
    }
    if (@($sum.Outages).Count -gt 0) {
        $y += 20; if ($y -gt $PH - $M - 200) { $pg = & $newPage; $g = $pg.G; $y = $M }
        $g.DrawString((T 'long.pdf.outages'), $fH, $ink, [single]$M, [single]$y); $y += 40
        foreach ($e in $sum.Outages) {
            if ($y -gt $PH - $M - 120) { $pg = & $newPage; $g = $pg.G; $y = $M }
            $g.DrawString(($e.Start.ToString('g', $Cul) + '  ·  ' + (Fmt-Dur ([math]::Max(4.0, ($e.End - $e.Start).TotalSeconds))) + '  ·  ' + (Problem-Text $e.Kind)), $fS, $ink, [single]$M, [single]$y); $y += 26
        }
    }
    $y += 30; if ($y -gt $PH - $M - 260) { $pg = & $newPage; $g = $pg.G; $y = $M }
    $note = (T 'long.pdf.note') + "`n`n" + (TF 'long.pdf.hash' $hash)
    $g.DrawString($note, $fS, $mut, [Drawing.RectangleF]::new([single]$M, [single]$y, [single]($PW - 2 * $M), [single]300))
    $out = @()
    for ($i = 0; $i -lt $pages.Count; $i++) {
        $p = $pages[$i]; $p.G.DrawString((TF 'rep.page' ($i + 1) $pages.Count), $fS, $mut, [single]$M, [single]($PH - 60)); $p.G.Dispose()
        $out += @{ W = $PW; H = $PH; Jpg = (To-Jpeg $p.B) }; $p.B.Dispose()
    }
    Write-ImagePdf $out $path
    foreach ($o in @($fT, $fH, $fN, $fS, $ink, $mut, $acc)) { $o.Dispose() }
}
# a chart drawn once into a picture: the window does not have to redraw it (calm, no flicker)
function New-LongChartBox($parent, [double]$x, [double]$y, [double]$w, [double]$h, [string]$mode) {
    $pb = New-Object Windows.Forms.PictureBox; $pb.SetBounds((S $x), (S $y), (S $w), (S $h)); $pb.BackColor = $C.White; $parent.Controls.Add($pb)
    $bmp = New-Object Drawing.Bitmap $pb.Width, $pb.Height
    $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear($C.White); $g.TextRenderingHint = 'ClearTypeGridFit'
    try { Draw-LongChart $g ([Drawing.RectangleF]::new(0, 0, $pb.Width, $pb.Height)) $ui.LongView.Tests $ui.LongView.Sum $mode (Get-LongColors $false) } catch { }
    $g.Dispose(); $pb.Image = $bmp
    $pb.AccessibleRole = 'Graphic'; $pb.AccessibleName = $(if ($mode -eq 'time') { T 'long.chart.time' } else { T 'long.chart.hour' })
    $pb.Add_Disposed({ if ($this.Image) { $this.Image.Dispose() } })
    return $pb
}
function Show-LongReport($from, $to) {
    $tests = Get-LongTests $from $to
    if ($tests.Count -eq 0) { [void](Show-Msg @((T 'long.none'), (T 'long.title'))); return }
    # the period starts with the first measurement (not 24 hours back when the run was short)
    $first = $tests[0].Time; $last = $tests[$tests.Count - 1].Time
    if ($first -gt $from) { $from = $first.AddMinutes(-1) }
    if ($to -gt (Get-Date)) { $to = Get-Date }
    if ($last.AddMinutes(1) -lt $to -and -not (Get-LongState)) { $to = $last.AddMinutes(1) }
    $sum = Get-LongSummary $tests $from $to
    $f = New-Dialog ((T 'long.report') + '  ·  ' + $AppTitle) 980 780
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 14), (S 14), (S 952), (S 704))
    $lH = New-Lbl $card (T 'long.report') $FontTitle $C.Ink; $lH.SetBounds((S 20), (S 12), (S 910), (S 30))
    $lS = New-Lbl $card ((Get-LongSummaryLines $sum) -join "`r`n") $FontUi $C.Ink; $lS.AutoEllipsis = $false; $lS.SetBounds((S 20), (S 48), (S 910), (S 200))
    $ui.LongView = @{ Tests = $tests; Sum = $sum }
    $l1 = New-Lbl $card (T 'long.chart.time') $FontBold $C.Ink; $l1.SetBounds((S 20), (S 254), (S 600), (S 20))
    $p1 = New-LongChartBox $card 20 276 910 200 'time'
    $l2 = New-Lbl $card (T 'long.chart.hour') $FontBold $C.Ink; $l2.SetBounds((S 20), (S 484), (S 600), (S 20))
    $p2 = New-LongChartBox $card 20 506 910 170 'hour'
    $lL = New-Lbl $card (T 'long.legend') $FontSmall $C.Text; $lL.SetBounds((S 20), (S 680), (S 910), (S 20))
    $bPdf = New-Button $f (T 'long.pdf') 14 732 260 34 $true
    $bPdf.Add_Click({
        try {
            $dir = Join-Path $ui.LogDir 'reports'; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $p = Join-Path $dir ('Messprotokoll_' + (Get-Date).ToString('yyyy-MM-dd_HH-mm') + '.pdf')
            $this.FindForm().Cursor = [Windows.Forms.Cursors]::WaitCursor
            Build-LongPdf $ui.LongView.Tests $ui.LongView.Sum $p
            $this.FindForm().Cursor = [Windows.Forms.Cursors]::Default
            try { Start-Process $p } catch { Start-Process explorer.exe ('/select,"' + $p + '"') }
        } catch { $this.FindForm().Cursor = [Windows.Forms.Cursors]::Default; [void](Show-Msg @(((TF 'err.tool' $_.Exception.Message) + '  (' + (T 'err.line') + ' ' + $_.InvocationInfo.ScriptLineNumber + ')'), $AppTitle, 'OK', 'Warning')) }
    })
    $bClose = New-Button $f (T 'btn.close') 846 732 120 34 $false; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    [void]$f.ShowDialog($form); $f.Dispose()
}
function Show-LongRun {
    $ls = Get-LongState
    $f = New-Dialog ((T 'long.title') + '  ·  ' + $AppTitle) 640 560
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $card = New-Card $f; $card.SetBounds((S 14), (S 14), (S 612), (S 484))
    $lH = New-Lbl $card (T 'long.head') $FontTitle $C.Ink; $lH.SetBounds((S 20), (S 14), (S 570), (S 30))
    $lD = New-Lbl $card (T 'long.desc') $FontDetail $C.Text; $lD.AutoEllipsis = $false; $lD.SetBounds((S 20), (S 50), (S 570), (S 150))
    $l1 = New-Lbl $card (T 'long.dur') $FontUi $C.Text; $l1.SetBounds((S 20), (S 214), (S 200), (S 22))
    $cbD = New-Object Windows.Forms.ComboBox; $cbD.DropDownStyle = 'DropDownList'; $cbD.SetBounds((S 230), (S 210), (S 200), (S 26)); $card.Controls.Add($cbD)
    foreach ($hh in $LongDurations) { [void]$cbD.Items.Add($(if ($hh -ge 48) { TF 'long.days' ([int]($hh / 24)) } else { TF 'long.hours' $hh })) }; $cbD.SelectedIndex = [array]::IndexOf($LongDurations, 24)
    $l2 = New-Lbl $card (T 'long.iv') $FontUi $C.Text; $l2.SetBounds((S 20), (S 250), (S 200), (S 22))
    $cbI = New-Object Windows.Forms.ComboBox; $cbI.DropDownStyle = 'DropDownList'; $cbI.SetBounds((S 230), (S 246), (S 200), (S 26)); $card.Controls.Add($cbI)
    foreach ($mm in $LongIntervals) { [void]$cbI.Items.Add((TF 'long.mins' $mm)) }; $cbI.SelectedIndex = 2
    $lE = New-Lbl $card '' $FontSmall $C.Text; $lE.AutoEllipsis = $false; $lE.SetBounds((S 230), (S 278), (S 360), (S 40))
    $upd = { $h = $LongDurations[[math]::Max(0, $cbD.SelectedIndex)]; $m = $LongIntervals[[math]::Max(0, $cbI.SelectedIndex)]; $n = [int][math]::Floor($h * 60 / $m); $mb = $n * (Get-QuickMB); $mbT = $(if ($mb -ge 1000) { ($mb / 1000).ToString('0.#', $Cul) + ' GB' } else { [string][int]$mb + ' MB' }); $lE.Text = (TF 'long.est' $n $mbT) + $(if ((Get-ConnKind).Kind -eq 'fixed') { '  ' + (T 'long.est.fixed') } else { '' }) }
    $cbD.Add_SelectedIndexChanged({ & $upd }); $cbI.Add_SelectedIndexChanged({ & $upd }); & $upd
    $lSt = New-Lbl $card '' $FontBold $C.Info; $lSt.AutoEllipsis = $false; $lSt.SetBounds((S 20), (S 330), (S 570), (S 60))
    if ($ls) { $done = @(Get-LongTests $ls.Start (Get-Date)).Count; $lSt.Text = TF 'long.running' $ls.Start.ToString('g', $Cul) $ls.End.ToString('g', $Cul) $done; $cbD.Enabled = $false; $cbI.Enabled = $false }
    $bGo = New-Button $f $(if ($ls) { T 'long.stop' } else { T 'long.start' }) 14 512 220 34 $true
    $bRep = New-Button $f (T 'long.showreport') 244 512 220 34 $false
    $bClose = New-Button $f (T 'btn.close') 506 512 120 34 $false; $bClose.DialogResult = 'Cancel'; $f.CancelButton = $bClose
    $bGo.Add_Click({
        if (Get-LongState) { Stop-LongRun $false; $this.FindForm().Tag = 'report-last'; $this.FindForm().Close(); return }
        Start-LongRun ([double]$LongDurations[$cbD.SelectedIndex]) ([int]$LongIntervals[$cbI.SelectedIndex]); $this.FindForm().Close()
    })
    $bRep.Add_Click({ $this.FindForm().Tag = 'report'; $this.FindForm().Close() })
    [void]$f.ShowDialog($form); $tag = [string]$f.Tag; $f.Dispose()
    if ($tag -like 'report*') {
        $from = (Get-Date).AddHours(-24); $to = Get-Date
        try { if ($cfg.LongLastStart) { $from = [datetime]::ParseExact([string]$cfg.LongLastStart, 's', $Inv); if ($cfg.LongLastEnd) { $to = [datetime]::ParseExact([string]$cfg.LongLastEnd, 's', $Inv) } } } catch { }
        if (Get-LongState) { $to = Get-Date }
        Show-LongReport $from $to
    }
}

function Get-ListText($lv) {
    $sb = New-Object Text.StringBuilder
    foreach ($it in $lv.Items) { if ($it.SubItems[1].Text) { [void]$sb.AppendLine($it.Text + ': ' + $it.SubItems[1].Text) } else { [void]$sb.AppendLine(''); [void]$sb.AppendLine('== ' + $it.Text) } }
    return $sb.ToString()
}
function Fill-SystemInfo($lv) {
    $lv.BeginUpdate()
    $head = {
        param($t) $it = $lv.Items.Add($t); [void]$it.SubItems.Add(''); $it.Font = $FontBold; $it.ForeColor = $C.Info
        $sl = $ui.SysLoad
        if ($sl) {
            $sl.N++; $sl.L.Text = (T 'sys.loading') + "`n`n" + (TF 'sys.loading.step' $t $sl.N 9); $sl.L.Refresh()
            if ($sl.P) { $sl.P.Value = $sl.N; $sl.P.Refresh() }
        }
    }
    $row = { param($k, $v) if ($null -eq $v -or [string]$v -eq '') { return }; $it = $lv.Items.Add('   ' + $k); [void]$it.SubItems.Add([string]$v) }
    $gb = { param($b) if (-not $b) { return '' }; return ([double]$b / 1073741824).ToString('0.0', $Cul) + ' GB' }
    try {
        & $head (T 'sys.h.system')
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        & $row (T 'sys.os') ($os.Caption + ' ' + $os.Version + ' (' + $os.OSArchitecture + ')')
        & $row (T 'sys.uptime') (Fmt-Dur ((Get-Date) - $os.LastBootUpTime).TotalSeconds)
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        if ($cs) { & $row (T 'sys.model') (($cs.Manufacturer + ' ' + $cs.Model).Trim()) }
        $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
        if ($bb) { & $row (T 'sys.board') (($bb.Manufacturer + ' ' + $bb.Product).Trim()) }
        $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
        if ($bios) { & $row 'BIOS' (($bios.Manufacturer + ' ' + $bios.SMBIOSBIOSVersion).Trim()) }
    } catch { & $row (T 'sys.os') $_.Exception.Message }
    try {
        & $head (T 'sys.h.cpu')
        foreach ($cpu in @(Get-CimInstance Win32_Processor -ErrorAction Stop)) {
            & $row (T 'sys.cpu') ($cpu.Name.Trim())
            & $row (T 'sys.cores') (TF 'sys.cores.v' $cpu.NumberOfCores $cpu.NumberOfLogicalProcessors)
            & $row (T 'sys.clock') ([string]$cpu.MaxClockSpeed + ' MHz')
            & $row (T 'sys.load') ([string]$cpu.LoadPercentage + ' %')
        }
    } catch { }
    try {
        & $head (T 'sys.h.gpu')
        foreach ($vc in @(Get-CimInstance Win32_VideoController -ErrorAction Stop)) {
            & $row (T 'sys.gpu') $vc.Name
            & $row (T 'sys.driver') $vc.DriverVersion
            if ($vc.CurrentHorizontalResolution) { & $row (T 'sys.screen') ([string]$vc.CurrentHorizontalResolution + ' × ' + [string]$vc.CurrentVerticalResolution + ' @ ' + [string]$vc.CurrentRefreshRate + ' Hz') }
        }
        $smi = $null; foreach ($pth in @((Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'), (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'))) { if (Test-Path $pth) { $smi = $pth; break } }
        if ($smi) {
            $o = & $smi '--query-gpu=temperature.gpu,utilization.gpu,memory.used,memory.total' '--format=csv,noheader,nounits' 2>$null
            if ($o) { $pp = ([string]@($o)[0]).Split(','); & $row (T 'sys.gputemp') ($pp[0].Trim() + ' °C'); & $row (T 'sys.gpuload') ($pp[1].Trim() + ' %'); & $row (T 'sys.vram') ($pp[2].Trim() + ' / ' + $pp[3].Trim() + ' MB') }
        }
        try { $ge = (Get-Counter '\GPU Engine(*engtype_3D)\Utilization Percentage' -ErrorAction Stop).CounterSamples | Measure-Object -Property CookedValue -Sum; & $row (T 'sys.gpu3d') ([math]::Round($ge.Sum, 0).ToString() + ' %') } catch { }
    } catch { }
    try {
        & $head (T 'sys.h.ram')
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $tot = [double]$os.TotalVisibleMemorySize * 1024; $free = [double]$os.FreePhysicalMemory * 1024
        & $row (T 'sys.ram') (TF 'sys.ram.v' (& $gb ($tot - $free)) (& $gb $tot) ([int](100 * ($tot - $free) / [math]::Max(1, $tot))))
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
        if ($mods.Count) { & $row (T 'sys.ram.mod') (($mods | ForEach-Object { (& $gb $_.Capacity) + $(if ($_.Speed) { ' ' + $_.Speed + ' MT/s' } else { '' }) }) -join ' + ') }
    } catch { }
    try {
        & $head (T 'sys.h.disk')
        foreach ($pd in @(Get-PhysicalDisk -ErrorAction Stop)) { & $row ([string]$pd.FriendlyName) ((& $gb $pd.Size) + ' · ' + [string]$pd.MediaType + ' · ' + [string]$pd.BusType + ' · ' + (T 'sys.health') + ' ' + [string]$pd.HealthStatus) }
        foreach ($ld in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3 OR DriveType=2' -ErrorAction SilentlyContinue)) { & $row ($ld.DeviceID + ' ' + [string]$ld.VolumeName) (TF 'sys.free' (& $gb $ld.FreeSpace) (& $gb $ld.Size)) }
    } catch { }
    try {
        & $head (T 'sys.h.net')
        foreach ($na in @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })) { & $row ([string]$na.Name) ([string]$na.InterfaceDescription + ' · ' + [string]$na.LinkSpeed) }
        $w = netsh wlan show interfaces 2>$null
        if ($w) {
            foreach ($ln in $w) {
                if ($ln -match '^\s*(Radio type|Funktyp|Channel|Kanal|Signal|Receive rate|Empfangsrate|Transmit rate|Übertragungsrate|Band)\s*(\(Mbps\))?\s*:\s*(.+)$') { & $row ('WLAN ' + $matches[1]) ($matches[3].Trim()) }
            }
        }
    } catch { }
    try {
        $bat = @(Get-CimInstance Win32_Battery -ErrorAction Stop)
        if ($bat.Count) { & $head (T 'sys.h.bat'); foreach ($b in $bat) { & $row (T 'sys.charge') ([string]$b.EstimatedChargeRemaining + ' %') } }
    } catch { }
    & $head (T 'sys.h.temp')
    $tz = $null; try { $tz = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop) } catch { }
    if ($tz -and $tz.Count) { foreach ($z in $tz) { & $row (T 'sys.zone') (([double]$z.CurrentTemperature / 10 - 273.15).ToString('0', $Cul) + ' °C') } }
    else { & $row (T 'sys.cputemp') (T 'sys.temp.na') }
    try {
        $bad = @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 })
        & $head (T 'sys.h.dev')
        if ($bad.Count -eq 0) { & $row (T 'sys.dev.ok') ([string][char]0x2713) }
        foreach ($d in $bad) { & $row ([string]$d.Name) (TF 'sys.dev.code' $d.ConfigManagerErrorCode) }
    } catch { }
    $lv.EndUpdate()
}

# ------------------------------------------------------------------ controls
$cmbModel.Add_SelectedIndexChanged({
    $rm = $RouterModels[$cmbModel.SelectedIndex]
    $cfg.RouterModel = $rm.Id; $ui.NextNavCheck = $null
    $sync.RouterType = $rm.Type
    $txtIp.Enabled=($rm.Type -ne 'none');$lblIp.Visible=$txtIp.Enabled;$txtIp.Visible=$txtIp.Enabled
    $txtPw.Enabled = ($rm.Type -eq 'huawei' -or $rm.Type -eq 'zte'); $chkRemember.Enabled = $txtPw.Enabled
    try { Update-Layout } catch { }
    $txtIp.Text = Resolve-RouterIp $rm   # detected router first, the usual address of the model only as fallback
    $btnConnect.PerformClick()
    Draw-Chart
})
$txtIp.Add_KeyPress({ $ui.IpTyped = $true })
$btnConnect.Add_Click({
    $sync.RouterIp = $txtIp.Text.Trim()
    if ($ui.IpTyped) { $ui.IpTyped = $false; Set-IpChoice $sync.RouterIp }   # typed by hand: keep it, otherwise follow the detected router
    $sync.Password = $txtPw.Text
    $sync.NeedPassword = $false
    $txtPw.BackColor = $C.White
    $cfg.RouterIp = $sync.RouterIp; $cfg.PwPlain = $txtPw.Text; $cfg.RememberPw = $chkRemember.Checked
    Save-Config
    $sync.Status = T 'st.connecting'
    $sync.Reconnect = $true
})
$btnSettings.Add_Click({ Invoke-Tool 'settings' })
$btnInfo.Add_Click({ Show-Info 0 })
$btnCompact.Add_Click({Show-CompactView})
$btnTools.Add_Click({ $menuTools.Show($btnTools, (New-Object Drawing.Point(0, $btnTools.Height))) })

$btnFind.Add_Click({
    if ($pnlFind.Visible) { $btnEndFind.PerformClick(); return }
    $pnlFind.Visible = $true; $pnlCards.Visible = $true; $btnEndFind.Visible = $true
    $cmbRange.SelectedIndex = 0
    Build-Cards; Update-FinderUi
    $txtPlace.Focus(); $flow.ScrollControlIntoView($pnlFind)
})
$btnMeasure.Add_Click({
    if ($ui.Meas) {
        $ui.Meas = $null; $ui.CurrentPos = $null
        if ($sync.SpeedRunning -and $ui.SpeedPurpose -eq 'place') { $sync.SpeedCancel = $true }
        $ui.LastResult = T 'find.cancelled'
        Update-FinderUi
        return
    }
    if ($Places.Count -ge $MaxPlaces) { return }
    if ($sync.SpeedRunning) { [void](Show-Msg @((T 'find.busy'), $AppTitle)); return }
    $name = $txtPlace.Text.Trim()
    if (-not $name) { $name = TF 'find.default' ($Places.Count + 1) }
    foreach ($p in $Places) { if ($p.Name -eq $name) { $name = $name + ' (' + ($Places.Count + 1) + ')' } }
    $ui.Meas = @{ Name = $name; Start = (Get-Date); Sum = @{}; Cnt = @{}; N = 0; Loss = 0; SpeedStarted = $false; Speed = $null }
    $ui.CurrentPos = $name
    $Markers.Add([pscustomobject]@{ Time = (Get-Date); Name = $name })
    if ($sync.Demo) { $sync.DemoJump = $true }   # demo: new spot = new simulated values
    Update-FinderUi; Draw-Chart
})
$txtPlace.Add_KeyDown({ if ($_.KeyCode -eq [Windows.Forms.Keys]::Enter) { $_.SuppressKeyPress = $true; $btnMeasure.PerformClick() } })
$numTarif.Add_ValueChanged({ $cfg.TarifDown = [string][int]$numTarif.Value; Save-Config; $ui.CardsDirty = $true })
$btnEndFind.Add_Click({
    if ($ui.Meas) { $btnMeasure.PerformClick() }
    $chkTone.Checked = $false
    $pnlFind.Visible = $false; $pnlCards.Visible = $false; $btnEndFind.Visible = $false
    Build-Cards
    if ($ui.Best -and $Places.Count -gt 1) {
        $sorted = @($Places | ForEach-Object { [pscustomobject]@{ P = $_; Score = (Place-Score $_) } } | Sort-Object -Property Score -Descending)
        $sumTxt = ($sorted | ForEach-Object { [string][char]0x2022 + ' ' + $_.P.Name + ': ' + (Place-Summary $_.P) + ', ' + (Speed-Text $_.P) }) -join "`n"
        if ($GlutOk) { Show-PlaceSummary $sorted } else { [void](Show-Msg @((TF 'find.summary' $ui.Best.Name (Place-Summary $ui.Best) (Speed-Text $ui.Best) $sumTxt), (T 'find.summary.title'))) }
    }
})

$btnSpeed.Add_Click({ Set-NavPage 0 })
$btnSpRun.Add_Click({ [void](Invoke-ManualSpeedTest) })
$btnEv.Add_Click({ $lstEv.Visible = -not $lstEv.Visible; Update-Lists })
$btnHelp.Add_Click({
    $lblHelp.Visible = -not $lblHelp.Visible
    $arrowTxt = $Arrow.Closed
    if ($lblHelp.Visible) { $arrowTxt = $Arrow.Open }
    $btnHelp.Text = $arrowTxt + ' ' + (T 'help.btn')
    if ($lblHelp.Visible) { $flow.ScrollControlIntoView($lblHelp) }
})
$chkTone.Add_CheckedChanged({ $sync.Tone = $chkTone.Checked })
$chkTop.Add_CheckedChanged({
    $form.TopMost = $chkTop.Checked
    foreach ($w in @($ui.CheckForm, $ui.AlignForm)) { if ($w -and -not $w.IsDisposed) { $w.TopMost = $chkTop.Checked } }
})
$chkAwake.Add_CheckedChanged({ Set-Awake $chkAwake.Checked })
$chkSimple.Add_CheckedChanged({ Draw-Chart })
$cmbRange.Add_SelectedIndexChanged({ Draw-Chart })
$btnCheck.Add_Click({ Show-Check })
$btnLegend.Add_Click({ $pnlLegend.Visible = -not $pnlLegend.Visible; Style-Button $btnLegend $pnlLegend.Visible; if ($pnlLegend.Visible) { Update-Layout; $pnlLegend.BringToFront() } })
$form.Add_Resize({ try { Update-Layout } catch { $lblStatus.Text = 'Layout: ' + $_.Exception.Message } })

# ------------------------------------------------------------------ clock: takes new values from the measuring part and updates the window
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 500
$timer.Add_Tick({
    try {
        if (-not $ui.NextNavCheck -or (Get-Date) -ge $ui.NextNavCheck) { $ui.NextNavCheck = (Get-Date).AddSeconds(15); try { Update-NavVisibility } catch { } }
        if (-not $ui.NextNet -or (Get-Date) -ge $ui.NextNet) { $ui.NextNet = (Get-Date).AddSeconds(1); Update-NetRate }
        try { Step-Speech } catch { }
        if (-not $ui.NextSec) { $ui.NextSec = (Get-Date).AddSeconds(30) } elseif ((Get-Date) -ge $ui.NextSec) { $ui.NextSec = (Get-Date).AddMinutes(5); Check-Security }
        $item = $null; $new = $false
        while ($sync.Queue.TryDequeue([ref]$item)) { Process-Sample $item; $new = $true }

        if ($sync.DoctorDone) {
            $sync.DoctorDone = $false
            $res = @($sync.DoctorResult)
            $ui.LastDoctor = $res
            $why = 'problem check'
            if ($sync.DoctorMode -eq 'auto') { $why = 'automatic after an outage' }
            Save-Report $res $why
            try { Save-CheckResult $res ([string]$sync.DoctorMode) } catch { }
            if ($sync.DoctorMode -eq 'auto' -and $ui.AutoEvent) {
                $first = @($res | Where-Object { $_.L -eq 'err' }) + @($res | Where-Object { $_.L -eq 'warn' })
                if ($first.Count -gt 0) { $ui.AutoEvent.Cause = $first[0].T } else { $ui.AutoEvent.Cause = T 'ev.short' }
                $new = $true
            }
            if ($ui.CheckWaiting -and $ui.CheckForm -and -not $ui.CheckForm.IsDisposed) {
                $ui.CheckWaiting = $false
                Show-Result $res
            }
        }
        if ($sync.ActionDone) {
            $sync.ActionDone = $false
            RtAdd ($sync.ActionResult + "`r`n") $C.Info $true
        }
        Watch-SpeedWorker
        if ($sync.SpeedDone) {
            $sync.SpeedDone = $false
            $res = $sync.SpeedRes
            if ($res) {
                $placeName = ''
                if ($ui.SpeedPurpose -eq 'place' -and $ui.Meas) { $ui.Meas.Speed = $res; $placeName = $ui.Meas.Name }
                if ($ui.SpeedPurpose -eq 'manual') {
                    try {
                        $tr = $sync.SpeedTrace.ToArray()
                        $ui.HomeSpreadDown = Get-Spread @($tr | Where-Object { $_.Kind -eq 'down' } | ForEach-Object { [double]$_.Value })
                        $ui.HomeSpreadUp = Get-Spread @($tr | Where-Object { $_.Kind -eq 'up-confirmed' } | ForEach-Object { [double]$_.Value })
                    } catch { $ui.HomeSpreadDown = $null; $ui.HomeSpreadUp = $null }
                }
                # the load profile is its own measurement: it does not replace the last speed test (start page, "Letzter Speedtest", before/after)
                $isSteps = ($ui.SpeedPurpose -eq 'steps')
                try { Save-RunProfile $res } catch { }
                try { Save-ServerPause } catch { }
                if ($res.Error -ne 'CANCELLED' -and -not $isSteps) { Save-SpeedTest $res $ui.SpeedPurpose $placeName; if ($ui.SpeedPurpose -eq 'manual') { try { Save-SpeedResult $res $true } catch { } } }
                Add-DataUsage ([double]$res.MB)
                # a cancelled test is thrown away completely (like the big speed tests do): no partial values, nothing saved
                if (-not $isSteps -and $res.Error -ne 'CANCELLED') { $ui.LastSpeed = $res }
                if ($res.Error -eq 'CANCELLED') { $ui.HomeShowResult = $false; $ui.HomeCancelled = $true }
                if ((Get-StepCount $res) -gt 0 -and $res.Error -ne 'CANCELLED') { Save-Steps $res; try { Save-StepsResult $res } catch { }; $ui.LastSteps = $res; $ui.StepsPending = $true }
                try { $rsp = Get-ResultSpeech $res; if ($homeView) { $homeView.AccessibleDescription = $rsp }; if ($res.Error -eq 'CANCELLED') { Say (T 'acc.cancelled') } else { Say $rsp } } catch { }
                if ($null -eq $res.Down -and $res.Error -and $res.Error -ne 'CANCELLED') {
                    try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  speed test failed: $($res.Error)`r`n`r`n", [Text.Encoding]::UTF8) } catch { }
                }
            }
            try { $ui.SpeedPs.EndInvoke($ui.SpeedAsync) } catch { }
            Update-SpeedUi
            $ui.HomeDirty = $true
        }
        # load profile finished: show its evaluation (once; the window must not open twice while it is open)
        if ($ui.StepsPending -and -not $ui.StepsOpen) { $ui.StepsPending = $false; $ui.StepsOpen = $true; try { Show-LoadSteps $ui.LastSteps } catch { } finally { $ui.StepsOpen = $false } }
        # long-term test (up to 24 h) has priority over the automatic tests
        if ($cfg.LongEnd) { try { Step-LongRun } catch { } }
        # automatic speed tests (daily profile)
        if (-not $cfg.LongEnd -and (Get-Date) -ge $ui.NextAutoTest) {
            $iv = [int](Get-Num $cfg.AutoMin 0)
            if ($iv -le 0) { $ui.NextAutoTest = [datetime]::MaxValue }
            elseif ($sync.SpeedRunning -or $ui.Meas) { $ui.NextAutoTest = (Get-Date).AddMinutes(1) }
            else { [void](Start-SpeedTest 'quick' 'auto'); $ui.NextAutoTest = (Get-Date).AddMinutes($iv) }
        }

        Update-NavStatus
        $stTxt = $sync.Status + $ui.CsvNote
        if ($lblStatus.Text -ne $stTxt) { $lblStatus.Text = $stTxt }
        if ($sync.NeedPassword) { $txtPw.BackColor = $C.Warn }
        if ($new) {
            Update-Tiles; Update-Lists; Draw-Chart; Update-Align
            if ($ui.Tray -and $ui.Last) {
                $tt = $AppTitle
                if ($ui.Last.Loss) { $tt += ' - ' + (T 'tile.nointernet') } elseif ($null -ne $ui.Last.Ping) { $tt += ' - Ping ' + (Show $ui.Last.Ping) + ' ms' }
                if ($tt.Length -gt 63) { $tt = $tt.Substring(0, 63) }
                $ui.Tray.Text = $tt
            }
        }
        if ($ui.CardsDirty) { $ui.CardsDirty = $false; Build-Cards; if ($ui.PlanForm -and -not $ui.PlanForm.IsDisposed) { & $ui.PlanRefresh; & $ui.PlanRedraw } }
        if ($pnlFind.Visible) { Update-FinderUi }
        if ($pnlSpeed.Visible -or $sync.SpeedRunning) { Update-SpeedUi }
        if ($ui.CellForm -and -not $ui.CellForm.IsDisposed -and (Get-Date) -ge $ui.CellForm.Tag.Next) { $ui.CellForm.Tag.Next = (Get-Date).AddSeconds(3); Fill-Cell }
    } catch {
        $lblStatus.Text = (T 'err.display') + ' ' + $_.Exception.Message
    }
})

# ------------------------------------------------------------------ self test (for GitHub Actions and "SelfTest.bat"): builds everything with sample data, without showing windows
if ($SelfTest) {
    $fails = New-Object System.Collections.Generic.List[string]
    function Test-Step([string]$name, [scriptblock]$code) {
        try { & $code; Write-Host ('OK    ' + $name) }
        catch { $fails.Add($name); Write-Host ('FAIL  ' + $name + ': ' + $_.Exception.Message + ' (line ' + $_.InvocationInfo.ScriptLineNumber + ')') }
    }
    Test-Step 'languages and countries loaded' {
        if ($Languages.Count -lt 2) { throw 'language files missing' }
        if ($Countries.Count -lt 10) { throw 'data\countries.csv missing or too short' }
    }
    Test-Step 'Glut look: icon, start animation, start page' {
        if (-not $GlutOk) { throw ('GlutUI.cs could not be compiled: ' + $GlutError) }
        if (-not [PINGdBmUI.Glut]::WmPing -or -not [PINGdBmUI.Glut]::WmDbm) { throw 'assets\wm-ping.png / wm-dbm.png missing' }
        $ib = [PINGdBmUI.Glut]::MakeIcon(32); $ib.Dispose()
        $ov = New-Object PINGdBmUI.SplashOverlay; $ov.Size = New-Object Drawing.Size((S 900), (S 600))
        $sb2 = New-Object Drawing.Bitmap $ov.Width, $ov.Height; $sg = [Drawing.Graphics]::FromImage($sb2)
        foreach ($tt in @(0.1, 0.8, 1.6, 2.2, 3.5)) { $ov.PaintFrame($sg, $tt) }
        $sg.Dispose(); $sb2.Dispose(); $ov.Dispose()
        foreach ($ctl in @($nav, $homeView)) { $ctl.Size = New-Object Drawing.Size((S 1200), (S 700)) }
        foreach ($mode in 0..3) {
            $homeView.Mode = $mode; $homeView.Chips = @(New-Object PINGdBmUI.Chip ('Test', 0))
            $bm = New-Object Drawing.Bitmap $homeView.Width, $homeView.Height; $homeView.DrawToBitmap($bm, (New-Object Drawing.Rectangle(0, 0, $homeView.Width, $homeView.Height))); $bm.Dispose()
        }
        $bm = New-Object Drawing.Bitmap $nav.Width, $nav.Height; $nav.DrawToBitmap($bm, (New-Object Drawing.Rectangle(0, 0, $nav.Width, $nav.Height))); $bm.Dispose()
        $lv = Get-UseLevels @{ Down = 241.0; Up = 47.6; Ping = 14.0; Jitter = 2.0; Loss = 0.0; PingDown = 38.0; PingUp = 31.0 }
        if ($lv[0] -ne 0 -or $lv[1] -ne 0 -or $lv[2] -ne 1) { throw ('use levels wrong: ' + ($lv -join ',')) }
        if ((Get-Spread @(1, 2, 3, 4, 5, 6, 7, 8, 9, 10))[1] -ne 10) { throw 'spread wrong' }
    }
    Test-Step 'layout' { $form.ClientSize = New-Object Drawing.Size((S 1100), (S 760)); Update-Layout }
    Test-Step 'sample values' {
        $t0 = (Get-Date).AddMinutes(-40)
        for ($i = 0; $i -lt 400; $i++) {
            $loss = ($i -ge 200 -and $i -lt 206)
            $s = [pscustomobject]@{ Time = $t0.AddSeconds(2 * $i); Net = '5G+4G'; Band = 'B3+n78'; Rsrp5 = (-90.0 + ($i % 7)); Sinr5 = (12.0 + ($i % 5)); Rsrp4 = -95.0; Sinr4 = 8.0
                                    Ping = $(if ($loss) { $null } else { 30.0 + ($i % 9) }); Loss = $loss; Down = 3.2; Up = 0.4; RouterOk = (-not $loss) }
            Process-Sample $s
        }
        if ($Events.Count -lt 1) { throw 'no outage detected in the sample data' }
    }
    Test-Step 'tiles and lists' { Update-Tiles; Update-Lists }
    Test-Step 'charts' { for ($i = 0; $i -lt $Ranges.Count; $i++) { (Render-Chart 900 520 $i $false).Dispose(); (Render-Chart 900 520 $i $true).Dispose() } }
    Test-Step 'spots' {
        foreach ($nm in @('Living room window', 'Kitchen', 'Bedroom')) {
            $Places.Add([pscustomobject]@{ Name = $nm; Time = (Get-Date); Sc5 = (50.0 + $Places.Count * 12); Sc4 = 55.0; Sinr5 = 12.0; Rsrp5 = -92.0; Sinr4 = 9.0; Rsrp4 = -95.0
                                           Ping = 35.0; Loss = 0; N = 25; Down = (30.0 + $Places.Count * 8); Up = 6.5 })
        }
        Build-Cards; Update-FinderUi
    }
    Test-Step 'speed test display' {
        $ui.LastSpeed = @{ Time = (Get-Date); Down = 48.2; Up = 9.1; Ping = 31.0; Jitter = 3.2; Loss = 0.0; PingDown = 95.0; PingUp = 120.0; Dns = 24.0; MB = 140.0; Error = ''; ServerDown = 'Test'; ServerUp = 'Test'; DownMin = 31.5; DownMax = 61.0; UpMin = 4.2; UpMax = 12.8; PingMin = 22.0; PingMax = 48.0; Rounds = 3; Dur = 120; Sent = 130; Lost = 1 }
        Update-SpeedUi
        if ((Get-BloatGrade $ui.LastSpeed) -ne 'C') { throw 'bufferbloat grade wrong' }
        $SpeedHist.Add((New-SpeedObj (Get-Date) 'manual' '' 48.2 9.1 31.0 3.2 0.0 95.0 120.0 24.0 140.0 'C'))
    }
    Test-Step 'start page with result' { $ui.HomeActive = $true; $ui.HomeShowResult = $true; Update-Home; if ($homeView.Mode -ne 2) { throw 'start page did not show the result' }; $ui.HomeShowResult = $false; Update-Home }
    Test-Step 'system information' { $lvx = New-Object Windows.Forms.ListView; [void]$lvx.Columns.Add('a'); [void]$lvx.Columns.Add('b'); Fill-SystemInfo $lvx; if ($lvx.Items.Count -lt 5) { throw 'too few system values' }; [void](Get-ListText $lvx) }
    Test-Step 'daily profile' {
        $pd = Get-ProfileData
        $pd.Samples = 10
        $pd.Hours[19].Sig = 35.0; $pd.Hours[3].Sig = 80.0; $pd.Hours[19].Ping = 140.0; $pd.Hours[19].Loss = 1.5; $pd.Hours[19].Down = 20.0; $pd.Speed = 1
        (Render-Profile 900 560 $pd).Dispose()
        [void](Profile-Summary $pd)
    }
    Test-Step 'floor plan heatmap' {
        $plan.Loaded = $true
        $plan.Pts['Living room window'] = @(0.2, 0.3); $plan.Pts['Kitchen'] = @(0.7, 0.4); $plan.Pts['Bedroom'] = @(0.5, 0.8)
        for ($mi = 0; $mi -lt $PlanMetrics.Count; $mi++) { (Render-Plan 800 500 $mi $true).Dispose() }
    }
    Test-Step 'country texts' {
        $keep = $cfg.Country
        foreach ($co in $Countries) { $cfg.Country = $co.Code; [void](Get-CountryText) }
        $cfg.Country = $keep
    }
    Test-Step 'cell info bands' { if (-not (Band-Info 'n78')) { throw 'band table' } }
    Test-Step 'tester report' { [void](Build-TesterReport) }
    Test-Step 'PDF report' {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('signalfinder-selftest-' + [guid]::NewGuid().ToString('N') + '.pdf')
        Build-Report $tmp
        $head = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($tmp), 0, 8)
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        if (-not $head.StartsWith('%PDF-1.4')) { throw 'not a PDF' }
    }
    Test-Step 'translations complete' {
        $en = Read-LangFile (Join-Path $LangDir 'en.lang')
        foreach ($lg in $Languages) {
            $h = Read-LangFile (Join-Path $LangDir ($lg.Code + '.lang'))
            $miss = @($en.Keys | Where-Object { -not $h.ContainsKey($_) -and -not $_.StartsWith('@') })
            if ($miss.Count) { Write-Host ('      ' + $lg.Code + ': ' + $miss.Count + ' texts missing (English is used): ' + (($miss | Select-Object -First 5) -join ', ')) }
        }
    }
    $form.Dispose()
    if ($fails.Count) { Write-Host ''; Write-Host ('SELF TEST FAILED: ' + ($fails -join ', ')); exit 1 }
    Write-Host ''; Write-Host 'SELF TEST PASSED'
    exit 0
}

# ------------------------------------------------------------------ start

# first start: welcome assistant (language, country, router, tariff) - shown after the start animation, inside the program
# first start: no dialog any more - the start page shows a hint ("set up briefly"), a click on it opens the setup
function Run-FirstStart {
    if ($cfg.Setup -eq '1') { return }
    if ($Check) { Run-Setup; return }
    Update-Home
    if ($cfg.Speak -eq '1' -or (Use-Reader)) { try { Say (T 'home.setup.notice.say') } catch { } }
}
function Run-Setup {
    $first = Show-Settings $true
    if ($first -eq 'restart') { $ui.Restart = $true; $ui.ForceClose = $true; $form.Close(); return }
    $idx = Get-ModelIdx $cfg.RouterModel
    if ($idx -ne $cmbModel.SelectedIndex) { $cmbModel.SelectedIndex = $idx }
    $txtIp.Text = $cfg.RouterIp; $sync.RouterIp = $cfg.RouterIp; $sync.RouterType = $RouterModels[$cmbModel.SelectedIndex].Type
    $numTarif.Value = [decimal][math]::Round((Tarif-Down))
    Apply-Settings; Update-Home
}

$rs = [runspacefactory]::CreateRunspace()
$rs.Open()
$rs.SessionStateProxy.SetVariable('sync', $sync)
$psw = [powershell]::Create()
$psw.Runspace = $rs
[void]$psw.AddScript([IO.File]::ReadAllText((Join-Path $ScriptDir 'FritzReadOnly.ps1'))).AddStatement().AddScript([IO.File]::ReadAllText((Join-Path $ScriptDir 'RouterUpnp.ps1'))).AddStatement().AddScript($collector.ToString())
$async = $psw.BeginInvoke()

$form.Add_FormClosing({
    # a running speed test is not ended by accident (e.g. the X at the top)
    if ($sync.SpeedRunning -and -not $ui.ForceClose) {
        $a = (Show-Msg @((T 'close.running.q'), $AppTitle, 'YesNo', 'Question'))
        if ($a -ne [Windows.Forms.DialogResult]::Yes) { $_.Cancel = $true; return }
    }
    $ui.Quitting=$true
    if($ui.Splash -and -not $ui.Splash.IsDisposed){$ui.Splash.Dispose()}
    if($ui.Compact -and -not $ui.Compact.IsDisposed){$ui.Compact.Close()}
    if($homeTimer){$homeTimer.Stop()}
    $timer.Stop()
    Set-Awake $false
    $sync.SpeedCancel = $true
    $sync.Running = $false
    Flush-Minute
    Flush-Pending
    if ($ui.Tray) { try { $ui.Tray.Visible = $false; $ui.Tray.Dispose() } catch { } }
    try { [void]$async.AsyncWaitHandle.WaitOne(4000) } catch { }
    try { $psw.Dispose(); $rs.Close() } catch { }
})
# start animation: lies over the window from the very first moment (no extra window); it starts moving once the data is loaded
$ui.Splash = $null
if ($GlutOk -and -not $NoSplash -and -not $Check -and -not $SelfTest -and $cfg.Splash -ne '0') {
    try {
        # the animation lives INSIDE the start page (a control that is certainly visible); navigation bar and
        # question line are hidden meanwhile, so the start page and with it the animation fill the whole window
        $ov = New-Object PINGdBmUI.SplashOverlay; $ov.Version = 'v' + $AppVersion; $ov.Dock = 'Fill'; $ov.LoadingText = T 'splash.loading'
        $homeView.Controls.Add($ov); $ui.Splash = $ov
        $nav.Visible = $false; $askBar.Visible = $false
        $ov.Add_Finished({
            $err = [string]$this.LastError
            $ui.Splash = $null; $this.Visible = $false; $homeView.Controls.Remove($this); $this.Dispose()
            $homeView.StartFadeIn(0.45); $nav.StartFadeIn(0.45)
            $nav.Visible = $true; $askBar.Visible = $true; $homeView.Invalidate(); [void]$homeView.Focus()
            $timer.Start(); $homeTimer.Start()
            if ($err) { try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'start-errors.txt'), ((Get-Date).ToString('s') + '  start animation: ' + $err + ' (' + $AppVersion + ')' + "`r`n"), [Text.Encoding]::UTF8) } catch { } }
            Write-StartTimes
            Run-FirstStart
        })
    } catch { $ui.Splash = $null }
}
# one line per start in measurements\start-times.txt: milliseconds since PowerShell began the script (and before: time in the .exe launcher)
function Write-StartTimes {
    if ($ui.StartWritten) { return }; $ui.StartWritten = $true
    try {
        Mark-Start 'ready'
        $pre = ''; if ($LaunchTicks -gt 0) { $pre = ' launch-to-script=' + [int](([datetime]::UtcNow.Ticks - $LaunchTicks) / 10000 - $StartClock.ElapsedMilliseconds) }
        [IO.File]::AppendAllText((Join-Path $ui.LogDir 'start-times.txt'), ((Get-Date).ToString('s') + ' ' + $AppVersion + $pre + ' ' + ($StartMarks -join ' ') + "`r`n"), [Text.Encoding]::UTF8)
    } catch { }
}
$form.Add_Shown({
    Mark-Start 'shown'
    try { Register-IncidentHotKey } catch { }
    try { Update-Layout } catch { }
    # the start animation begins right away; loading the history runs in its first moments (saves the waiting time)
    if ($ui.Splash) { $ui.Splash.Refresh(); $ui.Splash.Start() }
    $lblStatus.Text = T 'st.loading'
    $form.Refresh()
    $n = 0
    try { $n = Load-History } catch { }
    try { Load-Places } catch { }
    try { Load-SpeedTests } catch { }
    if ($SpeedHist.Count -gt 0) { $ui.LastSpeed = $SpeedHist[$SpeedHist.Count - 1] }
    Build-Cards
    if ($n -gt 0) { $Markers.Add([pscustomobject]@{ Time = (Get-Date); Name = (T 'chart.start') }) }
    Set-Awake $chkAwake.Checked
    Init-Tray
    Update-AutoSchedule
    Update-Lists
    Update-SpeedUi
    Draw-Chart
    # while the start animation runs, the other timers wait (smooth animation); measuring continues in the background
    if (-not $ui.Splash) { $timer.Start() }
    Set-ThemeTree $dash
    if ($GlutOk) { Set-NavPage 0; Update-NavStatus; if (-not $ui.Splash) { $homeTimer.Start() } } else { $dash.Visible = $true; Update-Layout }
    if ($Check) { Show-Check; Run-FirstStart; return }
    Mark-Start 'loaded'
    if ($ui.Splash) {
        # at the end the animation fades into the page background, then navigation and start page appear
        [void]$ui.Splash.Focus()
    } else { Write-StartTimes; Run-FirstStart }
})
# safety net: an error in a button or timer is written to measurements\problem-reports.txt and shown once – the program keeps running
try {
    [Windows.Forms.Application]::add_ThreadException({
        param($snd, $ev)
        try {
            $ex = $ev.Exception; $line = ''; $where = ''
            try { if ($ex.ErrorRecord) { $line = [string]$ex.ErrorRecord.InvocationInfo.ScriptLineNumber } } catch { }
            # without a script line: name the place in the program (first entry of the call list), so the cause can be found
            try { if (-not $line) { $fr = @(([string]$ex.StackTrace) -split "`r?`n" | Where-Object { $_.Trim() })[0]; if ($fr) { $where = ($fr.Trim() -replace '^(at|bei)\s+', '' -replace '\(.*$', '') } } } catch { }
            try { if (-not $line -and $ex.ErrorRecord -and $ex.ErrorRecord.ScriptStackTrace) { $where = (@(([string]$ex.ErrorRecord.ScriptStackTrace) -split "`r?`n")[0]) } } catch { }
            try { [IO.File]::AppendAllText((Join-Path $ui.LogDir 'problem-reports.txt'), "==== $((Get-Date).ToString($TimeFmt))  error: $($ex.Message) (line $line) $where`r`n$($ex.ToString())`r`n", [Text.Encoding]::UTF8) } catch { }
            if (-not $ui.ErrShownAt -or ((Get-Date) - $ui.ErrShownAt).TotalSeconds -gt 15) {
                $ui.ErrShownAt = Get-Date
                $m = TF 'err.tool' $ex.Message; if ($line) { $m += '  (' + (T 'err.line') + ' ' + $line + ')' } elseif ($where) { $m += "`n(" + $where + ')' }
                [void](Show-Msg @($m, $AppTitle, 'OK', 'Warning'))
            }
        } catch { }
    })
} catch { }
Mark-Start 'pre-show'
[void]$form.ShowDialog()
if ($ui.Restart) { Restart-App }

} catch {
    $msg = $_.Exception.Message
    $line = $_.InvocationInfo.ScriptLineNumber
    if ($SelfTest) { Write-Host ('SELF TEST CRASHED: ' + $msg + ' (line ' + $line + ')'); exit 2 }
    try { [System.Windows.Forms.MessageBox]::Show("PINGdBm could not start:`n`n$msg`n`nLine: $line", 'PINGdBm', 'OK', 'Error') | Out-Null }
    catch { Write-Host $_; Read-Host 'Press Enter to exit' }
}
