# Sets up one run of the performance A/B test (game closed). See docs/PERFORMANCE.md.
#   -Mod on|off     CollectiblePins enabled in mods.txt
#   -Probe on|off   FrameProbe (devtools\FrameProbe) enabled: measures frames with the mod off too
#   -Tag <text>     label for this run, written to both mods' out\perf.txt (the first line)
#   -NoModPerf      CollectiblePins runs without its own measurements (no out\perf.txt)
# Example: powershell -ExecutionPolicy Bypass -File tools\debug\perf-ab.ps1 -Mod off -Probe on -Tag A-sem-mod
param(
    [ValidateSet("on", "off")][string]$Mod = "on",
    [ValidateSet("on", "off")][string]$Probe = "on",
    [string]$Tag = "",
    [switch]$NoModPerf,
    [string]$Game = "C:\Program Files (x86)\Steam\steamapps\common\StellarBlade\SB\Binaries\Win64"
)
$ErrorActionPreference = "Stop"
$mods = Join-Path $Game "ue4ss\Mods"
if (Get-Process -Name "SB-Win64-Shipping" -ErrorAction SilentlyContinue) { throw "Close the game first." }
$repo = Join-Path $PSScriptRoot "..\.."

# FrameProbe: its main.lua plus the same perf.lua as the mod.
$probeDir = Join-Path $mods "FrameProbe"
New-Item -ItemType Directory -Force (Join-Path $probeDir "scripts"), (Join-Path $probeDir "out") | Out-Null
Copy-Item (Join-Path $repo "devtools\FrameProbe\scripts\main.lua") (Join-Path $probeDir "scripts") -Force
Copy-Item (Join-Path $repo "CollectiblePins\scripts\perf.lua") (Join-Path $probeDir "scripts") -Force
Set-Content (Join-Path $probeDir "out\perf.txt") $Tag -Encoding ASCII

$modOut = Join-Path $mods "CollectiblePins\out"
if ($NoModPerf) { Remove-Item (Join-Path $modOut "perf.txt") -ErrorAction SilentlyContinue }
elseif (Test-Path $modOut) { Set-Content (Join-Path $modOut "perf.txt") $Tag -Encoding ASCII }

function Set-ModLine([string]$name, [string]$state) {
    $txt = Join-Path $mods "mods.txt"
    $v = if ($state -eq "on") { "1" } else { "0" }
    $lines = @(Get-Content $txt)
    $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^\s*$name\s*:") { $lines[$i] = "$name : $v"; $found = $true }
    }
    if (-not $found) {
        # mods.txt asks to keep the built-in Keybinds last: insert above its comment.
        $at = -1
        for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "^; Built-in keybinds|^\s*Keybinds\s*:") { $at = $i; break } }
        if ($at -ge 0) { $lines = @($lines[0..($at - 1)]) + "$name : $v" + @($lines[$at..($lines.Count - 1)]) }
        else { $lines += "$name : $v" }
    }
    Set-Content $txt $lines -Encoding ASCII
}
Set-ModLine "CollectiblePins" $Mod
Set-ModLine "FrameProbe" $Probe
Get-Content (Join-Path $mods "mods.txt") | Where-Object { $_ -match "CollectiblePins|FrameProbe" }
"Tag: '$Tag'. Start the game, Continue, stand still; results in UE4SS.log ('desempenho') and each mod's out\perf.tsv."
