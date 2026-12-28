# Builds the light WebP copies the site loads. Originals in images/<bike>/ stay untouched.
#   images/web/<bike>/<n>.webp    up to 1200 px, detail page
#   images/web/<bike>/<n>-s.webp  up to 560 px, cards and thumbnails
#   images/hero/<bike>.webp       up to 1000 px, ad page and home banner
# Run from the repo root. Needs ffmpeg. Existing copies are skipped; pass -Force to rebuild.
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$bikes = [IO.File]::ReadAllText("$($PWD.Path)\data\bikes.json", [Text.Encoding]::UTF8) | ConvertFrom-Json

function Box([int]$n) { "scale='min($n,iw)':'min($n,ih)':force_original_aspect_ratio=decrease:flags=lanczos" }
$enc = '-frames:v 1 -c:v libwebp -compression_level 5'
$jobs = @()

foreach ($b in $bikes) {
  $files = if ($b.gallery) { @($b.gallery) } else { @(1..$b.photos | ForEach-Object { "$_.jpg" }) }
  $dir = "images/web/$($b.id)"
  New-Item -ItemType Directory -Force $dir | Out-Null
  $in = ''; $out = ''; $i = 0; $seen = @{}
  foreach ($f in $files) {
    $stem = [IO.Path]::GetFileNameWithoutExtension($f)
    if ($seen[$stem]) { throw "duplicate photo name $($b.id)/$stem" }
    $seen[$stem] = $true
    if (-not $Force -and (Test-Path "$dir/$stem.webp") -and (Test-Path "$dir/$stem-s.webp")) { continue }
    $in += " -i `"images/$($b.id)/$f`""
    $out += " -map ${i}:v:0 -vf `"$(Box 1200)`" $enc -quality 80 `"$dir/$stem.webp`""
    $out += " -map ${i}:v:0 -vf `"$(Box 560)`" $enc -quality 76 `"$dir/$stem-s.webp`""
    $i++
  }
  if ($i) { $jobs += "-hide_banner -loglevel error -y$in$out" }
}
foreach ($h in Get-ChildItem images/hero -Filter *.png) {
  $o = "images/hero/$($h.BaseName).webp"
  if ($Force -or -not (Test-Path $o)) {
    $jobs += "-hide_banner -loglevel error -y -i `"images/hero/$($h.Name)`" -vf `"$(Box 1000)`" $enc -quality 82 `"$o`""
  }
}

$running = @()
foreach ($j in $jobs) {
  while (@($running | Where-Object { -not $_.HasExited }).Count -ge 6) { Start-Sleep -Milliseconds 150 }
  $running += Start-Process ffmpeg -ArgumentList $j -NoNewWindow -PassThru
}
$running | ForEach-Object { $_.WaitForExit() }

$bad = 0
foreach ($b in $bikes) {
  $files = if ($b.gallery) { @($b.gallery) } else { @(1..$b.photos | ForEach-Object { "$_.jpg" }) }
  foreach ($f in $files) {
    $stem = [IO.Path]::GetFileNameWithoutExtension($f)
    foreach ($o in "images/web/$($b.id)/$stem.webp", "images/web/$($b.id)/$stem-s.webp") {
      if (-not (Test-Path $o) -or (Get-Item $o).Length -lt 500) { $bad++; "FAILED $o" }
    }
  }
}
"jobs=$($jobs.Count) failed=$bad"
