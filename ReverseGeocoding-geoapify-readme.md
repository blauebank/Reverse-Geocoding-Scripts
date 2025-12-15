###########################################
# ReverseGeocoding-geoapify.ps1
###########################################
## Zweck des Skripts

Dieses Skript ergänzt JPEG-Bilddateien automatisiert um eine **Sub-Location** (IPTC und XMP), basierend auf vorhandenen GPS-Koordinaten in den Bildmetadaten.  
Es ist für Fotoarchive gedacht, bei denen präzise Ortsangaben unterhalb der Stadt- oder Regionenebene benötigt werden, z. B. Sehenswürdigkeiten, Gebäude, Plätze oder klar identifizierbare Orte.

## Funktionsweise

Für jede JPEG-Datei im angegebenen Arbeitsverzeichnis prüft das Skript:

1. ob GPS-Koordinaten vorhanden sind  
2. ob bereits eine IPTC Sub-location existiert  

Nur wenn GPS-Daten vorhanden sind **und** noch keine Sub-location gesetzt ist, werden externe Abfragen ausgeführt.

Die Ortsbestimmung erfolgt zweistufig:

### 1. Geoapify Places API

- Abfrage nahegelegener Points of Interest
- Auswahl des besten Ergebnisses über eine Bewertungslogik
- Berücksichtigung von:
  - Kategorienprioritäten
  - Entfernung (quadratische Distanzstrafe)
  - Sprach- und Zeichensatzfilter (nur Lateinschrift)

### 2. Geoapify Reverse-Geocoding (Fallback)

Falls kein geeigneter POI ermittelt werden kann, wird ein Reverse-Geocoding durchgeführt, um eine strukturierte Ortsangabe (z. B. Viertel, Straße) zu erhalten.

Der ermittelte Wert wird bereinigt und anschließend geschrieben in:

- IPTC:Sub-location  
- XMP:LocationShownSublocation  

## API-Abfragen und Counter

Das Skript zählt ausschließlich **tatsächlich ausgeführte Geoapify-HTTP-Anfragen**.  
Dateien, die vor der API-Abfrage übersprungen werden (z. B. wegen fehlender GPS-Daten oder bereits vorhandener Sub-location), werden nicht gezählt.

Die Gesamtanzahl der API-Requests wird am Ende des Laufs in die Logdatei geschrieben.

## Wichtige Dateien

- Skript:  
  `ReverseGeocoding-geoapify.ps1`

- Arbeitsverzeichnis (Pfad zur Bildsammlung):  
  `ReverseGeocoding-geoapify-dir.txt`

- API-Key:  
  `ReverseGeocoding-geoapify-key.key`

- Logdatei (inkl. API-Counter):  
  `ReverseGeocoding-geoapify-log.log`