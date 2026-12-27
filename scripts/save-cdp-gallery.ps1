param(
  [Parameter(Mandatory=$true)][string]$CdpFile,
  [Parameter(Mandatory=$true)][string]$BikeId
)
$root = Split-Path -Parent $PSScriptRoot
$raw = Get-Content $CdpFile -Raw
$j = $raw | ConvertFrom-Json
$payload = $j.result.value
if (-not $payload) { throw "No CDP value in $CdpFile" }
$parsed = $payload | ConvertFrom-Json
$items = @()
if ($parsed.items) { $items = @($parsed.items) }
elseif ($parsed -is [System.Array]) { $items = @($parsed) }
else { $items = @($parsed) }
$dir = Join-Path $root ("images\" + $BikeId)
if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$i = 1
foreach ($item in $items) {
  if (-not $item.b64) { continue }
  $bytes = [Convert]::FromBase64String($item.b64)
  if ($bytes.Length -lt 8000) { continue }
  $ext = "jpg"
  if ($bytes.Length -gt 8 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50) { $ext = "png" }
  elseif ($bytes.Length -gt 12 -and [Text.Encoding]::ASCII.GetString($bytes[0..3]) -eq "RIFF") { $ext = "webp" }
  [IO.File]::WriteAllBytes((Join-Path $dir "$i.$ext"), $bytes)
  $i++
}
Write-Output "$BikeId saved=$($i-1)"
