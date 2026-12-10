> Historischer Bericht zur Beta 2. Aktueller Lieferstand: BETA3_KOMPAKTMODUS.md.

# PINGdBm 2.3 Beta 2 – gesicherter Zwischenstand

Stand 04.12.2026. Basis: Beta 1. Diese Etappe enthält Statistik-/Startkorrekturen
und den neu gewünschten Kompaktmodus. Sie ist kein Abschluss der gesamten Überarbeitung.

## Neu implementiert

- Gemeinsames Modul MeasurementMath.ps1: Minimum, zeitgewichteter Durchschnitt
  und Maximum stammen aus denselben Übertragungsintervallen. Auch der Rest am
  Phasenende und echte Nullwerte gehen in alle drei Werte ein. Anlaufzeit wird
  einheitlich behandelt; Rundenergebnisse werden über ihre Intervalle aggregiert.
- Upload-Endstatistik verwendet nur bestätigte Anfragen. Die Verteilung auf einzelne
  Zeitabschnitte bleibt eine Schätzung über die Anfragedauer, keine Paketzeitmessung.
  Bestätigte Upload-Intervalle sind im JSON-Protokoll entsprechend gekennzeichnet.
- Alte inkonsistente Min/Max-Spannen werden beim Laden ausgeblendet und als ältere,
  nicht vergleichbare Statistik markiert. Es werden keine historischen Messwerte
  erfunden und keine Originaldateien nachträglich umgeschrieben.
- Direkter gemeinsamer Startaufruf: Der Start hängt nicht länger von PerformClick
  auf einem Knopf in einem unsichtbaren alten Bereich ab. Ein Startfehler oder
  unerwartet beendeter Messprozess gibt den Zustand für einen neuen Versuch frei.
- Werkzeuge → Kompaktmodus: kleines verschiebbares Fenster mit App-Symbol,
  Download, Upload, Ping, Quelle/Status und optional „Immer vorne“. „Öffnen“,
  Klick auf Logo/Werte oder Schließen des kleinen Fensters stellt die Hauptansicht
  wieder her. Der bestehende Messprozess läuft weiter; das Widget startet keine
  zusätzlichen Speedtests. Das Hauptfenster wird minimiert, nicht beendet.
- Der Kompaktmodus trennt aktuelle Router-Datenraten, einen aktiven Speedtest,
  ein letztes Testergebnis und veraltete Daten ausdrücklich. Ohne Routerdaten ist
  eine ständig aktuelle Datenrate nicht automatisch verfügbar. Die letzte
  Geschwindigkeit wird dann auch als letzter Test und nicht als Livewert bezeichnet.

## Tatsächlich geprüft

- 35 lokale Regressionstests bestanden; Ergebnis unter tools/INTERVAL_TEST_RESULT.txt.
- Getestet: Schlussintervall, unterschiedliche Rundendauern, Nullwerte, ungültige
  Eingaben, bestätigte Upload-Intervalle und Ausblenden inkonsistenter Altstatistik.
- Der Screenshotfall wurde mit passenden künstlichen Daten reproduziert: 1 s mit
  272,6 Mbit/s plus 0,2 s mit 69,8 Mbit/s ergeben 238,8 Mbit/s im Mittel. Minimum
  ist dann 69,8 statt 272,6. Das ist eine Regression, keine Rekonstruktion der
  tatsächlichen historischen Rohdaten des Nutzers.
- Direkter Erststart, zweiter Start, Abbruch, Konflikt mit einer laufenden Raumaufnahme
  und Wiederfreigabe nach einem künstlichen Workerfehler ohne Windows-UI getestet.
- Datenlogik des Kompaktmodus geprüft: aktuelle Daten, veraltete Daten, letzter Test,
  Live-Nullwert und Messpause. Seine sichtbare Windows-Bedienung ist noch ungeprüft.
- Echter lokaler HTTP-Test: Download etwa 8,21 Mbit/s mit drei Intervallen einschließlich
  Restintervall; bestätigter Upload etwa 25,67 Mbit/s. Statistische Konsistenz und
  Upload-Nutzdatenbudget im Test eingehalten. Kein Nachweis der Internetgenauigkeit.
- Alle PowerShell-Dateien syntaktisch und auf UTF-8-BOM geprüft.
- Sprachschlüsselprüfung für 16 Dateien: jeweils 474 Schlüssel, keine fehlenden
  Schlüssel/Platzhalterfehler. Neue Texte sind außerhalb Deutsch teilweise Englisch.
- Windows-GitHub-Action um die neuen Regressionstests ergänzt, hier nicht ausgelöst.

## Nicht als getestet ausgeben

Kein vollständiger Lauf auf echtem Windows 11 / Windows PowerShell 5.1 in dieser
Etappe. Kein echter Routertest, keine unabhängigen Internet-Gegenmessungen und
keine visuelle/Bedienprüfung des Kompaktfensters auf verschiedenen DPI-Stufen.
Der direkte Startfehler wurde im Code beseitigt und in isolierten Aufrufen geprüft;
damit sind andere mögliche Ursachen eines fehlgeschlagenen Teststarts nicht ausgeschlossen.

## Nutzung dieses Zwischenstands

Gesamtes ZIP entpacken; START_HIER_PINGdBm.bat starten. Für den kleinen Modus im
Hauptfenster Werkzeuge → Kompaktmodus auswählen. Standardmäßig liegt er nicht
immer vorne; die Option lässt sich im kleinen Fenster einschalten. Ein Klick
auf Öffnen führt zurück. Keine zusätzliche Installation für das Widget erforderlich.
Vorhandene Messdateien sichern, bevor eine ältere Version durch diese ersetzt wird.

## Weiterhin verbindlich

- Windows-11-Anwendung auf SSD/USB-Stick; kein Umbau zu einer Webseite.
- Einfache und erweiterte Bedienung sollen denselben nachvollziehbaren Messkern nutzen.
- Modulare Trennung von Messkern, Oberfläche und späteren Erweiterungen.
- Haupt-Speedtest soll im eigentlichen Hauptfenster stattfinden. Das separate
  Speedtestfenster ist in diesem begrenzten Zwischenstand NOCH vorhanden;
  seine Ablösung ist die nächste Oberflächenetappe.
- Zeiger darf nur reale Messwerte darstellen; Glättung verändert keine Messdaten.
- Tarife/Anschlussart sollen manuell auswählbar sein, automatische Erkennung
  dient als Hilfe und darf unbekannte Vertragswerte nicht erfinden.
- Datenbudget und Dauer sollen klar einstellbar sein. Wenig Daten und lange
  Volllast sind physikalisch nicht zugleich garantiert. Sparsam wäre: kurze
  Geschwindigkeitsprobe plus längere sparsame Stabilitätsbeobachtung.
- Projektverwaltung bleibt zurückgestellt. Raumvergleich, anklickbare Details,
  verständlicher Problem-Check, Logo und bessere Darstellung bleiben auf der Liste.
- Webseite als optionales Messziel: zunächst Antwortzeit/Erreichbarkeit, keine
  Behauptung einer vollständigen Browser-Ladeanalyse. Noch nicht implementiert.
- Offizieller Nachweis: getrenntes Verfahren in der Originalanwendung; PINGdBm
  besitzt aktuell keinen nachgewiesenen offiziellen Nachweisstatus. Integration
  oder Nutzung öffentlichen Messcodes müsste gesondert geprüft werden.
- Gaming, Messgegenstellen, Antennenvergleich, ESP32 und Zigbee sind spätere
  Erweiterungsentwürfe. Keine Neuheit, Genauigkeit oder Herstellerkompatibilität
  versprechen, die nicht überprüft wurde.

## Nächste kleine Etappe

1. Kurzen Windows-Test dieses Zwischenstands durchführen: Erststart, erneuter
   Start, Abbruch, Wechsel in den Kompaktmodus, weiterlaufende Anzeige, Rückkehr
   und Beenden. Neue Beobachtungen zuerst beheben.
2. Danach Speedtest in das Hauptfenster integrieren, ohne neue Messlogik und
   ohne gleichzeitigen Umbau aller Nebenfunktionen.
3. Anschließend Tarif-/Budgetführung und klarer Phasenablauf, dann Ergebnisdetails.
   Jede Etappe separat sichern und geplante/implementierte/getestete Punkte trennen.
4. Kontingent ist nicht zuverlässig vorhersagbar. Nur relevante Module lesen,
   keine unnötigen Wiederholungen und keine mehrstündige Alles-auf-einmal-Änderung.

Grundlage der älteren Entscheidungen:
[PINGdBm_PROJEKTGEDAECHTNIS_2026-12-04.md](https://chatgpt.com/library?file_id=libfile_71d569351e308191aba239bc37f87ca1&account_id=personal)

Startauftrag für die Fortsetzung:
„Nutze Beta 2 und diesen Zwischenstand. Prüfe zuerst die Windows-Rückmeldung
zu Statistik, direktem Teststart und Kompaktmodus. Hauptfensterintegration folgt
als eigene kleine Etappe. Projektverwaltung bleibt zurückgestellt.“
