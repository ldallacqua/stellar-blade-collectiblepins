# Copies the mod's Lua scripts into the game's UE4SS Mods folder.
# Usage: powershell -ExecutionPolicy Bypass -File tools\deploy.ps1 [-Game "<...>\StellarBlade\SB\Binaries\Win64"]
param([string]$Game = "C:\Program Files (x86)\Steam\steamapps\common\StellarBlade\SB\Binaries\Win64")
$ErrorActionPreference = "Stop"
$src = Join-Path $PSScriptRoot "..\CollectiblePins\scripts"
$dst = Join-Path $Game "ue4ss\Mods\CollectiblePins\scripts"
if (-not (Test-Path (Join-Path $Game "ue4ss"))) { throw "UE4SS not found under $Game" }
New-Item -ItemType Directory -Force $dst | Out-Null
New-Item -ItemType Directory -Force (Join-Path $Game "ue4ss\Mods\CollectiblePins\out") | Out-Null
Copy-Item (Join-Path $src "*.lua") $dst -Force
Get-ChildItem $dst -Filter *.lua | ForEach-Object { "{0,-18} {1,8} bytes" -f $_.Name, $_.Length }
"Deployed to $dst (restart the game or hot-load through the dev channel)."
