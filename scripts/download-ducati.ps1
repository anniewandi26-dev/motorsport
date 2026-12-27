$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
$ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
$sets = Get-Content (Join-Path $root "data\ducati-galleries.json") -Raw | ConvertFrom-Json
foreach ($set in $sets) {
  $dir = Join-Path $root ("images\" + $set.id)
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $i = 1
  foreach ($url in $set.urls) {
    $dest = Join-Path $dir "$i.png"
    & curl.exe -sS -L -A $ua -m 40 -o $dest $url | Out-Null
    if ((Test-Path $dest) -and ((Get-Item $dest).Length -gt 20000)) { $i++ }
    elseif (Test-Path $dest) { Remove-Item $dest -Force }
  }
  Write-Output "$($set.id) photos=$($i-1)"
}
Write-Output "DUCATI DONE"
