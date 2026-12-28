# Builds one self-contained HTML file (data and photos embedded) from index.html.
# Usage: powershell -ExecutionPolicy Bypass -File scripts\build-standalone.ps1 [-Out path]
# Keep this file ASCII only: Windows PowerShell reads it without a BOM.
param([string]$Out = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Motorsport-Superbike.html'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:html = [IO.File]::ReadAllText((Join-Path $root 'index.html'), $utf8)

function Swap([string]$old, [string]$new, [int]$expect = 1) {
  $count = ($script:html.Length - $script:html.Replace($old, '').Length) / $old.Length
  if ($count -ne $expect) { throw "Expected $expect, found $count of: $old" }
  $script:html = $script:html.Replace($old, $new)
}
function Base64Of([string]$rel) { [Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $root $rel))) }
function ImageBlock([string]$rel) { '<script type="text/plain" data-asset="' + $rel + '">' + (Base64Of $rel) + '</script>' }

# 1. Helpers, available before anything else runs.
$helpers = @'
<script>
["localStorage", "sessionStorage"].forEach(function (name) {
  try { window[name].getItem("x"); } catch (_) {
    var box = {};
    try {
      Object.defineProperty(window, name, { configurable: true, value: {
        getItem: function (k) { return k in box ? box[k] : null; },
        setItem: function (k, v) { box[k] = String(v); },
        removeItem: function (k) { delete box[k]; }
      } });
    } catch (_) {}
  }
});
// Web hosts differ in what they allow: blob: photo addresses are often blocked, so photos use data:
// addresses, and the online copy when the host blocks those too or removed the embedded photo.
var ONLINE = "https://anniewandi26-dev.github.io/motorsport/";
var SITE = /^https?:$/.test(location.protocol) ? location.href : ONLINE;
var photosBlocked = false;
(function () {
  var probe = new Image();
  probe.onerror = function () { photosBlocked = true; };
  probe.src = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
  document.addEventListener("error", function (e) {
    var path = e.target && e.target.getAttribute && e.target.getAttribute("data-path");
    if (!path || (e.target.getAttribute("src") || "").indexOf("data:") !== 0) return;
    e.target.src = ONLINE + path;
  }, true);
})();
function asset(path) {
  var el = photosBlocked ? null : document.querySelector('script[data-asset="' + path + '"]');
  if (el && !el.nextSibling && document.readyState === "loading") el = null; // still downloading
  return el && el.textContent ? "data:image/webp;base64," + el.textContent : ONLINE + path;
}
// Photos are only read when something asks for them.
function assetList(paths) {
  var list = [];
  paths.forEach(function (p, i) {
    Object.defineProperty(list, i, { enumerable: true, configurable: true, get: function () { return asset(p); } });
  });
  return list;
}
function embedded(name) {
  return Promise.resolve(JSON.parse(document.getElementById("data-" + name).textContent));
}
// Phone file viewers cannot open a second copy of the file, so sections open in place there.
function canOpenTabs() {
  if (/^https?:$/.test(location.protocol)) return true;
  return location.protocol === "file:" && !/iPhone|iPad|iPod|Android/i.test(navigator.userAgent || "");
}
</script>
'@
Swap '</head>' ($helpers + "`n</head>")

# Phone file previews often do not run scripts, which would leave the visitor stuck on the ad page.
$zh = '&#36825;&#20010;&#39044;&#35272;&#19981;&#33021;&#36816;&#34892;&#32593;&#39029;&#65292;&#35831;&#28857;&#36825;&#37324;&#25171;&#24320;&#32593;&#39029;&#29256;'
Swap '<body class="ad-open">' ('<body class="ad-open">' + "`n" + '<noscript><a href="https://anniewandi26-dev.github.io/motorsport/" style="visibility:visible;position:fixed;inset:0 0 auto 0;z-index:2147483647;padding:18px;background:#5ce1ff;color:#03141c;font:700 17px/1.5 system-ui,sans-serif;text-align:center;text-decoration:underline">This preview cannot run the site. Tap here to open it online.<br>' + $zh + '</a></noscript>')

# 2. Safari page: shown first, as on the website. iPhones open SITE in Safari: the domain the file is
#    hosted on, or the online site for a local file. Computers continue into this file (?enter=1).
Swap 'if (!iphoneSafari) {' 'if (!iphoneSafari && !/[?&](enter|view)=/.test(location.search)) {'
Swap 'if (!/iPhone/i.test(ua)) return false;' 'if (/[?&](enter|view)=/.test(location.search)) return true;
    if (!/iPhone/i.test(ua)) return false;'
Swap 'const u = new URL(location.href);' 'const u = new URL(SITE);'
Swap 'const href = location.href;' 'const href = SITE;'
Swap 'const isAppleMobile = /iPhone|iPad|iPod/i.test(ua);' 'const isAppleMobile = /iPhone|iPad|iPod/i.test(ua);
    if (!isAppleMobile) { location.search = "?enter=1"; return; }'

# 3. Data.
foreach ($name in 'locales', 'ui', 'markets', 'safari_ui', 'bikes', 'launches', 'specs') {
  Swap ('fetch("data/' + $name + '.json").then((r) => r.json())') ('embedded("' + $name + '")')
}

# 4. Photo addresses.
function Inline([string]$rel) { 'data-path="' + $rel + '" src="data:image/webp;base64,' + (Base64Of $rel) + '"' }
Swap 'src="images/hero/ducati-panigale-v4.webp"' (Inline 'images/hero/ducati-panigale-v4.webp') 2
# The Safari page gets its first background at once; the slides take over when the file has loaded.
Swap '<img id="safariBgA" alt="" />' ('<img id="safariBgA" class="on" alt="" ' + (Inline 'images/web/yamaha-yzf-r1m/1-s.webp') + ' />')
Swap 'const shots = BIKES.flatMap((bike) => bike.photos || []).filter(Boolean);' 'const shots = assetList(BIKES.flatMap((bike) => bike.photoPaths));'
$heroes = [regex]::Matches($script:html, '\["(images/hero/[a-z0-9-]+\.webp)", ') | ForEach-Object { $_.Groups[1].Value }
if ($heroes.Count -ne 8) { throw "Expected 8 hero photos, found $($heroes.Count)" }
Swap 'img.src = shots[index][0];' 'img.src = asset(shots[index][0]);'
Swap 'pre.src = shots[i][0];' 'pre.onerror = function () { window.setTimeout(loadNext, 1500); };
    pre.src = asset(shots[i][0]);'
Swap 'src="images/hero/suzuki-hayabusa.webp"' ('src="' + "' + asset(""images/hero/suzuki-hayabusa.webp"") + '" + '"')
Swap 'src: "images/hero/" + bike.id + ".webp"' 'src: asset("images/hero/" + bike.id + ".webp")'
Swap 'return Object.assign({}, b, { photos: web.map((s) => s + ".webp"), thumbs: web.map((s) => s + "-s.webp"), img: web[0] + "-s.webp" });' `
  'return Object.assign({}, b, { photoPaths: web.map((s) => s + ".webp"), photos: assetList(web.map((s) => s + ".webp")), thumbs: assetList(web.map((s, i) => s + (i ? ".webp" : "-s.webp"))), img: asset(web[0] + "-s.webp") });'

# 5. Section buttons.
Swap 'link.addEventListener("click", () => {' 'link.addEventListener("click", (e) => {
      if (!canOpenTabs()) { e.preventDefault(); showView(link.getAttribute("data-tab")); return; }'

# Photos that come from the online copy need a CORS copy before their background can be measured.
Swap 'const mark = () => {' 'const mark = (source) => {'
Swap 'ctx.drawImage(img, 0, 0, 16, 16);' 'ctx.drawImage(source, 0, 0, 16, 16);'
Swap 'img.dataset.stage = "1";
      } catch (_) {}' 'img.dataset.stage = "1";
      } catch (_) {
        if (source !== img || !/^https?:/.test(img.src)) return;
        const copy = new Image(), src = img.src;
        copy.crossOrigin = "anonymous";
        copy.onload = () => { if (img.src === src) mark(copy); };
        copy.src = src;
      }'
Swap 'if (img.complete && img.naturalWidth) mark();' 'if (img.complete && img.naturalWidth) mark(img);'
Swap 'img.addEventListener("load", mark, { once: true });' 'img.addEventListener("load", () => mark(img), { once: true });'
Swap 'fallback: bike.photos[0]' 'fallback: ONLINE + bike.photoPaths[0]'

# 6. Embedded blocks. On a web host the file downloads top to bottom, so what the first screens need
#    (data, hero photos, card photos) comes before the main script and the large photos come after it.
#    Until a large photo has arrived, asset() uses the online copy.
$blocks = New-Object System.Collections.Generic.List[string]
foreach ($name in 'locales', 'ui', 'markets', 'safari_ui', 'bikes', 'launches', 'specs') {
  $json = [IO.File]::ReadAllText((Join-Path $root "data\$name.json"), $utf8).TrimStart([char]0xFEFF).Replace('</', '<\/').Replace('<!--', '<\u0021--')
  $blocks.Add('<script type="application/json" id="data-' + $name + '">' + $json + '</script>')
}
$bikes = [IO.File]::ReadAllText((Join-Path $root 'data\bikes.json'), $utf8) | ConvertFrom-Json
$photoCount = 0
$late = New-Object System.Collections.Generic.List[string]
$heroes | ForEach-Object { $blocks.Add((ImageBlock $_)) }
$adBikes = @($bikes | Where-Object { $_.tier -eq 'superbike' } | Select-Object -First 2 | ForEach-Object { $_.id })
foreach ($bike in $bikes) {
  $names = @($bike.gallery | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
  if (-not $names.Count) { throw "No gallery for $($bike.id)" }
  $blocks.Add((ImageBlock "images/web/$($bike.id)/$($names[0])-s.webp"))
  foreach ($n in $names) {
    $block = ImageBlock "images/web/$($bike.id)/$n.webp"
    if ($n -eq $names[0] -and $adBikes -contains $bike.id) { $blocks.Add($block) } else { $late.Add($block) }
    $photoCount++
  }
}
$main = [regex]::Matches($script:html, '<script>\r?\n\(async function \(\) \{')
if ($main.Count -ne 1) { throw 'Main script not found' }
$at = $main[0].Index
$writer = New-Object IO.StreamWriter($Out, $false, $utf8)
try {
  $writer.Write($script:html.Substring(0, $at))
  foreach ($b in $blocks) { $writer.Write($b); $writer.Write("`n") }
  $end = $script:html.LastIndexOf('</body>')
  $writer.Write($script:html.Substring($at, $end - $at))
  foreach ($b in $late) { $writer.Write($b); $writer.Write("`n") }
  $writer.Write($script:html.Substring($end))
} finally { $writer.Dispose() }
'{0}: {1:N1} MB, {2} bikes, {3} photos' -f $Out, ((Get-Item $Out).Length / 1MB), $bikes.Count, $photoCount
