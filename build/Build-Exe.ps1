<#
  Builds dist\PINGdBm.exe (one file) and dist\PINGdBm-<version>-portable.zip on Windows.
  Needs nothing extra: it uses the C# compiler of the .NET Framework 4.x that is part of Windows.
  Start:  powershell -ExecutionPolicy Bypass -File build\Build-Exe.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$ver  = ([regex]::Match((Get-Content (Join-Path $root 'PINGdBm.ps1') -Raw), "\`$AppVersion\s*=\s*'([^']+)'")).Groups[1].Value
if (-not $ver) { throw 'Version not found in PINGdBm.ps1' }
$dist = Join-Path $root 'dist'; $stage = Join-Path $dist 'stage'
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null

# program files only: no personal data, no build output
$skipDirs  = @('cache', 'measurements', 'launcher', 'build', 'dist', '.git', '.github', 'docs\history')
$skipFiles = @('settings.ini', 'VERSION', '.gitignore', '.gitattributes', 'tools\HTTP_TEST_RESULT.txt', 'tools\INTERVAL_TEST_RESULT.txt')
Get-ChildItem $root -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($root.Length + 1)
    foreach ($d in $skipDirs) { if ($rel -like "$d\*") { return } }
    if ($skipFiles -contains $rel) { return }
    $dst = Join-Path $stage $rel
    New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
    Copy-Item $_.FullName $dst
}
[IO.File]::WriteAllText((Join-Path $stage 'VERSION'), $ver)

# ready-made display library: the first start of a new version skips the C# compile (same file name that PINGdBm.ps1 computes)
$fw0 = [Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()
$src = [IO.File]::ReadAllText((Join-Path $root 'GlutUI.cs'), [Text.Encoding]::UTF8)
$sha = [Security.Cryptography.SHA256]::Create()
$h = (($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($src + '|' + $PSVersionTable.CLRVersion)) | Select-Object -First 6 | ForEach-Object { $_.ToString('x2') }) -join '')
New-Item -ItemType Directory -Path (Join-Path $stage 'cache') -Force | Out-Null
& (Join-Path $fw0 'csc.exe') /nologo /optimize+ /target:library "/out:$(Join-Path $stage "cache\glutui-$h.dll")" /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:Accessibility.dll (Join-Path $root 'GlutUI.cs')
if ($LASTEXITCODE -ne 0) { throw 'csc (GlutUI) failed' }

# payload.bin: gzip of "PDBM1", number of files, then path + length + bytes per file (VERSION first)
$payload = Join-Path $dist 'payload.bin'
$verItem = Get-Item (Join-Path $stage 'VERSION')
$files = @($verItem) + @(Get-ChildItem $stage -Recurse -File | Where-Object { $_.FullName -ne $verItem.FullName } | Sort-Object FullName)
$fs = [IO.File]::Create($payload); $gz = New-Object IO.Compression.GZipStream($fs, [IO.Compression.CompressionMode]::Compress)
$bw = New-Object IO.BinaryWriter($gz, [Text.Encoding]::UTF8)
$bw.Write('PDBM1'); $bw.Write([int]$files.Count)
foreach ($f in $files) { $data = [IO.File]::ReadAllBytes($f.FullName); $bw.Write($f.FullName.Substring($stage.Length + 1)); $bw.Write([long]$data.Length); $bw.Write($data) }
$bw.Close()
Add-Type -AssemblyName System.IO.Compression.FileSystem

$csc = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
$fw  = [Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()
$exe = Join-Path $dist 'PINGdBm.exe'
& $csc /nologo /optimize+ /target:winexe /platform:anycpu "/out:$exe" "/win32icon:$(Join-Path $root 'assets\pingdbm.ico')" "/resource:$payload,payload.bin" `
    "/r:$(Join-Path $fw 'System.Windows.Forms.dll')" "/r:$(Join-Path $fw 'System.Drawing.dll')" (Join-Path $root 'launcher\PINGdBmLauncher.cs')
if ($LASTEXITCODE -ne 0) { throw 'csc failed' }

# setup for a firm installation (carries the portable PINGdBm.exe inside)
$verTxt = Join-Path $dist 'version.txt'; [IO.File]::WriteAllText($verTxt, $ver)
$setup = Join-Path $dist 'PINGdBm-Setup.exe'
& $csc /nologo /optimize+ /target:winexe /platform:anycpu "/out:$setup" "/win32icon:$(Join-Path $root 'assets\pingdbm.ico')" "/resource:$exe,app.exe" "/resource:$verTxt,version" `
    "/r:$(Join-Path $fw 'System.Windows.Forms.dll')" "/r:$(Join-Path $fw 'System.Drawing.dll')" (Join-Path $root 'launcher\PINGdBmSetup.cs')
if ($LASTEXITCODE -ne 0) { throw 'csc (setup) failed' }
Remove-Item $verTxt
# download for Windows: two clearly named folders - install firmly, or portable without installation
$win = Join-Path $dist 'win'; $w = Join-Path $win "PINGdBm-$ver"
$d1 = Join-Path $w '1 Installieren - fest auf diesem PC'; $d2 = Join-Path $w '2 Portabel - USB-Stick ohne Installation'
New-Item -ItemType Directory -Path $d1, $d2 -Force | Out-Null
Copy-Item $setup $d1; Copy-Item $exe $d2
[IO.File]::WriteAllText((Join-Path $w 'LIES MICH.txt'), ((Get-Content (Join-Path $root 'build\LIES-MICH.txt') -Raw -Encoding UTF8) -replace "`r?`n", "`r`n"), [Text.Encoding]::UTF8)
$winZip = Join-Path $dist ("PINGdBm-$ver-windows.zip")
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($win, $winZip, 'Optimal', $false)
Remove-Item $win -Recurse -Force

# portable zip for people who prefer the open folder
$zip = Join-Path $dist ("PINGdBm-$ver-portable.zip")
$tmp = Join-Path $dist 'zip'; New-Item -ItemType Directory -Path $tmp | Out-Null
Copy-Item $stage (Join-Path $tmp 'PINGdBm') -Recurse
[IO.Compression.ZipFile]::CreateFromDirectory($tmp, $zip, 'Optimal', $false)
Remove-Item $tmp, $stage, $payload -Recurse -Force

Get-FileHash $exe, $setup, $zip, $winZip -Algorithm SHA256 | ForEach-Object { '{0}  {1}' -f $_.Hash.ToLowerInvariant(), (Split-Path $_.Path -Leaf) } | Set-Content (Join-Path $dist 'SHA256SUMS.txt')
Write-Host "Fertig: $exe"
Write-Host "        $zip"
