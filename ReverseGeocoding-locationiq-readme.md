###########################################
# ReverseGeocoding-LocationIQ.ps1
###########################################
## Zweck des Skripts

Dieses Skript ergänzt JPEG-Bilddateien automatisiert um **Land, Region und Stadt** (IPTC und XMP), basierend auf vorhandenen GPS-Koordinaten.  
Der Fokus liegt auf der zuverlässigen Ergänzung administrativer Ortsdaten und nicht auf Points of Interest.

## Funktionsweise

Für jede JPEG-Datei im Arbeitsverzeichnis prüft das Skript:

1. ob GPS-Koordinaten vorhanden sind  
2. ob bereits eine IPTC City existiert  

Nur wenn keine Stadt eingetragen ist, wird eine API-Abfrage ausgeführt.

Die Ortsdaten werden über **LocationIQ Reverse-Geocoding** mit englischer Ausgabe ermittelt.  
Aus der Antwort werden folgende Informationen extrahiert:

- Land (inkl. ISO-Code, Umrechnung Alpha-2 → Alpha-3)
- Region / Bundesstaat
- Stadt oder nächstpassende Ortsbezeichnung

Zusätzlich wird geprüft, ob die ermittelten Daten ausschließlich Lateinschrift enthalten.

Die Ergebnisse werden geschrieben nach:

- IPTC (Country, Province/State, City)
- XMP Photoshop Felder
- XMP LocationShown Felder

## API-Abfragen und Counter

Das Skript zählt ausschließlich **tatsächlich ausgeführte LocationIQ-API-Abfragen**.  
Dateien ohne GPS-Daten oder mit bereits vorhandener Stadt werden nicht gezählt.

Die Gesamtanzahl der API-Anfragen wird am Ende des Laufs in die Logdatei geschrieben.

## Wichtige Dateien

- Skript:  
  `ReverseGeocoding-LocationIQ.ps1`

- Arbeitsverzeichnis (Pfad zur Bildsammlung):  
  `ReverseGeocoding-locationiq-dir.txt`

- API-Key:  
  `ReverseGeocoding-locationiq-key.key`

- Logdatei (inkl. API-Counter):  
  `ReverseGeocoding-locationiq-log.log`


## Technische Daten
### Ein ExifTool-Aufruf pro Datei
Alle IPTC- und XMP-Tags werden in einem einzigen ExifTool-Aufruf geschrieben.
Gründe:

- bessere Performance bei großen Bildmengen
- atomarer Schreibvorgang ohne inkonsistente Zwischenzustände
- eindeutige Fehlerbehandlung über einen Exitcode

Mehrere ExifTool-Aufrufe pro Datei werden bewusst vermieden.

Argument-Array mit Splatting statt Backticks

Der ExifTool-Aufruf wird über ein Argument-Array (@args) ausgeführt.
Gründe:
- robust gegenüber Refactoring, Kommentaren und Copy-Paste
- keine Abhängigkeit von Zeilenfortsetzungszeichen
- wartbar und erweiterbar

Backticks sind syntaktisch korrekt, werden hier aber bewusst nicht verwendet, da sie operativ fragil sind.

### Invoke-RestMethod statt Invoke-WebRequest
Für den Zugriff auf die LocationIQ-JSON-API wird Invoke-RestMethod verwendet.
Gründe:

direktes JSON-Handling ohne manuelle Konvertierung

geringerer Overhead

empfohlene Praxis für REST-APIs in modernen PowerShell-Versionen

Rate-Limit-Absicherung
Zwischen API-Aufrufen wird eine kurze Pause eingelegt, um LocationIQ-Rate-Limits einzuhalten und sporadische HTTP-429-Fehler zu vermeiden.

### ExifTool-Exitcode-Prüfung
Nach jedem ExifTool-Aufruf wird der Exitcode ausgewertet.
Erst bei erfolgreicher Ausführung wird ein erfolgreicher Schreibvorgang geloggt.

### Robuste GPS-Wert-Ermittlung
GPS-Koordinaten werden direkt über -s3 aus ExifTool gelesen.
String-Parsing der ExifTool-Ausgabe wird vermieden, um Formatabhängigkeiten zu eliminieren.

### Lateinschrift-Validierung über Unicode-Klassen
Die Prüfung auf Lateinschrift basiert auf Unicode-Kategorien statt auf festen Codepoint-Bereichen, um zu permissive oder fehlerhafte Zuordnungen zu vermeiden.

### Explizite Abhängigkeiten
Der Pfad zu ExifTool wird vor der Verarbeitung geprüft. Fehlende Abhängigkeiten führen zu einem sofortigen Abbruch mit klarer Fehlermeldung.