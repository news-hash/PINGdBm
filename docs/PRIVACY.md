# Datenschutz / Privacy

**Kurz:** PINGdBm läuft vollständig lokal. Es gibt keinen Server des Projekts, keine Konten, keine Werbung und keine Telemetrie. Die Entwickler erhalten keinerlei Daten.

## Welche Daten entstehen – und wo liegen sie?

Alles liegt **im Programmordner** (z. B. auf dem USB-Stick), nichts auf dem PC:

| Datei / Ordner | Inhalt |
|---|---|
| `settings.ini` | Sprache, Land, Router-IP, Tarif, Optionen; das Router-Passwort nur bei »Merken« – dann mit Windows DPAPI verschlüsselt (nur derselbe Windows-Benutzer auf demselben PC kann es lesen) |
| `measurements/signal_*.csv` | Messwerte alle 2 Sekunden (Signal, Ping, Datenrate) |
| `measurements/minutes_*.csv` | Minutenmittel für das Tagesprofil |
| `measurements/places.csv`, `speedtests.csv` | Platzmessungen und Speedtests |
| `measurements/floorplan/` | dein Grundriss-Bild und die gesetzten Punkte |
| `measurements/reports/` | erzeugte PDF-Berichte |
| `measurements/problem-reports.txt` | Ergebnisse des Problem-Checks |

**Löschen:** Ordner `measurements` und Datei `settings.ini` löschen – fertig.

## Verbindungen nach außen

Für Ping und Speedtest verbindet sich das Programm mit den in [REQUIREMENTS.md](REQUIREMENTS.md) genannten Servern (Cloudflare, Tele2, OVH, Hetzner, Leaseweb). Wie bei jedem Webseitenaufruf sehen diese Server deine öffentliche IP-Adresse. Es werden keine weiteren Daten übertragen. Für deren Verarbeitung gelten die Datenschutzerklärungen der jeweiligen Betreiber.

Bewusst **nicht** verwendet: Messdienste, die Ergebnisse samt IP-Adresse veröffentlichen.

## Fragezeile (Google-Suche im KI-Modus)

Nur wenn du unten im Fenster eine Frage eintippst und auf »Fragen« klickst, öffnet PINGdBm deinen Browser mit der Google-Suche im KI-Modus. Vorher zeigt ein Fenster **jeden einzelnen Wert**, der mitgeschickt werden könnte, und du wählst: mit Messwerten fragen, nur die Frage senden oder abbrechen.

Mitgeschickt werden können nur technische Werte: Programmversion, Windows-Version, gewähltes Routermodell bzw. Anschlussart, WLAN oder LAN-Kabel, Name des Mobilfunknetzes, Netz und Band, Empfangsstärke und -qualität (RSRP/SINR), aktueller Ping, letzter Speedtest, Tarif laut Einstellung und die Anzahl der Störungen der letzten 24 Stunden.

**Nie** mitgeschickt: Namen, Ortsnamen deiner Plätze, IP-Adressen, Zell-ID/PCI/TAC, IMEI/IMSI/ICCID, MAC-Adressen, WLAN-Namen, Standort, Uhrzeiten. Fragen, die eine E-Mail-Adresse oder eine lange Ziffernfolge (z. B. Telefon- oder Kundennummer) enthalten, sendet das Programm nicht. Die Anfrage geht direkt aus deinem Browser an Google; es gilt die Datenschutzerklärung von Google. Wie bei jeder Suche sieht Google deine öffentliche IP-Adresse.

## PC-Werkzeuge (Festplatten-Check, Speicher-Analyse, Datenverkehr)

Alle drei laufen nur lokal und senden nichts. Die Speicher-Analyse liest Dateinamen, Größen und Datum (für doppelte Dateien zusätzlich den Inhalt gleich großer Dateien, um Prüfsummen zu bilden) und speichert die Ergebnisse nicht. Der Festplatten-Check schreibt mit Administratorrechten kurz eine Datei `cache/disk-health.json` in den Programmordner und löscht sie sofort wieder. Der Datenverkehr liest Windows-Zähler, die Liste der Verbindungen und die digitalen Signaturen der Programme; nichts davon verlässt den PC.

## Standortbezogene Daten

Die Zellinfo (Zell-ID, PCI, TAC) kann grob verraten, wo du wohnst. Sie bleibt im Programm. Der **Tester-Bericht** für GitHub enthält sie absichtlich nicht – ebenso keine IMEI, Telefonnummer, Seriennummer, WLAN-Namen oder öffentliche IP-Adresse. Du siehst den Bericht vollständig, bevor du ihn veröffentlichst.

## Auf GitHub

Wenn du ein Issue erstellst, ist es öffentlich und mit deinem GitHub-Konto verknüpft. Dafür gilt die [GitHub-Datenschutzerklärung](https://docs.github.com/de/site-policy/privacy-policies/github-general-privacy-statement).

## Brauche ich als Projektbetreiber eine Datenschutzerklärung oder ein Impressum?

*(Hinweis für Forks; keine Rechtsberatung.)* Das Programm selbst verarbeitet keine Daten auf Servern des Betreibers – diese Seite dient der Transparenz. Ein Impressum nach § 5 DDG verlangt das deutsche Recht nur für geschäftsmäßige Angebote; ein privates, nicht-kommerzielles Open-Source-Repository ohne Werbung, Spenden-Shop o. Ä. fällt in der Regel nicht darunter. Wer das Projekt kommerziell anbietet oder eine eigene Website dafür betreibt, sollte das prüfen lassen.

---

**English:** Everything stays in the program folder. No accounts, no telemetry, nothing is sent to the developers. Speed test servers see your public IP address like any website. Delete the `measurements` folder and `settings.ini` to remove all data. The GitHub test report contains no IMEI, phone number, cell ID, Wi-Fi name or public IP.

## Ansagen / Announcements

Ansagen sprechen entweder die in Windows eingebaute Stimme (läuft vollständig auf dem Computer) oder dein Bildschirmleser. Es wird dafür nichts gesendet oder installiert.
Announcements use either the voice built into Windows (runs fully on the computer) or your screen reader. Nothing is sent or installed for this.
