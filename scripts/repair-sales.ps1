$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
$sources = Get-Content (Join-Path $root "data\sources.json") -Raw | ConvertFrom-Json

function Save-Url([string]$url, [string]$dest) {
  $tmp = "$dest.part"
  & curl.exe -sS -L -A $ua -m 45 -o $tmp $url | Out-Null
  if (-not (Test-Path $tmp)) { return $false }
  $len = (Get-Item $tmp).Length
  if ($len -lt 8000) { Remove-Item $tmp -Force -ErrorAction SilentlyContinue; return $false }
  $fs = [IO.File]::OpenRead($tmp)
  $buf = New-Object byte[] 16
  [void]$fs.Read($buf, 0, 16)
  $fs.Close()
  $head = [Text.Encoding]::ASCII.GetString($buf)
  if ($head -match "<!DOCTYPE|<html|Access") { Remove-Item $tmp -Force -ErrorAction SilentlyContinue; return $false }
  Move-Item $tmp $dest -Force
  return $true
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

$only = $args[0]
$priceFix = @{}
foreach ($bike in $sources) {
  if ($only -and $bike.kind -ne $only) { continue }
  $pageFile = Join-Path $root ("_extract\sales-pages\" + $bike.id + ".html")
  if (-not (Test-Path $pageFile)) { continue }
  $html = [IO.File]::ReadAllText($pageFile)

  if ($bike.kind -eq "suzuki") {
    $path = ([uri]$bike.page).AbsolutePath
    $pm = [regex]::Match($html, 'data-href="' + [regex]::Escape($path) + '"[\s\S]{0,1600}?data-subtitle="Base MSRP \$([0-9,]+)"')
    if ($pm.Success) { $priceFix[$bike.id] = [int]($pm.Groups[1].Value -replace ",", "") }

    $og = [regex]::Match($html, 'property="og:image" content="[^"]*?/motorcycles/([^/"?]+)/')
    $folder = if ($og.Success) { $og.Groups[1].Value } else { "" }
    $slug = $path.Trim("/").Split("/")[-1]
    $media = [regex]::Matches($html, "/-/media/project/cycles/images/products/motorcycles/[^""'?\s]+\.(?:png|jpg|jpeg|webp)") | ForEach-Object { $_.Value }
    $keep = $media | Where-Object {
      $parts = $_.Split("/")
      $f = $parts[8]
      ($folder -and $f -eq $folder) -or ($f -eq $slug)
    }
    $studio = @($keep | Where-Object { $_ -notmatch "action-gallery|pph_|logo" })
    $action = @($keep | Where-Object { $_ -match "action-gallery" })
    $urls = Unique-Urls (@($studio + $action) | ForEach-Object { "https://suzukicycles.com$_" + "?w=1400" })
    $dir = Join-Path $root ("images\" + $bike.id)
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $i = 1
    foreach ($u in $urls) {
      if ($i -gt 6) { break }
      $ext = if ($u -match "\.png") { "png" } else { "jpg" }
      if (Save-Url $u (Join-Path $dir "$i.$ext")) { $i++ }
    }
    Write-Output "$($bike.id) suzuki photos=$($i-1) usd=$($priceFix[$bike.id]) folder=$folder"
  }

  if ($bike.kind -eq "kawasaki") {
    $studio = [regex]::Matches($html, 'class="stillImage[^"]*"[^>]*data-src="(https://kawasaki-global-admin.com/ContentStorage/KMC/Products/[^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    if (-not $studio) {
      $studio = [regex]::Matches($html, 'data-src="(https://kawasaki-global-admin.com/ContentStorage/KMC/Products/[^"]+)"[^>]*class="stillImage') | ForEach-Object { $_.Groups[1].Value }
    }
    $backs = [regex]::Matches($html, "background-image:url\((https://kawasaki-global-admin.com/ContentStorage/KMC/Products/[^)]+)\)") | ForEach-Object { $_.Groups[1].Value }
    $feat = [regex]::Matches($html, 'class="slideImage" src="(https://kawasaki-global-admin.com/ContentStorage/KMC/ProductTopFeature/[^"]+)" alt="([^"]*)"') 
    $featUrls = @()
    foreach ($m in $feat) {
      $alt = $m.Groups[2].Value
      # Skip graphic banners that are mostly headline art.
      if ($alt -match "AERODYNAMIC|DOWNFORCE|CUTTING") { continue }
      $featUrls += $m.Groups[1].Value
    }
    $urls = Unique-Urls (@($studio + $backs + $featUrls) | ForEach-Object { if ($_ -match "\?w=") { $_ -replace "w=\d+", "w=1250" } else { $_ + "?w=1250" } })
    $dir = Join-Path $root ("images\" + $bike.id)
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $i = 1
    foreach ($u in $urls) {
      if ($i -gt 6) { break }
      $ext = if ($u -match "\.png") { "png" } else { "jpg" }
      if (Save-Url $u (Join-Path $dir "$i.$ext")) { $i++ }
    }
    Write-Output "$($bike.id) kawasaki photos=$($i-1)"
  }

  if ($bike.kind -eq "ktm") {
    $clean = [regex]::Matches($html, "https://azwecdnepstoragewebsiteuploads\.azureedge\.net/PHO_BIKE_(?:PERS|90)[^""'\s]+") | ForEach-Object { $_.Value } | Where-Object { $_ -notmatch "pmw-logo|wty|logo" }
    $rest = [regex]::Matches($html, "https://azwecdnepstoragewebsiteuploads\.azureedge\.net/PHO_BIKE_[^""'\s]+") | ForEach-Object { $_.Value }
    $urls = Unique-Urls @($clean + $rest)
    $dir = Join-Path $root ("images\" + $bike.id)
    $existing = @(Get-ChildItem $dir -File -ErrorAction SilentlyContinue).Count
    if ($existing -ge 5 -and $clean.Count -ge 5) {
      # still refresh so warranty-badge hero is not first
    }
    if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $i = 1
    foreach ($u in $urls) {
      if ($i -gt 6) { break }
      $ext = if ($u -match "\.png") { "png" } else { "jpg" }
      if (Save-Url $u (Join-Path $dir "$i.$ext")) { $i++ }
    }
    Write-Output "$($bike.id) ktm photos=$($i-1)"
  }
}

$priceFix | ConvertTo-Json | Set-Content (Join-Path $root "data\suzuki-prices.json") -Encoding UTF8
Write-Output "REPAIR DONE"
