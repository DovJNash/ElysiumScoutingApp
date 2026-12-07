# Builds the website and uploads it to Cloudflare.
#   powershell -ExecutionPolicy Bypass -File tool\deploy_web.ps1
# Needs: Flutter, Node.js, and `npx wrangler login` done once on this PC.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

# --no-web-resources-cdn: CanvasKit is served by the website itself, so the
# offline cache (service worker) holds everything and the site opens offline.
flutter build web --release --no-web-resources-cdn
if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }

# Build leftovers that only help developers: not published.
Get-ChildItem build\web -Recurse -Filter '*.map' | Remove-Item -Force
Remove-Item build\web\.last_build_id -Force -ErrorAction SilentlyContinue

$env:Path = "C:\Program Files\nodejs;$env:Path"
npx --yes wrangler@latest deploy
if ($LASTEXITCODE -ne 0) { throw 'wrangler deploy failed' }
