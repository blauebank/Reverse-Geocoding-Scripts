# =====================================================================
# Reverse Geocoding mit MAPBOX
# (Land / Code / Region / Stadt / Sublocation – deutsche Bezeichnungen)
# =====================================================================

$exif = "C:\Program Files (x86)\= Grafik\ExifTool\ExifTool.exe"
$ua   = "ReverseGeoScript/1.0 (non-commercial batch processing)"

# ----------------------------------------------------------
# Arbeitsverzeichnis laden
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
# Mapbox API-Key laden
# ----------------------------------------------------------
$keyFile = ".\mapbox.key"
if (-not (Test-Path $keyFile)) {
    Write-Host "FEHLER: Die Datei 'mapbox.key' existiert nicht."
    exit
}
$mapboxKey = (Get-Content $keyFile -Raw).Trim()
if ($mapboxKey -eq "") { Write-Host "FEHLER: Key-Datei leer."; exit }

# ----------------------------------------------------------
# Limits & Logging
# ----------------------------------------------------------
$dailyLimit = 3000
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
$counterFile = ".\mapbox_counter.json"
if (Test-Path $counterFile) {
    $counter = Get-Content $counterFile | ConvertFrom-Json
    if ($counter.date -ne (Get-Date).ToString("yyyy-MM-dd")) {
        $counter = @{ date = (Get-Date).ToString("yyyy-MM-dd"); count = 0 }
    }
} else {
    $counter = @{ date = (Get-Date).ToString("yyyy-MM-dd"); count = 0 }
}

# ----------------------------------------------------------
# ISO2 → ISO3 Mapping
# ----------------------------------------------------------
$isoMap = @{
 "DE"="DEU"; "AT"="AUT"; "CH"="CHE"; "FR"="FRA"; "ES"="ESP"; "IT"="ITA";
 "NL"="NLD"; "BE"="BEL"; "DK"="DNK"; "NO"="NOR"; "SE"="SWE"; "FI"="FIN";
 "PL"="POL"; "CZ"="CZE"; "PT"="PRT"; "GB"="GBR"; "US"="USA"; "JP"="JPN";
 "TH"="THA"; "LK"="LKA"; "CN"="CHN"; "SG"="SGP"; "KR"="KOR"; "TW"="TWN"
}

# ----------------------------------------------------------
# Mapbox API-Aufruf
# ----------------------------------------------------------
function Invoke-Mapbox {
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
# JSON aus Mapbox unter PowerShell 7 robust extrahieren
# (funktioniert immer, egal ob Stream, Raw, Bytes oder Header)
# ----------------------------------------------------------
function Parse-Json {
    param($resp)

    try {
        # 1. Versuch: Stream nutzen (Preferred under PS7)
        if ($resp.RawContentStream -ne $null) {
            $reader = New-Object System.IO.StreamReader($resp.RawContentStream, [System.Text.Encoding]::UTF8)
            $jsonText = $reader.ReadToEnd()
            return $jsonText | ConvertFrom-Json
        }

        # 2. Fallback: PS liefert Bytearray in .Content
        if ($resp.Content -is [byte[]]) {
            $jsonText = [System.Text.Encoding]::UTF8.GetString($resp.Content)
            return $jsonText | ConvertFrom-Json
        }

        # 3. Letzter Fallback (z.B. wenn RawContent verwendet werden muss)
        $raw = $resp.RawContent -replace '.*?\r?\n\r?\n',''
        return $raw | ConvertFrom-Json
    }
    catch {
        Log "JSON-Parsing-Fehler: $($_.Exception.Message)"
        return $null
    }
}

# ----------------------------------------------------------
# HAUPTSCHLEIFE
# ----------------------------------------------------------
Log "### ReverseGeocoding-Mapbox.ps1 gestartet ###"
Log "### Arbeitsordner: $dir ###"
Log "### Requests heute: $($counter.count) ###"
Log ""

Get-ChildItem -Path $dir -Filter *.jpg | ForEach-Object {

    $file = $_.FullName
    Log ""
    Log "### Datei: $file"

    # GPS
    $lat = & $exif -n -GPSLatitude  $file | ForEach-Object { ($_ -split ":")[1].Trim() }
    $lon = & $exif -n -GPSLongitude $file | ForEach-Object { ($_ -split ":")[1].Trim() }

    if (-not $lat -or -not $lon) {
        Log "Keine GPS-Daten – übersprungen."
        return
    }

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

    # ISO3 Code
    $alpha3 = ""
    if ($alpha2 -and $isoMap.ContainsKey($alpha2)) {
        $alpha3 = $isoMap[$alpha2]
    }

    # ----------------------------------------------------------
    # CITY (Ihre Logik: feinster Wert)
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
    # IPTC schreiben
    # ----------------------------------------------------------
    & $exif -overwrite_original `
      -IPTC:Country-PrimaryLocationName="$country" `
      -IPTC:Country-PrimaryLocationCode="$alpha3" `
      -IPTC:Province-State="$region" `
      -IPTC:City="$city" `
      -IPTC:Sub-location="$subLocation" `
      "$file"

    Log "→ IPTC aktualisiert"
}

Log ""
Log "### Lauf beendet. Requests heute: $($counter.count) ###"
