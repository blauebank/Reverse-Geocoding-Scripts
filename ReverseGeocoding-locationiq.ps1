# =====================================================================
# Reverse Geocoding (Land / Code / Staat / Stadt / SubLocation)
# → schreibt IPTC und XMP Location Shown Felder
# LocationIQ – API-Key wird aus Datei 'locationiq.key' geladen
# Arbeitsverzeichnis wird aus 'reverse_geocoding_dir.txt' geladen
# =====================================================================

Write-Host "### ReverseGeocoding-geoapify.ps1 – Version 2.0 – Loaded ###"
Start-Sleep -Milliseconds 200
Write-Host "### Skriptpfad: $PSCommandPath ###"


$exif = "C:\Program Files (x86)\= Grafik\ExifTool\ExifTool.exe"
$ua   = "ReverseGeoScript/1.0 (non-commercial batch processing)"

# ----------------------------------------------------------
# Arbeitsverzeichnis aus externer Datei lesen
# ----------------------------------------------------------
$dirFile = ".\reverse_geocoding_dir.txt"
if (-not (Test-Path $dirFile)) {
    Write-Host "FEHLER: Die Datei 'reverse_geocoding_dir.txt' existiert nicht."
    exit
}

$dirPath = (Get-Content $dirFile -Raw).Trim()
if ($dirPath -eq "") {
    Write-Host "FEHLER: 'reverse_geocoding_dir.txt' ist leer."
    exit
}
if (-not (Test-Path $dirPath)) {
    Write-Host "FEHLER: Der angegebene Pfad existiert nicht:"
    Write-Host "       $dirPath"
    exit
}

$dir = (Get-Item $dirPath).FullName

# ----------------------------------------------------------
# API-Key laden
# ----------------------------------------------------------
$keyFile = ".\locationiq.key"
if (-not (Test-Path $keyFile)) {
    Write-Host "FEHLER: Die Datei 'locationiq.key' existiert nicht."
    exit
}
$locationIQKey = (Get-Content $keyFile -Raw).Trim()
if ($locationIQKey -eq "") { Write-Host "FEHLER: Key-Datei leer."; exit }

# ----------------------------------------------------------
# Limits & Logging
# ----------------------------------------------------------
$dailyLimit = 4300
$logFile = ".\ReverseGeo.log"

function Log {
    param([string]$msg)
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Add-Content $logFile "$timestamp  $msg"
    Write-Host $msg
}

# ----------------------------------------------------------
# Tageszähler
# ----------------------------------------------------------
$counterFile = ".\locationiq_counter.json"
if (Test-Path $counterFile) {
    $counter = Get-Content $counterFile | ConvertFrom-Json
    if ($counter.date -ne (Get-Date).ToString("yyyy-MM-dd")) {
        $counter = @{ date = (Get-Date).ToString("yyyy-MM-dd"); count = 0 }
    }
} else {
    $counter = @{ date = (Get-Date).ToString("yyyy-MM-dd"); count = 0 }
}

# ----------------------------------------------------------
# ISO2 → ISO3
# ----------------------------------------------------------
$isoMap = @{
 "DE"="DEU"; "AT"="AUT"; "CH"="CHE"; "FR"="FRA"; "ES"="ESP"; "IT"="ITA";
 "NL"="NLD"; "BE"="BEL"; "DK"="DNK"; "NO"="NOR"; "SE"="SWE"; "FI"="FIN";
 "PL"="POL"; "CZ"="CZE"; "PT"="PRT"; "GB"="GBR"; "US"="USA"; "JP"="JPN";
 "TH"="THA"; "LK"="LKA"; "CN"="CHN"
}

# ----------------------------------------------------------
# API-Aufruf (deutsche Sprache)
# ----------------------------------------------------------
function Invoke-LIQ {
    param([string]$url)

    if ($counter.count -ge $dailyLimit) {
        Log "Tageslimit ($dailyLimit) erreicht – Abbruch."
        exit
    }

    try {
        $resp = Invoke-WebRequest `
            -Uri $url `
            -Headers @{ "User-Agent" = $ua } `
            -TimeoutSec 10 `
            -ErrorAction Stop

        $counter.count++
        ($counter | ConvertTo-Json) | Set-Content $counterFile -Encoding UTF8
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
# HAUPTSCHLEIFE
# ----------------------------------------------------------
Log "### ReverseGeocoding-LocationIQ-DE.ps1 gestartet ###"
Log "### Arbeitsordner: $dir ###"
Log "### Requests heute: $($counter.count) ###"
Log ""

Get-ChildItem -Path $dir -Filter *.jpg | ForEach-Object {

    $file = $_.FullName
    Log ""
    Log "### Datei: $file"

    $lat = & $exif -n -GPSLatitude  $file | ForEach-Object { ($_ -split ":")[1].Trim() }
    $lon = & $exif -n -GPSLongitude $file | ForEach-Object { ($_ -split ":")[1].Trim() }

    if (-not $lat -or -not $lon) {
        Log "Keine GPS-Daten – übersprungen."
        return
    }

    Log "LAT = $lat"
    Log "LON = $lon"

    $url = "https://eu1.locationiq.com/v1/reverse.php?key=$locationIQKey&lat=$lat&lon=$lon&format=json&normalizeaddress=1&accept-language=de"

    $resp = Invoke-LIQ $url
    if ($resp -eq $null) { Log "Keine Antwort – übersprungen."; return }

    $json = $resp.Content | ConvertFrom-Json
    $addr = $json.address

    # Land
    $country = $addr.country
    if (-not $country) { $country = $addr.nation }
    if (-not $country) { $country = "" }

    # Ländercode ISO3
    $alpha2 = $addr.country_code
    if ($alpha2) {
        $alpha2 = $alpha2.ToUpper()
        $alpha3 = $isoMap[$alpha2]
        if (-not $alpha3) { $alpha3 = $alpha2 + "X" }
    } else {
        $alpha3 = ""
    }

    # Region (Bundesland)
    $state = $addr.state
    if (-not $state) { $state = $addr.region }
    if (-not $state) { $state = $addr.state_district }
    if (-not $state) { $state = "" }

    # Stadt
    $city = $addr.city
    if (-not $city) { $city = $addr.town }
    if (-not $city) { $city = $addr.village }
    if (-not $city) { $city = $addr.county }
    if (-not $city) { $city = "" }

    # SubLocation: bevorzugt benannter Ort, sonst Straße + Hausnummer
    $sublocation = ""
    $placeKeys = @(
        "attraction", "building", "mall", "museum", "hotel", "restaurant",
        "school", "hospital", "stadium", "cinema", "theatre", "university",
        "college", "public_building", "place_of_worship"
    )

    foreach ($key in $placeKeys) {
        if ($addr.$key) {
            $sublocation = $addr.$key
            break
        }
    }

    if ($sublocation -eq "" -and $addr.road) {
        $sublocation = $addr.road
        if ($addr.house_number) {
            $sublocation += " " + $addr.house_number
        }
    }

    # Detaillierte Ausgabe aller Werte
    Log ("→ Geodaten extrahiert:")
    Log ("   Land:           $country")
    Log ("   Code (ISO3):    $alpha3")
    Log ("   Region (Bund):  $state")
    Log ("   Stadt:          $city")
    Log ("   SubLocation:    $sublocation")

    # IPTC + XMP schreiben
    & $exif -overwrite_original `
      -IPTC:Country-PrimaryLocationName="$country" `
      -IPTC:Country-PrimaryLocationCode="$alpha3" `
      -IPTC:Province-State="$state" `
      -IPTC:City="$city" `
      -IPTC:Sub-location="$sublocation" `
      -XMP:LocationShownCountryName="$country" `
      -XMP:LocationShownProvinceState="$state" `
      -XMP:LocationShownCity="$city" `
      -XMP:LocationShownSublocation="$sublocation" `
      "$file"

    Log "→ IPTC und XMP aktualisiert"
}

Log ""
Log "### Lauf beendet. Requests heute: $($counter.count) ###"
