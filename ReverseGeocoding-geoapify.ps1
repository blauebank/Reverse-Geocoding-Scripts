# =====================================================================
# Geoapify POI + Reverse-Geocoding – SubLocation
# Version 4.74 – neue Bewertungslogik (keine Summierung, Distanz²)
# =====================================================================

Write-Host "### ReverseGeocoding-geoapify.ps1 – Version 4.7 – Loaded ###"
Start-Sleep -Milliseconds 200
Write-Host "### Skriptpfad: $PSCommandPath ###"

$exif = "C:\Program Files (x86)\= Grafik\ExifTool\ExifTool.exe"

# ----------------------------------------------------------
# Arbeitsverzeichnis
# ----------------------------------------------------------
$dirFile = ".\reverse_geocoding_dir.txt"
if (-not (Test-Path $dirFile)) { Write-Host "FEHLER: Datei fehlt."; exit }

$dirPath = (Get-Content $dirFile -Raw).Trim()
if ($dirPath -eq "" -or -not (Test-Path $dirPath)) { Write-Host "FEHLER: Pfad ungültig."; exit }

$dir = (Get-Item $dirPath).FullName

# ----------------------------------------------------------
# API Key
# ----------------------------------------------------------
$keyFile = Join-Path $PSScriptRoot "geoapify.key"
if (-not (Test-Path $keyFile)) { Write-Host "FEHLER: geoapify.key fehlt."; exit }

$geoapifyKey = (Get-Content $keyFile).Trim()
if ([string]::IsNullOrWhiteSpace($geoapifyKey)) { Write-Host "FEHLER: key leer."; exit }

$ua = "ReverseGeoScript/4.7"

# ----------------------------------------------------------
# Logging
# ----------------------------------------------------------
$logFile = ".\GeoapifyPOI.log"
function Log {
    param([string]$msg)
    $t = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Add-Content $logFile "$t  $msg"
    Write-Host $msg
}

Log ""
Log "### Geoapify POI/Reverse-Skript gestartet – Version 4.7 ###"
Log "### Ordner: $dir ###"
Log ""

# ----------------------------------------------------------
# HTTP
# ----------------------------------------------------------
function Invoke-Geoapify {
    param([string]$url)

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
# Sprachfilter – latin only
# ----------------------------------------------------------
function Is-LatinString {
    param([string]$text)

    if ([string]::IsNullOrWhiteSpace($text)) { return $false }

    foreach ($ch in $text.ToCharArray()) {
        $code = [int][char]$ch

        if (
            ($code -ge 0x0020 -and $code -le 0x007F) -or
            ($code -ge 0x00A0 -and $code -le 0x00FF) -or
            ($code -ge 0x0100 -and $code -le 0x024F) -or
            ($code -ge 0x1E00 -and $code -le 0x1EFF)
        ) { continue }

        if ($code -in 0x0020,0x002D,0x002C,0x002E,0x0027) { continue }

        return $false
    }

    return $true
}

# ----------------------------------------------------------
# Unicode Clean
# ----------------------------------------------------------
function Clean-SubLocation {
    param([string]$text)

    if ([string]::IsNullOrWhiteSpace($text)) { return "" }

    $clean = $text -replace '[^\p{L}0-9 \-,\.]', ''
    $clean = ($clean -replace '\s+', ' ').Trim()
    return $clean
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
# Kategorie-Prioritäten (unverändert)
# ----------------------------------------------------------
$CategoryPriority = @{

    "accommodation"             = 5000
    "accommodation.hotel"       = 5000
    "accommodation.resort"      = 4800
    "accommodation.guest_house" = 4500

    "tourism"                   = 4000
    "tourism.attraction"        = 4200
    "tourism.sights"            = 4100
    "tourism.museum"            = 4200
    "tourism.artwork"           = 3800

    "heritage"                  = 3800
    "building.historic"         = 3500

    "airport"                   = 4500
    "airport.terminal"          = 4600
    "railway.station"           = 4200
    "public_transport.station"  = 4200

    "commercial.shopping_mall"  = 2500
    "catering.restaurant"       = 3300
    "catering"                  = 3200
    "catering.cafe"             = 2000
    "catering.fast_food"        = 1400

    "leisure"                   = 3000
    "leisure.park"              = 3500

    "commercial.supermarket"    = 700
    "education.university"      = 1000

    "commercial"                = -200
    "office"                    = -300
    "service"                   = -300
    "shop"                      = -500
    "building"                  = -200
    "natural"                   = -200
    "sport"                     = -200

    "public_transport.stop"     = -800
    "bus_stop"                  = -900
    "tram_stop"                 = -900
    "railway.halt"              = -950

    "man_made"                  = -3000
    "man_made.pipeline"         = -5000
    "industrial"                = -4000
}

# ----------------------------------------------------------
# Bewertungsparameter (Variante C)
# ----------------------------------------------------------
$DistancePenaltyFactor = 0.05

# ----------------------------------------------------------
# höchste Kategorie ermitteln
# ----------------------------------------------------------
function Get-HighestCategoryScore {
    param($categories)

    if (-not $categories) { return 0 }

    $max = 0
    foreach ($cat in $categories) {
        if ($CategoryPriority.ContainsKey($cat)) {
            $value = $CategoryPriority[$cat]
            if ($value -gt $max) { $max = $value }
        }
    }
    return $max
}

# ----------------------------------------------------------
# finaler Score (Variante C: Distanz², keine Summierung)
# ----------------------------------------------------------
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
# best name from Places
# ----------------------------------------------------------
function Get-BestPOINameFromPlaces {
    param($poi)

    if (-not $poi -or -not $poi.features -or $poi.features.Count -eq 0) {
        return ""
    }

    $bestName  = ""
    $bestScore = -1e12

    foreach ($f in $poi.features) {
        $props = $f.properties
        if (-not $props) { continue }

        $candidate = $props."name:en"
        if ($candidate -and (Is-LatinString $candidate)) {
            $name = $candidate
        }
        elseif ($props.name -and (Is-LatinString $props.name)) {
            $name = $props.name
        }
        elseif ($props.address_line1 -and (Is-LatinString $props.address_line1)) {
            $name = $props.address_line1
        }
        else {
            continue
        }

        $score = Get-FinalPOIScore $props

        if ($score -gt $bestScore) {
            $bestScore = $score
            $bestName  = $name
        }
    }

    return $bestName
}

# ----------------------------------------------------------
# best address (Places)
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
        if ($props.distance -ne $null) { [double]::TryParse($props.distance.ToString(), [ref]$dist) | Out-Null }

        if ($dist -lt $bestDist) {
            $bestDist = $dist
            $bestAddr = $addr
        }
    }

    return $bestAddr
}

# ----------------------------------------------------------
# Reverse fallback
# ----------------------------------------------------------
function Get-POIFromReverse {
    param($rev)

    if (-not $rev -or -not $rev.results -or $rev.results.Count -eq 0) {
        return @{ POI = ""; Address = "" }
    }

    $r = $rev.results[0]

    $poiName = ""
    if ($r.name -and (Is-LatinString $r.name)) { $poiName = $r.name }

    $addr = Build-SubLocation $r.suburb $r.quarter $r.street $r.housenumber

    return @{ POI = $poiName; Address = $addr }
}

# ----------------------------------------------------------
# Hauptlauf
# ----------------------------------------------------------
Get-ChildItem -Path $dir -Filter *.jpg | ForEach-Object {

    $file = $_.FullName
    Log ""
    Log "### Datei: $file"

    $existing = & $exif -s -s -s -IPTC:Sub-location "$file"
    if ($existing -and $existing.Trim() -ne "") {
        Log "Sub-location existiert bereits ('$existing') – übersprungen."
        return
    }

    $lat = & $exif -n -GPSLatitude  $file | ForEach-Object { ($_ -split ":")[1].Trim() }
    $lon = & $exif -n -GPSLongitude $file | ForEach-Object { ($_ -split ":")[1].Trim() }

    if (-not $lat -or -not $lon) {
        Log "? Keine GPS-Daten."
        return
    }

    $latF = [double]::Parse($lat, [System.Globalization.CultureInfo]::InvariantCulture)
    $lonF = [double]::Parse($lon, [System.Globalization.CultureInfo]::InvariantCulture)

    Log "Koordinaten: $latF , $lonF"

    $subLocation = ""

    # 1) PLACES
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

    # 2) Reverse fallback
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

    $cleanSub = Clean-SubLocation $subLocation

    Log "? Sub-location (roh): $subLocation"
    Log "? Sub-location (clean): $cleanSub"

    if ($cleanSub -eq "") {
        Log "? Bereinigte SubLocation leer."
        return
    }

    Log "? Schreibe Sub-location: $cleanSub"

    $exifOutput = & $exif -overwrite_original `
        -charset filename=UTF8 `
        -charset IPTC=UTF8 `
        -IPTC:Sub-location="$cleanSub" `
        -XMP:LocationShownSublocation="$cleanSub" `
        "$file" 2>&1

    if ($exifOutput -match "1 image files updated") {
        Log "? Sub-location erfolgreich geschrieben."
    }
    else {
        Log "WARNUNG: ExifTool hat nichts geändert."
        $exifOutput | ForEach-Object { Log "ExifTool: $_" }
    }
}

Log ""
Log "### Lauf abgeschlossen – Version 4.7 ###"
