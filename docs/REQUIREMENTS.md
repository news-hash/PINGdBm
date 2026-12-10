# Mindestanforderungen / Minimum requirements

## Computer

| | Minimum | Hinweis |
|---|---|---|
| Betriebssystem | Windows 10 Version 1809 oder neuer, Windows 11 (auch ARM) | Windows 7/8.1 nicht getestet |
| PowerShell | Windows PowerShell 5.1 | bei Windows 10/11 eingebaut; PowerShell 7 wird **nicht** benötigt |
| .NET Framework | 4.7.2 oder neuer | bei Windows 10/11 eingebaut |
| Bildschirm | 1280 × 720 | hohe DPI-Skalierung wird unterstützt |
| Verbindung | WLAN oder LAN-Kabel zum Router | |
| Rechte | normaler Benutzer | **keine** Administratorrechte nötig |

Nicht unterstützt: macOS, Linux, Android, iOS. Firmen-PCs mit gesperrten PowerShell-Skripten (AppLocker, Constrained Language Mode) funktionieren meist nicht.

## USB-Stick / SSD

- Mindestens 50 MB frei. Aufzeichnung: ca. 5–10 MB pro Tag Dauerbetrieb.
- Dateisystem exFAT, NTFS oder FAT32; muss einen Laufwerksbuchstaben haben.
- Wird der Stick kurz abgezogen, puffert das Programm die Werte und schreibt sie nach.

## Router

- **Voller Funktionsumfang:** Huawei-Router mit HiLink-Weboberfläche (meist `192.168.8.1`), z. B. 5G CPE 5s (H153-381), 5G CPE Pro, B311, B535, B618, B818, E5xxx, E3372h.
- **Alle anderen Router:** Ping, Ausfälle, Speedtest, Tagesprofil, Grundriss, PDF.

## Netzwerkverbindungen des Programms

| Ziel | Zweck |
|---|---|
| Router (lokal) | Signalwerte, SIM-Status, Neustart |
| 1.1.1.1, 8.8.8.8 | Ping |
| speed.cloudflare.com, speedtest.tele2.net, proof.ovh.net, fsn1-speed.hetzner.com, hel1-speed.hetzner.com, speedtest.*.leaseweb.net | Speedtest |
| www.msftconnecttest.com, zufällige `*.example.com` | Problem-Check, DNS-Zeit |

Keine anderen Verbindungen, keine Telemetrie, keine Update-Abfrage.

## Datenverbrauch

| Aktion | Verbrauch |
|---|---|
| Live-Anzeige, Ping | wenige KB pro Stunde |
| Speedtest | bis zum eingestellten Limit (Standard 300 MB, verteilt auf alle Runden) |
| Schnelltest (Auto-Messung) | max. 30 MB |
| Platzmessung | ca. 20–80 MB je nach Geschwindigkeit |
