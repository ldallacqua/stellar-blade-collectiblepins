-- Hot-loads mappins.lua (and icons.lua) from out\test\ into the running game. The map Tick hook
-- calls _G.COLLECTIBLEPINS_MAP_TICK, so install() only swaps that function; nothing is re-hooked.
-- The new module removes the old module's widgets from the map by name when it first builds
-- (removeStale). The compass (ui.lua) cannot be swapped like this: it needs a game restart.
local dir = outDir .. "test\\"
local icons = assert(loadfile(dir .. "icons.lua"))()
icons.setLog(log)
shared.icons = icons
local mp = assert(loadfile(dir .. "mappins.lua"))()
mp.install(shared)
out("mappins.lua e icons.lua novos instalados; abra o mapa para ver")
