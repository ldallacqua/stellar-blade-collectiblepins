#!/usr/bin/env bash
# Waits (up to 25 min) for the game process to disappear, then prints the last mod log lines and the
# newest crash folder. Polls every 5 s (keep it light: aggressive polling caused stutter once).
# Usage (Git Bash): GAME="/c/Program Files (x86)/Steam/steamapps/common/StellarBlade/SB/Binaries/Win64" tools/debug/crashwatch.sh
GAME="${GAME:-/c/Program Files (x86)/Steam/steamapps/common/StellarBlade/SB/Binaries/Win64}"
L="$GAME/ue4ss/UE4SS.log"
CRASHES="$(cygpath -u "$LOCALAPPDATA" 2>/dev/null || echo "$LOCALAPPDATA")/SB/Saved/Crashes"
start=$(date +%s)
while [ $(( $(date +%s) - start )) -lt 1500 ]; do
  if ! tasklist //FI "IMAGENAME eq SB-Win64-Shipping.exe" | grep -q SB-Win64; then
    echo "GAME CLOSED after $(( $(date +%s) - start )) s"
    grep -a "CollectiblePins\|attempt to\|stack traceback" "$L" | tail -6 | cut -c1-300
    ls -t "$CRASHES" 2>/dev/null | head -1
    exit 0
  fi
  sleep 5
done
echo "still running"
