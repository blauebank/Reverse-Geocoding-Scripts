# =====================================================================
# Geoapify POI + Reverse-Geocoding – SubLocation
# Version 5.0 – Refactored mit gemeinsamer Library
# =====================================================================

param(
    [switch]$DebugPOI,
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

Write-Host "### ReverseGeocoding-geoapify.ps1 – Version 5.0 – Loaded ###"
Start-Sleep -Milliseconds 200
Write-Host "### Skriptpfad: $PSCommandPath ###"

# Parameter überschreiben Konstante
if ($OnlyImages) { $ProcessMode = "ImagesOnly" }
if ($OnlyVideos) { $ProcessMode = "VideosOnly" }

# ----------------------------------------------------------
# Skript-spezifische Konfiguration
# ----------------------------------------------------------
$ua = "ReverseGeoScript/5.0"

$dirFile     = ".\ReverseGeocoding-geoapify-dir.txt"
$keyFile     = Join-Path $PSScriptRoot "ReverseGeocoding-geoapify-key.key"
$logFile     = ".\ReverseGeocoding-geoapify-log.log"
$counterFile = Join-Path $PSScriptRoot "ReverseGeocoding-geoapify-counter.json"
$dailyLimit  = 2500

$EnableDebugOutput = $DebugPOI

# ----------------------------------------------------------
# Logging
# ----------------------------------------------------------
function Log {
    param([string]$msg)
    Write-GeoLog -Message $msg -LogFile $logFile
}

function LogDebug {
    param([string]$msg)
    if ($EnableDebugOutput) {
        Log "[DEBUG] $msg"
    }
}

# ----------------------------------------------------------
# Tageszähler
# ----------------------------------------------------------
$Counter = Initialize-DailyCounter -CounterFile $counterFile

# ----------------------------------------------------------
# Verzeichnis & Key einlesen
# ----------------------------------------------------------
if (-not (Test-Path $dirFile)) { Write-Host "FEHLER: $dirFile fehlt."; exit }

$dirPath = (Get-Content $dirFile -Raw).Trim()
if ($dirPath -eq "" -or -not (Test-Path $dirPath)) { Write-Host "FEHLER: Pfad ungültig."; exit }

$dir = (Get-Item $dirPath).FullName

if (-not (Test-Path $keyFile)) { Write-Host "FEHLER: $keyFile fehlt."; exit }

$geoapifyKey = (Get-Content $keyFile).Trim()
if ([string]::IsNullOrWhiteSpace($geoapifyKey)) { Write-Host "FEHLER: Key leer."; exit }

# ----------------------------------------------------------
# HTTP
# ----------------------------------------------------------
function Invoke-Geoapify {
    param([string]$url)
    
    if (Test-DailyLimitReached -Counter $Counter -Limit $dailyLimit) {
        Log "ABBRUCH: Geoapify-Tageslimit ($dailyLimit) erreicht."
        Save-DailyCounter -Counter $Counter -CounterFile $counterFile
        exit 1
    }
    
    $Counter.count++
    Save-DailyCounter -Counter $Counter -CounterFile $counterFile
    
    try {
        $resp = Invoke-WebRequest -Uri $url `
            -Headers @{ "User-Agent" = $ua } `
            -TimeoutSec 60 `
            -ErrorAction Stop
        
        return $resp.Content | ConvertFrom-Json
    }
    catch {
        Log "HTTP-Fehler: $($_.Exception.Message)"
        return $null
    }
}

# ----------------------------------------------------------
# SubLocation builder
# ----------------------------------------------------------
function Build-SubLocation {
    param($suburb, $quarter, $street, $housenumber)
    
    $parts = @()
    if ($suburb)  { $parts += $suburb }
    if ($quarter) { $parts += $quarter }
    if ($street)  { $parts += $street }
    if ($housenumber -and $parts.Count -gt 0) { $parts += $housenumber }
    
    if ($parts.Count -eq 0) { return "" }
    return ($parts -join " ")
}

# ----------------------------------------------------------
# Kategorie-Prioritäten laden
# ----------------------------------------------------------
$CategoryPriorityPath = Join-Path $PSScriptRoot "CategoryPriority.psd1"

if (Test-Path $CategoryPriorityPath) {
    Write-Host "Lade externe Kategorien aus $CategoryPriorityPath"
    $CategoryPriority = Import-PowerShellDataFile -Path $CategoryPriorityPath
} else {
    throw "Fehler: CategoryPriority.psd1 nicht gefunden: $CategoryPriorityPath"
}

# ----------------------------------------------------------
# Bewertungsparameter
# ----------------------------------------------------------
$DistancePenaltyFactor = 0.05

function Get-HighestCategoryScore {
    param($categories)
    
    if (-not $categories) { return 0 }
    
    $max = 0
    foreach ($cat in $categories) {
        if ($CategoryPriority.ContainsKey($cat)) {
            $value = $CategoryPriority[$cat]
            if ($value -gt $max) {
                $max = $value
            }
        }
    }
    return $max
}

function Get-FinalPOIScore {
    param($props)
    
    if (-not $props) { return -1e12 }
    
    $dist = 0
    if ($props.PSObject.Properties.Match("distance").Count -gt 0 -and $props.distance -ne $null) {
        [double]::TryParse($props.distance.ToString(), [ref]$dist) | Out-Null
    }
    
    $cat = Get-HighestCategoryScore $props.categories
    $penalty = $DistancePenaltyFactor * ($dist * $dist)
    
    return $cat - $penalty
}

# ----------------------------------------------------------
# POI Prefix
# ----------------------------------------------------------
function Get-POIPrefix {
    param($categories)
    
    if (-not $categories) { return "" }
    
    if ($categories -contains "accommodation.hotel" -or
        $categories -contains "tourism.hotel" -or
        $categories -contains "tourism.accommodation") {
        return "Hotel "
    }
    
    if ($categories -contains "amenity.cafe" -or
        $categories -contains "catering.cafe") {
        return "Cafe "
    }
    
    if ($categories -contains "catering.restaurant" -or
        $categories -contains "catering" -or
        $categories -contains "amenity.restaurant") {
        return "Restaurant "
    }
    
    return ""
}

# ----------------------------------------------------------
# Best POI from Places
# ----------------------------------------------------------
function Get-BestPOINameFromPlaces {
    param($poi)
    
    if (-not $poi -or -not $poi.features -or $poi.features.Count -eq 0) {
        return ""
    }
    
    $bestName  = ""
    $bestScore = -1e12
    
    if ($EnableDebugOutput) {
        LogDebug "----------------------------"
        LogDebug "POI-Auswertung gestartet:"
    }
    
    foreach ($f in $poi.features) {
        $props = $f.properties
        if (-not $props) { continue }
        
        $name = $null
        $usedFallbackAddress = $false
        $intl = $props.name_international
        
        if ($intl -and $intl.de -and (Test-IsLatinText $intl.de)) {
            $name = $intl.de
        }
        elseif ($props."name:de" -and (Test-IsLatinText $props."name:de")) {
            $name = $props."name:de"
        }
        elseif ($intl -and $intl.en -and (Test-IsLatinText $intl.en)) {
            $name = $intl.en
        }
        elseif ($props."name:en" -and (Test-IsLatinText $props."name:en")) {
            $name = $props."name:en"
        }
        elseif ($intl -and $intl.fr -and (Test-IsLatinText $intl.fr)) {
            $name = $intl.fr
        }
        elseif ($props."name:fr" -and (Test-IsLatinText $props."name:fr")) {
            $name = $props."name:fr"
        }
        elseif ($intl -and $intl.es -and (Test-IsLatinText $intl.es)) {
            $name = $intl.es
        }
        elseif ($props."name:es" -and (Test-IsLatinText $props."name:es")) {
            $name = $props."name:es"
        }
        elseif ($props.name -and (Test-IsLatinText $props.name)) {
            $name = $props.name
        }
        elseif ($props.address_line1 -and (Test-IsLatinText $props.address_line1)) {
            $name = $props.address_line1
            $usedFallbackAddress = $true
        }
        else {
            continue
        }
        
        $score = Get-FinalPOIScore $props
        if ($usedFallbackAddress) { $score -= 2000 }
        
        if ($EnableDebugOutput) {
            $distStr = if ($props.distance) { "{0:N1}" -f $props.distance } else { "?" }
            $cats = if ($props.categories) { ($props.categories -join ", ") } else { "-" }
            $scoreStr = "{0:N2}" -f $score
            LogDebug "POI: $name"
            LogDebug "→ Kategorien: $cats"
            LogDebug "→ Score: $scoreStr   |  Distanz: $distStr"
        }
        
        if ($score -gt $bestScore) {
            $bestScore = $score
            $prefix   = Get-POIPrefix $props.categories
            $bestName = "$prefix$name"
        }
    }
    
    return $bestName
}

# ----------------------------------------------------------
# Best Address from Places
# ----------------------------------------------------------
function Get-BestAddressFromPlaces {
    param($poi)
    
    if (-not $poi -or -not $poi.features -or $poi.features.Count -eq 0) { return "" }
    
    $bestAddr = ""
    $bestDist = [double]::PositiveInfinity
    
    foreach ($f in $poi.features) {
        $props = $f.properties
        if (-not $props) { continue }
        
        $addr = Build-SubLocation $props.suburb $props.quarter $props.street $props.housenumber
        if ([string]::IsNullOrWhiteSpace($addr)) { continue }
        
        $dist = 999999
        if ($props.distance -ne $null) {
            [double]::TryParse($props.distance.ToString(), [ref]$dist) | Out-Null
        }
        
        if ($dist -lt $bestDist) {
            $bestDist = $dist
            $bestAddr = $addr
        }
    }
    
    return $bestAddr
}

# ----------------------------------------------------------
# Reverse Fallback
# ----------------------------------------------------------
function Get-POIFromReverse {
    param($rev)
    
    if (-not $rev -or -not $rev.results -or $rev.results.Count -eq 0) {
        return @{ POI = ""; Address = "" }
    }
    
    $r = $rev.results[0]
    
    $poiName = ""
    if ($r.name -and (Test-IsLatinText $r.name)) { $poiName = $r.name }
    
    $addr = Build-SubLocation $r.suburb $r.quarter $r.street $r.housenumber
    
    return @{ POI = $poiName; Address = $addr }
}

# ----------------------------------------------------------
# Hauptlauf
# ----------------------------------------------------------
$modeText = Get-ProcessModeText -ProcessMode $ProcessMode

Log ""
Log "### Geoapify POI/Reverse-Skript gestartet – Version 5.0 ($modeText) ###"
Log "### Ordner: $dir ###"
Log "### Geoapify-Requests heute: $($Counter.count) / $dailyLimit ###"
Log ""

$fileFilter = Get-MediaFileFilter -ProcessMode $ProcessMode
Get-ChildItem -Path $dir -Include $fileFilter -Recurse | ForEach-Object {
    
    $file = $_.FullName
    $isVideo = Test-IsVideoFile $file
    $fileType = if ($isVideo) { "Video" } else { "Bild" }
    
    Log ""
    Log "### Datei ($fileType): $file"
    
    # Sub-location prüfen (Library-Funktion)
    if (Test-HasLocationMetadata -FilePath $file -CheckField "SubLocation") {
        $existing = if ($isVideo) {
            & $Global:ExifToolPath -s -s -s -XMP:LocationShownSublocation $file
        } else {
            & $Global:ExifToolPath -s -s -s -IPTC:Sub-location $file
        }
        Log "Sub-location existiert bereits ('$existing') – übersprungen."
        return
    }
    
    # GPS auslesen (Library-Funktion)
    $gps = Get-GPSCoordinates -FilePath $file
    
    if (-not $gps) {
        Log "? Keine GPS-Daten."
        return
    }
    
    $latF = [double]::Parse($gps.Latitude, [System.Globalization.CultureInfo]::InvariantCulture)
    $lonF = [double]::Parse($gps.Longitude, [System.Globalization.CultureInfo]::InvariantCulture)
    
    Log "Koordinaten: $latF , $lonF"
    
    $subLocation = ""
    
    # ------------------------------------------------------
    # 1) PLACES
    # ------------------------------------------------------
    $poiUrl = "https://api.geoapify.com/v2/places?categories=accommodation,catering,commercial,entertainment,tourism,leisure,heritage,sport,education,healthcare,man_made,natural,office,service,public_transport,railway,beach,airport,amenity,building&bias=proximity:$lonF,$latF&limit=20&apiKey=$geoapifyKey"
    
    Log "? Places-URL: $poiUrl"
    
    $poi = Invoke-Geoapify $poiUrl
    
    $poiNamePlaces = Get-BestPOINameFromPlaces $poi
    if ($poiNamePlaces -ne "") {
        Log "? POI (Places) gewählt: $poiNamePlaces"
        $subLocation = $poiNamePlaces
    }
    else {
        $addrPlaces = Get-BestAddressFromPlaces $poi
        if ($addrPlaces -ne "") {
            Log "? Adresse (Places) gewählt: $addrPlaces"
            $subLocation = $addrPlaces
        }
    }
    
    # ------------------------------------------------------
    # 2) Reverse Fallback
    # ------------------------------------------------------
    if ($subLocation -eq "") {
        
        Log "? Reverse-Geocoding wird versucht."
        
        $revUrl = "https://api.geoapify.com/v1/geocode/reverse?lat=$latF&lon=$lonF&format=json&apiKey=$geoapifyKey"
        Log "? Reverse-URL: $revUrl"
        
        $rev = Invoke-Geoapify $revUrl
        $revInfo = Get-POIFromReverse $rev
        
        if ($revInfo.POI -ne "") {
            Log "? POI (Reverse) gewählt: $($revInfo.POI)"
            $subLocation = $revInfo.POI
        }
        elseif ($revInfo.Address -ne "") {
            Log "? Adresse (Reverse) gewählt: $($revInfo.Address)"
            $subLocation = $revInfo.Address
        }
    }
    
    if ($subLocation -eq "") {
        Log "? Keine SubLocation gefunden."
        return
    }
    
    # Text bereinigen (Library-Funktion)
    $cleanSub = Clean-LocationText $subLocation
    
    Log "? Sub-location (roh): $subLocation"
    Log "? Sub-location (clean): $cleanSub"
    
    if ($cleanSub -eq "") {
        Log "? Bereinigte SubLocation leer."
        return
    }
    
    Log "? Schreibe Sub-location: $cleanSub"
    
    # SubLocation schreiben (Library-Funktion)
    $result = Write-SubLocationOnly -FilePath $file -SubLocation $cleanSub
    
    Log "? Sub-location erfolgreich geschrieben ($result)."
}

Log ""
Log "### Lauf abgeschlossen – Version 5.0 ($modeText) ###"
