# Übersetzen / Translating

Alle Texte stehen in `lang/<code>.lang` (UTF-8). Deutsch (`de`) ist das Original, Englisch (`en`) die Rückfallsprache: fehlt ein Schlüssel, erscheint der englische Text.

## Format

```
@name = Deutsch          Name im Sprachmenü
@rtl  = 0                1 = Schrift von rechts nach links (Arabisch)
@font = Segoe UI         optional: Schriftart für diese Sprache
key = Text               \n = neue Zeile, {0} {1} … füllt das Programm aus
```

- Platzhalter `{0}`, `{1}` … müssen erhalten bleiben (Reihenfolge darf sich ändern).
- Keine geschweiften Klammern außer Platzhaltern.
- Ansprache: locker (»du«) wo die Sprache das kennt.

## Bestehende Sprache verbessern

Alle Sprachen außer DE/EN wurden maschinell übersetzt. Muttersprachler: Datei bearbeiten → Pull Request oder Issue »Übersetzung«.

## Neue Sprache

1. `lang/en.lang` kopieren nach `lang/<ISO-639-1>.lang` (z. B. `sv.lang`).
2. `@name` setzen und übersetzen.
3. Prüfen: `powershell -File tools\Check-Translations.ps1` – zeigt fehlende Schlüssel und Platzhalter-Fehler.
4. Pull Request.

Länderspezifischer Hinweistext: Schlüssel `country.note.<land>` (z. B. `country.note.de`) und in `data/countries.csv` das Flag `NOTE` setzen.

---

**English:** Texts live in `lang/<code>.lang`. Copy `en.lang`, translate, keep `{0}` placeholders, run `tools\Check-Translations.ps1`, open a pull request. All languages except German and English are machine-translated – native speakers, please help!
