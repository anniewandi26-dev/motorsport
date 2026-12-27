$ErrorActionPreference = "Continue"
$root = "C:\Users\User\Desktop\Motorsport摩托"
$ua = "MotorsportCatalog/1.0 (https://localhost; educational superbike catalog; slow refill)"
$imgRoot = Join-Path $root "images"
$bikes = Get-Content (Join-Path $root "data\bikes.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$logPath = Join-Path $root "scripts\fill-log.txt"
"" | Set-Content $logPath -Encoding UTF8

function Write-Log($msg) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $msg)
  Add-Content -Path $logPath -Value $line -Encoding UTF8
  Write-Output $line
}

function Get-Json($url) {
  for ($attempt = 1; $attempt -le 5; $attempt++) {
    Start-Sleep -Milliseconds 700
    $tmp = Join-Path $env:TEMP ("msf-" + [guid]::NewGuid().ToString() + ".json")
    $code = & curl.exe -sS -A $ua -m 25 -o $tmp -w "%{http_code}" -- $url
    $txt = ""
    if (Test-Path $tmp) { $txt = [System.IO.File]::ReadAllText($tmp) }
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    if ($code -eq "429" -or $txt -match "too many requests") {
      Write-Log ("RATE wait attempt=$attempt")
      Start-Sleep -Seconds (8 * $attempt)
      continue
    }
    if ([string]::IsNullOrWhiteSpace($txt) -or $txt.TrimStart().StartsWith("<")) { return $null }
    try { return ($txt | ConvertFrom-Json) } catch { return $null }
  }
  return $null
}

function Test-PhotoName([string]$name) {
  if ([string]::IsNullOrWhiteSpace($name)) { return $false }
  $n = $name.ToLowerInvariant()
  if ($n -match '\.(svg|gif|tif|tiff|pdf|webm|ogv|ogg)$') { return $false }
  if ($n -match '(logo|icon|flag|map|symbol|commons-logo|wiki letter|ambox|disambig|padlock|folder icon)') { return $false }
  return $true
}

function Add-Unique([System.Collections.Generic.List[string]]$list, [string]$url) {
  if ([string]::IsNullOrWhiteSpace($url)) { return }
  $clean = ($url -replace '\?.*$','').ToLowerInvariant()
  if ($clean -notmatch '\.(jpe?g|png|webp)$') { return }
  foreach ($u in $list) {
    if ((($u -replace '\?.*$','').ToLowerInvariant()) -eq $clean) { return }
  }
  [void]$list.Add($url)
}

function Wiki-Exists([string]$title) {
  if (-not $title) { return $false }
  $q = Get-Json ("https://en.wikipedia.org/w/api.php?action=query&format=json&titles=" + [uri]::EscapeDataString($title))
  if (-not ($q -and $q.query -and $q.query.pages)) { return $false }
  foreach ($p in $q.query.pages.PSObject.Properties) {
    if ($p.Value.missing) { return $false }
    if ($p.Value.pageid) { return $true }
  }
  return $false
}

function Resolve-WikiTitle($bike) {
  if (Wiki-Exists $bike.wiki) { return $bike.wiki }
  $os = Get-Json ("https://en.wikipedia.org/w/api.php?action=opensearch&limit=1&namespace=0&format=json&search=" + [uri]::EscapeDataString($bike.q))
  if ($os -and $os.Count -ge 2 -and $os[1] -and $os[1].Count -ge 1) { return [string]$os[1][0] }
  return $bike.wiki
}

function Add-FromWikiImages([System.Collections.Generic.List[string]]$urls, [string]$title) {
  if (-not $title) { return }
  $api = "https://en.wikipedia.org/w/api.php?action=query&generator=images&gimlimit=40&prop=imageinfo&iiprop=url|mime&iiurlwidth=1000&format=json&titles=" + [uri]::EscapeDataString($title)
  $q = Get-Json $api
  if (-not ($q -and $q.query -and $q.query.pages)) { return }
  foreach ($p in $q.query.pages.PSObject.Properties) {
    $page = $p.Value
    if (-not (Test-PhotoName ([string]$page.title))) { continue }
    if (-not $page.imageinfo) { continue }
    $ii = $page.imageinfo[0]
    $mime = [string]$ii.mime
    if ($mime -and $mime -notmatch '^image/(jpeg|png|webp)$') { continue }
    $src = [string]$ii.thumburl
    if (-not $src) { $src = [string]$ii.url }
    Add-Unique $urls $src
  }
}

function Add-FromCommonsCategory([System.Collections.Generic.List[string]]$urls, [string]$cat) {
  if (-not $cat) { return }
  $title = $cat
  if ($title -notmatch '^Category:') { $title = "Category:" + $title }
  $api = "https://commons.wikimedia.org/w/api.php?action=query&generator=categorymembers&gcmtype=file&gcmlimit=30&prop=imageinfo&iiprop=url|mime&iiurlwidth=1000&format=json&gcmtitle=" + [uri]::EscapeDataString($title)
  $q = Get-Json $api
  if (-not ($q -and $q.query -and $q.query.pages)) { return }
  foreach ($p in $q.query.pages.PSObject.Properties) {
    $page = $p.Value
    if (-not (Test-PhotoName ([string]$page.title))) { continue }
    if (-not $page.imageinfo) { continue }
    $ii = $page.imageinfo[0]
    $mime = [string]$ii.mime
    if ($mime -and $mime -notmatch '^image/(jpeg|png|webp)$') { continue }
    $src = [string]$ii.thumburl
    if (-not $src) { $src = [string]$ii.url }
    Add-Unique $urls $src
  }
}

function Save-Image([string]$url, [string]$dest) {
  $tmp = $dest + ".part"
  & curl.exe -sS -L -A $ua -m 35 -o $tmp -- $url | Out-Null
  if (-not (Test-Path $tmp)) { return $false }
  $len = (Get-Item $tmp).Length
  if ($len -lt 8000) {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $false
  }
  $bytes = [System.IO.File]::ReadAllBytes($tmp)
  $isJpg = ($bytes.Length -gt 3 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8)
  $isPng = ($bytes.Length -gt 4 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50)
  $isWebp = ($bytes.Length -gt 12 -and $bytes[0] -eq 0x52 -and $bytes[8] -eq 0x57)
  if (-not ($isJpg -or $isPng -or $isWebp)) {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $false
  }
  Move-Item $tmp $dest -Force
  return $true
}

function Existing-Count([string]$dir) {
  if (-not (Test-Path $dir)) { return 0 }
  return @(Get-ChildItem $dir -File | Where-Object { $_.Name -match '^[1-6]\.jpg$' -and $_.Length -gt 8000 }).Count
}

$filled = 0
$still = 0
$i = 0
foreach ($bike in $bikes) {
  $i++
  $dir = Join-Path $imgRoot $bike.id
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $have = Existing-Count $dir
  if ($have -ge 6) {
    Write-Log ("$i/$($bikes.Count) SKIP $($bike.id) have=$have")
    continue
  }

  $title = Resolve-WikiTitle $bike
  $candidates = New-Object System.Collections.Generic.List[string]
  Add-FromWikiImages $candidates $title
  Add-FromCommonsCategory $candidates ($title -replace ' ', '_')
  Add-FromCommonsCategory $candidates ($bike.brand + " " + $bike.model)
  Add-FromCommonsCategory $candidates $bike.brand
  if ($candidates.Count -lt 6) {
    Add-FromWikiImages $candidates $bike.brand
  }

  $slot = 0
  $existingGood = @{}
  Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[1-6]\.jpg$' -and $_.Length -gt 8000 } | ForEach-Object {
    $existingGood[$_.Name] = $true
  }
  foreach ($u in $candidates) {
    if ($slot -ge 6) { break }
    while ($slot -lt 6 -and $existingGood.ContainsKey(("{0}.jpg" -f ($slot + 1)))) { $slot++ }
    if ($slot -ge 6) { break }
    $dest = Join-Path $dir ("{0}.jpg" -f ($slot + 1))
    if (Save-Image $u $dest) { $slot++ }
  }

  $now = Existing-Count $dir
  if ($now -ge 5) {
    $filled++
    Write-Log ("$i/$($bikes.Count) FILL $($bike.id) photos=$now cand=$($candidates.Count) wiki=$title")
  } else {
    $still++
    Write-Log ("$i/$($bikes.Count) SHORT $($bike.id) photos=$now cand=$($candidates.Count) wiki=$title")
  }
}

Write-Log ("DONE filled=$filled still=$still total=$($bikes.Count)")
