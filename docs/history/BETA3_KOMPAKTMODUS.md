> Historischer Beta-3-Bericht. Aktueller Stand: BETA4_AENDERUNGEN_UND_OFFENE_PUNKTE.md.

# PINGdBm 2.3 Beta 3 – Kompaktmodus

Stand: 04.12.2026. Vollständiges Paket, basierend auf Beta 2.

## Bedienung

1. Gesamtes ZIP in einen neuen Ordner entpacken; bisherige Version behalten.
2. START_HIER_PINGdBm.bat im obersten Ordner starten.
3. Im Hauptfenster den eigenen Knopf **Kompaktmodus** wählen. Er ist nicht mehr
   im Werkzeuge-Menü versteckt. Die kleine Fenstergröße bleibt 370 × 156
   logische Pixel, angepasst an die vorhandene Skalierung.
4. **Live / Ergebnis** oben im kleinen Fenster anklicken: Ansicht wechseln,
   drei Wertefelder bestimmen, PC-Netzwerkadapter und Speedtest-Dauer wählen.
5. Alternativ eine Zahl oder ihre Beschriftung anklicken: dieses Wertefeld
   beispielsweise auf Download Min, Ø oder Max, Jitter, Paketverlust,
   Ping unter Download-/Uploadlast, Testverbrauch oder 4G-/5G-Signal umstellen.
6. Der breite Knopf startet den Speedtest mit der eingestellten Dauer und dem
   angezeigten Datenbudget. Während des Tests dient er zum Abbrechen. Es wird
   dafür kein zusätzliches Speedtest-Fenster geöffnet. Nach Ende eines hier
   gestarteten Tests wechselt die Anzeige automatisch zu dessen Ergebnis.
7. **Öffnen** oder Klick auf Logo/Name stellt die Hauptansicht wieder her.
   Auch Schließen des kleinen Fensters führt zurück. Der Messprozess läuft weiter.

Ausgewählte Wertefelder, Ansicht, Adapter und Immer-vorne-Einstellung werden
in settings.ini neben dem Programm gespeichert. Es wird nichts installiert.
Alle Änderungen werden wieder als vollständiges ZIP geliefert.

## Bedeutung der Daten

**Live ohne aktiven Speedtest:** Die aktuelle PC-Übertragungsrate wird etwa
jede Sekunde passiv aus Bytezählern der aktiven LAN-/WLAN-Netzwerkadapter
berechnet. Das erzeugt selbst keinen Testverkehr. Das erste Ablesepaar braucht
etwa eine Sekunde; vorher steht ein Strich statt eines erfundenen Nullwerts.
Die Rate umfasst auch lokale Dateiübertragungen und andere Anwendungen.
Sie ist keine Aussage über die maximal mögliche Internetgeschwindigkeit.

Standard ist die Summe aktiver LAN-/WLAN-Adapter. Bei mehreren oder virtuellen
Adaptern einen einzelnen Adapter wählen: sonst können weitergeleitete Daten
in mehr als einem Zähler auftreten. Die Adapterauswahl betrifft diese passive
Anzeige; sie bindet den Speedtest nicht an einen bestimmten Netzwerkweg.
PC-Adapterwerte können vom gesamten Router-Datenverkehr abweichen, weil
andere Geräte nicht zu diesem PC gehören. Falls die PC-Zähler nicht verfügbar
sind, können frische vorhandene Routerraten einspringen; die Quelle ist benannt.
PPP-/Tunneladapter werden nicht zusätzlich zur LAN-/WLAN-Summe gezählt.

**Live während des Speedtests:** Down/Up zeigt die echte momentane Rate der
jeweils aktiven Testphase. Upload-Livewerte sind vorläufige Sendezähler;
Endergebnisse beruhen weiterhin auf bestätigten Anfragen. Min/Ø/Max ist nur
für tatsächlich vorhandene Testintervalle verfügbar. Ping und Funksignale
in der Live-Ansicht kommen aus der Verbindungsüberwachung. Nicht gemessene
oder veraltete Werte bleiben leer, statt alte Ergebnisse als Livewerte auszugeben.

**Ergebnis:** Werte stammen aus dem ausgewählten letzten bzw. gerade beendeten
Test, einschließlich dessen Ping, Jitter und Statistik. Uhrzeit und Quelle
stehen in der Statuszeile; Funkwerte werden nicht aus einer anderen Zeit
hineingemischt. Abbruch, Datenlimit und Teilergebnisse sind gekennzeichnet.
Verfügbare Werte hängen von Router und Messphase ab; ein Strich ist kein Nullwert.

Vor Start stehen Dauer und Nutzdatenbudget auf dem Startknopf. Das Datenlimit
ändert man weiterhin in den Einstellungen der Hauptansicht. Zusätzlicher
Protokollverkehr kann beim Anbieter zählen; das Nutzdatenbudget ist kein
exaktes Limit für dessen Abrechnung. Die bestehende Messroutine und ihre
Datenlimits wurden in dieser Etappe nicht neu gestaltet.

## Tatsächlich geprüft

- 64 gezielte automatisierte Logikprüfungen erfolgreich (PowerShell 7.4.6,
  Linux). Vollständiges Ergebnis: tools/INTERVAL_TEST_RESULT.txt.
- Darunter die bisherigen Statistik-/Worker-Startprüfungen, neue Rate aus
  Bytes/Zeit, Adapterwahl, echter Leerlaufwert 0, Zählerrücksetzung,
  veraltete Daten, Trennung von Live und Ergebnis, Objekt-/Hash-Ergebnisse,
  Min/Ø/Max, Abbruch-/Limitstatus, direkter Kompaktstart, automatischer
  Wechsel zum Ergebnis und Auswahllogik. Fenster-Steuerelemente wurden
  für die Aktualisierungslogik durch Testobjekte ersetzt.
- Alle PowerShell-Dateien syntaktisch geprüft, UTF-8-BOM geprüft.
- 16 Sprachdateien mit je 505 Schlüsseln geprüft; neue Texte sind Deutsch
  bzw. Englisch als Rückfall. Keine Behauptung vollständiger Übersetzung.
- Vollständigkeit des ZIP und unveränderte Beta-2-Ausgangskopie geprüft.

## Noch nicht tatsächlich geprüft / bewusst zurückgestellt

- Keine Windows-Oberfläche hier ausgeführt: Darstellung, Klicks, Fokus,
  Skalierung und echte Windows-Adapterzähler brauchen einen Windows-11-Test.
  Der lokale Linux-Host verweigert das Auflisten der Netzwerkadapter;
  der neue Leser behandelt dies ohne Absturz. Rechenlogik und Umgang mit
  fehlenden Zählern sind getestet, echte Windows-Übertragungsraten hier nicht.
- Die HTTP-Engine wurde in dieser Etappe nicht verändert; deren lokaler
  Integrationstest aus Beta 2 wird nicht als neu durchgeführter Test ausgegeben.
- Langsamer Programmstart bleibt wie besprochen für später.
- Die vollständige Integration der großen Speedtest-Anzeige in das Hauptfenster
  ist weiterhin offen. Der neue Kompaktstart selbst öffnet kein Zusatzfenster.
- Projektverwaltung bleibt zurückgestellt. Keine neuen Hardwaremodule.
- Keine offizielle Zertifizierung oder Genauigkeitsgarantie gegenüber fremden
  Messanbietern. Die übrigen offenen Aufgaben stehen im Beta-2-Zwischenstand.

Nächster sinnvoller Schritt: diese Version unter Windows 11 kurz mit und ohne
Router-API prüfen, dann den großen Speedtest ins Hauptfenster integrieren.
