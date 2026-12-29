# ReefSweep-App 0.3.0+27 · Servo und Stepper

Die Servo-Funktionen sind für ReefSweep-Servo 0.2.2 (dd0c447) ausgelegt.
Der Stepper behält seinen eigenen Editor für vier Profile. Der bisherige
Demo-Modus simuliert weiterhin das ältere Gerätemodell. Für die neuen
Servo-Seiten eine echte Einheit hinzufügen.

## Inbetriebnahme und Prüfung

1. Im Heim-WLAN die gespeicherte Einheit aktualisieren. Falls nötig das Gerät
   über die Suche oder die IP hinzufügen. Beim ersten Einrichten ist der
   Gerätename im WLAN `ReefSweep-Servo-…`. Eine gespeicherte Einheit
   muss nach dem App-Update nicht neu angelernt werden.
2. Ohne aufgesteckte Pumpe den Servo einschalten und zunächst manuell 0°,
   dann kleine Winkel anfahren. Der Bogen zeigt die Sollposition.
   In Automatik und Handbetrieb hält **Pause** an. **Start** wechselt in
   Automatik. **Motor AUS** beendet die Ansteuerung. Die gespeicherte
   Neustartoption bleibt erhalten.
3. Über das Uhrsymbol **Profile & Zeitplan** öffnen. Werte antippen oder
   Grenzen und Haltepunkte im Bogen verschieben. Je Profil stehen drei
   Zwischenhalte mit 1–120 s Pause zur Verfügung. Beim Entfernen eines
   Halts bleiben die anderen Winkel und Pausen zusammen. Die Endpausen
   sind unabhängig und dürfen 0 s betragen. Änderungen werden gemeinsam
   übertragen. Nach dem Speichern die Werte nochmals im Browser prüfen.
4. Zum Gegencheck im Browser bei geöffnetem App-Editor eine Einstellung
   ändern. Die App muss das Speichern des alten Entwurfs verweigern.
   Anschließend neu laden. Die Gerätezeit ist eine Momentaufnahme beim
   Laden. Ohne Uhrzeit greift das Ersatzprofil. Bei Nacht kann das Gerät
   alternativ parken. Profilwechsel beenden keinen Handbetrieb.
5. Automatik, Fütterung (2 oder 5 Minuten), vorzeitiges Beenden und
   Abschalten prüfen. Bei deaktiviertem Haltesignal bleibt Pause von
   Aus unterscheidbar. **Servokalibrierung** unter dem Zahnrad öffnen.
   PWM-Grenzen, Mitte und Richtung erst bei ausgeschaltetem Servo ändern.
   Wenn das Signal aus ist, kann sich die Pumpe verdrehen.
6. Unter **Servo-Service** Diagnose und SSID kontrollieren. Für WLAN-Wechsel
   und manuelle Updates den Service-Code des letzten Starts aus dem
   USB-Monitor (115200 Baud) eingeben. Die App speichert ihn nicht.
   Ein angenommener WLAN-Auftrag belegt noch keine Verbindung. Im neuen
   Netz erneut suchen und die Geräte-ID prüfen. Die Servo-Firmware bietet
   keinen Befehl für WLAN-Löschen an. Aus der App entfernen bleibt möglich.
7. Ein Firmware-Update ist für diese App-Version nicht erforderlich.
   Nur bei geplantem Update eine vertrauenswürdige unkomprimierte
   ReefSweep-Servo-BIN für D1 mini wählen. Die App prüft Größe (4 KiB
   bis 1 MiB), ESP-Header und das Hostnamenmuster der Servo-Firmware.
   Das ist keine Signaturprüfung. Nur im vertrauenswürdigen Heimnetz
   verwenden, da die Firmware lokales HTTP nutzt. Versorgung eingeschaltet
   lassen und nach dem Neustart Version und möglichen Autostart prüfen.
8. Stepper parallel öffnen. Vier Profile, Zonen und Referenzdiagnose
   müssen weiterhin verfügbar sein. Keine Servo-PWM-Felder am Stepper.

## Technische Schnittstelle

Die App erkennt `motor_kind=1` mit `servo_profiles` und `servo_schedule`
über `GET /api/v1/device`. Das Gerät wird vor Schreibzugriffen erneut
identifiziert. Bedienbefehle senden die Geräte-ID an `/api/v1/action`.
Die bisherige Ersteinrichtung nutzt die Endpunkte unter `/api/v1/wifi`.

Die v1-Profilansicht ist schreibgeschützt. Die App verwendet daher für die
Konfiguration die Formulare der Firmware. `GET /state` liefert alle 38
Ganzzahlen und die Konfigurations-ID. Vor `POST /config` werden die ID und
die Ausgangswerte verglichen. Anschließend prüft die App die zurückgegebenen
Werte. Keine automatischen Schreibwiederholungen. Bei Verbindungsabbruch
zuerst neu laden. Die Webrouten verlangen das Heimnetz. Erst nach Schließen
des Einrichtungs-AP sind alle Funktionen verfügbar.

Die Testdaten in `test/fixtures/servo022.json` stammen aus den nativen
Programmen `tests/native/api.cpp` und `bridge.cpp` der Servo-Firmware.
Die Flutter-Tests verwenden HTTP-Testantworten. Funkverbindung, Flash,
Bewegung und Wiederanlauf sind separat an der Hardware zu prüfen.
