# Mitmachen / Contributing

Danke, dass du helfen willst! Am wertvollsten sind:

1. **Router-Tests** – siehe [docs/TESTING.md](docs/TESTING.md)
2. **Übersetzungen** – siehe [docs/TRANSLATING.md](docs/TRANSLATING.md)
3. **Länderdaten** – Behörde oder Messtool falsch/fehlt? `data/countries.csv` anpassen (Spalten: `code;regulator;regulator_url;tool;tool_url;flags`) und die Quelle im Pull Request nennen. Nur offizielle Seiten von Behörden.

## Regeln für Code

- Nur Windows PowerShell 5.1 + .NET Framework, **keine** externen oder kostenpflichtigen Abhängigkeiten.
- Portabel: nichts außerhalb des Programmordners schreiben, nichts installieren, keine Registry.
- Keine Telemetrie, keine neuen Server ohne Eintrag in `docs/REQUIREMENTS.md` und `docs/PRIVACY.md`.
- Texte nie fest im Code – immer `T 'schluessel'` und Eintrag in **allen** `lang/*.lang` (mindestens `de` und `en`; andere fallen auf Englisch zurück).
- `PINGdBm.ps1` als **UTF-8 mit BOM** und CRLF speichern (PowerShell 5.1 braucht das BOM).
- Keine typografischen Anführungszeichen („“) im Code.
- Vor dem Pull Request: `Run-SelfTest.bat` und `tools\Check-Translations.ps1`. Beides läuft auch automatisch in GitHub Actions.

## Release erstellen (für Maintainer)

1. Version in `PINGdBm.ps1` (`$AppVersion`) und `CHANGELOG.md` erhöhen.
2. Committen, dann ein Tag setzen und hochladen: `git tag v2.4.0` · `git push --tags`.
3. GitHub Actions prüft alles unter Windows, baut `PINGdBm.exe` + portable ZIP + `SHA256SUMS.txt` und legt das Release an (Versionen mit „beta“ als Vorabversion).

Lokal bauen: `powershell -ExecutionPolicy Bypass -File build\Build-Exe.ps1` (Windows) oder `build/build-exe.sh` (Linux/macOS mit Mono). Ergebnis im Ordner `dist`.

## Lizenz deiner Beiträge

PINGdBm steht unter der **PolyForm Noncommercial License 1.0.0** (siehe `LICENSE`): kostenlos für alle nicht-kommerziellen Zwecke, Verkauf nur mit Erlaubnis. Mit einem Pull Request erklärst du dich einverstanden, dass dein Beitrag unter dieser Lizenz Teil von PINGdBm wird und dass Jan Kiaulehn ihn auch unter einer anderen Lizenz verwenden darf (z. B. für eine spätere Lizenzänderung oder eine kommerzielle Einzelerlaubnis). Dein Name bleibt in der Änderungsgeschichte erhalten.
