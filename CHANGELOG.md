# Changelog

## 2.4.0-beta.50

- **Neue Lizenz: PolyForm Noncommercial 1.0.0** statt MIT. PINGdBm bleibt kostenlos und der Quellcode offen – für private Nutzung, Lernen, Hobby, gemeinnützige Vereine, Schulen, Hochschulen und Behörden. Verkaufen oder damit Geld verdienen ist nur mit schriftlicher Erlaubnis des Urhebers erlaubt.

## 2.4.0-beta.49

- **PDF-Bericht ging nicht mehr** („NULL kann nicht in DateTime konvertiert werden“): ein gespeicherter Stresstest ohne Uhrzeit brachte den Bericht zum Absturz – behoben.
- **Schließen-Knöpfe in Fenstern, die neben dem Hauptfenster offen bleiben** (Vorfälle, Problem-Check …) schließen jetzt zuverlässig.
- **Systeminfo**: das Fenster gehört jetzt fest zu PINGdBm – vorher konnte Windows kurz ein anderes Programm (z. B. den Browser) nach vorne holen.
- **Flüssiger während des Messens**: Messwerte werden in kleinen Paketen geschrieben (alle 10 Sekunden, während eines Speedtests erst danach) – ein langsamer USB-Stick bremst die Anzeige nicht mehr. Der Flugschreiber rechnet nur noch, wenn wirklich eine Ping-Spitze da ist.
- **Ergebnis-PDFs ohne Grafik** (Speedtest, Problem-Check, Profi-Werkzeuge, Vorfall) sind jetzt echte Text-PDFs: in Millisekunden erstellt, klein, voll durchsuchbar. Speedtest-PDF zeigt den echten Anteil vom Tarif (auch über 100 %) und die tatsächliche Dauer.
- **Speicher-Analyse**: neuer Knopf „← Zurück“ in der Ordneransicht. In „Was man aufräumen könnte“ erscheinen keine Kästchen mehr, wenn es nichts gibt, was sicher gelöscht werden darf – stattdessen ein klarer Hinweis, was die orangen Zeilen per Doppelklick öffnen.

## 2.4.0-beta.48

- **Ordner „Ergebnisse“**: jede Messung landet sofort als durchsuchbares PDF und als Text bei den Messwerten – Speedtest, Stresstest, Problem-Check, Route/DNS/IPv6, Gaming-Check, letzter Vorfall und am Ende der Langzeitmessung das Messprotokoll. Pro Art liegt dort immer nur das neueste Ergebnis (der Ordner wird nicht voller); in den Einstellungen lassen sich ältere Ergebnisse auf Wunsch aufheben. Eine kurze Meldung zeigt, wo gespeichert wurde. Werkzeuge → „Ergebnisse“ öffnet den Ordner.
- **Profi-Werkzeuge**: neuer Knopf „Als Datei öffnen“; „Text kopieren“ liefert sauber ausgerichtete Spalten (keine Tabulatoren mehr, die beim Einfügen verrutschen). Die Route zeigt je Station die Adresse, die am häufigsten antwortet, und fragt die Stationen leicht versetzt ab.
- **Leiste ohne „Diagnose“**: der Bereich zeigte nur dieselbe Ansicht wie „Messen“. Der Problem-Check steckt in den Werkzeugen und hinter dem Status oben rechts. Die Leiste: Messen · Empfang · Verlauf · Extras (Strg+1 bis Strg+4).
- **Problem-Check**: „Schließen“ schließt jetzt zuverlässig, auch mit Esc.
- **Extras**: Systeminfo, Festplatten-Check, Speicher-Analyse und Datenverkehr zeigen sofort „Wird vorbereitet …“, statt dass das Fenster kurz verschwindet.
- **Langzeit-Auswertung**: der Zeitraum beginnt mit der ersten Messung (nicht pauschal 24 Stunden zurück); Diagramme werden einmal als Bild gezeichnet (kein Flackern); Download wieder blau; „schwächste Uhrzeit“ erst ab Tests zu mindestens drei Uhrzeiten. Die Datenschätzung zeigt GB und den Hinweis, dass das am Festnetz ohne Volumengrenze unbedenklich ist.
- **Schnellerer Start**: die Startanimation beginnt sofort und ist gut eine Sekunde kürzer (laut deiner Messung von 7,4 auf etwa 5,8 Sekunden bis „bereit“). Zusätzliche Zeitmarken in `start-times.txt` zeigen beim nächsten Mal, wo der Rest der Zeit bleibt.
- **Frage an die KI**: die übermittelten Daten enthalten jetzt kurz, was PINGdBm ausmacht – Open Source, mit und für blinde und sehbehinderte Menschen entwickelt, Testserver werden genannt, Daten bleiben lokal, ergänzt die amtliche Messung.

## 2.4.0-beta.47

- **Router für Deutschland, Österreich, Schweiz, USA, Japan und Frankreich**: die Router-Auswahl zeigt die üblichen Geräte deines Landes (Speedport, Vodafone Station, o2 HomeBox, A1 WLAN Box, Magenta, Drei, Swisscom Internet-Box, Sunrise, Salt, Xfinity, Spectrum, AT&T, Fios, T-Mobile 5G, NTT, Aterm, Buffalo, Livebox, Freebox, SFR Box, Bbox …) plus weltweit verkaufte Marken (ASUS, Netgear, TP-Link, Linksys, eero, UniFi, OpenWrt, MikroTik, Synology, Starlink). Die Liste steht in `data/routers.csv` und lässt sich per Pull Request ergänzen.
- **Neu: Leitungswerte ohne Passwort über UPnP** – für fast alle Heimrouter (auch „Beliebiger Router“ bei DSL, Kabel, Glasfaser, Mesh): Leitungsgeschwindigkeit, Leitung getrennt, Neusynchronisation, Neueinwahl, neue öffentliche IP und Datenverkehr. Nur lesen, nur im Heimnetz. Ist UPnP aus, läuft alles andere wie bisher.
- **FRITZ!Box** nutzt denselben Weg: zusätzlich Leitungsgeschwindigkeit, Neusynchronisation und Neueinwahl; die Gerätebeschreibung wird nur noch einmal geladen statt bei jeder Abfrage.
- **T-Mobile 5G Home Internet** (Arcadyan, Sagemcom, Nokia): 5G-/4G-Signal und Bänder ohne Passwort – Beta.
- **Vorfälle erkennen die Leitung**: meldet der Router in dem Moment eine Trennung, Neusynchronisation oder Neueinwahl, lautet das Urteil „Leitung / Router-Verbindung“ – ein guter Beleg für eine Störungsmeldung.
- **Router nicht in der Liste?** In den Einstellungen gibt es jetzt „Router-Bezeichnung“ und „Internetanbieter“ (mit Vorschlägen je Land). Beides steht im Bericht und in der Frage an die KI.
- Neue Spalten in der Messdatei: Leitungsgeschwindigkeit, Leitungsstatus, Verbindungsdauer, Fingerabdruck der öffentlichen IP. Ein Länderwechsel startet PINGdBm neu (die Router-Liste hängt davon ab).

## 2.4.0-beta.46

- **Aufgeräumte Leiste**: „Gaming“ und „PC“ sind zu **„Extras“** zusammengelegt – ein Fenster mit Gaming-Check, Systeminfo, Festplatten-Check, Speicher-Analyse und Datenverkehr. Die Leiste hat jetzt fünf Bereiche (Strg+1 bis Strg+5).
- Passen nicht alle Knöpfe in eine Zeile, rutschen sie in eine zweite statt aus dem Fenster.

## 2.4.0-beta.45

- **PDF-Bericht durchsuchbar**: über jeder Seite liegt jetzt eine unsichtbare Textebene (wie bei einem eingescannten und erkannten Dokument). Strg+F findet Werte, Telefonnummern und Texte lassen sich markieren und kopieren, Screenreader können den Bericht vorlesen. Das Aussehen bleibt unverändert scharf. Titel, Sprache und Ersteller stehen in den PDF-Eigenschaften.
- **Bericht zusätzlich als Webseite (.html)**: im selben Ordner, mit echten Überschriften, Tabellen und den Diagrammen als Bilder – eine einzige Datei, öffnet in jedem Browser, ideal für Screenreader, zum Kopieren und zum Weiterleiten.
- **Vorfälle im Bericht**: die letzten 30 „Gerade hat es geruckelt“-Vorfälle mit Urteil, höchstem Ping, Router-Ping und Aussetzern.
- Hinweis: die Textebene nutzt die PDF-Standardschrift; bei Chinesisch und Japanisch ist die Webseite die durchsuchbare Fassung.

## 2.4.0-beta.44

- **Neu: „Gerade hat es geruckelt“ (⚑)** – in der Mini-Ansicht, in den Werkzeugen oder mit **Strg+Alt+R** überall in Windows (auch mitten im Spiel). PINGdBm misst noch eine Minute weiter und wertet 2 Minuten davor bis 1 Minute danach aus.
- **Klares Urteil, woran es lag**: Heimnetz/WLAN/Router (auch der eigene Router antwortete schlecht), Mastwechsel, schwächerer Funk, Internet weg bei funktionierendem Router, ausgelastete Leitung, Verzögerung hinter dem Router – oder „nichts Auffälliges gemessen“ (dann lag es eher am Gerät, an der App oder am Spielserver).
- **Zusatzprüfungen genau im Moment**: kommen große Pakete durch (MTU), klappt eine echte Web-Verbindung (HTTPS), wie schnell antwortet die Namensauflösung (DNS) – dazu passende Windows-Netzwerkmeldungen (WLAN getrennt, Adapter zurückgesetzt, DNS-Zeitüberschreitung …), ohne Administratorrechte.
- **Flugschreiber**: Aussetzer und starke Ping-Spitzen werden auf Wunsch automatisch festgehalten (höchstens alle 3 Minuten, abschaltbar).
- **Vorfall-Liste** (Werkzeuge → Vorfälle): jeder Vorfall mit Verlaufsgrafik (Internet-Ping, Router-Ping, Aussetzer), Urteil und Beobachtungen; Text kopieren für Hotline oder Forum. Gespeichert in `incidents.csv` und `incidents\`.

## 2.4.0-beta.43

- **Router-Ping bei jeder Messung**: alle 2 Sekunden wird neben dem Internet auch der eigene Router angepingt (ohne gewählten Router: das Standard-Gateway). Antwortet auch der Router nicht, wird der Aussetzer dem Heimnetz zugeordnet statt dem Anbieter.
- **Mehr Funkwerte in der Messdatei**: Mast-Kennung (PCI), Kanal (EARFCN / NR-ARFCN), Signalqualität RSRQ, RSSI, Sendeleistung des Routers und Bandbreite – Werte, die der Router ohnehin liefert, wurden bisher verworfen. Damit lassen sich später Mastwechsel, überlastete Funkzellen am Abend und ein Router am Sendelimit erkennen.
- **Datenschutz**: die Zell-ID (verrät den Standort des Mastes) wird nur als kurzer Fingerabdruck gespeichert – genug, um einen Wechsel zu sehen. Telefonnummer, IMEI, SIM-Kennung (IMSI/ICCID) landen nie in Messdateien oder Berichten.
- Neue Spalten stehen am Ende der Messdatei; ältere Dateien bleiben lesbar und bekommen die neue Kopfzeile, damit Excel alle Spalten benennt. Welches Ping-Ziel geantwortet hat, steht jetzt mit drin.

## 2.4.0-beta.42

- **Router-Neuanmeldung repariert**: verlor ein Huawei-Router seine Sitzung, schlug das erneute Anmelden still fehl (leere Adresse) – genau während eines Router-Problems fehlten dann die Signalwerte.
- **Keine falschen „5G verloren“-Meldungen mehr**: im Leerlauf schaltet der Mast 5G absichtlich ab (Strom sparen). Gemeldet wird das nur noch, wenn gerade Daten fließen.
- **Problem-Check prüft Ping, DNS und Webseiten getrennt**: blockiert ein Netz nur Ping, meldet er nicht mehr „kein Internet“, sondern „Ping blockiert, Internet geht“. Webseiten werden zusätzlich ohne Namensauflösung geprüft – so wird ein DNS-Fehler eindeutig erkannt.
- **Langzeitmessung ehrlicher**: zeigt die **Messabdeckung** („18 von 24 Stunden gemessen, 2 Lücken“) getrennt von der Erreichbarkeit. Eine beantwortete Messung beendet einen Ausfall – zwei kurze Aussetzer werden nicht mehr zu einem zusammengezogen.
- **Kurztest passt zur Leitung**: Datenmenge richtet sich nach dem Tarif (genug für einen echten Wert auch bei schnellen Leitungen, nie über dem eingestellten Limit). Die Datenschätzung der Langzeitmessung rechnet mit genau diesem Wert.
- **IPv4/IPv6 und Route vorsichtiger formuliert**: ein Unterschied gilt erst ab 10 ms bzw. 25 % und ist ein Hinweis, kein Beweis; die Zuordnung der Stationen ist als Faustregel gekennzeichnet.
- **Tachonadel bleibt auf dem Ergebnis** statt auf null zurückzufahren.
- **Besser lesbare Knöpfe**: Schrift auf farbigen Knöpfen wählt automatisch hell oder dunkel (Kontrast nach WCAG) – auf Orange jetzt dunkle Schrift statt Weiß (vorher nur 2,8 : 1).

## 2.4.0-beta.41

- **Langzeitmessung wertet den Dauer-Ping aus**: direkt aus den gespeicherten Dateien über den ganzen Zeitraum (auch über Neustarts hinweg) – Verfügbarkeit in Prozent, alle Ausfälle, Ping je Uhrzeit, beste und schlechteste Stunde. Im PDF eine eigene Seite mit „Dauer-Ping nach Uhrzeit“ und „Tag für Tag“ (jede Zeile ein Tag, jedes Feld eine Stunde).
- **Fairer Umgang mit den Testservern**: meldet ein Server „zu viele Anfragen“ (429) oder „abgelehnt“ (403), bekommt er 24 Stunden Pause (solange genug andere da sind). PINGdBm meldet sich mit Name und Version bei den Servern.
- Vorbereitet: Knopf „♥ Unterstützen“ (erscheint, sobald ein Link eingetragen ist), GitHub-„Sponsor“-Datei.

## 2.4.0-beta.40

- **Profi-Werkzeuge** (Werkzeuge-Karte und Menü):
  - **Route (MTR)**: jede Station zwischen PC und Cloudflare wird 30-mal angepingt (wie WinMTR) – Verlust, letzter/Ø/bester/schlechtester Wert, Rechnername; Bewertung, ob ein Problem zu Hause, beim Anbieter oder weiter draußen liegt, und wo der größte Sprung ist.
  - **DNS-Vergleich**: dein Windows-DNS gegen Router, Cloudflare, Google, Quad9, DNS4EU und AdGuard (je 8 bekannte Namen × 3 Runden) – mit Empfehlung, ob sich ein Wechsel lohnt.
  - **IPv4 / IPv6**: dasselbe Ziel über beide Protokolle – erkennt den typischen Umweg über einen Anbieter-Tunnel (z. B. DS-Lite) und kaputtes IPv6.
  - Jedes Ergebnis lässt sich als Text kopieren (für Forum, Ticket oder Hotline).
- **Deinstallieren direkt aus PINGdBm** (Werkzeuge → „Deinstallieren …“): die installierte Version startet ihren Deinstaller, die portable Version löscht sich nach Bestätigung selbst (Programmordner und .exe).
- Deinstaller wartet, bis PINGdBm wirklich beendet ist, und löscht dann zuverlässig.

## 2.4.0-beta.39

- Frage-Zeile: die an Google übergebene Frage ist kürzer (wichtigste Werte zuerst); der vollständige Text liegt zusätzlich in der Zwischenablage. Ein kurzer Hinweis erklärt Googles Rückfrage „Mit dieser Suche fortfahren?“ (Schutz für vorausgefüllte Suchen – „Ja, weiter“ ist in Ordnung).

## 2.4.0-beta.38

- **Farben wie im Titelbild**: tiefes, neutrales Schwarz mit anthrazitfarbenen Karten statt Braun – Orange bleibt die Lichtfarbe. Auch Setup und Startfenster.
- **Logo wieder wie früher**: „PING“ silbern, „dBm“ in gebürstetem Kupfer/Bernstein (unabhängig von der Akzentfarbe).
- README mit neuem Titelbild.

## 2.4.0-beta.37

- **PDF-Bericht doppelt so scharf** (300 dpi, Grafiken in Druckauflösung) und **wächst mit den Daten**: alle Speedtests der letzten 30 Tage (bis 40, mit Zusammenfassung), letzter Stresstest mit Grafik und Bewertung, Tagesprofil (sobald mehrere Stunden gemessen sind), Stellen und Grundriss, bis zu 60 Störungen – Tabellen laufen auf Folgeseiten weiter.
- **Langzeitmessung bis 7 Tage** (1, 3, 6, 12, 24 Stunden, 2, 3 oder 7 Tage).
- Tagesprofil: Zahlen über den Säulen haben Platz und liegen nicht mehr auf dem Rand.
- Deinstallieren: klare Frage „auch Messungen, Einstellungen und Grundriss löschen? Ja = alles löschen“ mit Angabe des Ordners.

## 2.4.0-beta.36

- Setup: richtig skaliert auf hochauflösenden Bildschirmen (nichts mehr abgeschnitten), Knöpfe passen sich dem Text an, dunkle Titelleiste.
- Schnellerer erster Start einer neuen Version: die .exe übersetzt die Anzeige-Bibliothek, während PowerShell startet (vorher nacheinander).
- PowerShell startet ohne Logo und nicht-interaktiv (etwas schneller).
- Start-Zeiten werden in „measurements\start-times.txt“ notiert (eine Zeile pro Start), damit sich ein langsamer Start genau finden lässt.

## 2.4.0-beta.35

- Setup: PINGdBm wird zuerst bei Windows angemeldet (Einstellungen → Apps), danach die Verknüpfungen – ein Fehler bei einer Verknüpfung verhindert die Anmeldung nicht mehr.
- Ist PINGdBm schon installiert, bietet das Setup neben „Aktualisieren“ auch „Entfernen …“.
- Startmenü-Eintrag „PINGdBm deinstallieren“; „PINGdBm-Deinstallieren.exe“ im Programmordner entfernt PINGdBm auch per Doppelklick.

## 2.4.0-beta.34

- **Restzeit statt Prozent**: Speedtest und Stresstest zeigen „läuft seit … s · noch ca. … s“. Die Restzeit beruht auf echten Werten: PINGdBm merkt sich, wie lange jede Phase bei deinem Anschluss wirklich dauert, und korrigiert während des Tests, wenn er schneller oder langsamer läuft als sonst.
- **Akzentfarbe ohne Neustart**: wie Hell/Dunkel wird sie sofort übernommen.
- Fenster (Einstellungen und alle anderen) bekommen ihre Farben, bevor sie sichtbar werden, und blenden kurz weich ein – kein Flackern beim Öffnen.
- Speicher-Analyse „Aufräumen“: Zeilen, die man nicht anhaken kann (Hinweise, geschützte Dateien), haben wirklich kein Kästchen mehr.
- Frage-Zeile: zur Frage gehört jetzt die Messmethode (parallele Verbindungen, Durchschnitt über die ganze Phase, nur bestätigte Upload-Daten, Dauer, Datenmenge) und der Hinweis, wenn der Tarif nur der Standardwert ist – damit Antworten zur Genauigkeit auf Fakten beruhen.

## 2.4.0-beta.33

- **PDF-Bericht neu gestaltet**: immer hell gedruckt (im dunklen Modus war Text weiß auf Weiß), neues Symbol, orange Akzentleiste, Abschnitts-Überschriften, helle Kacheln, Tabellen mit Zebrastreifen, Verlaufsgrafik zeigt den wirklich gemessenen Zeitraum statt 24 Stunden mit einem Strich am Rand, Kasten „Offizielle Messung“ passt sich der Textlänge an.
- **Setup**: scharf auf hochauflösenden Bildschirmen, dunkles Design im PINGdBm-Look, Fortschrittsbalken mit den einzelnen Schritten und „✓ PINGdBm ist installiert“ mit Knopf „Starten“.
- „Ping unter Last“ / „Belastungsprofil“ heißt jetzt verständlicher **Stresstest**.
- **Startfenster beim Öffnen**: sofort ein kleines Fenster „PINGdBm wird gestartet …“ mit laufendem Balken (beim ersten Start einer neuen Version „wird vorbereitet“), bis das Programmfenster da ist.

## 2.4.0-beta.32

- **Belastungsmessung auf der Startseite klar erkennbar**: „Belastungsmessung · Download 50 %“, kurze Erklärung, was gemessen wird, und „läuft seit … s · insgesamt ca. … s“.
- **Frage-Zeile versteht die Grafik**: zur Frage gehen jetzt auch die Werte der sichtbaren Grafik (Zeitraum, typischer/niedrigster/höchster Ping, die größten Ausreißer mit Uhrzeit, Ausfälle), der letzte Speedtest im Detail und die letzte Belastungsmessung – mit dem Hinweis, dass kein Bild angehängt ist.
- **Tagesprofil übersichtlicher**: Wert über jeder Säule, Einheit im Titel, Hilfslinien alle 3 Stunden, leere Grafiken (z. B. Signal ohne Mobilfunk-Router) entfallen, Hinweis „aussagekräftig nach etwa 3 Tagen“.

## 2.4.0-beta.31

- **Neues App-Symbol** aus dem Logo: silberner Tacho mit oranger Spitze und Signalbalken, scharf in allen Größen (16–256 px) – für Programmfenster, Taskleiste, .exe und Verknüpfungen.
- **Zwei Wege**: „PINGdBm-Setup.exe“ installiert fest auf diesem PC (ohne Administrator-Rechte, Startmenü, auf Wunsch Desktop-Verknüpfung, Eintrag unter Einstellungen → Apps zum Deinstallieren); „PINGdBm.exe“ bleibt portabel für den USB-Stick. Der Windows-Download enthält beide in klar benannten Ordnern plus „LIES MICH.txt“.
- Bildschirmleser: Standardaktion gezeichneter Knöpfe heißt je nach Sprache „Drücken“ / „Press“.

## 2.4.0-beta.30

- **Werkzeuge direkt in der Übersicht**: eigene Karte in der rechten Spalte mit Problem-Check, Langzeitmessung, Ping unter Last, Vorher/Nachher, Tagesprofil, PDF-Bericht, Testbericht, Messwerte-Ordner (Grundriss, Antenne, Zell-Info nur bei Mobilfunk).
- **Messungen löschen**: wählbar Speedtests, Verlauf, Empfangsvergleich/Grundriss, Berichte – alles in den Papierkorb (wiederherstellbar), danach Neustart; Einstellungen bleiben.
- Abgebrochener Speedtest wird komplett verworfen – keine Teilwerte mehr, Hinweis „Test abgebrochen – nichts gespeichert“.
- Auswahllisten (z. B. Router) sagen beim Öffnen die Anzahl, jeden Eintrag beim Durchblättern und die Wahl an.
- Doppelte Einstellungen-/Hilfe-Knöpfe in der zweiten Zeile entfernt; abgeschnittene Hinweise mit „&“ (z. B. „Hilfe & Infos“) behoben.

## 2.4.0-beta.29

- **Messgrafiken neu und verständlicher**: dünne Linien mit weicher Fläche, runde Achsenwerte (0, 100, 200 …), Phasen „Ruhe / Download / Upload“ als farbige Bereiche statt eigener Legende. Ping-Grafik jetzt wie üblich: je niedriger, desto besser; Hintergrund grün / gelb / rot = gut / spürbar / ruckelt. Unter jeder Grafik ein Satz „So liest du das“.
- „Median“ heißt überall „typisch“ (der mittlere Wert); „90 % unter“ heißt „9 von 10 Messungen unter“.
- Einstellungen: „Erklärung anzeigen“ ist zu Beginn aus, aber in der Akzentfarbe hervorgehoben.
- Festnetz-Erkennung griff nicht (Namensgleichheit mit einer anderen Funktion) – behoben; „Festnetz erkannt · volle Testdauer“ erscheint jetzt.

## 2.4.0-beta.28

- **Menüs sprechen**: Werkzeuge, Auswahlmenüs und Barrierefrei-Menü sagen den gewählten Eintrag mit der eigenen Stimme an (Bildschirmleser lesen Menüs selbst).
- Verlauf: „Werkzeuge“ und „Problem-Check“ wieder oben in der Leiste neben „Empfang vergleichen“, die Legende unten – mehr Platz für die rechte Spalte.
- Werkzeuge: Grundriss-Heatmap, Antenne ausrichten und Zell-Info erscheinen nur, wenn kein Festnetz erkannt ist (sie brauchen einen Mobilfunk-Router).
- Grundriss-Heatmap: dunkler Hintergrund, Raster wie Karopapier mit Maßstab; ohne gemessene Stellen eine klare Erklärung und ein Knopf „Jetzt Stellen messen“ statt der Meldung „Bitte links zuerst eine Stelle auswählen“.

## 2.4.0-beta.27

- Ping unter Last: Grafik war nach dem Belastungstest leer (Datenreihe wurde falsch übernommen) – behoben.
- Empfang vergleichen: das zweite Tarif-Feld ist weg (Tarif nur noch in den Einstellungen).
- Mini-Ansicht: **magnetisch** – haftet an Bildschirmrand und Taskleiste (an/aus im Menü ◐); kompakter, deutlich schmaler möglich (Logo und Schriftzug weichen zuerst).
- **Experten-Modus** für Bildschirmleser: alles wird weiter mit Namen und Wert angesagt, die langen Erklärungen fallen weg, Ergebnisse kurz.
- **Natürlichere Stimme**: die neueren Windows-Stimmen (z. B. Katja, Stefan, Aria) werden bevorzugt; Stimme im Barrierefrei-Menü wählbar, die alte Stimme bleibt als Rückfall.
- Einstellungen: neuer Abschnitt „Barrierefreiheit“ (Ansagen, Experten-Modus, Sprechtempo, Ausgabe); alle Felder haben Namen und – außer im Experten-Modus – ihre Erklärung für Bildschirmleser.
- Sprachen: Deutsch, English, Français, Español, Italiano, 中文, 日本語 (sieben statt sechzehn halb übersetzter).

## 2.4.0-beta.26

- Mini-Ansicht: zwei eigene Symbole – ⤒ „Immer im Vordergrund“ und ◉ „Festsetzen“ (nicht verschiebbar, Größe fest). Beide unabhängig an- und ausschaltbar, orange = an; die Einstellung wird gespeichert.

## 2.4.0-beta.25

- Die Live-Anzeige des PC-Datenverkehrs unten rechts ist weg: sie zählte allen Verkehr des PCs samt Protokoll-Anteil und wich deshalb vom Speedtest ab. Der aktuelle Datenverkehr bleibt in der Mini-Ansicht und unter PC → Datenverkehr.

## 2.4.0-beta.24

- **Belastungsprofil ist eine eigene Messung**: es ersetzt nicht mehr den letzten Speedtest (Startseite, „Letzter Speedtest“, „Vorher / Nachher“ zeigen den normalen Test, nicht die einzelnen Stufen).
- **Mausrad** scrollt überall das, worüber der Mauszeiger steht – Seiten der Auswertung, Listen, Textfelder, Störungsliste. Geschlossene Auswahllisten werden dabei nicht versehentlich verstellt.
- Messdetails: Zeitachse stand treppenförmig versetzt; „Ruhe“ und „Download“ lagen übereinander; Median-Beschriftungen waren am rechten Rand abgeschnitten – behoben. Gleicher Fehler im PDF der Langzeitmessung behoben.
- Ping unter Last: Werte an den Punkten stehen auf der Seite, auf der keine Linie verläuft.
- Verlauf: Störungsliste im dunklen Modus dunkel und nur so hoch wie nötig.
- **Mini-Ansicht**: an allen Rändern und Ecken in Breite und Höhe veränderbar – breit = Werte nebeneinander, hoch = untereinander. „Anheften“ hält das Fenster vorne **und** fest an seinem Platz (nicht verschiebbar, Größe fest). Das ✕ sitzt wieder rechts oben (Ursache: Variablenname).

## 2.4.0-beta.23

- **Festnetz oder SIM-Karte wird erkannt** (Windows: Mobilfunk im PC oder „getaktete Verbindung“; Signalwerte des Routers; gewählter Anschluss). Bei Festnetz läuft der Speedtest die volle Zeit (bis 3 GB), bei Mobilfunk oder unklarem Anschluss gilt das Datenlimit. Abschaltbar in den Einstellungen.
- Startseite zeigt, was erkannt wurde („Festnetz erkannt · volle Testdauer“); „Datenlimit erreicht“ heißt jetzt „kürzer gemessen (Datenlimit)“.

## 2.4.0-beta.22

- Startseite: Fehler „Methode nicht gefunden: System.String.Split(Char, StringSplitOptions)“ behoben (die mitgelieferte, unter Linux vorübersetzte Anzeige-Bibliothek passte nicht zu Windows; sie wird jetzt wieder auf dem PC selbst übersetzt – nur Windows-Builds liefern sie fertig mit).
- Mini-Ansicht: Breite lässt sich am linken und rechten Rand wie bei jedem Windows-Fenster ziehen; die Knöpfe (✕ ganz rechts) werden nach jeder Größenänderung neu angeordnet.

## 2.4.0-beta.21

- **Schnellerer Start**: der Verlauf der letzten 24 Stunden wird deutlich schneller eingelesen, die Startanimation ist etwa 10 % kürzer.
- **Sanfter Übergang** von der Startanimation ins Programm: Navigation und Startseite blenden weich ein.
- **Kein Einstellungsfenster mehr beim ersten Start** – stattdessen ein dezenter, gut sichtbarer Hinweis „Tipp: kurz einrichten (Router & Tarif)“ auf der Startseite. Messen geht sofort.
- Speedtest: der **Ping in Ruhe** wird gleich nach seiner Messung angezeigt, nicht erst am Ende.
- Ping unter Last: Upload-Stufen schlugen fehl („Ungültiger URI“) – behoben. Werte an den Punkten bleiben im Bild und liegen nicht mehr auf der Linie (Download oberhalb, Upload unterhalb).
- Auswertung und Info-Fenster: kein heller Rahmen mehr um die Seiten; lange Seiten lassen sich scrollen.

## 2.4.0-beta.20

- Verlauf: „Legende“, „Problem-Check“ und „Werkzeuge“ stehen unten in der rechten Spalte untereinander – keine Überlappung mehr mit „Empfang vergleichen“.
- Alle Fenster öffnen sich mittig über dem Programmfenster; Auswertung und Speicher-Analyse haben dieselbe Höhe.
- Listen: der weiße Rest der Kopfzeile (über der Scrollleiste) ist im dunklen Modus dunkel.
- Auswertung: leere Seiten haben einen großen Knopf „Jetzt einen Speedtest machen“ bzw. „Neues Belastungsprofil messen“.

## 2.4.0-beta.19

- **Ein Fenster „Auswertung“** statt mehrerer: Seiten „Letzter Speedtest“, „Ping unter Last“ und „Vorher / Nachher“.
- **Vorher / Nachher** ohne „merken“: zwei beliebige der letzten zehn Speedtests auswählen; Uhrzeiten stehen in den Spaltenköpfen.
- **Ping unter Last**: Kurven wurden nicht gezeichnet (Fehler beim Zusammenstellen der Datenreihen) – behoben; Werte an jedem Punkt, Legende in der Grafik, Dauer und Datenmenge, Auswahl eines früheren Profils zum Vergleich. Upload-Stufen werden auch gemessen, wenn der Download viel Datenbudget gebraucht hat; was nicht gemessen werden konnte, steht als Hinweis da.
- **Messdetails-Grafiken** mit Einheiten (Mbit/s, ms), Zeitachse in Sekunden, farbigen Phasen (Ruhe / Download / Upload), Legende in der Grafik und Median-Linie mit Wert je Phase.
- **QoS-Hinweis passend zum gewählten Router** (FRITZ!Box, TP-Link, GL.iNet, Teltonika, Zyxel, Mobilfunk-Router, sonstige) mit Menüpfad und Richtwerten (90 % der Messung).
- Speicher-Analyse: Ordneransicht – ein Klick öffnet den Ordner in der Liste, Doppelklick im Explorer. Doppelte Dateien als Gruppen mit Überschrift („Gruppe 3 · je 6,5 GB · 2 gleiche Dateien“) und Status bleibt / anhakbar / geschützt; nicht anhakbare Zeilen ohne Kästchen.
- Knöpfe zeigen den orangen Rahmen nur noch bei Bedienung mit der Tastatur; „Legende“ ist orange, solange sie offen ist.

## 2.4.0-beta.18

- Belastungsprofil öffnete sich nach jedem normalen Speedtest (leeres Fenster) – behoben. Es ist jetzt als „Erweiterter Test: Ping unter Last“ direkt auf der Startseite unter der Langzeitmessung erreichbar; die Auswertung erscheint nur nach diesem Test.
- Speicher-Analyse: „Übersicht in Grafiken“ zeigt wieder alle vier Diagramme. Klick auf eine Dateiart zeigt, in welchen Ordnern sie liegt; Klick auf einen Ordner öffnet eine Ordneransicht wie im Explorer, mit Größe und Anteil, Doppelklick geht tiefer. Die größten Dateien erklären, was sie sind (z. B. KI-Modell, Grafiktreiber-Cache, virtuelle Festplatte). Doppelte Dateien laden schneller.
- Knopf „Kompaktmodus“ unter der Router-Zeile entfernt (das Symbol oben rechts reicht). Bei Routern ohne Anmeldung steht statt eines grauen Feldes „Kein Passwort nötig“ mit Erklärung.

## 2.4.0-beta.17

- **Belastungsprofil** (Werkzeuge): Download und Upload je mit voller Geschwindigkeit und gedrosselt auf 25/50/75 %, Ping läuft mit. Grafik „Auslastung → zusätzliche Verzögerung“ mit Zonen (kaum spürbar / spürbar / ruckelt), Tabelle mit Median, 90-%-Wert und verlorenen Antworten, Urteil in Worten, Datenverbrauch wird vorher genannt. Gespeichert in measurements\load-steps.
- **Vorher / Nachher**: Messung als „Vorher“ merken (mit Notiz, z. B. „Priorisierung aus“), am Router etwas ändern, neu messen und vergleichen – Werte nebeneinander mit besser/schlechter, bei Belastungsprofilen beide Kurven übereinander.
- Messdetails: Upload-Kurve lag zeitlich falsch (Sekunden der Upload-Phase statt seit Teststart) – behoben, ältere Messungen werden beim Anzeigen korrigiert. Download jetzt wirklich blau. „Weitere Angaben“ zeigt die tatsächliche Testdauer statt „0 s“.

## 2.4.0-beta.16

- Behoben: Fehler „Kein Konstruktor für Drawing.Pen“ und „falsches Format“. Ursache: eine Hilfsvariable `$c` überschrieb die Farbtabelle `$C` (PowerShell unterscheidet keine Groß-/Kleinschreibung). Alle betroffenen Stellen umbenannt.

## 2.4.0-beta.15

- Fehlermeldungen ohne Zeilennummer nennen jetzt die Programmstelle; measurements\problem-reports.txt enthält den vollständigen Ablauf. Bereichswahl in der Leiste ohne Zahlen-Umwandlung, die fehlschlagen kann.
- PINGdBm.exe zusätzlich als ZIP (manche Browser blockieren den Download einzelner .exe-Dateien).

## 2.4.0-beta.14

- Fehler „Auf das verworfene Objekt kann nicht zugegriffen werden“ beim Schließen von Fenstern (z. B. Hilfe & Infos) behoben.
- Router-Passwort: Feld, Beschriftung und „merken“ erscheinen im Hauptfenster nur noch bei Huawei/ZTE (sonst wird kein Passwort gebraucht).
- Eingabefelder: obere Rahmenlinie wird nicht mehr von der Beschriftung verdeckt; Knöpfe und Felder auf Karten ohne dunkle Ecken.
- Hilfe & Infos: heller Rahmen um den Text entfernt; im Hilfe-Modus verdeckt kein Hinweisfenster mehr den nächsten Knopf.
- Hauptfenster für Bildschirmleser: Routerwahl, Adresse, Passwort, „Name der Stelle“, „Messen“ und alle anderen Bedienelemente haben Namen und Erklärung.

## 2.4.0-beta.13

- **Einheitlicher Look**: alle Knöpfe rund und flach (Akzent für die Hauptaktion), Auswahllisten und Eingabefelder ohne helle Windows-Rahmen, dunkle Listenköpfe, keine seitlichen Scrollbalken und keine weiße Ecke mehr.
- **Einstellungen neu**: aufgeräumt in Abschnitten (Grundlagen, Router & Verbindung, Tarif & Speedtest, Hinweise & Aussehen), mehr Luft, Erklärungen unter der Zeile. Das Router-Passwort erscheint nur noch bei Huawei/ZTE.
- **Hilfe & Infos**: Seitenwahl oben wie die Hauptleiste statt grauer Reiter.
- **Barrierefrei überall**: Im Hilfe-Modus funktionieren Klicks weiter; jedes Feld, jede Kachel (Standort, 5G/4G, Ping, Datenrate) und jeder Knopf erklärt sich; die Verlaufsgrafik und die Detail-Grafiken werden in Worten beschrieben. In allen Extra-Fenstern (PC, Gaming, Details …): F1 liest das Fenster vor, F5 Hilfe-Modus, Tab sagt jedes Feld an.
- **Speicher-Analyse**: neue Seite „Übersicht in Grafiken“ (größte Ordner, Dateiendungen, Alter, Dateigrößen). Aufräumen mit Häkchen – nur in Downloads/Desktop/Dokumente/Bilder/Videos/Musik, nie System-, Programm-, Cloud- oder kürzlich geänderte Dateien, von Duplikaten bleibt immer eine Kopie; alles nur in den Papierkorb, mit Bestätigung und erneuter Prüfung direkt davor; Protokoll in measurements\recycled-files.txt.
- Miniansicht: Absturz beim Öffnen behoben.
- Lizenz: © 2026 Jan Kiaulehn (MIT).

## 2.4.0-beta.12

- **Bildschirmleser**: Alle gezeichneten Teile (Leiste, Startseite mit Ergebnis und Kacheln, Meldungsfenster) haben jetzt Namen und Rollen für NVDA, JAWS und die Windows-Sprachausgabe. Eingabefelder bekommen automatisch den Namen ihrer Beschriftung.
- **Keine doppelte Stimme**: Läuft ein Bildschirmleser, gehen die Ansagen an ihn (UI-Automation-Benachrichtigung) statt an die Windows-Stimme. Ausgabe wählbar: automatisch / Windows-Stimme / nur Bildschirmleser. Läuft beim Start ein Bildschirmleser, sind die Ansagen von selbst an.
- **Sprechtempo** in fünf Stufen (F7/F8 oder Menü). F9 öffnet das Menü Barrierefrei, Strg+1…6 wechselt den Bereich, Pfeiltasten gehen von Knopf zu Knopf (sichtbarer Fokusrahmen). Im Hilfe-Modus wird auch per Tastatur erklärt.
- **Miniansicht**: ◉ fixiert statt des Textes „Immer vorne“; am rechten Rand schmaler ziehen bis auf einen Wert, die Breite bleibt gespeichert; an Logo und Titel verschiebbar.
- **Öffentliche Version**: Hilfe-Text und „Über“ auf den aktuellen Stand gebracht, Router-Liste nach Anschlussart sortiert und verständlicher beschriftet (DSL/Kabel/Glasfaser/Mesh: „Beliebiger Router“, FRITZ!Box: „Datenverkehr live (Beta)“). Veraltete Übersetzungen dieser Texte entfernt (Englisch als Ersatz).
- **PINGdBm.exe**: eine einzelne Datei (kleiner Starter, Quelltext in launcher/), entpackt sich in `PINGdBm-App` daneben und behält Messwerte und Einstellungen bei Updates. Bauen mit build/Build-Exe.ps1 (Windows, ohne Zusatzsoftware) oder build/build-exe.sh; GitHub Actions baut Releases automatisch.
- Neues README mit Bildern, SECURITY.md (SmartScreen/Virenscanner erklärt), Issue-Formulare, .gitattributes/.gitignore.

## 2.4.0-beta.11

- **Hell/Dunkel sofort**: Der Wechsel passiert jetzt im laufenden Programm, ohne Schließen und Neustart (auch über die Einstellungen).
- **Speicher-Analyse hängt nicht mehr**: Laufwerke und Papierkorb werden im Hintergrund abgefragt (ein schlafendes oder getrenntes Laufwerk blockierte vorher das Fenster). Die Analyse-Threads laufen mit niedriger Priorität, Fehler darin können das Programm nicht mehr beenden.
- Die Knöpfe „Doppelte Dateien“ und „Was man aufräumen könnte“ reagieren auch während der Analyse (Hinweis, dass das Ergebnis gleich kommt); am Ende wird der gewählte Bereich angezeigt.

## 2.4.0-beta.10

- **Speicher-Analyse schneller und mit Ladebalken**: startet sofort beim Öffnen; der Balken zeigt Schritt 1 (Dateien lesen, mit Prozent bei ganzen Laufwerken, sonst gleitender Balken) und Schritt 2 (doppelte Dateien suchen, mit Prozent). Die größten Dateien erscheinen schon während des Suchens.
- Mehrere Ordner werden gleichzeitig gelesen; doppelte Dateien erst per schnellem Fingerabdruck (Anfang, Mitte, Ende) vorsortiert, dann mehrere Dateien gleichzeitig mit dem schnellen SHA-256 von Windows verglichen; Dateien über 64 MB über 16 verteilte Stücke. Laufwerke werden erst nach dem Öffnen des Fensters abgefragt.

## 2.4.0-beta.9

- **Miniansicht minimalistisch**: kein Speedtest, kein Live-Knopf, keine Infozeile mehr – nur drei Werte. Klick auf einen Wert wählt, was dort steht; die Auswahl, die Position und die Transparenz (◐, 10–50 %) bleiben gespeichert. Werte, die nur ein Test liefern kann, kommen aus dem letzten Speedtest (Herkunft im Tooltip). ⤢ öffnet das Hauptfenster.
- **Einstellungen** haben ein echtes Zahnrad statt des sonnenähnlichen Symbols.
- **Hell/Dunkel** per Klick in der Leiste (kurzer Neustart, Messungen bleiben).
- **Barrierefrei** (Figur in der Leiste): **Vorlesen** mit der Windows-Stimme (Start, Testphasen, Ergebnis mit Tarif-Prozent und Note, alle Meldungen, Hilfe-Texte) und **Große Ansicht mit starkem Kontrast**. Tasten F1 Hilfe, F2 Test starten/abbrechen, F3 Ergebnis, F4 Verbindung, F6 Vorlesen an/aus. Eigene Startdateien Start-Vorlesen.bat und Start-GrosseAnsicht.bat. Bildschirmleser bekommen Name und Ergebnis des Startbereichs.
- **Hilfe-Modus** kennt jetzt die Testergebnisse: Tacho (laufender Wert bzw. Ergebnis), „Nochmal messen“, „Details ansehen“ und die Einschätzungen (Streaming, Videocalls, Gaming).
- **Speicher-Analyse**: Absturz behoben. Duplikat-Liste wird in C# sortiert und sicher gelesen, Papierkorb-Größe mit einem schnellen Windows-Aufruf statt Liste aller Dateien, alle Schritte abgesichert.
- **Sicherheitsnetz**: Ein Fehler in einem Knopf oder Timer beendet das Programm nicht mehr, sondern wird in measurements\problem-reports.txt notiert und einmal angezeigt.

## 2.4.0-beta.8

- **Tacho**: Skala mit gleichen Abständen zwischen den Zahlen (0 · 10 · 50 · 100 · 250 · 500 · 1k · 2,5k · 5k · 10k in Deutschland, wo es bis 10 Gbit/s gibt; sonst bis 3 Gbit/s). Text und Tacho stehen als ein Block zusammen in der Mitte.
- **Messdetails** (»Details ansehen« oder Klick auf eine Kachel): Grafiken für Geschwindigkeit und Ping während der Messung (in Ruhe, beim Download, beim Upload, verlorene Antworten), vollständige Statistik und Hinweise »Was auffällt«. Dafür werden jetzt auch die einzelnen Ping-Werte gespeichert.
- **Langzeitmessung** 1–24 Stunden, alle 5–60 Minuten, übersteht einen Neustart des Programms; danach Auswertung (Quoten ≥ 90 % / < 50 % des Tarifs, Stundenprofil, Ausfälle) und **PDF-Messprotokoll** mit PINGdBm-Siegel, allen Messungen und Prüfsumme. Ausdrücklich kein amtlicher Nachweis.
- Automatische Messungen: zusätzlich alle 3, 4, 6, 12 Stunden und 1× am Tag.
- **Festplatten-Check** filigran: schlanke Zeilen ohne Kästen, eigene Symbole für SSD, NVMe, Festplatte (HDD) und USB, Zustand farbig.
- **PC-Bereich**: nach jedem Werkzeug geht es zurück zur Übersicht.
- **Hilfe-Modus**: »?« in der Leiste, dann auf etwas zeigen – Erklärung mit aktuellen Werten; Esc beendet.
- Dunkle, umbrechende Tooltips statt großer weißer Kästen (auch in der Miniansicht); Menüs (Werkzeuge, Miniansicht) im PINGdBm-Look; Zahlenfelder in den Einstellungen dunkel.

## 2.4.0-beta.7

- **Miniansicht modern**: ohne Windows-Rahmen und ohne helle Titelleiste, dunkel, runde Ecken (Windows 11), an freien Stellen verschiebbar, × zum Schließen; »Immer vorne« als flaches Kästchen.
- Systeminfo: Während des Ladens keine leeren Tabellenlinien mehr; Tabellenköpfe dunkel.
- »Platz finden« heißt jetzt **»Empfang«** (»Empfang vergleichen«, »Stelle« statt »Platz«). Der Bereich wird ausgeblendet, wenn der PC per LAN-Kabel an einem Festnetz-Router hängt – dort ist die Stelle egal.
- Startseite: neuer Link **»Netz in meiner Gegend ↗«** (nur Deutschland) zu den offiziellen Karten der Bundesnetzagentur; der Ort wird dort selbst eingegeben, PINGdBm sendet keinen Standort.
- Neuer Bereich **»PC«** mit Zusatzwerkzeugen (klar getrennt von der Internet-Messung):
  - **Festplatten-Check**: Zustand, Abnutzung (SSD), Temperatur, Betriebsstunden, Fehler; Ampel gut/beobachten/sichern!; Details auf Wunsch mit Administratorrechten.
  - **Speicher-Analyse**: Anteil von Videos, Bildern, Musik, PDF, Dokumenten, Archiven/Sicherungen, Installationsdateien, Programmen, Spielen, Programmdaten, System; die 20 größten Dateien; doppelte Dateien (gleicher Inhalt); Aufräum-Kandidaten. Löscht nie etwas.
  - **Datenverkehr**: live Empfangen/Senden mit Kurve, Programme mit Internetverbindung samt Signatur-Prüfung, Zustand des Virenschutzes. Warnung (abschaltbar) nur bei Funden des Virenschutzes oder wenn er ausgeschaltet wird.
- Unten rechts im Hauptfenster: aktuelle Datenrate ↓/↑, Klick öffnet den Datenverkehr.

## 2.4.0-beta.6

- Behoben: Absturz nach der Startanimation (»Panel … op_Multiply«). Eine Variable der Einrichtung hieß wie der Zoomfaktor (PowerShell unterscheidet keine Groß-/Kleinschreibung).
- Behoben: »Fragen« meldete »Die Argumenttypen stimmen nicht überein«. Die Messwerte werden jetzt einzeln und fehlertolerant gesammelt; Fehlermeldungen nennen die Zeile.
- Kein PowerShell-Fenster mehr neben dem Programm: Start über `conhost --headless` (Windows Terminal ignoriert »versteckt«), zusätzlich blendet sich das Programm das Konsolenfenster selbst aus. Fehlersuche: Start-DebugConsole.bat zeigt die Konsole weiter.
- Schnellerer Start: Die C#-Teile werden nur beim ersten Start übersetzt und als DLL im Ordner `cache` (im Programmordner) gespeichert.
- Startanimation ruckelt nicht mehr: Während sie läuft, warten die übrigen Zeitgeber (gemessen wird im Hintergrund weiter). Vorher steht »PINGdBm wird gestartet …«.
- Diagnose: Fortschritt in Prozent, Balken, Sekunden und zuletzt geprüfter Punkt. »Router neu starten« erscheint nur noch, wo es geht (der graue Knopf war unlesbar).
- Auswahllisten im neuen Look: Router-Liste zeigt das Modell groß und Anschlussart/Hinweis leise rechts daneben, Markierung in der Akzentfarbe; Rahmen und Pfeil im Windows-Dunkelmodus. Kontrollkästchen flach mit Akzentfarbe, dunkle Scrollbalken.
- Platzsuche: Anleitungstext wird nicht mehr abgeschnitten.
- Miniansicht: Werte springen nicht mehr zwischen Zahl und »–«; der letzte Wert bleibt bis zu 8 s stehen, bis ein neuer kommt. Eigener, gut sichtbarer Knopf oben in der Leiste.
- **Neu: Gaming-Check** (oben »Gaming«): eine Minute lang 10 Pings pro Sekunde, live als Grafik; Ergebnis mit Ping, Jitter, Paketverlust, Lag-Spitzen und Bewertung für Shooter, MOBA/Sport und Strategie/MMO, dazu ein Tipp. Ergebnisse in measurements/gaming-checks.csv. FPS hängen vom PC ab und werden nicht gemessen (Hinweis im Fenster).
- Schmale Fenster: In der Leiste steht dann nur der farbige Zustandspunkt.

## 2.4.0-beta.5

- Behoben: Das Logo am Anfang war weiterhin nicht zu sehen; stattdessen kam sofort die Startseite und danach das Einstellungsfenster. Die Startanimation liegt jetzt in der Startseite selbst (Navigationsleiste und Fragezeile sind währenddessen ausgeblendet), blendet am Ende weich ab, danach erscheinen Startseite und – beim ersten Start – die Einrichtung. Falls beim Zeichnen etwas schiefgeht, geht das Programm trotzdem weiter und notiert den Grund in measurements/start-errors.txt.
- Hintergrund ohne Farbverlauf: Auf vielen Bildschirmen zeigte der dunkle Verlauf sichtbare Stufen hinter dem Tacho. Jetzt eine einzige ruhige Farbe.
- System: Beim Öffnen steht sofort »Systeminfos werden gelesen …« mit dem gerade gelesenen Teil (z. B. »Grafikkarte (3 von 9)«) und einem Fortschrittsbalken.

## 2.4.0-beta.4

- **Router-Adresse automatisch**: Bei jedem Start übernimmt das Programm die Adresse des Routers, mit dem der PC gerade verbunden ist (Windows-Standardgateway). Eine von Hand eingetragene Adresse bleibt fest; »Automatisch« in den Einstellungen schaltet zurück. Vorher stand immer 192.168.8.1 drin.
- **Tacho ruhiger und edler**: dünner Bogen ohne Leuchtschichten, feine Striche, Zahlen außen, schlanker Zeiger. Kein Lichtschein mehr hinter dem Tacho (auf dunklen Bildschirmen waren Ringe zu sehen). Startseite insgesamt kleiner und leichter (Schriften, Knöpfe, Kacheln).
- **Zeiger**: läuft flüssiger (während der Bewegung wird nur noch der Tacho neu gezeichnet) und gleitet nach dem Ergebnis von selbst zurück auf 0; die Zahl bleibt stehen.
- Behoben: Die große Zahl im Tacho fehlte während und nach dem Test (PowerShell machte aus »keine Zahl« einen leeren Text).
- Behoben: Die Startanimation mit Logo lief unsichtbar hinter der Startseite. Sie liegt jetzt über dem ganzen Fenster.
- **Einstellungen mit Erklärungen**: zu jedem Punkt auf Wunsch eine Erklärung – was es ist, wo man die Angabe findet, wie man sie eingibt, Vor- und Nachteile. Beim ersten Start sind die Erklärungen eingeschaltet. Das Router-Passwort kann jetzt auch hier eingegeben werden.
- **Fragezeile** unten im Fenster: Frage eintippen, »Fragen« – öffnet die Google-Suche im KI-Modus. Vorher zeigt ein Fenster alle Messwerte, die mitgeschickt werden könnten (nur technische, keine personenbezogenen Daten); man wählt: mit Werten, nur Frage oder abbrechen. Siehe docs/PRIVACY.md.
- Behoben: Die Einstellungen zeigten das Routermodell vom Programmstart statt des aktuellen.

## 2.4.0-beta.3

- Behoben: Band-Anzeige bei Huawei-Routern mit neuer Firmware (z. B. 5G CPE 5s H153-381). Statt „B20“ (aus „20MHz@1600(B3)“ gelesen) stehen jetzt die echten Bänder, z. B. „B3 + n78 + n28“.
- Ein langsamer Ping (über 300 ms) gilt nicht mehr als Störung, solange gerade viele Daten laufen (Speedtest, Download, Streaming). Das ist Last, kein Ausfall – vorher löste es unnötige automatische Problem-Checks aus.
- Gesehen in echten Messungen am H153-381 (o2): ohne Last 30–40 ms Ping, unter Last kurzzeitig 500–1100 ms.

## 2.4.0-beta.2

- Behoben: Absturz beim Klick auf „Test starten“ („op_Multiply“) – eine Rechnung für die Restzeit wurde von PowerShell als Liste gelesen.
- Startseite: auf großen Bildschirmen größer und mittig, Lichtschein hinter dem Tacho dezenter.
- Diagramme: weicher Farbverlauf statt harter Farbstreifen; überall gilt „oben = besser“ (Ping-Achse umgedreht: niedriger Ping oben).
- Meldungen und Fragen im PINGdBm-Look statt grauer Windows-Fenster; dunkle Titelleisten unter Windows 10/11.
- Ergebnis der Platzsuche als Rangliste (bester Platz hervorgehoben, Download/Upload/Ping, Vergleichsbalken).
- Fortschrittsbalken der Platzmessung im neuen Look.

## 2.4.0-beta.1

- **Neues Design „Glut“**: dunkles Design mit orangem Akzent nach dem gewählten Entwurf; heller Modus als Gegenstück; Akzentfarbe wählbar (Orange, Blau, Violett, Grün); „Wie Windows“ folgt der Windows-Einstellung. Gilt für das ganze Programm inklusive Dialoge.
- **Neue Startseite „Messen“** mit Navigation oben (Messen · Platz finden · Verlauf · Diagnose · System), großem Tacho, Startknopf und drei Wertekacheln. Der Speedtest läuft im Hauptfenster, das separate Speedtest-Fenster ist entfernt.
- **Speedtest-Ablauf**: vier Phasenbalken mit echtem Fortschritt, Gesamtprozent und höchstmöglicher Restzeit; Zeiger gedämpft (keine Sprünge), Zahl nur 4× pro Sekunde (Mittel der letzten Sekunde); deutliche Ergebnisansicht mit Urteil für Streaming, Videocalls und Gaming, Spanne „meist X–Y“ und Tarifanteil; der Zeiger bleibt auf dem Ergebnis stehen.
- **Messdauer richtet sich nach der Genauigkeit**: Download und Upload enden, sobald drei aufeinanderfolgende 1-Sekunden-Mittel um höchstens 10 % auseinanderliegen (frühestens 4 s nach dem Anlauf, höchstens 15 s / 12 s). 6 parallele Verbindungen.
- **Startanimation neu**: läuft im Programmfenster (kein Extra-Fenster), Logo taucht aus dem Schatten auf, Endbild steht länger, weiche Überblendung in die fertige Startseite. Kein Klick nötig (Klick oder Taste überspringt).
- **Logo und Icon** in der Akzentfarbe (dBm farbig), README-Logo orange.
- **Neu: Systeminfo** (Bereich „System“): Windows, Prozessor, Grafik (bei NVIDIA mit Temperatur), Arbeitsspeicher, Laufwerke mit Zustand, Netzwerk/WLAN, Akku, Geräte mit Problemen aus dem Geräte-Manager. Nur Windows-Bordmittel, kein Treiber.
- Behoben: IP-Feld im Einrichtungsassistenten war ausgegraut; Schließen über das X während eines Tests fragt jetzt nach; Einrichtungsassistent erscheint nach der Startanimation im Programm.
- Aufgeräumt: Beta-Berichte nach `docs/history/`.
- Neue Texte vollständig auf Deutsch und Englisch; die übrigen 14 Sprachen zeigen neue Texte vorerst auf Englisch.

## 2.2.0

- Neuer Name: **PINGdBm** (vorher Signal-Finder), neues Logo
- Neue Startanimation im Stil des Logos: Tachonadel schwingt aus, Skala leuchtet blau auf, Schriftzug blendet ein (ca. 2,5 s, Klick überspringt, abschaltbar)
- Neues Programm-Icon (kleiner Tacho)
- Startdatei heißt jetzt `Start-PINGdBm.bat`, Skript `PINGdBm.ps1`

## 2.1.0

- Grafik neu: oben Ping, Mitte 5G, unten 4G – je Netz Qualität (dB, links) und Empfang (dBm, rechts) in einem Diagramm; leere Diagramme sagen jetzt, warum (Router nicht verbunden / hier kein Signal)
- Speedtest: Testdauer wählbar (30 s bis 1 h, Standard 2 min mit 3 Runden), Ping und Paketverlust laufen die ganze Zeit, Min/Max für Download, Upload und Ping, Anteil vom Tarif ohne Deckelung, übersichtlichere Anzeige
- Upload mit 4 statt 2 Verbindungen (genauere Werte bei schnellen Leitungen)
- Datenlimit-Standard 300 MB (gilt für den ganzen Test)
- Router-Liste: mehr Huawei-Modelle, ZTE und Netgear (Beta, Signalwerte versuchsweise), FRITZ!Box, TP-Link, Teltonika, Zyxel, GL.iNet, Alcatel/TCL
- Hinweis bei der Platzmessung: »Router und Antenne nicht bewegen«

## 2.0.0

- Neu: 16 Sprachen (DE, EN, FR, ES, IT, PT, NL, PL, TR, RU, UK, AR, HI, ZH, JA, KO), inkl. Rechts-nach-links für Arabisch
- Neu: Einrichtungsassistent beim ersten Start (Sprache, Land, Router, Tarif Down/Up, Datenlimit)
- Neu: Länderauswahl mit Regulierungsbehörde und offiziellem Messtool (`data/countries.csv`)
- Neu: Speedtest Pro – Upload, Ping unter Last mit Bufferbloat-Note, Jitter, Paketverlust, DNS-Zeit, Datenlimit, Tagesverbrauch
- Neu: Automatische Messungen und Tagesprofil nach Uhrzeit
- Neu: Grundriss-Heatmap
- Neu: Antenne ausrichten (1-Sekunden-Werte, bester Wert)
- Neu: Zellinfo mit Erklärungen
- Neu: PDF-Bericht (2 Seiten)
- Neu: Windows-Benachrichtigung bei Ausfall / Rückkehr
- Neu: Tester-Bericht und Issue-Vorlagen für GitHub
- Neu: Info-Fenster mit Hilfe/FAQ, Mindestanforderungen, Datenschutz, Land, Über
- Neu: Startanimation (abschaltbar), Programm-Icon
- Neu: Selbsttest (`-SelfTest`) und GitHub-Actions-Prüfung
- Geändert: Messordner heißt jetzt `measurements`, Einstellungen `settings.ini` (alte `einstellungen.txt` wird übernommen)

## 1.0.0

- Erste Version: Live-Signal, Grafik, besten Platz finden, Download-Speedtest, Problem-Check, CSV-Aufzeichnung
