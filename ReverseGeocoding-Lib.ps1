# =====================================================================
# ReverseGeocoding-Lib.ps1 – Gemeinsame Funktionen für alle Geocoding-Skripte
# Version 1.0
# =====================================================================
# Einbinden mit: . "$PSScriptRoot\ReverseGeocoding-Lib.ps1"
# =====================================================================

# ----------------------------------------------------------
# KONFIGURATION
# ----------------------------------------------------------
$Global:ExifToolPath = "C:\Program Files (x86)\= Grafik\ExifTool\ExifTool.exe"

# Unterstützte Dateitypen
$Global:ImageExtensions = @(".jpg", ".jpeg")
$Global:VideoExtensions = @(".mp4", ".mov", ".m4v")

# ----------------------------------------------------------
# ISO2 → ISO3 Ländercode-Mapping (vollständig)
# ----------------------------------------------------------
$Global:IsoCountryMap = @{
    # Europa
    "DE"="DEU"; "AT"="AUT"; "CH"="CHE"; "FR"="FRA"; "ES"="ESP"; "IT"="ITA"
    "NL"="NLD"; "BE"="BEL"; "LU"="LUX"; "DK"="DNK"; "NO"="NOR"; "SE"="SWE"
    "FI"="FIN"; "PL"="POL"; "CZ"="CZE"; "SK"="SVK"; "HU"="HUN"; "PT"="PRT"
    "GB"="GBR"; "IE"="IRL"; "GR"="GRC"; "HR"="HRV"; "SI"="SVN"; "RO"="ROU"
    "BG"="BGR"; "RS"="SRB"; "BA"="BIH"; "ME"="MNE"; "MK"="MKD"; "AL"="ALB"
    "LT"="LTU"; "LV"="LVA"; "EE"="EST"; "UA"="UKR"; "BY"="BLR"; "MD"="MDA"
    "RU"="RUS"; "IS"="ISL"; "MT"="MLT"; "CY"="CYP"; "MC"="MCO"; "AD"="AND"
    "LI"="LIE"; "SM"="SMR"; "VA"="VAT"
    
    # Asien
    "JP"="JPN"; "CN"="CHN"; "TW"="TWN"; "HK"="HKG"; "MO"="MAC"; "KR"="KOR"
    "KP"="PRK"; "TH"="THA"; "VN"="VNM"; "LA"="LAO"; "KH"="KHM"; "MM"="MMR"
    "MY"="MYS"; "SG"="SGP"; "ID"="IDN"; "PH"="PHL"; "BN"="BRN"; "TL"="TLS"
    "IN"="IND"; "PK"="PAK"; "BD"="BGD"; "LK"="LKA"; "NP"="NPL"; "BT"="BTN"
    "MV"="MDV"; "AF"="AFG"; "IR"="IRN"; "IQ"="IRQ"; "SA"="SAU"; "AE"="ARE"
    "QA"="QAT"; "KW"="KWT"; "BH"="BHR"; "OM"="OMN"; "YE"="YEM"; "JO"="JOR"
    "IL"="ISR"; "PS"="PSE"; "LB"="LBN"; "SY"="SYR"; "TR"="TUR"; "GE"="GEO"
    "AM"="ARM"; "AZ"="AZE"; "KZ"="KAZ"; "UZ"="UZB"; "TM"="TKM"; "TJ"="TJK"
    "KG"="KGZ"; "MN"="MNG"
    
    # Amerika
    "US"="USA"; "CA"="CAN"; "MX"="MEX"; "GT"="GTM"; "BZ"="BLZ"; "SV"="SLV"
    "HN"="HND"; "NI"="NIC"; "CR"="CRI"; "PA"="PAN"; "CU"="CUB"; "JM"="JAM"
    "HT"="HTI"; "DO"="DOM"; "PR"="PRI"; "TT"="TTO"; "BB"="BRB"; "BS"="BHS"
    "CO"="COL"; "VE"="VEN"; "EC"="ECU"; "PE"="PER"; "BO"="BOL"; "CL"="CHL"
    "AR"="ARG"; "UY"="URY"; "PY"="PRY"; "BR"="BRA"; "GY"="GUY"; "SR"="SUR"
    "GF"="GUF"
    
    # Afrika
    "EG"="EGY"; "LY"="LBY"; "TN"="TUN"; "DZ"="DZA"; "MA"="MAR"; "SD"="SDN"
    "SS"="SSD"; "ET"="ETH"; "ER"="ERI"; "DJ"="DJI"; "SO"="SOM"; "KE"="KEN"
    "UG"="UGA"; "TZ"="TZA"; "RW"="RWA"; "BI"="BDI"; "MZ"="MOZ"; "ZW"="ZWE"
    "ZA"="ZAF"; "NA"="NAM"; "BW"="BWA"; "ZM"="ZMB"; "MW"="MWI"; "MG"="MDG"
    "MU"="MUS"; "SC"="SYC"; "NG"="NGA"; "GH"="GHA"; "CI"="CIV"; "SN"="SEN"
    "ML"="MLI"; "BF"="BFA"; "NE"="NER"; "TD"="TCD"; "CM"="CMR"; "GA"="GAB"
    "CG"="COG"; "CD"="COD"; "AO"="AGO"
    
    # Ozeanien
    "AU"="AUS"; "NZ"="NZL"; "PG"="PNG"; "FJ"="FJI"; "SB"="SLB"; "VU"="VUT"
    "NC"="NCL"; "PF"="PYF"; "WS"="WSM"; "TO"="TON"; "GU"="GUM"
}

# ----------------------------------------------------------
# DATEITYP-FUNKTIONEN
# ----------------------------------------------------------

function Global:Test-IsVideoFile {
    <#
    .SYNOPSIS
        Prüft, ob eine Datei ein Video ist.
    #>
    param([string]$FilePath)
    
    $ext = [System.IO.Path]::GetExtension($FilePath).ToLower()
    return $Global:VideoExtensions -contains $ext
}

function Global:Test-IsImageFile {
    <#
    .SYNOPSIS
        Prüft, ob eine Datei ein Bild ist.
    #>
    param([string]$FilePath)
    
    $ext = [System.IO.Path]::GetExtension($FilePath).ToLower()
    return $Global:ImageExtensions -contains $ext
}

function Global:Get-MediaFileFilter {
    <#
    .SYNOPSIS
        Gibt den Dateifilter basierend auf dem Verarbeitungsmodus zurück.
    .PARAMETER ProcessMode
        "All", "ImagesOnly", oder "VideosOnly"
    #>
    param([string]$ProcessMode = "All")
    
    switch ($ProcessMode) {
        "ImagesOnly" { return @("*.jpg", "*.jpeg", "*.JPG", "*.JPEG") }
        "VideosOnly" { return @("*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V") }
        default      { return @("*.jpg", "*.jpeg", "*.JPG", "*.JPEG", "*.mp4", "*.MP4", "*.mov", "*.MOV", "*.m4v", "*.M4V") }
    }
}

function Global:Get-ProcessModeText {
    <#
    .SYNOPSIS
        Gibt den Anzeigetext für den Verarbeitungsmodus zurück.
    #>
    param([string]$ProcessMode = "All")
    
    switch ($ProcessMode) {
        "ImagesOnly" { return "nur Bilder" }
        "VideosOnly" { return "nur Videos" }
        default      { return "Bilder + Videos" }
    }
}

# ----------------------------------------------------------
# GPS-AUSLESE
# ----------------------------------------------------------

function Global:Get-GPSCoordinates {
    <#
    .SYNOPSIS
        Liest GPS-Koordinaten aus einer Bild- oder Videodatei.
    .OUTPUTS
        PSCustomObject mit Lat und Lon, oder $null wenn keine GPS-Daten.
    #>
    param([string]$FilePath)
    
    $exif = $Global:ExifToolPath
    $lat = $null
    $lon = $null
    
    if (Test-IsVideoFile $FilePath) {
        # Videos: GPS kann in verschiedenen Tags sein
        # Versuche zuerst Composite (kombiniert)
        $gpsRaw = & $exif -n -Composite:GPSLatitude -Composite:GPSLongitude $FilePath
        
        if ($gpsRaw) {
            $lat = $gpsRaw | Where-Object { $_ -match "GPS Latitude" } | ForEach-Object { ($_ -split ":\s*", 2)[1].Trim() }
            $lon = $gpsRaw | Where-Object { $_ -match "GPS Longitude" } | ForEach-Object { ($_ -split ":\s*", 2)[1].Trim() }
        }
        
        # Fallback: QuickTime-Tags direkt
        if (-not $lat -or -not $lon) {
            $gpsCoord = & $exif -n -s3 -QuickTime:GPSCoordinates $FilePath
            if ($gpsCoord -and $gpsCoord -match "^([-\d.]+)\s+([-\d.]+)") {
                $lat = $Matches[1]
                $lon = $Matches[2]
            }
        }
        
        # Fallback: Keys-Namespace (Apple-Videos)
        if (-not $lat -or -not $lon) {
            $gpsCoord = & $exif -n -s3 -Keys:GPSCoordinates $FilePath
            if ($gpsCoord -and $gpsCoord -match "^([-\d.]+)\s+([-\d.]+)") {
                $lat = $Matches[1]
                $lon = $Matches[2]
            }
        }
    }
    else {
        # Bilder: Standard-GPS-Tags
        $lat = & $exif -n -GPSLatitude  $FilePath | ForEach-Object { ($_ -split ":")[1].Trim() }
        $lon = & $exif -n -GPSLongitude $FilePath | ForEach-Object { ($_ -split ":")[1].Trim() }
    }
    
    if (-not $lat -or -not $lon) {
        return $null
    }
    
    return [PSCustomObject]@{
        Latitude  = $lat
        Longitude = $lon
    }
}

# ----------------------------------------------------------
# LATEINSCHRIFT-PRÜFUNG
# ----------------------------------------------------------

function Global:Test-IsLatinText {
    <#
    .SYNOPSIS
        Prüft, ob ein Text nur lateinische Zeichen enthält.
    #>
    param([string]$Text)
    
    if ([string]::IsNullOrWhiteSpace($Text)) { return $true }
    
    foreach ($ch in $Text.ToCharArray()) {
        $code = [int][char]$ch
        
        # Erlaubte Bereiche:
        # - Basic Latin (0x0020-0x007F)
        # - Latin-1 Supplement bis Latin Extended-B (0x00A0-0x024F)
        # - Latin Extended Additional (0x1E00-0x1EFF)
        # - Typografische Anführungszeichen
        if ($code -ge 0x0020 -and $code -le 0x007F) { continue }
        if ($code -ge 0x00A0 -and $code -le 0x024F) { continue }
        if ($code -ge 0x1E00 -and $code -le 0x1EFF) { continue }
        if ($code -in 0x2018, 0x2019, 0x201C, 0x201D) { continue }
        
        return $false
    }
    
    return $true
}

# ----------------------------------------------------------
# ISO-CODE KONVERTIERUNG
# ----------------------------------------------------------

function Global:ConvertTo-ISO3 {
    <#
    .SYNOPSIS
        Konvertiert ISO2-Ländercode zu ISO3.
    #>
    param([string]$ISO2Code)
    
    if ([string]::IsNullOrWhiteSpace($ISO2Code)) { return "" }
    
    $upper = $ISO2Code.ToUpper()
    
    if ($Global:IsoCountryMap.ContainsKey($upper)) {
        return $Global:IsoCountryMap[$upper]
    }
    
    # Fallback: ISO2 + "X"
    return $upper + "X"
}

# ----------------------------------------------------------
# METADATEN-PRÜFUNG
# ----------------------------------------------------------

function Global:Test-HasLocationMetadata {
    <#
    .SYNOPSIS
        Prüft, ob eine Datei bereits Orts-Metadaten hat.
    .PARAMETER CheckField
        "City", "Country", oder "SubLocation"
    #>
    param(
        [string]$FilePath,
        [string]$CheckField = "City"
    )
    
    $exif = $Global:ExifToolPath
    $isVideo = Test-IsVideoFile $FilePath
    
    $value = switch ($CheckField) {
        "City" {
            if ($isVideo) {
                & $exif -s3 -XMP-iptcExt:LocationShownCity $FilePath
            } else {
                & $exif -s3 -IPTC:City $FilePath
            }
        }
        "Country" {
            if ($isVideo) {
                & $exif -s3 -XMP-iptcExt:LocationShownCountryName $FilePath
            } else {
                & $exif -s3 -IPTC:Country-PrimaryLocationName $FilePath
            }
        }
        "SubLocation" {
            if ($isVideo) {
                & $exif -s3 -XMP:LocationShownSublocation $FilePath
            } else {
                & $exif -s3 -IPTC:Sub-location $FilePath
            }
        }
    }
    
    return (-not [string]::IsNullOrWhiteSpace($value))
}

# ----------------------------------------------------------
# METADATEN SCHREIBEN
# ----------------------------------------------------------

function Global:Write-LocationMetadata {
    <#
    .SYNOPSIS
        Schreibt Orts-Metadaten in eine Datei (IPTC + XMP für Bilder, nur XMP für Videos).
    #>
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [string]$Country = "",
        [string]$CountryCode = "",
        [string]$Region = "",
        [string]$City = "",
        [string]$SubLocation = ""
    )
    
    $exif = $Global:ExifToolPath
    $isVideo = Test-IsVideoFile $FilePath
    
    if ($isVideo) {
        # Videos: Nur XMP-Tags (IPTC wird nicht unterstützt)
        $args = @("-overwrite_original")
        
        if ($Country)      { $args += "-XMP-photoshop:Country=$Country" }
        if ($Region)       { $args += "-XMP-photoshop:State=$Region" }
        if ($City)         { $args += "-XMP-photoshop:City=$City" }
        if ($CountryCode)  { $args += "-XMP:LocationShownCountryCode=$CountryCode" }
        if ($Country)      { $args += "-XMP:LocationShownCountryName=$Country" }
        if ($Region)       { $args += "-XMP:LocationShownProvinceState=$Region" }
        if ($City)         { $args += "-XMP:LocationShownCity=$City" }
        if ($SubLocation)  { $args += "-XMP:LocationShownSublocation=$SubLocation" }
        
        $args += $FilePath
        & $exif @args
        
        return "XMP"
    }
    else {
        # Bilder: IPTC + XMP
        $args = @("-overwrite_original")
        
        # IPTC
        if ($Country)      { $args += "-IPTC:Country-PrimaryLocationName=$Country" }
        if ($CountryCode)  { $args += "-IPTC:Country-PrimaryLocationCode=$CountryCode" }
        if ($Region)       { $args += "-IPTC:Province-State=$Region" }
        if ($City)         { $args += "-IPTC:City=$City" }
        if ($SubLocation)  { $args += "-IPTC:Sub-location=$SubLocation" }
        
        # XMP
        if ($Country)      { $args += "-XMP-photoshop:Country=$Country" }
        if ($Region)       { $args += "-XMP-photoshop:State=$Region" }
        if ($City)         { $args += "-XMP-photoshop:City=$City" }
        if ($CountryCode)  { $args += "-XMP:LocationShownCountryCode=$CountryCode" }
        if ($Country)      { $args += "-XMP:LocationShownCountryName=$Country" }
        if ($Region)       { $args += "-XMP:LocationShownProvinceState=$Region" }
        if ($City)         { $args += "-XMP:LocationShownCity=$City" }
        if ($SubLocation)  { $args += "-XMP:LocationShownSublocation=$SubLocation" }
        
        $args += $FilePath
        & $exif @args
        
        return "IPTC/XMP"
    }
}

function Global:Write-SubLocationOnly {
    <#
    .SYNOPSIS
        Schreibt nur die SubLocation in eine Datei.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][string]$SubLocation
    )
    
    $exif = $Global:ExifToolPath
    $isVideo = Test-IsVideoFile $FilePath
    
    if ($isVideo) {
        & $exif -overwrite_original `
            -charset filename=UTF8 `
            -XMP:LocationShownSublocation="$SubLocation" `
            $FilePath 2>&1
        return "XMP"
    }
    else {
        & $exif -overwrite_original `
            -charset filename=UTF8 `
            -charset IPTC=UTF8 `
            -IPTC:Sub-location="$SubLocation" `
            -XMP:LocationShownSublocation="$SubLocation" `
            $FilePath 2>&1
        return "IPTC/XMP"
    }
}

# ----------------------------------------------------------
# TAGESZÄHLER
# ----------------------------------------------------------

function Global:Initialize-DailyCounter {
    <#
    .SYNOPSIS
        Initialisiert oder lädt einen Tageszähler.
    #>
    param(
        [Parameter(Mandatory=$true)][string]$CounterFile
    )
    
    $today = (Get-Date).ToString("yyyy-MM-dd")
    
    if (Test-Path $CounterFile) {
        $counter = Get-Content $CounterFile | ConvertFrom-Json
        if ($counter.date -ne $today) {
            $counter = @{ date = $today; count = 0 }
        }
    }
    else {
        $counter = @{ date = $today; count = 0 }
    }
    
    return $counter
}

function Global:Save-DailyCounter {
    <#
    .SYNOPSIS
        Speichert den Tageszähler.
    #>
    param(
        [Parameter(Mandatory=$true)]$Counter,
        [Parameter(Mandatory=$true)][string]$CounterFile
    )
    
    $Counter | ConvertTo-Json | Set-Content $CounterFile -Encoding UTF8
}

function Global:Test-DailyLimitReached {
    <#
    .SYNOPSIS
        Prüft, ob das Tageslimit erreicht ist.
    #>
    param(
        [Parameter(Mandatory=$true)]$Counter,
        [Parameter(Mandatory=$true)][int]$Limit
    )
    
    return $Counter.count -ge $Limit
}

# ----------------------------------------------------------
# LOGGING
# ----------------------------------------------------------

function Global:Write-GeoLog {
    <#
    .SYNOPSIS
        Schreibt eine Log-Nachricht in Datei und Konsole.
    #>
    param(
        [string]$Message,
        [string]$LogFile
    )
    
    $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Add-Content $LogFile "$timestamp  $Message"
    Write-Host $Message
}

# ----------------------------------------------------------
# TEXT-BEREINIGUNG
# ----------------------------------------------------------

function Global:Clean-LocationText {
    <#
    .SYNOPSIS
        Bereinigt Ortstext von unerwünschten Zeichen.
    #>
    param([string]$Text)
    
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    
    $clean = $Text -replace '[^\p{L}0-9 \-,\.]', ''
    $clean = ($clean -replace '\s+', ' ').Trim()
    return $clean
}

# ----------------------------------------------------------
# LIBRARY GELADEN
# ----------------------------------------------------------
Write-Host "### ReverseGeocoding-Lib.ps1 – Version 1.0 – Loaded ###" -ForegroundColor Cyan

