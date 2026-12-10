# Sicherheit / Security

PINGdBm ist portabel und schreibt nur in seinen eigenen Ordner. Es installiert nichts, ändert keine Registry, sendet keine Telemetrie.
Wohin es sich verbindet, steht in [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) und [docs/PRIVACY.md](docs/PRIVACY.md).

**Sicherheitslücke gefunden?** Bitte nicht als öffentliches Issue, sondern über *Security → Report a vulnerability* in diesem Repository (privat).

**Found a vulnerability?** Please do not open a public issue; use *Security → Report a vulnerability* in this repository (private).

## Warum warnt Windows / ein Virenscanner vor PINGdBm.exe?

`PINGdBm.exe` ist ein kleiner Starter: Er entpackt die Programmdateien in den Ordner `PINGdBm-App` neben der .exe und startet sie mit der PowerShell von Windows. Dieses Muster nutzen leider auch Schadprogramme, und die .exe ist nicht mit einem kostenpflichtigen Zertifikat signiert. Deshalb kann SmartScreen („Der Computer wurde durch Windows geschützt“) oder ein Virenscanner warnen.

- Der komplette Quelltext des Starters ist [launcher/PINGdBmLauncher.cs](launcher/PINGdBmLauncher.cs) (unter 120 Zeilen).
- Jede Release-Datei wird von GitHub Actions aus genau diesem Quelltext gebaut; die Prüfsummen stehen in `SHA256SUMS.txt`.
- Wer der .exe nicht traut, nimmt die **portable ZIP** und startet `Start-PINGdBm.bat` – das ist dasselbe Programm, offen lesbar.
