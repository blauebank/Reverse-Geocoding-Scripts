# =====================================================================
# Reverse-Geocoding mit LocationIQ (EN-only), schreibt Country / Region / City in IPTC/XMP
# Version 5.0 – Refactored mit gemeinsamer Library
# =====================================================================

param(
    [switch]$DebugLog,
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

Write-Host "### ReverseGeocoding-LocationIQ.ps1 – Version 5.0 – Loaded ###"
Start-Sleep -Milliseconds 80

# Parameter überschreiben Konstante
if ($OnlyImages) { $ProcessMode = "ImagesOnly" }
if ($OnlyVideos) { $ProcessMode = "VideosOnly" }

# ----------------------------------------------------------
# Skript-spezifische Konfiguration
# ----------------------------------------------------------
$ua = "ReverseGeoScript/5.0 (EN-only)"

$dirFile     = ".\ReverseGeocoding-locationiq-dir.txt"
$keyFile     = ".\ReverseGeocoding-locationiq-key.key"
$logFile     = ".\ReverseGeocoding-locationiq-log.log"
$debugFile   = ".\ReverseGeocoding-locationiq-Debuglog.log"
$counterFile = ".\ReverseGeocoding-locationiq-counter.json"
$dailyLimit  = 4500

# ----------------------------------------------------------
# Logging (skript-spezifisch mit Debug-Option)
# ----------------------------------------------------------
function Log($msg) {
    Write-GeoLog -Message $msg -LogFile $logFile
}

function DebugLog($msg) {
    if ($DebugLog) {
        $t = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Add-Content $debugFile "$t  $msg"
    }
}

if ($DebugLog) {
    Clear-Content $debugFile -ErrorAction SilentlyContinue
}

# ----------------------------------------------------------
# Tageszähler
# ----------------------------------------------------------
$Counter = Initialize-DailyCounter -CounterFile $counterFile

# ----------------------------------------------------------
# Verzeichnis & Key einlesen
# ----------------------------------------------------------
if (-not (Test-Path $dirFile)) {
    Write-Host "FEHLER: $dirFile fehlt."
    exit
}

$dirPath = (Get-Content $dirFile -Raw).Trim()
if (-not (Test-Path $dirPath)) {
    Write-Host "FEHLER: Verzeichnis existiert nicht."
    exit
}

$dir = (Get-Item $dirPath).FullName

if (-not (Test-Path $keyFile)) {
    Write-Host "FEHLER: $keyFile fehlt."
    exit
}

$locationIQKey = (Get-Content $keyFile -Raw).Trim()

# ----------------------------------------------------------
# LocationIQ API
# ----------------------------------------------------------
function Get-LocationIQ-EN($lat, $lon) {
    
    if (Test-DailyLimitReached -Counter $Counter -Limit $dailyLimit) {
        Log "ABBRUCH: LocationIQ-Tageslimit ($dailyLimit) erreicht."
        Save-DailyCounter -Counter $Counter -CounterFile $counterFile
        exit 1
    }
    
    $Counter.count++
    Save-DailyCounter -Counter $Counter -CounterFile $counterFile
    
    $url = "https://eu1.locationiq.com/v1/reverse.php" +
           "?key=$locationIQKey&lat=$lat&lon=$lon" +
           "&format=json&normalizeaddress=1&accept-language=en"
    
    DebugLog "API: $url"
    
    try {
        $resp = Invoke-WebRequest -Uri $url -Headers @{ "User-Agent" = $ua } -TimeoutSec 10 -ErrorAction Stop
    }
    catch {
        DebugLog "HTTP-Fehler: $($_.Exception.Message)"
        return $null
    }
    
    return ($resp.Content | ConvertFrom-Json).address
}

function Extract-RegionCity($addr) {
    
    $state = $addr.state
    if (-not $state) { $state = $addr.region }
    if (-not $state) { $state = $addr.state_district }
    if (-not $state) { $state = $addr.county }
    if (-not $state) { $state = "" }
    
    $city = $addr.city
    if (-not $city) { $city = $addr.town }
    if (-not $city) { $city = $addr.village }
    if (-not $city) { $city = $addr.municipality }
    if (-not $city) { $city = $addr.city_district }
    if (-not $city) { $city = $addr.suburb }
    if (-not $city) { $city = $addr.county }
    if (-not $city) { $city = "" }
    
    [PSCustomObject]@{
        Region = $state
        City   = $city
    }
}

# ----------------------------------------------------------
# Hauptlauf
# ----------------------------------------------------------
$modeText = Get-ProcessModeText -ProcessMode $ProcessMode

Log "### ReverseGeocoding gestartet (Version 5.0, EN-only, $modeText) ###"
Log "Arbeitsverzeichnis: $dir"
Log "### LocationIQ-Requests heute: $($Counter.count) / $dailyLimit ###"
Log ""

$fileFilter = Get-MediaFileFilter -ProcessMode $ProcessMode
$files = Get-ChildItem -Path $dir -Include $fileFilter -Recurse

foreach ($f in $files) {
    
    $file = $f.FullName
    $isVideo = Test-IsVideoFile $file
    $fileType = if ($isVideo) { "Video" } else { "Bild" }
    
    Log ""
    Log "### Datei ($fileType): $file"
    DebugLog "Datei: $file (Typ: $fileType)"
    
    # GPS auslesen (Library-Funktion)
    $gps = Get-GPSCoordinates -FilePath $file
    
    if (-not $gps) {
        Log "Keine GPS-Daten – übersprungen."
        continue
    }
    
    $lat = $gps.Latitude
    $lon = $gps.Longitude
    DebugLog "GPS: lat=$lat, lon=$lon"
    
    # Stadt schon vorhanden? (Library-Funktion)
    if (Test-HasLocationMetadata -FilePath $file -CheckField "City") {
        $existingCity = if ($isVideo) {
            & $Global:ExifToolPath -s3 -XMP-iptcExt:LocationShownCity $file
        } else {
            & $Global:ExifToolPath -s3 -IPTC:City $file
        }
        Log "Stadt vorhanden ('$existingCity') – übersprungen."
        continue
    }
    
    # Geodaten abrufen
    $addr = Get-LocationIQ-EN $lat $lon
    if (-not $addr) {
        Log "Keine EN-Daten – übersprungen."
        continue
    }
    
    $rc = Extract-RegionCity $addr
    
    # Nur Lateinschrift akzeptieren (Library-Funktion)
    $probe = "$($addr.country) $($rc.Region) $($rc.City)"
    if (-not (Test-IsLatinText $probe)) {
        Log "Nicht-lateinische Zeichen – übersprungen."
        continue
    }
    
    # ISO3-Code (Library-Funktion)
    $alpha3 = ConvertTo-ISO3 -ISO2Code $addr.country_code
    
    $country = $addr.country
    if (-not $country) { $country = "" }
    
    Log "→ Land:   $country"
    Log "→ Region: $($rc.Region)"
    Log "→ Stadt:  $($rc.City)"
    
    # Metadaten schreiben (Library-Funktion)
    $result = Write-LocationMetadata -FilePath $file `
        -Country $country `
        -CountryCode $alpha3 `
        -Region $rc.Region `
        -City $rc.City
    
    Log "→ $result aktualisiert"
}

Log ""
Log "### Lauf beendet – LocationIQ-Requests heute: $($Counter.count) ###"
