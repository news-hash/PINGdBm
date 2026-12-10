# Testen helfen / Help testing

PINGdBm wurde mit einem Huawei 5G CPE 5s (H153-381) in Deutschland entwickelt. Damit es mit anderen Routern und in anderen Ländern zuverlässig läuft, brauchen wir Rückmeldungen.

## So geht's (5 Minuten)

1. Programm starten, mit dem Router verbinden, ein paar Minuten laufen lassen.
2. Einmal **Speedtest** und einmal **Problem-Check** ausführen.
3. **Werkzeuge → Tester-Bericht für GitHub** öffnen. Den Text lesen – er enthält keine IMEI, Telefonnummer, Zell-ID, WLAN-Namen oder öffentliche IP.
4. »Auf GitHub melden …« öffnet das Formular *Router-Test*. Bericht einfügen, kurz beschreiben, was ging und was nicht. Absenden.

Ein GitHub-Konto (kostenlos) ist dafür nötig.

## Besonders gesucht

- Huawei 5G CPE Pro / Pro 2 / CPE 5, B311, B535, B618, B818, E3372h, E5xxx
- **ZTE (MC801A, MC888, MF289F …) und Netgear Nighthawk (M1–M6): Signalwerte sind Beta** – kommen Werte an? Mit oder ohne Passwort?
- Andere Länder als Deutschland (stimmen Behörde und Messtool?)
- Sprachen mit anderer Schrift (Chinesisch, Japanisch): Wird alles lesbar angezeigt?
- Windows auf ARM, hohe DPI-Skalierung (150 %, 200 %)

## Automatischer Selbsttest

`Run-SelfTest.bat` baut alle Fenster, Grafiken und einen PDF-Bericht mit Beispieldaten und meldet OK/FAIL je Teil. Derselbe Test läuft bei jeder Änderung automatisch auf GitHub (Actions, Windows-Server).

---

**English:** Run the program with your router for a few minutes, do one speed test and one problem check, then open *Tools → Test report for GitHub*, review the text and submit it via the *Router test* issue form. Wanted: other Huawei models, other countries, non-Latin scripts, ARM and high-DPI setups.
