# =====================================================================
# Reverse Geocoding für Bilder in E:\Daten - Erinnerungen\test
# Metadaten werden direkt in die Bilddateien geschrieben (IPTC)
# Nutzung von LocationIQ (5.000 Requests/Tag kostenlos)
# =====================================================================

$exif = "C:\Program Files (x86)\= Grafik\ExifTool\ExifTool.exe"
$dir  = "E:\Daten - Erinnerungen\test"
$ua   = "ReverseGeoScript/1.0"

# Ihren LocationIQ-Key hier eintragen
$locationIQKey = "pk.d662deb5f0a398c8c076746b6930bd1d"

$isoMap = @{
 "DE"="DEU"; "TH"="THA"; "FR"="FRA"; "US"="USA"; "GB"="GBR"; "ES"="ESP";
 "IT"="ITA"; "CN"="CHN"; "JP"="JPN"; "AT"="AUT"; "CH"="CHE"; "NL"="NLD";
 "BE"="BEL"; "DK"="DNK"; "NO"="NOR"; "SE"="SWE"; "FI"="FIN"; "PL"="POL";
 "CZ"="CZE"; "PT"="PRT"; "LK"="LKA"
}

Write-Host "### ReverseGeocoding-LocationIQ.ps1 gestartet ###"
Write-Host "### Bilderordner: $dir ###"
Write-Host ""

function Invoke-WebRequestSafe {
 param([string]$Url,[int]$Retries=3,[int]$Timeout=10)

 for ($i=1; $i -le $Retries; $i++) {
  try {
   $job = Start-Job -ScriptBlock {
    param($u,$h)
    Invoke-WebRequest -Uri $u -Headers $h -UseBasicParsing
   } -ArgumentList $Url, @{ "User-Agent" = $ua }

   if (Wait-Job $job -Timeout $Timeout) {
    $res = Receive-Job $job
    Remove-Job $job
    return $res
   } else {
    Write-Host "Timeout ($Timeout s), Versuch $i"
    Remove-Job $job -Force
   }
  } catch {
   Write-Host "Fehler HTTP, Versuch $i"
  }
  Start-Sleep -Seconds 1
 }
 return $null
}

Get-ChildItem -Path $dir -Filter *.jpg | ForEach-Object {

 $file = $_.FullName
 Write-Host ""
 Write-Host "### Datei gefunden: $file"

 $lat = & $exif -n -GPSLatitude  $file | ForEach-Object { ($_ -split ":")[1].Trim() }
 $lon = & $exif -n -GPSLongitude $file | ForEach-Object { ($_ -split ":")[1].Trim() }

 if (-not $lat -or -not $lon) {
  Write-Host "Überspringe (keine GPS-Daten)"
  return
 }

 Write-Host "LAT = $lat"
 Write-Host "LON = $lon"

 # LocationIQ-Endpoint
 $url = "https://eu1.locationiq.com/v1/reverse.php?key=$locationIQKey&lat=$lat&lon=$lon&format=json&normalizeaddress=1&accept-language=en"
 $response = Invoke-WebRequestSafe -Url $url -Retries 3 -Timeout 10

 if ($response -eq $null) {
  Write-Host "Keine Antwort vom Server – überspringe"
  return
 }

 $json = $response.Content | ConvertFrom-Json
 $addr = $json.address

 # Country
 $country = $addr.country
 if (-not $country) { $country = "" }

 # ISO2 ? ISO3
 $alpha2 = $addr.country_code
 if ($alpha2) {
  $alpha2 = $alpha2.ToUpper()
  $alpha3 = $isoMap[$alpha2]
  if (-not $alpha3) { $alpha3 = $alpha2 + "X" }
 } else {
  $alpha3 = ""
 }

 # State
 $state = $addr.state
 if (-not $state) { $state = $addr.region }
 if (-not $state) { $state = "" }

 # City
 $city = $addr.city
 if (-not $city) { $city = $addr.town }
 if (-not $city) { $city = $addr.village }
 if (-not $city) { $city = $addr.county }
 if (-not $city) { $city = "" }

 # Sublocation
 $s = $addr.suburb
 if (-not $s) { $s = $addr.neighbourhood }
 if (-not $s) { $s = $addr.hamlet }
 if (-not $s) { $s = $addr.locality }
 if (-not $s) { $s = $addr.quarter }
 if (-not $s) { $s = "" }

 Write-Host "? Country:     $country"
 Write-Host "? CountryCode: $alpha3"
 Write-Host "? State:       $state"
 Write-Host "? City:        $city"
 Write-Host "? SubLocation: $s"

 & $exif -overwrite_original `
  -IPTC:ApplicationRecordVersion=4 `
  -IPTC:Country-PrimaryLocationName="$country" `
  -IPTC:Country-PrimaryLocationCode="$alpha3" `
  -IPTC:Province-State="$state" `
  -IPTC:City="$city" `
  -IPTC:SubLocation="$s" `
  "$file"
}
