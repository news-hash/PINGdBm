# Häufige Fragen / FAQ

**Windows sagt »Der Computer wurde durch Windows geschützt« oder die Skripte starten nicht.**
Dateien aus dem Internet sind markiert. Vor dem Entpacken: Rechtsklick auf die ZIP → Eigenschaften → »Zulassen« anhaken → OK. Alternativ im SmartScreen-Fenster »Weitere Informationen → Trotzdem ausführen«.

**Ich sehe keine 5G/4G-Werte.**
Signalwerte liefern nur Huawei-HiLink-Router, oft erst nach Anmeldung mit dem Passwort der Router-Oberfläche (nicht dem WLAN-Passwort). Bei anderen Routern misst das Programm Ping, Ausfälle und Geschwindigkeit.

**Der Speedtest ist langsamer als mein Tarif.**
Im Mobilfunk teilen sich alle Nutzer einer Funkzelle die Kapazität, abends ist oft mehr los. Teste zu verschiedenen Zeiten oder aktiviere »Automatisch messen« und schau ins Tagesprofil. Auch WLAN zwischen Laptop und Router kann bremsen – zum Vergleich per Kabel messen.

**Was bedeutet »Ping unter Last« / die Note A+ bis F?**
Wie stark die Reaktionszeit steigt, wenn die Leitung voll ausgelastet ist (»Bufferbloat«). Steigt sie stark, ruckeln Videocalls, sobald jemand etwas herunterlädt. A+/A ist ideal.

**Wie funktioniert der Grundriss?**
Werkzeuge → Heatmap auf Grundriss. Foto oder Skizze deiner Wohnung laden (oder leeres Raster). Links einen gemessenen Platz wählen und auf die Stelle im Plan klicken. Ab zwei Punkten färbt das Programm die Fläche dazwischen ein (Interpolation) – je mehr Plätze, desto genauer. Als Bild speichern möglich.

**Wie viel Datenvolumen verbraucht das?**
Nur der Speedtest nennenswert – Standard max. 300 MB pro Test, einstellbar. Die Einstellungen zeigen bei Auto-Messung eine Schätzung pro Tag. Bei begrenztem Volumen Limit senken und Auto-Messung aus lassen.

**Kann ich mit den Messungen meinen Anbieter in Anspruch nehmen?**
Nein, dafür zählt das offizielle Messtool deines Landes (Info-Fenster → »Dein Land«). In Deutschland: App »Breitbandmessung Nachweisverfahren Mobilfunk« der Bundesnetzagentur. Der PDF-Bericht hilft aber gut beim Gespräch mit dem Anbieter.

**Ist der Router-Neustart gefährlich?**
Nein, das entspricht Stecker ziehen. 2–3 Minuten kein Internet.

**Läuft das auf Mac, Linux, Android?**
Nein, nur Windows 10/11.

**Kostet das etwas?**
Nein. MIT-Lizenz, keine kostenpflichtigen Bibliotheken oder Dienste.

**Wo melde ich Fehler?**
GitHub → Issues → »Fehler melden«. Hilfreich: Ausgabe von `Start-DebugConsole.bat` und der Tester-Bericht.

**Wie entsteht das Urteil „Streaming / Videocalls / Gaming“?**
Nach festen, offenen Regeln (keine Fremdbewertung):
- Streaming: Download ab 25 Mbit/s sehr gut, ab 10 gut, ab 5 eingeschränkt; Paketverlust über 2 % stuft eine Stufe ab.
- Videocalls: sehr gut bei Download ≥ 10, Upload ≥ 5 Mbit/s, Ping unter Last ≤ 100 ms, Jitter ≤ 30 ms, Verlust < 1 %; gut bei ≥ 4 / ≥ 2 Mbit/s und ≤ 150 ms.
- Gaming: sehr gut bei Ping ≤ 30 ms, Anstieg unter Last ≤ 30 ms, Jitter ≤ 10 ms, Verlust < 0,5 %; gut bei ≤ 60 / ≤ 80 / ≤ 20 ms und < 1 %; eingeschränkt bis 100 ms.

**Warum dauert der Speedtest mal kürzer, mal länger?**
Download und Upload laufen so lange, bis der Wert stabil ist (drei 1-Sekunden-Mittel liegen höchstens 10 % auseinander), frühestens 4 Sekunden nach dem Anlauf und höchstens 15 bzw. 12 Sekunden. Eine gleichmäßige Leitung ist schneller fertig als eine schwankende. Das Datenlimit kann den Test früher beenden; das wird angezeigt.

**Kann ich PINGdBm blind oder ohne Maus bedienen?**
Ja. F1 nennt alle Tasten, F2 startet einen Test, F3 sagt das Ergebnis an, F4 die Verbindung. Tab wechselt zwischen den Bereichen, die Pfeiltasten gehen von Knopf zu Knopf. Läuft NVDA, JAWS oder die Windows-Sprachausgabe, gehen die Ansagen an deinen Bildschirmleser – in deinem Tempo, ohne zweite Stimme. Ohne Bildschirmleser spricht die Windows-Stimme; das Tempo stellst du mit F7/F8 oder im Menü »Barrierefrei« (F9) ein.

**Was ist der Unterschied zwischen PINGdBm.exe und der ZIP?**
Keiner im Programm. Die .exe ist eine einzige Datei und packt sich beim ersten Start in den Ordner `PINGdBm-App` daneben aus. Die ZIP ist dieser Ordner zum Selbst-Entpacken. Messwerte und Einstellungen bleiben bei einem Update der .exe erhalten.
