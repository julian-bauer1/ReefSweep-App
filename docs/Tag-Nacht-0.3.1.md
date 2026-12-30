# Tag und Nacht in ReefSweep 0.3.1

Die Änderungen betreffen ausschließlich die Flutter-App. Referenzen sind
Stepper `47cc9fa` (Hardstop ohne StallGuard) und Servo `dd0c447` (0.2.2).

## Stepper im Alltag

1. **Punkte & Grenzen** öffnen. Ein neuer Punkt teilt den letzten Abschnitt in zwei Teile. Verschieben oder den Winkel direkt eingeben. Bis zu fünf innere Punkte sind möglich.
2. **Punkte speichern** und den gemeinsamen Bereich bestätigen. Die Geometrie betrifft auch die unter **Erweitert** sichtbaren Profile. Die Firmware behält Werte nach Abschnittsnummer bei. Entfernen löscht den letzten Abschnitt mitsamt seinen Werten. Änderungen an Grenzen können den aktuell gefahrenen Bereich ändern.
3. **Tag** öffnen, den neuen Abschnitt bewusst einschalten und sein Tempo prüfen. Die Firmware legt ihn inaktiv mit 12 °/s an. Bis zur Aktivierung kann sich der gefahrene Bereich verkürzen. Tempo gilt in beiden Richtungen. Eine Pause von 0 s bedeutet Durchfahrt. **Tag speichern** und bei **Nacht** wiederholen.
4. **Zeitplan** öffnen und die beiden Startzeiten festlegen. Der Vorschlag für einen leeren Plan ist 08:00 und 20:00 Uhr. Erst „Zeitplan aktivieren“ schreibt ihn. Alternativ ein Profil fest wählen. Das schaltet einen aktiven Zeitplan nach Bestätigung aus.

Die Kurzansicht ordnet Platz 1 dem Tag und Platz 2 der Nacht zu. Die vorhandenen Namen bleiben sichtbar. Ein freier Platz übernimmt beim Anlegen die Werte des manuell gewählten Profils. Prüfe diese vor dem Speichern. Ein eigener Zeitplan mit anderen Plätzen oder zusätzlichen Zeitfenstern öffnet den vollständigen Editor. Auch deaktivierte Entwürfe bleiben erhalten. Die Demo nutzt weiter den vollständigen Editor.

## Test am Gerät

- Am Servo und Stepper einen Punkt knapp neben seiner Mitte greifen und senkrecht ziehen. Die Seite bleibt stehen. In der freien Mitte lässt sich die Seite weiter scrollen.
- Unter **Manuell positionieren** das Ziel im Bogen verschieben. Vor der Bestätigung darf sich die Pumpe durch diese Eingabe nicht bewegen. Fahrbefehl und Richtung zuerst mit kleinem Winkel und freiem Weg prüfen.
- Beim Stepper mit ausgeschaltetem Motor Punkte, zwei verschiedene Geschwindigkeiten und eine Pause einstellen. Nach Speicherbestätigung die Seite neu öffnen und Werte vergleichen. Anschließend den Hin- und Rückweg kontrollieren. Für Nacht ein anderes Tempo testen.
- Prüfen, ob ein bestehender Sonderplan beim Öffnen unverändert bleibt. Bei synchronisierter Geräteuhr den Wechsel Tag/Nacht mit geschlossener App beobachten.
- Servo 0.2.2 speichert ein Tempo pro Profil. Bis zu drei Haltepunkte sind möglich. Eine Pause von 0 s deaktiviert dort den Punkt. Unterschiedliche Abschnittstempi erfordern eine Firmware-Erweiterung.

## Entwurf für spätere Firmwarestände

Die folgenden Schritte sind ein Vorschlag. Die App 0.3.1 installiert keine Firmware und migriert keine Geräte.

### Gemeinsame Software für weitere ESP-Projekte

| Baustein | Verantwortung |
| --- | --- |
| ESP-Device-Core | Einrichtungs-AP, WLAN-Suche und Wiederverbindung, mDNS, Geräteidentität, Zeit, Diagnose, gemeinsame Update-Schnittstelle |
| Plattformadapter | ESP8266 oder ESP32, konkrete WLAN- und HTTP-Bibliothek, nichtflüchtiger Speicher, Uhr und OTA-Schreibzugriff |
| Boardprofil | Exaktes Modul, verfügbare GPIOs, USB und UART, Flash-Layout und reservierte Anschlüsse |
| ReefSweep-Core | Profile, Winkel, Pausen, Bewegungsplanung und einheitlicher Gerätezustand |
| Anwendung und Motortreiber | Servo-PWM oder Stepper mit Taktgenerator, TMC2209, Referenzierung und Freigabe |

Ein anderes Projekt bindet nur ESP-Device-Core und sein Boardprofil ein. Die Anwendung registriert Produktname, Dienste, eigene Webansichten und eine Funktion, die den Betriebszustand vor Updates prüft. Abhängigkeiten jeweils auf einen getesteten Commit festlegen. Keine zweite Kopie des allgemeinen Codes in ReefSweep-Core pflegen.

**Erster Nachweis** ist ein separates, motorloses Beispiel mit Statusseite. Dieselbe Anwendung auf D1 mini, C3 Super Mini und S3 DevKitC bauen. Auf jedem Board Ersteinrichtung, falsches WLAN-Kennwort, erneute Verbindung, geänderte IP, Neustart und Geräteerkennung prüfen. Anschließend Servo-PWM und Stepper-Takt getrennt testen, auch unter WLAN-Last. Das vorhandene C3-DevKitM-1-Testziel im Stepper-Projekt ist kein fertiges Super-Mini-Profil.

### Gemeinsames Bedienmodell

Jedes Gerät meldet seine Grenzen und Fähigkeiten. Ein Punkt braucht einen Winkel und eine Pause. Ob der Punkt existiert, wird unabhängig von der Dauer gespeichert. Zwischen zwei aufeinanderfolgenden Punkten oder Grenzen liegt genau ein Tempo. Beim Aufteilen erben beide Abschnitte zunächst das bisherige Tempo. Bestehende Servo-Profile übernehmen ihr bisheriges Tempo in alle Abschnitte. Der Controller führt den gesamten Plan ohne laufende App aus. Ältere Clients dürfen neue Felder nicht unbemerkt zurücksetzen.

### Update und Controllerwechsel

- App und Weboberfläche lesen dieselben Metadaten. Das Updateziel kombiniert Produkt, Antrieb, Boardrevision und Speicherlayout. Ein Servo-Image passt auch bei identischem Board nicht zu einem Stepper.
- Nur passende Versionen anbieten. Vor dem Schreiben Freigabe einholen, Bewegung beenden und Antrieb sperren. Der Controller prüft Ziel, Größe und Signatur. Bei Fehler abbrechen und eine klare Meldung anzeigen. Nach Neustart erst Geräte-ID, Version und gespeicherte Einstellungen überprüfen. Die erste Installation per USB bleibt möglich.
- Aktuell nimmt Servo 0.2.2 über `/update` eine lokale BIN-Datei mit Service-Code an. Der Stepper besitzt bereits eine Signaturprüfung und erfordert zur Freigabe einen passenden öffentlichen Schlüssel und die lokale Entsperrung. Vor Vereinheitlichung die beiden Verfahren getrennt halten.
- Für einen **physischen Tausch** den neuen Controller neu einrichten und als neues Gerät identifizieren. Die App kann später einen versionierten Export von Name, Profilen und Zeitplan übernehmen, nachdem Winkel, Tempo und Funktionen geprüft wurden. Geräte-ID, Zugangsdaten, Kalibrierung, Referenzposition und Motorfreigabe bleiben gerätespezifisch. Bei Abweichungen vor einer Übernahme nachfragen.
- Negativtests umfassen falschen Antrieb, falsches Board, beschädigte Datei, Verbindungsabbruch und fehlende Startbestätigung. Rückfall auf eine ältere Firmware erst nach einem erfolgreichen Test je Board zusagen.

### Technische Referenzen

- [WLAN unter Arduino-ESP32](https://docs.espressif.com/projects/arduino-esp32/en/latest/api/wifi.html)
- [ESP32-C3 GPIO und USB](https://docs.espressif.com/projects/esp-idf/en/stable/esp32c3/api-reference/peripherals/gpio.html)
- [ESP32-S3 DevKitC und Modulvarianten](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32s3/esp-dev-kits-en-master-esp32s3.pdf)
- [ESP32-C3 OTA-Partitionen und Startbestätigung](https://docs.espressif.com/projects/esp-idf/en/stable/esp32c3/api-reference/system/ota.html)
