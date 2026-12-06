# Copies the raw game dumps written by the dev commands (mod out\ folder) into data\raw\ (git-ignored).
# Usage: powershell -ExecutionPolicy Bypass -File tools\sync-raw.ps1 [-Game "<...>\StellarBlade\SB\Binaries\Win64"]
param([string]$Game = "C:\Program Files (x86)\Steam\steamapps\common\StellarBlade\SB\Binaries\Win64")
$ErrorActionPreference = "Stop"
$out = Join-Path $Game "ue4ss\Mods\CollectiblePins\out"
$raw = Join-Path $PSScriptRoot "..\data\raw"
New-Item -ItemType Directory -Force $raw | Out-Null
$n = 0
foreach ($pat in @("tbl_*.tsv", "rows_*.txt", "harvest_*.tsv", "names*.tsv")) {
    Get-ChildItem $out -Filter $pat -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName $raw -Force; $n++ }
}
"Copied $n files from $out to $raw"
