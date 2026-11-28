$ErrorActionPreference = "Stop"

$tools = $PSScriptRoot
$root = Split-Path $tools -Parent
$data = Join-Path $root "data"
$vendor = Join-Path $tools "vendor"
$echartsPath = Join-Path $vendor "echarts.min.js"
$echartsUrl = "https://cdn.jsdelivr.net/npm/echarts@5.5.1/dist/echarts.min.js"

$catCsvPath = Join-Path $data "verified_category_data.csv"
$distCsvPath = Join-Path $data "verified_district_data.csv"
$i18nBasePath = Join-Path $data "i18n_th_en.json"
$i18nExtPath = Join-Path $data "i18n_dashboard_ext.json"
$logoPath = Join-Path (Join-Path $root "assets") "nso_logo.png"
$templatePath = Join-Path $tools "dashboard_template.html"
$outPath = Join-Path $root "kalasin_industrial_dashboard.html"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$echartsInlined = $false
$echartsJs = ""
if (-not (Test-Path $echartsPath)) {
    if (-not (Test-Path $vendor)) {
        New-Item -ItemType Directory -Path $vendor -Force | Out-Null
    }
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $echartsUrl -OutFile $echartsPath -TimeoutSec 30
    } catch {
        Write-Warning ("Failed to download ECharts: " + $_.Exception.Message)
        if (Test-Path $echartsPath) { Remove-Item $echartsPath -Force }
    }
}

if (Test-Path $echartsPath) {
    $echartsJs = [System.IO.File]::ReadAllText($echartsPath, [System.Text.Encoding]::UTF8)
    $echartsJs = [System.Text.RegularExpressions.Regex]::Replace($echartsJs, "</script", "<\/script", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $echartsInlined = $true
}

$catCsv = [System.IO.File]::ReadAllText($catCsvPath, [System.Text.Encoding]::UTF8)
$distCsv = [System.IO.File]::ReadAllText($distCsvPath, [System.Text.Encoding]::UTF8)
$i18nBase = [System.IO.File]::ReadAllText($i18nBasePath, [System.Text.Encoding]::UTF8)
$i18nExt = [System.IO.File]::ReadAllText($i18nExtPath, [System.Text.Encoding]::UTF8)
$template = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)

# Validate JSONs
$baseObj = $i18nBase | ConvertFrom-Json
$extObj = $i18nExt | ConvertFrom-Json

$thKeys = @($extObj.th.ui.PSObject.Properties.Name | Sort-Object)
$enKeys = @($extObj.en.ui.PSObject.Properties.Name | Sort-Object)

if ($thKeys.Count -ne $enKeys.Count) {
    throw "i18n_dashboard_ext.json key count mismatch: th=$($thKeys.Count), en=$($enKeys.Count)"
}
for ($i = 0; $i -lt $thKeys.Count; $i++) {
    if ($thKeys[$i] -ne $enKeys[$i]) {
        throw "i18n_dashboard_ext.json key mismatch: $($thKeys[$i]) vs $($enKeys[$i])"
    }
    $k = $thKeys[$i]
    if ([string]::IsNullOrWhiteSpace($extObj.th.ui.$k)) { throw "Empty th.ui value for key: $k" }
    if ([string]::IsNullOrWhiteSpace($extObj.en.ui.$k)) { throw "Empty en.ui value for key: $k" }
}

# Validate no </script inside data blobs
foreach ($pair in @(
    @{ name="verified_category_data.csv"; text=$catCsv },
    @{ name="verified_district_data.csv"; text=$distCsv },
    @{ name="i18n_th_en.json"; text=$i18nBase },
    @{ name="i18n_dashboard_ext.json"; text=$i18nExt }
)) {
    if ([System.Text.RegularExpressions.Regex]::IsMatch($pair.text, "</script", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
        throw "Data file contains closing script tag: $($pair.name)"
    }
}

# Validate CSV row counts
$catRows = Import-Csv -Path $catCsvPath
$distRows = Import-Csv -Path $distCsvPath
if ($catRows.Count -ne 231) {
    throw "Expected 231 category rows, found $($catRows.Count)"
}
if ($distRows.Count -ne 162) {
    throw "Expected 162 district rows, found $($distRows.Count)"
}

$buildInfo = "Build: " + (Get-Date -Format "yyyy-MM-dd HH:mm") + " | ECharts 5.5.1"

$html = $template
if ($echartsInlined) {
    $html = $html.Replace("%%ECHARTS_JS%%", $echartsJs)
} else {
    $fallbackTag = '<script src="https://cdn.jsdelivr.net/npm/echarts@5.5.1/dist/echarts.min.js"></script>'
    $html = $html.Replace("<script>%%ECHARTS_JS%%</script>", $fallbackTag)
}

$html = $html.Replace("%%CATEGORY_CSV%%", $catCsv.TrimStart([char]0xFEFF))
$html = $html.Replace("%%DISTRICT_CSV%%", $distCsv.TrimStart([char]0xFEFF))
$html = $html.Replace("%%I18N_BASE%%", $i18nBase.TrimStart([char]0xFEFF))
$html = $html.Replace("%%I18N_EXT%%", $i18nExt.TrimStart([char]0xFEFF))
$html = $html.Replace("%%BUILD_INFO%%", $buildInfo)

if (-not (Test-Path $logoPath)) {
    throw "Logo file not found: $logoPath"
}
$logoBytes = [System.IO.File]::ReadAllBytes($logoPath)
$logoDataUri = "data:image/png;base64," + [System.Convert]::ToBase64String($logoBytes)
$html = $html.Replace("%%NSO_LOGO_DATA_URI%%", $logoDataUri)

$leftover = [System.Text.RegularExpressions.Regex]::Matches($html, "%%[A-Z0-9_]+%%")
if ($leftover.Count -gt 0) {
    throw "Unreplaced placeholder found: $($leftover[0].Value)"
}

[System.IO.File]::WriteAllText($outPath, $html, (New-Object System.Text.UTF8Encoding($false)))
$fileInfo = Get-Item $outPath

Write-Output "Output path: $($fileInfo.FullName)"
Write-Output "Size (bytes): $($fileInfo.Length)"
Write-Output "Category rows: $($catRows.Count)"
Write-Output "District rows: $($distRows.Count)"
Write-Output "ECharts inlined: $echartsInlined"
