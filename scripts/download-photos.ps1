$ErrorActionPreference = "Continue"
$root = "C:\Users\User\Desktop\Motorsport摩托"
$ua = "MotorsportCatalog/1.0 (educational superbike catalog)"
$imgRoot = Join-Path $root "images"
New-Item -ItemType Directory -Force -Path $imgRoot | Out-Null
$bikes = Get-Content (Join-Path $root "data\bikes.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$logPath = Join-Path $root "scripts\download-log.txt"
"" | Set-Content $logPath -Encoding UTF8

function Write-Log($msg) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $msg)
  Add-Content -Path $logPath -Value $line -Encoding UTF8
  Write-Output $line
}

function Get-Json($url) {
  $tmp = Join-Path $env:TEMP ("ms-" + [guid]::NewGuid().ToString() + ".json")
  & curl.exe -sS -A $ua -m 25 -o $tmp -- $url | Out-Null
  if (-not (Test-Path $tmp)) { return $null }
  try {
    $txt = [System.IO.File]::ReadAllText($tmp)
    if ([string]::IsNullOrWhiteSpace($txt)) { return $null }
    return ($txt | ConvertFrom-Json)
  } catch {
    return $null
  } finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  }
}

function Test-PhotoName([string]$name) {
  if ([string]::IsNullOrWhiteSpace($name)) { return $false }
  $n = $name.ToLowerInvariant()
  if ($n -match '\.(svg|gif|tif|tiff|pdf|webm|ogv)$') { return $false }
  if ($n -match '(logo|icon|flag|map|symbol|commons-logo|wiki letter|ambox|edit-|question_book|increase2|decrease2|folder|padlock|crystal_clear|nuvola|gnome-|people icon|disambig|red_pog|blue_pog)') { return $false }
  return $true
}

function Add-Unique([System.Collections.Generic.List[string]]$list, [string]$url) {
  if ([string]::IsNullOrWhiteSpace($url)) { return }
  $clean = $url -replace '\?.*$',''
  if ($clean -notmatch '\.(jpe?g|png|webp)$') { return }
  foreach ($u in $list) {
    if (($u -replace '\?.*$','') -eq $clean) { return }
  }
  [void]$list.Add($url)
}

function Get-WikiMediaUrls([string]$title) {
  $urls = New-Object System.Collections.Generic.List[string]
  if ([string]::IsNullOrWhiteSpace($title)) { return $urls }
  $enc = [uri]::EscapeDataString($title)
  $media = Get-Json "https://en.wikipedia.org/api/rest_v1/page/media-list/$enc"
  if ($media -and $media.items) {
    foreach ($item in $media.items) {
      if ($item.type -ne "image") { continue }
      $t = [string]$item.title
      if (-not (Test-PhotoName $t)) { continue }
      $src = $null
      if ($item.srcset) {
        $best = $item.srcset | Select-Object -Last 1
        $src = [string]$best.src
      }
      if (-not $src -and $item.src) { $src = [string]$item.src }
      if ($src) {
        if ($src.StartsWith("//")) { $src = "https:" + $src }
        Add-Unique $urls $src
      }
    }
  }
  if ($urls.Count -lt 6) {
    $q = Get-Json ("https://en.wikipedia.org/w/api.php?action=query&titles=" + [uri]::EscapeDataString($title) + "&prop=images&imlimit=30&format=json")
    if ($q -and $q.query -and $q.query.pages) {
      foreach ($p in $q.query.pages.PSObject.Properties) {
        $page = $p.Value
        if (-not $page.images) { continue }
        foreach ($img in $page.images) {
          $ft = [string]$img.title
          if (-not (Test-PhotoName $ft)) { continue }
          $file = $ft -replace '^File:',''
          $fp = "https://commons.wikimedia.org/wiki/Special:FilePath/" + [uri]::EscapeDataString($file) + "?width=1000"
          Add-Unique $urls $fp
        }
      }
    }
  }
  return $urls
}

function Get-OpenverseUrls([string]$query) {
  $urls = New-Object System.Collections.Generic.List[string]
  if ([string]::IsNullOrWhiteSpace($query)) { return $urls }
  $ov = Get-Json ("https://api.openverse.org/v1/images/?q=" + [uri]::EscapeDataString($query) + "&page_size=20")
  if ($ov -and $ov.results) {
    foreach ($r in $ov.results) {
      $u = [string]$r.url
      $title = [string]$r.title
      if (-not (Test-PhotoName ($u + " " + $title))) { continue }
      Add-Unique $urls $u
    }
  }
  return $urls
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

$ok = 0
$short = 0
$i = 0
foreach ($bike in $bikes) {
  $i++
  $dir = Join-Path $imgRoot $bike.id
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $existing = @(Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[1-6]\.(jpg|jpeg|png|webp)$' })
  if ($existing.Count -ge 6) {
    Write-Log ("$i/$($bikes.Count) SKIP $($bike.id) already 6")
    $ok++
    continue
  }

  $candidates = New-Object System.Collections.Generic.List[string]
  foreach ($u in (Get-WikiMediaUrls $bike.wiki)) { Add-Unique $candidates $u }
  Start-Sleep -Milliseconds 180
  if ($candidates.Count -lt 8) {
    foreach ($u in (Get-OpenverseUrls $bike.q)) { Add-Unique $candidates $u }
    Start-Sleep -Milliseconds 180
  }
  if ($candidates.Count -lt 6) {
    foreach ($u in (Get-OpenverseUrls ($bike.brand + " " + $bike.model + " motorcycle"))) { Add-Unique $candidates $u }
    Start-Sleep -Milliseconds 180
  }

  $saved = 0
  foreach ($u in $candidates) {
    if ($saved -ge 6) { break }
    $dest = Join-Path $dir ("{0}.jpg" -f ($saved + 1))
    if (Save-Image $u $dest) { $saved++ }
  }

  if ($saved -ge 5) {
    $ok++
    Write-Log ("$i/$($bikes.Count) OK $($bike.id) photos=$saved cand=$($candidates.Count)")
  } else {
    $short++
    Write-Log ("$i/$($bikes.Count) SHORT $($bike.id) photos=$saved cand=$($candidates.Count)")
  }
}

Write-Log ("DONE ok=$ok short=$short total=$($bikes.Count)")
