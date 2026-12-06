# Copies the mod's Lua scripts into the game's UE4SS Mods folder.
# Usage: powershell -ExecutionPolicy Bypass -File tools\deploy.ps1 [-Game "<...>\StellarBlade\SB\Binaries\Win64"]
# An install from before the rename (Mods\OutfitPins) is moved to Mods\CollectiblePins first, with
# its out\ folder, and mods.txt / mods.json are updated. That needs the game closed.
param([string]$Game = "C:\Program Files (x86)\Steam\steamapps\common\StellarBlade\SB\Binaries\Win64")
$ErrorActionPreference = "Stop"
$mods = Join-Path $Game "ue4ss\Mods"
if (-not (Test-Path $mods)) { throw "UE4SS not found under $Game" }
$old = Join-Path $mods "OutfitPins"
$new = Join-Path $mods "CollectiblePins"
if ((Test-Path $old) -and -not (Test-Path $new)) {
    if (Get-Process -Name "SB-Win64-Shipping" -ErrorAction SilentlyContinue) {
        throw "Close the game first: Mods\OutfitPins must be renamed to Mods\CollectiblePins."
    }
    Rename-Item $old "CollectiblePins"
    $txt = Join-Path $mods "mods.txt"
    if (Test-Path $txt) {
        $lines = Get-Content $txt
        $lines = $lines -replace '^\s*OutfitPins\s*:', 'CollectiblePins :'
        Set-Content $txt $lines -Encoding ASCII
    }
    $json = Join-Path $mods "mods.json"
    if (Test-Path $json) {
        (Get-Content $json -Raw) -replace '"OutfitPins"', '"CollectiblePins"' | Set-Content $json -Encoding ASCII -NoNewline
    }
    "Moved Mods\OutfitPins to Mods\CollectiblePins (out\ kept) and updated mods.txt / mods.json."
} elseif ((Test-Path $old) -and (Test-Path $new)) {
    Write-Warning "Both Mods\OutfitPins and Mods\CollectiblePins exist. Disable or delete the old one."
}
$src = Join-Path $PSScriptRoot "..\CollectiblePins\scripts"
$dst = Join-Path $new "scripts"
New-Item -ItemType Directory -Force $dst | Out-Null
New-Item -ItemType Directory -Force (Join-Path $new "out") | Out-Null
Copy-Item (Join-Path $src "*.lua") $dst -Force
Get-ChildItem $dst -Filter *.lua | ForEach-Object { "{0,-18} {1,8} bytes" -f $_.Name, $_.Length }
"Deployed to $dst (restart the game or hot-load through the dev channel)."
