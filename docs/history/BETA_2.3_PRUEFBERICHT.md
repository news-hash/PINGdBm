> Historischer Bericht zu Beta 1. Aktueller Stand: BETA2_ZWISCHENSTAND.md.

# PINGdBm 2.3 Beta 1 – Änderungen und Prüfgrenzen

Basis: vom Nutzer gelieferte PINGdBm-v2.2.zip. Andere ZIPs wurden zum Vergleich
entpackt; die Umsetzung setzt auf der neuesten benannten Version auf.

## Umsetzung
- Dauerhaft erreichbarer Raumvergleich oberhalb der scrollenden Seitenleiste.
  Die Funktionen waren im 2.2-Code vorhanden, jedoch durch Scrollpositionen leicht
  verdeckt. Das Öffnen scrollt nun ausdrücklich zur Raumaufnahme.
- 30 Sekunden Signalaufnahme, 5 Sekunden davon Einregelzeit. Der ergänzende
  aktive Speedtest kann wegen Serverauswahl und Antworten länger dauern;
  nach den 30 Sekunden werden keine weiteren Signalwerte eingemischt.
- Neues separates Speedtestfenster: dunkler, silber/cyanfarbener Zeiger im Stil
  des gelieferten Logos, zeitabhängig geglättete Anzeige, Download/Upload-Kurven.
  Die Glättung beeinflusst keine Messdaten. Echt gemessene Nullwerte bleiben Null;
  Serverwahl, Ping, Übertragungspausen und Abbruch bleiben separate Zustände.
- Min/Mittel/Max pro Richtung sichtbar, rohe Intervalle mit Zeit und Runde als
  JSON unter measurements/speed-intervals. Durchschnitte über Runden werden nach
  aktiver Messzeit gewichtet. Pausen werden nicht als 0 Mbit/s verrechnet.
- Upload-Kurve während des Laufs zeigt vorläufig gesendete Bytes. Die Endstatistik
  für Upload verwendet bestätigte Anfragen; Zeitintervalle werden aus deren
  Überlappung geschätzt. Das ist keine Messung der einzelnen Pakete am Netzadapter.
- Nutzdatenbudget wird von parallelen Workern vor dem Lesen/Senden reserviert.
  Netzwerk-/TLS-/HTTP-Overhead und Serverproben sind kein präzises Abrechnungsbudget.
- Weitere Messwerte sind im Speedtest unten aufklappbar. Während eines Tests
  sind die Detailwerte ausdrücklich als Werte des letzten fertigen Tests markiert.
- Standard „Nur Verbindung (WLAN/LAN)“: ohne Router-API und ohne Routeranmeldung.
  Verwendet die aktuelle Windows-Route; die Auswahl bindet keinen Netzwerkadapter.
- Kategorien DSL, Kabel, Glasfaser, WLAN/Mesh sowie Mobilfunk. Kategorien werden
  in der Auswahl gekennzeichnet. Die neuen allgemeinen Profile bieten Basismessung,
  keine implementierte DSL-Synchronisations-, DOCSIS-Kanal- oder ONT-Diagnose.
  Bestehende Huawei-/ZTE-/Netgear-Adapter behalten ihren bisherigen Prüfstatus.
- Persönlichen Ratschlag am Ende des Datenschutztextes entfernt; technische
  Aussagen zu Testdaten, öffentlicher IP, Serverbetreibern und Windows-Spuren
  berichtigt. Neue Texte sind Deutsch/Englisch; andere Sprachen verwenden
  für neue Texte Englisch. Bestehende Sprachbestände bleiben erhalten.

## Tatsächlich geprüft
- Alle PowerShell-Dateien syntaktisch geprüft (PowerShell 7.4.6 auf Linux).
- SpeedMeter.cs mit C# 5 gegen Windows .NET Framework 4.8 Referenzen übersetzt.
- Bestehende Übersetzungsprüfung: 16 Dateien, jeweils 462 Schlüssel, ohne
  fehlende Schlüssel oder Platzhalterfehler. Das belegt keine sprachliche Qualität.
- Echter HTTP-Loopbacktest des unverändert geladenen Run-Load mit einem
  kontrolliert gedrosselten lokalen Server: Download rund 8,14 Mbit/s bei
  nominell rund 8,19 Mbit/s, zwei rohe Messintervalle, bestätigter Upload rund
  25,73 Mbit/s. Diese Zahlen sind Testläufe, keine Garantie der Internetgenauigkeit.
- Nutzdatenmenge des Upload-Testlaufs bleibt unter dem gesetzten Budget.
- Codekontrolle: dauerhaftes Raum-Bedienelement und Verbindungsprofil vorhanden.
- Wiederholbare Fixtures unter tools. Erst Serve-SpeedFixture.py starten,
  danach Test-SpeedEngine.ps1. Python ist nur für diese Entwicklerprüfung nötig.

## Noch offen vor einer Verkaufsfreigabe
- Vollständiger Windows-PowerShell-5.1-Selbsttest und manuelle Bedienprüfung
  mit DPI-Skalierung, neuem Fenster und echter Zeigerdarstellung. Die vorhandene
  Windows-GitHub-Action ist enthalten, wurde hier aber nicht ausgelöst.
- Wiederholte Gegenmessungen auf LAN, WLAN und mehreren Mobilfunkanschlüssen.
  Bisher keine nachgewiesene Gleichwertigkeit zu Ookla, Cloudflare oder einem
  behördlichen Messverfahren und keine belastbare prozentuale Genauigkeitsangabe.
- Tests mit realen Routermodellen und Firmwareständen, statt pauschaler
  Kompatibilitätsversprechen für ganze Herstellerfamilien.
- Verfügbarkeit, Nutzungserlaubnis und gegebenenfalls kommerzielle Nutzbarkeit
  der fremden Speedtest-Endpunkte vor öffentlicher Vermarktung klären.
- Bestehende Speicherpfade und Fehlerbehandlung vollständig auf Datenverlust prüfen:
  insbesondere fängt die Basisversion mehrere Schreibfehler weiterhin still ab.
  Das ist ein weiterer Grund, diesen Stand als Beta statt fertiges Kaufprodukt anzusehen.

## Einschätzung
Der stärkste Ansatz ist die Verbindung aus Raumvergleich, Funkwerten, Verlauf,
Ausfalldiagnose und Messberichten. Ein verlässlicher kostenloser Betatest auf
GitHub ist derzeit sinnvoller als ein Verkaufsstart. Erst reproduzierbare
Messqualität, stabile Bedienung und geprüfte Gerätegrenzen rechtfertigen den
nächsten Schritt. Es wurde hier nichts auf GitHub veröffentlicht.

Methodikquellen zur Einordnung:
https://github.com/cloudflare/speedtest/blob/main/README.md
https://www.berec.europa.eu/sites/default/files/files/document_register_store/2022/6/BoR_PC01_%2822%29_05_Ookla.pdf
