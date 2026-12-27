$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
$sources = Get-Content (Join-Path $root "data\sources.json") -Raw | ConvertFrom-Json
$pageDir = Join-Path $root "_extract\sales-pages"
New-Item -ItemType Directory -Force -Path $pageDir | Out-Null
$log = Join-Path $root "scripts\fetch-sales-log.txt"
"" | Set-Content $log

function Save-Url([string]$url, [string]$dest) {
  $tmp = "$dest.part"
  & curl.exe -sS -L -A $ua -m 45 -o $tmp $url | Out-Null
  if (-not (Test-Path $tmp)) { return $false }
  $len = (Get-Item $tmp).Length
  $head = ""
  if ($len -gt 20) {
    $fs = [IO.File]::OpenRead($tmp)
    $buf = New-Object byte[] 16
    [void]$fs.Read($buf, 0, 16)
    $fs.Close()
    $head = [Text.Encoding]::ASCII.GetString($buf)
  }
  if ($len -lt 8000 -or $head -match "<!DOCTYPE|<html|Access Denied") {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $false
  }
  Move-Item $tmp $dest -Force
  return $true
}

function Get-Html([string]$url, [string]$file) {
  & curl.exe -sS -L -A $ua -m 40 -o $file $url | Out-Null
  if (-not (Test-Path $file)) { return "" }
  return [IO.File]::ReadAllText($file)
}

function Unique-Urls([string[]]$urls) {
  $seen = @{}
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($u in $urls) {
    if (-not $u) { continue }
    $clean = ($u -replace "&amp;", "&")
    $key = ($clean -split "\?")[0].ToLowerInvariant()
    if ($seen.ContainsKey($key)) { continue }
    $seen[$key] = $true
    $out.Add($clean)
  }
  return $out
}

$results = @()
foreach ($bike in $sources) {
  $pageFile = Join-Path $pageDir ($bike.id + ".html")
  $html = Get-Html $bike.page $pageFile
  $urls = @()
  $usd = [int]$bike.usd

  if ($bike.kind -eq "yamaha" -and $html) {
    $m = [regex]::Match($html, "images_products/([^/]+)/1200px/([^']+)'\+i\+'\.JPG")
    if ($m.Success) {
      $folder = $m.Groups[1].Value
      $prefix = $m.Groups[2].Value
      foreach ($n in 1,7,13,19,25,31) {
        $urls += "https://yamahamotorsports.com/media/images_products/$folder/1200px/$prefix$n.JPG.webp"
      }
    }
    $pm = [regex]::Match($html, 'id="startingMSRP">\$([0-9,]+)')
    if ($pm.Success) { $usd = [int]($pm.Groups[1].Value -replace ",", "") }
  }
  elseif ($bike.kind -eq "kawasaki" -and $html) {
    $studio = [regex]::Matches($html, "https://kawasaki-global-admin.com/ContentStorage/KMC/Products/[^""'\s]+") | ForEach-Object { $_.Value }
    $backs = [regex]::Matches($html, "https://kawasaki-global-admin.com/ContentStorage/KMC/Products/[^""'\s\)]+") | ForEach-Object { $_.Value }
    $feat = [regex]::Matches($html, "https://kawasaki-global-admin.com/ContentStorage/KMC/ProductTopFeature/[^""'\s]+") | ForEach-Object { $_.Value }
    $urls = @($studio + $backs + $feat)
    $urls = $urls | ForEach-Object { if ($_ -match "\?w=") { $_ } else { $_ + "?w=1250" } }
  }
  elseif ($bike.kind -eq "suzuki" -and $html) {
    $media = [regex]::Matches($html, "/-/media/project/cycles/images/products/motorcycles/[^""'?\s]+\.(?:png|jpg|jpeg|webp)") | ForEach-Object { $_.Value }
    $slug = ([uri]$bike.page).AbsolutePath.Trim("/").Split("/")[-1]
    $og = [regex]::Match($html, 'property="og:image" content="[^"]*?(/-/media/project/cycles/images/products/motorcycles/[^/"?]+/[^/"?]+)')
    $folder = ""
    if ($og.Success) { $folder = ($og.Groups[1].Value -split "/")[6] }
    $keep = $media | Where-Object {
      ($_ -match [regex]::Escape("/$slug/")) -or ($folder -and $_ -match [regex]::Escape("/$folder/"))
    }
    $studio = $keep | Where-Object { $_ -match "cgi|gallery/" -and $_ -notmatch "action-gallery" }
    $action = $keep | Where-Object { $_ -match "action-gallery" }
    $urls = @()
    foreach ($p in ($studio + $action + $keep)) {
      $urls += "https://suzukicycles.com$p" + "?w=1400"
    }
    $pm = [regex]::Match($html, 'Base MSRP \$([0-9,]+)')
    if (-not $pm.Success) { $pm = [regex]::Match($html, 'data-subtitle="Base MSRP \$([0-9,]+)"') }
    if ($pm.Success) { $usd = [int]($pm.Groups[1].Value -replace ",", "") }
  }
  elseif ($bike.kind -eq "ktm" -and $html) {
    $urls = [regex]::Matches($html, "https://azwecdnepstoragewebsiteuploads\.azureedge\.net/PHO_BIKE_(?:90|PERS)[^""'\s]+") | ForEach-Object { $_.Value }
    $pm = [regex]::Match($html, 'data-amount="([0-9.]+)"')
    if ($pm.Success) { $usd = [int][double]$pm.Groups[1].Value }
  }

  $urls = Unique-Urls $urls
  $dir = Join-Path $root ("images\" + $bike.id)
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $gallery = @()
  $i = 1
  foreach ($u in $urls) {
    if ($gallery.Count -ge 6) { break }
    $ext = "jpg"
    if ($u -match "\.webp") { $ext = "webp" }
    elseif ($u -match "\.png") { $ext = "png" }
    elseif ($u -match "\.jpeg") { $ext = "jpg" }
    $name = "$i.$ext"
    $dest = Join-Path $dir $name
    if (Save-Url $u $dest) {
      $gallery += $name
      $i++
    }
  }
  $line = "$($bike.id) photos=$($gallery.Count) usd=$usd"
  Add-Content $log $line
  Write-Output $line
  $results += [pscustomobject]@{
    id = $bike.id
    brand = $bike.brand
    model = $bike.model
    name = "$($bike.brand) $($bike.model)"
    usd = $usd
    tier = $bike.tier
    market = "international"
    engine = $bike.engine
    power = $bike.power
    photos = $gallery.Count
    gallery = $gallery
    page = $bike.page
    highlights = @("$($bike.engine) · $($bike.power)", "US MSRP from official sales page")
  }
}

$results | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $root "data\bikes-sales.json") -Encoding UTF8
$ok = @($results | Where-Object { $_.photos -ge 5 }).Count
Write-Output "DONE ok=$ok total=$($results.Count)"
