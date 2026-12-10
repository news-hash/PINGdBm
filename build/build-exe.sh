#!/usr/bin/env bash
# Same as Build-Exe.ps1, for Linux/macOS with Mono (mcs). Result: dist/PINGdBm.exe, dist/PINGdBm-<version>-portable.zip
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
ver="$(grep -oP "\\\$AppVersion\s*=\s*'\K[^']+" "$root/PINGdBm.ps1")"
dist="$root/dist"; stage="$dist/stage/PINGdBm"
rm -rf "$dist"; mkdir -p "$stage"
( cd "$root" && find . -type f \
    -not -path './cache/*' -not -path './measurements/*' -not -path './launcher/*' -not -path './build/*' \
    -not -path './dist/*' -not -path './.git/*' -not -path './.github/*' -not -path './docs/history/*' \
    -not -name 'settings.ini' -not -name 'VERSION' -not -name '.gitignore' -not -name '.gitattributes' -not -name '*_TEST_RESULT.txt' -print0 | while IFS= read -r -d '' f; do mkdir -p "$stage/$(dirname "$f")"; cp "$f" "$stage/$f"; done )
printf '%s' "$ver" > "$stage/VERSION"
# no ready-made display library here: Mono's compiler can pick methods that do not exist in Windows' .NET Framework
# (Build-Exe.ps1 on Windows adds it, compiled with the real csc)
python3 "$root/build/make-payload.py" "$stage" "$dist/payload.bin"
mcs -nologo -optimize+ -target:winexe -platform:anycpu -out:"$dist/PINGdBm.exe" -win32icon:"$root/assets/pingdbm.ico" \
    -resource:"$dist/payload.bin,payload.bin" -r:System.Windows.Forms.dll -r:System.Drawing.dll "$root/launcher/PINGdBmLauncher.cs"
( cd "$dist/stage" && zip -qr -X "$dist/PINGdBm-$ver-portable.zip" PINGdBm )
# setup for a firm installation: carries the portable PINGdBm.exe inside
printf '%s' "$ver" > "$dist/version.txt"
mcs -nologo -optimize+ -target:winexe -platform:anycpu -out:"$dist/PINGdBm-Setup.exe" -win32icon:"$root/assets/pingdbm.ico" \
    -resource:"$dist/PINGdBm.exe,app.exe" -resource:"$dist/version.txt,version" -r:System.Windows.Forms.dll -r:System.Drawing.dll "$root/launcher/PINGdBmSetup.cs"
rm -f "$dist/version.txt"
# download for Windows: two clearly named folders - install firmly, or portable without installation
w="$dist/win/PINGdBm-$ver"; mkdir -p "$w/1 Installieren - fest auf diesem PC" "$w/2 Portabel - USB-Stick ohne Installation"
cp "$dist/PINGdBm-Setup.exe" "$w/1 Installieren - fest auf diesem PC/"
cp "$dist/PINGdBm.exe" "$w/2 Portabel - USB-Stick ohne Installation/"
sed 's/$/\r/' "$root/build/LIES-MICH.txt" > "$w/LIES MICH.txt"
( cd "$dist/win" && zip -qr -X "$dist/PINGdBm-$ver-windows.zip" "PINGdBm-$ver" ); rm -rf "$dist/win"
rm -rf "$dist/stage" "$dist/payload.bin"
( cd "$dist" && sha256sum PINGdBm.exe PINGdBm-Setup.exe "PINGdBm-$ver-portable.zip" "PINGdBm-$ver-windows.zip" > SHA256SUMS.txt )
echo "dist/PINGdBm.exe, dist/PINGdBm-$ver-portable.zip"
