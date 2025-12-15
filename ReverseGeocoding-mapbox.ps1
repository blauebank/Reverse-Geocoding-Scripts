# =====================================================================
# Reverse Geocoding mit MAPBOX
# (Land / Code / Region / Stadt / Sublocation – deutsche Bezeichnungen)
# Version 2.0 – Refactored mit gemeinsamer Library
# =====================================================================

param(
    [switch]$OnlyImages,
    [switch]$OnlyVideos
)

# =====================================================================
# EINSTELLUNGEN – hier schnell anpassen:
# =====================================================================
# Verarbeitungsmodus: "All", "ImagesOnly", "VideosOnly"
# (Parameter -OnlyImages oder -OnlyVideos überschreiben diese Einstellung)
$ProcessMode = "All"
# =====================================================================

# Gemeinsame Library laden
. "$PSScriptRoot\ReverseGeocoding-Lib.ps1"

Write-Host "### ReverseGeocoding-Mapbox.ps1 – Version 2.0 – Loaded ###"

# Parameter überschreiben Konstante
if ($OnlyImages) { $ProcessMode = "ImagesOnly" }
if ($OnlyVideos) { $ProcessMode = "VideosOnly" }

# ----------------------------------------------------------
# Skript-spezifische Konfiguration
# ----------------------------------------------------------
$ua = "ReverseGeoScript/2.0 (non-commercial batch processing)"

$dirFile     = ".\ReverseGeocoding-mapbox-dir.txt"
$keyFile     = ".\ReverseGeocoding-mapbox-key.key"
$logFile     = ".\ReverseGeocoding-mapbox-log.log"
$counterFile = ".\mapbox_counter.json"
$dailyLimit  = 3000

# ----------------------------------------------------------
# Logging
# ----------------------------------------------------------
function Log {
    param([string]$msg)
    Write-GeoLog -Message $msg -LogFile $logFile
}

# ----------------------------------------------------------
# Tageszähler
# ----------------------------------------------------------
$Counter = Initialize-DailyCounter -CounterFile $counterFile

# ----------------------------------------------------------
# Verzeichnis & Key einlesen
# ----------------------------------------------------------
if (-not (Test-Path $dirFile)) {
    Write-Host "FEHLER: $dirFile existiert nicht."
    exit
}

$dirPath = (Get-Content $dirFile -Raw).Trim()

if ($dirPath -eq "") {
    Write-Host "FEHLER: $dirFile ist leer."
    exit
}

if (-not (Test-Path $dirPath)) {
    Write-Host "FEHLER: Der angegebene Pfad existiert nicht:"
    Write-Host "       $dirPath"
    exit
}

$dir = (Get-Item $dirPath).FullName

if (-not (Test-Path $keyFile)) {
    Write-Host "FEHLER: $keyFile existiert nicht."
    exit
}

$mapboxKey = (Get-Content $keyFile -Raw).Trim()
if ($mapboxKey -eq "") { Write-Host "FEHLER: Key-Datei leer."; exit }

# ----------------------------------------------------------
# Mapbox API
# ----------------------------------------------------------
function Invoke-Mapbox {
    param([string]$url)
    
    if (Test-DailyLimitReached -Counter $Counter -Limit $dailyLimit) {
        Log "Tageslimit ($dailyLimit) erreicht – Abbruch."
        exit
    }
    
    try {
        $resp = Invoke-WebRequest `
            -Uri $url `
            -Headers @{ "User-Agent" = $ua } `
            -TimeoutSec 10 `
            -ErrorAction Stop
        
        $Counter.count++
        Save-DailyCounter -Counter $Counter -CounterFile $counterFile
        Start-Sleep -Seconds 3
        return $resp
        
    } catch {
        if ($_.Exception.Response.StatusCode.value__ -eq 429) {
            Log "Rate Limit (HTTP 429) – sofortiger Abbruch."
            exit
        }
        Log "HTTP-Fehler: $($_.Exception.Message)"
        Start-Sleep -Seconds 3
        return $null
    }
}

# ----------------------------------------------------------
# JSON Parsing (PS7-kompatibel)
# ----------------------------------------------------------
function Parse-Json {
    param($resp)
    
    try {
        # 1. Versuch: Stream nutzen
        if ($resp.RawContentStream -ne $null) {
            $reader = New-Object System.IO.StreamReader($resp.RawContentStream, [System.Text.Encoding]::UTF8)
            $jsonText = $reader.ReadToEnd()
            return $jsonText | ConvertFrom-Json
        }
        
        # 2. Fallback: Bytearray
        if ($resp.Content -is [byte[]]) {
            $jsonText = [System.Text.Encoding]::UTF8.GetString($resp.Content)
            return $jsonText | ConvertFrom-Json
        }
        
        # 3. Letzter Fallback
        $raw = $resp.RawContent -replace '.*?\r?\n\r?\n',''
        return $raw | ConvertFrom-Json
    }
    catch {
        Log "JSON-Parsing-Fehler: $($_.Exception.Message)"
        return $null
    }
}

# ----------------------------------------------------------
# Hauptlauf
# ----------------------------------------------------------
$modeText = Get-ProcessModeText -ProcessMode $ProcessMode

Log "### ReverseGeocoding-Mapbox.ps1 gestartet (Version 2.0, $modeText) ###"
Log "### Arbeitsordner: $dir ###"
Log "### Requests heute: $($Counter.count) ###"
Log ""

$fileFilter = Get-MediaFileFilter -ProcessMode $ProcessMode
Get-ChildItem -Path $dir -Include $fileFilter -Recurse | ForEach-Object {
    
    $file = $_.FullName
    $isVideo = Test-IsVideoFile $file
    $fileType = if ($isVideo) { "Video" } else { "Bild" }
    
    Log ""
    Log "### Datei ($fileType): $file"
    
    # GPS auslesen (Library-Funktion)
    $gps = Get-GPSCoordinates -FilePath $file
    
    if (-not $gps) {
        Log "Keine GPS-Daten – übersprungen."
        return
    }
    
    $lat = $gps.Latitude
    $lon = $gps.Longitude
    
    Log "LAT = $lat"
    Log "LON = $lon"
    
    $url = "https://api.mapbox.com/geocoding/v5/mapbox.places/$lon,$lat.json?language=de&access_token=$mapboxKey"
    $resp = Invoke-Mapbox $url
    
    if ($resp -eq $null) { Log "Keine Antwort – übersprungen."; return }
    
    $json = Parse-Json $resp
    if ($json -eq $null -or -not $json.features) {
        Log "Keine Geodaten gefunden."
        return
    }
    
    $features = $json.features
    
    # ----------------------------------------------------------
    # SUBLOCATION
    # ----------------------------------------------------------
    $subLocation = ""
    foreach ($f in $features) {
        if ($f.place_type -contains "locality" -or
            $f.place_type -contains "neighborhood" -or
            $f.place_type -contains "district") {
            $subLocation = $f.text_de
            break
        }
    }
    
    # ----------------------------------------------------------
    # REGION
    # ----------------------------------------------------------
    $region = ""
    foreach ($f in $features) {
        if ($f.place_type -contains "region") {
            $region = $f.text_de
            break
        }
    }
    
    # ----------------------------------------------------------
    # COUNTRY
    # ----------------------------------------------------------
    $country = ""
    $alpha2 = ""
    
    foreach ($ctx in $features[0].context) {
        if ($ctx.id -like "country.*") {
            $country = $ctx.text_de
            $alpha2 = $ctx.short_code.ToUpper()
            break
        }
    }
    
    # ISO3-Code (Library-Funktion)
    $alpha3 = ConvertTo-ISO3 -ISO2Code $alpha2
    
    # ----------------------------------------------------------
    # CITY
    # ----------------------------------------------------------
    $city = ""
    
    # 1. place
    foreach ($f in $features) {
        if ($f.place_type -contains "place") {
            $city = $f.text_de
            break
        }
    }
    
    # 2. kein place → region
    if ($city -eq "" -and $region -ne "") {
        $city = $region
    }
    
    # 3. Notlösung
    if ($city -eq "") {
        foreach ($f in $features) {
            if ($f.place_type -contains "district" -or
                $f.place_type -contains "locality") {
                $city = $f.text_de
                break
            }
        }
    }
    
    Log "SubLocation: $subLocation"
    Log "Stadt:       $city"
    Log "Region:      $region"
    Log "Land:        $country"
    Log "Code:        $alpha3"
    
    # ----------------------------------------------------------
    # Metadaten schreiben (Library-Funktion)
    # ----------------------------------------------------------
    $result = Write-LocationMetadata -FilePath $file `
        -Country $country `
        -CountryCode $alpha3 `
        -Region $region `
        -City $city `
        -SubLocation $subLocation
    
    Log "→ $result aktualisiert"
}

Log ""
Log "### Lauf beendet. Requests heute: $($Counter.count) ###"
