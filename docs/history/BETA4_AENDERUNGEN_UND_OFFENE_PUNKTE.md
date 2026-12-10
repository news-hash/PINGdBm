# PINGdBm 2.3 Beta 4 – Änderungs- und Prüfbericht

Stand 04.12.2026. Grundlage: vollständige Beta 3. Rückmeldung/Bilder des Nutzers
stammen teilweise von einem früheren Test; die Befunde wurden am aktuellen Code
nachgeprüft. Dies ist ein Entwicklungsstand mit lokal geprüfter Logik, keine
behauptete Windows-/Gerätefreigabe. Frühere Versionen bleiben unverändert.

## Bedienung und umgesetzte Änderungen

- Speedtest im Hauptfenster: Seitenknopf **Speedtest** öffnet eine eingebettete
  Ansicht unterhalb der Verbindungszeile. **Zur Übersicht** schaltet zurück.
  Es wird dabei kein weiteres Messfenster erzeugt. Kompaktmodus bleibt separat
  über seinen eigenen Knopf erreichbar, laufende Tests bleiben gemeinsam.
- Standard: 6 Sekunden Download, 8 Sekunden Upload, dazu kurze Vorbereitung.
  Die Gesamtdauer ist nicht exakt 14 oder 20 Sekunden: Serverwahl, Verbindungen,
  Latenzen, Datenbudget und Fehler beeinflussen sie. Langzeitmessungen sind
  weiterhin ausdrücklich wählbar. Das bisherige 120-Sekunden-Standardprofil
  wird einmal auf das neue Standardprofil umgestellt; spätere eigene Auswahl
  wird gespeichert (SpeedPresetVersion=4).
- Keine Restzeitauffüllung im Standardtest. Nach ausgeschöpftem Phasenbudget
  können verkürzte Tests markiert enden; es folgt keine minutenlange Pingpause.
  Ausdrücklich gewählte Langzeitmessungen können geplante Pingpausen enthalten;
  diese erscheinen als eigene Phase ohne vorgetäuschten Geschwindigkeitswert.
- Echte Live-Daten aus Bytezählern werden ungefähr alle 100 ms veröffentlicht.
  Netzwerk und Betriebssystem können den Takt beeinflussen. Zahlen zeigen diese
  Messwerte, die Nadel wird ausschließlich visuell geglättet. Eine getrennte
  Aktivitäts-/Fortschrittsanzeige läuft auch während Serverwahl und Vorbereitung.
- Ping unter Last blockiert nicht länger die Veröffentlichung von Datenraten;
  seine Abfragen laufen asynchron. Zeitgrenzen für Verbindungen wurden gesenkt,
  aktive HTTP-Anfragen werden am Phasenende abgebrochen. Ein Verbindungsabbruch
  ohne Nutzdaten ergibt kein scheinbar gültiges Kapazitätsergebnis 0 Mbit/s.
- Niedrige Raten bleiben erhalten: unter 1 Mbit/s in kbit/s, bei noch geringeren
  Werten in bit/s. Die Hauptanzeige zeigt die Einheit dazu. Die Skala der Nadel
  ist in Mbit/s beschriftet. KB/s (dezimal) entspricht Mbit/s × 125; KB und kbit
  sind verschiedene Einheiten. Mehr Nachkommastellen sind keine Genauigkeitsgarantie.
- Min/Ø/Max beruhen nun auf derselben Basis von ungefähr 250-ms-Intervallen
  nach der Anlaufzeit, einschließlich letzter Teilintervalle. Extremwerte sind
  deshalb nicht direkt mit alten 1-Sekunden-Extremwerten vergleichbar. Die
  Intervallmethode ist im JSON-Protokoll vermerkt. CSV erhält bis zu 6 Dezimalstellen.
- Upload: Livewerte bleiben vorläufige Sendezähler; die Endstatistik verwendet
  bestätigte HTTP-Anfragen. Deren Zuordnung zu Zeitintervallen ist weiterhin
  eine Schätzung über ihre Dauer, keine Messung einzelner Paketankunftszeiten.
- Datenbudget kann direkt in der eingebetteten Ansicht eingestellt werden.
  Es bezeichnet Nutzdaten; Protokollverkehr kann zusätzlich beim Anbieter zählen.
  Ein Datenlimit kann eine lange Volllastmessung beenden und deren Aussage begrenzen.
- DNS-Messung korrigiert: begrenzte Abfrage des ausgewählten Messservers statt
  dreier zufälliger, nicht existierender example.com-Namen. Windows-DNS-Cache
  kann enthalten sein; daher nicht als ungecachter DNS-Benchmark ausgegeben.
- Startanimation: bleibt bis **Programm öffnen** stehen. Enter/Escape können
  sie überspringen. Das Ausblenden erfolgt über der bereits vorbereiteten
  Hauptansicht, statt zuerst auf den Desktop zu schließen. Die technische
  Ladezeit vor der fertigen Hauptansicht wurde nicht grundsätzlich optimiert.
- Problem-Check bei **Nur Verbindung WLAN/LAN** prüft jetzt die Verbindung,
  statt sofort nur einen grünen Profilhinweis auszugeben. Als Routerziel dient
  dabei das Windows-Gateway, nicht eine vorher gespeicherte fremde Router-IP.
  Nicht unterstützte Neustartaktionen werden nicht angeboten. Die Erkennung
  ohne auslesbare SSID behauptet nicht mehr automatisch eine LAN-Kabelverbindung.
- Router-IP bei Verbindung ohne Router wird im Hauptfenster ausgeblendet.
  Wechsel der Routerauswahl im Einstellungsdialog verändert den IP-Zustand
  des dortigen Feldes statt vor dem Speichern das Hauptfenster zu beeinflussen.

## Routerauswahl: tatsächlicher Mehrwert und Grenzen

Ein gemeinsamer neuer, ausschließlich lesender **FRITZ! IGD-Adapter** fragt die
aktuellen WAN-Byte-Raten der Box über die dokumentierte GetAddonInfos-Aktion
ab. Die Box muss die nötigen lokalen Statusinformationen bereitstellen.
Keine Zugangsdaten, keine Portfreigaben, keine Änderungen an der Routerkonfiguration.
XML mit externen Entitäten und Kontrolladressen auf anderen Hosts werden abgewiesen.
Nicht verfügbare Schnittstellen werden klar als nicht verfügbar angezeigt;
PC-/Internetmessungen funktionieren unabhängig von diesem Zusatz weiter.

22 benannte FRITZ!-Profile plus ein gemeinsames Profil nutzen diese Implementierung:

| Kategorie | Modelle/Profilnamen |
|---|---|
| DSL | 7510, 7530, 7530 AX, 7590, 7590 AX, 7690 |
| Kabel | 6591 Cable, 6660 Cable, 6670 Cable, 6690 Cable |
| Glasfaser | 5530 Fiber, 5590 Fiber, 5690 Pro, 5690 XGS |
| LTE/5G | 6820 LTE, 6850 LTE, 6850 5G, 6860 5G, 6890 LTE |
| WAN/Mesh | 4050, 4060, 4690 |

Die Profile sind ausdrücklich **Geräteprüfung offen** markiert. Die Schnittstelle
wird zur Laufzeit abgefragt; konkrete Firmware, Provideranpassung und Gastnetz
können den Zugriff verhindern. Das ist keine Zertifizierung aller genannten Boxen.
Die Namen orientieren sich an Herstellerunterlagen, nicht an einer nachgewiesenen
Verkaufsrangliste. Für die Behauptung „meistverkauft“ liegen keine geprüften
Absatzzahlen vor. AVM und FRITZ! werden als dieselbe Gerätefamilie behandelt.

Weitere Marken nur in eine Liste zu schreiben brächte meist keinen Zusatznutzen:
WLAN/LAN-Ping, Speedtest und PC-Traffic funktionieren bereits mit beliebigen
Routern. Die bisherigen Huawei-/ZTE-/Netgear-Anbindungen bleiben erhalten;
auch daraus folgt keine hier durchgeführte Hardwareprüfung. Für die weiteren
Marken aus dem Nutzerbild wurden keine ungetesteten API-Fähigkeiten erfunden.

## Was sinnvoll fehlt – priorisierte fachliche Bestandsaufnahme

Diese Prüfung fokussiert Messablauf, Darstellung und Routerzugriff. Sie ersetzt
keine vollständige Prüfung aller Funktionen auf echten Windows-PCs und Routern.

| Funktion | Stand und Nutzen | Nächster sinnvoller Schritt |
|---|---|---|
| WLAN oder Internet als Engpass unterscheiden | Noch keine gezielte zweistufige Messung. Speedtest allein trennt das nicht zuverlässig. | Gateway/LAN-Gegenstelle und Internet getrennt messen; Ergebnisse nebeneinander erklären. |
| Zwei PCs im selben LAN testen | Noch nicht implementiert; sinnvoll auch ohne Internet und gegen künstliche Webservergrenzen. | Eigener lokaler Sender/Empfänger, explizite Verbindung, Datenbudget und Firewallhinweis. |
| DSL-Synchronisation, SNR, CRC/Fehlerzähler | FRITZ! dokumentiert passende TR-064-Funktionen; neuer Adapter liest vorerst WAN-Traffic. | Separates authentifiziertes Lesemodul mit getesteten Benutzerrechten. Sync-Rate nie mit gemessenem IP-Durchsatz gleichsetzen. |
| WLAN-Kanal, Signal und mögliche Störer | Noch kein vollständiges WLAN-Diagnosemodul. UniFi bietet hardwareabhängige Umfeld-/Airtime-Werkzeuge. | Erst Windows-WLAN-Daten und Berechtigungen prüfen; echte Spektralanalyse braucht passende Hardware. |
| Anschlussart und Tarif automatisch sicher erkennen | Manuelle Tarifwerte vorhanden. Leitungskapazität und gebuchten Vertrag kann ein Speedtest nicht zuverlässig erraten. | Erkannte Hinweise zeigen und bestätigen lassen; kein vorgetäuschtes Vertragswissen. |
| Spielerelevante Verbindungsqualität | Ping, Jitter, Verlust und Last-Ping grundsätzlich vorhanden. Kurzer Standard liefert nur wenige Leerlaufproben. | Separates sparsames längeres Gaming-Profil, p95/p99-Latenzen, Lastanstieg und klare Stichprobengröße. |
| ASUS / TP-Link / Telekom / weitere Hersteller | Teilweise eigene Monitor-/Diagnosefunktionen, aber keine gemeinsame garantierte API. | Herstellerweise dokumentierte Leseschnittstellen und reale Testgeräte/Firmware prüfen, erst dann weitere Profile freigeben. |
| Externe Webseite nach Eingabe prüfen | Nicht in dieser Etappe umgesetzt. Eine Webseitenantwort ist kein universeller Leitungstest. | DNS, TCP/TLS, erste Antwort, Übertragung getrennt ausweisen und Zieladresse erklären. |
| Messgenauigkeit gegenüber bekannten Anbietern | Noch keine systematische Validierung auf vielen Anschlussarten und Bandbreiten. | Kontrollierter LAN-Referenztest, mehrere unabhängige Gegenstellen, Wiederholungen und Rohdatenvergleich. Keine pauschale ±x-%-Garantie. |
| Offizieller deutscher Nachweis | Eigene Routine, kein amtliches Nachweisverfahren. | Zur offiziellen Originalanwendung führen; eigene Integration separat prüfen. |
| Projektverwaltung / ESP32 / Zigbee / neue Hardware | Weiterhin bewusst zurückgestellt. | Erst Start und Messkern auf Windows absichern. Zigbee/2,4-GHz-Spektrum nicht aus gewöhnlichen IP-Bytezählern ableiten. |

ASUS dokumentiert einen Traffic Monitor, TP-Link DSL-Statistiken bei der
Fehlersuche; das belegt eine Funktion ihrer eigenen Oberfläche, keine von
PINGdBm fertig unterstützte Programmierschnittstelle.

## Tatsächlich ausgeführte Prüfungen

- **73 Logik-/Regressionsprüfungen erfolgreich**, PowerShell 7.4.6 auf Linux.
  Ergebnis: tools/INTERVAL_TEST_RESULT.txt. Einschließlich der bisherigen
  Statistik-/Kompakt-/Startprüfungen, niedriger Einheiten, Standardprofil,
  eingebettetem Aufbau und Problem-Check ohne Verbindung (mit Testobjekten).
- Lokaler HTTP-Server: Download ca. 8 Mbit/s im erwarteten Drosselbereich,
  bestätigter Upload, Nutzdatenbudget, real gedrosselter Download ca. 51 kbit/s,
  stockende Gegenstelle zeitlich begrenzt und ohne erfundenes Nullergebnis.
- Vollständiger Worker: auf 120 Sekunden konfigurierter Test endete nach
  ausgeschöpftem Budget nach rund 3 Sekunden, mit Limitkennzeichnung und
  konsistenter Statistik. Kein Internet-Speedtest zum Nutzeranschluss ausgeführt.
- **6 zusätzliche FRITZ!-Prüfungen erfolgreich**: HTTP-Deskriptor und SOAP
  gegen lokale Simulation, XML-Entitäten, Schema, fremde Kontrolladressen,
  negative/ungültige Werte und fehlende Fähigkeiten.
- Reproduzierbar für Entwickler: `python tools/Run-LocalIntegration.py --powershell <PowerShell-Pfad>`.
  Ergebnis: tools/HTTP_TEST_RESULT.txt. Python wird nicht zum Starten der App benötigt.
- C#-Anzeige erfolgreich gegen offizielle .NET-Framework-4.8-/Windows-Forms-
  Referenzassemblies kompiliert. Das ist eine Typ-/Compilerprüfung, kein GUI-Lauf.
- PowerShell-Syntax und UTF-8-BOM geprüft; 16 Sprachdateien mit je 521 Schlüsseln
  geprüft. Neue Texte Deutsch/Englisch, andere Sprachen mit englischem Rückfall.
- ZIP-Inhalt und Unverändertheit der Beta-3-Ausgangsdateien geprüft.

## Noch nicht tatsächlich getestet

Windows-11-Fenster, Skalierung, Klicks, Fokus, Animation/Überblendung und
Flüssigkeit unter echter Last; echte Windows-Adapterzähler; neue FRITZ!-Abfragen
auf einem physischen Router; Routeraktionen und alle Hersteller-/Firmwarevarianten.
Der Windows-SelfTest im Repository wurde hier nicht ausgeführt. Eine erfolgreiche
Compilerprüfung ist keine Bestätigung der sichtbaren Benutzeroberfläche.

Kurzer Standardtest und lange genaue Beobachtung haben unterschiedliche Zwecke:
wenige Sekunden taugen für eine schnelle Momentaufnahme; belastbare Aussagen über
seltene Ausreißer oder Paketverluste benötigen längere Messungen. Unterschiedliche
Server, Netzwege, Cache und Messmethoden können unterschiedliche Endwerte ergeben.

## Quellen zur Funktions- und Schnittstellenrecherche

Primärquellen, abgerufen 04.12.2026; keine Aussage über aktuelle Verkaufsränge:

- FRITZ! Schnittstellen: https://fritz.com/pages/schnittstellen
- AVM IGD, GetAddonInfos/Byte-Raten: https://fritz.support/resources/IGD_v1.pdf
- FRITZ! WANCommonInterfaceConfig: https://fritz.support/resources/TR-064_WAN_Common_Interface_Config.pdf
- FRITZ! Modell-/Anschlussübersicht: https://business.avm.de/downloads/de/FRITZ_auf_einen_Blick.pdf
- Telekom Smart-Serie: https://www.telekom.de/hilfe/geraete/router/speedport/smart-serie
- ASUS Traffic Monitor: https://www.asus.com/de/support/faq/114483/
- TP-Link DSL-Fehlersuche: https://www.tp-link.com/de/support/faq/2238/
- UniFi WLAN-Diagnose: https://help.ui.com/hc/en-us/articles/32064585817495-WiFi-Troubleshooting-Guide
- M-Lab Methodenunterschiede: https://www.measurementlab.net/frequently-asked-questions/

Nächste Etappe: Windows-11-Praxistest dieses vollständigen Pakets. Erst danach
weitere Routermodule oder neue Messfunktionen hinzufügen; konkrete Fehler samt
Zeitpunkt, gewähltem Profil und Messphase festhalten. Vollständige ZIP-Lieferung
bleibt vereinbart. Projektverwaltung bleibt zurückgestellt.
