param([switch]$Rebuild, [int]$Port = 8089)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
$previousNoProxy = $env:NO_PROXY
try {
    if ($Rebuild -or !(Test-Path 'build/web/index.html')) {
        flutter --no-version-check build web --no-pub --release --no-wasm-dry-run --no-web-resources-cdn `
            --dart-define=XY_CAR_PREVIEW_RELAY=true --dart-define=XY_CAR_LIVE_ACCOUNT=false `
            --dart-define=XY_CAR_CCY_DEFAULT=true --dart-define=CCY_CONFIG_SPIKE=true
        if ($LASTEXITCODE) { throw 'Web build failed' }
    }
    $python = Join-Path $env:USERPROFILE '.cache/codex-runtimes/codex-primary-runtime/dependencies/python/python.exe'
    if (!(Test-Path $python)) { $python = 'python' }
    # Keep the loopback preview's vehicle list off the system proxy.
    $env:NO_PROXY = (@($previousNoProxy, 'cznas.pp.ua') | Where-Object { $_ }) -join ','
    Write-Host "XY-Car http://127.0.0.1:$Port/"
    & $python scripts/web_preview_server.py --directory build/web --port $Port --api-upstream https://cznas.pp.ua:18281
    if ($LASTEXITCODE) { throw 'Preview server exited with an error' }
} finally {
    $env:NO_PROXY = $previousNoProxy
    Pop-Location
}
