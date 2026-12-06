-- Pure-Lua test of savefile.lua through the dev channel. No hooks, no game objects.
-- Setup: copy savefile.lua, tracker.lua and collect_db.lua from CollectiblePins\scripts to out\test\.
-- To test against a fixed save, also put a COPY of the save at out\test\copy.sav (delete it
-- afterwards: it is the user's progress). Without copy.sav it only checks that the real save file
-- is found and its size, and never prints the path (it contains the SteamID).
-- Writes out\test\savefile_state.txt in the same line format as tools/debug/savestate.js, so the
-- two can be diffed. Then runs the whole watcher + tracker.applySave on the copy, with a clean
-- state file, and prints the counts per world.
local dir = outDir .. "test\\"
local SF = assert(loadfile(dir .. "savefile.lua"))()

local p, why = SF.path()
out("arquivo do save encontrado:", p ~= nil, why or "")
if p then
    local t0 = os.clock()
    local n = SF.probe(p)
    out(string.format("tamanho %s bytes (olhada %.2f ms)", tostring(n), (os.clock() - t0) * 1000))
end

local src = dir .. "copy.sav"
local t0 = os.clock()
local d = SF.read(src)
if not d then out("sem out\\test\\copy.sav: fim"); return end
local readMs = (os.clock() - t0) * 1000
local facts = SF.parse(d)
local s = facts.stats
out(string.format("leitura %.1f ms, análise %.1f ms, %d eventos, válido=%s", readMs, s.ms, s.events, tostring(SF.valid(d, facts))))
out(string.format("conquistas %d (completas %d, álbum %d, Acquire_Item pendentes %d), inventário %d, objetos %d",
    s.ach, s.achDone, s.album, s.acqPending, s.inv, s.env))

local lines = {}
for a in pairs(facts.items) do lines[#lines + 1] = "I " .. a end
for a in pairs(facts.ach) do lines[#lines + 1] = "A " .. a end
local acts = {}
for e, v in pairs(facts.env) do
    if v.state ~= "" then lines[#lines + 1] = "S " .. e .. " " .. v.state end
    if v.dropped then lines[#lines + 1] = "E " .. e end
    if v.act == "ESBObject_Disable" then lines[#lines + 1] = "D " .. e end
    acts[tostring(v.act)] = (acts[tostring(v.act)] or 0) + 1
    if v.loc then lines[#lines + 1] = string.format("P %s %.0f %.0f %.0f", e, v.loc[1], v.loc[2], v.loc[3]) end
end
table.sort(lines)
writeFile("test\\savefile_state.txt", "V 2\n" .. table.concat(lines, "\n") .. "\n")
for k, c in pairs(acts) do out("  EnvActivate", k, c) end
out("linhas", #lines)

-- Cortado no meio (como numa gravação pela metade): não pode passar na validação.
local half = d:sub(1, #d // 3)
local f2 = SF.parse(half)
out("save pela metade: válido=" .. tostring(SF.valid(half, f2)), f2.stats.ach, f2.stats.env)

-- O vigia inteiro sobre a cópia, com um tracker limpo (sem out\test\test_state_file.txt), e as
-- contagens do mundo Xion: com o save de 2026-12-05 23:52 deram 42 faltando, 25 indisponíveis,
-- 2 pegos (tools/analysis/donecheck.js).
os.remove(dir .. "test_state_file.txt")
local db = loadfile(dir .. "collect_db.lua")()
local T = loadfile(dir .. "tracker.lua")()
T.init({ log = function() end, outDir = dir, file = "test_state_file.txt", markers = db.markers })
local logs = {}
-- log de verdade do mod (print do UE4SS) dentro do vigia: pega funções do UE4SS chamadas de
-- dentro da corrotina, que falham no jogo.
local w = SF.watcher({ log = function(f, ...) local s = string.format(f, ...); logs[#logs + 1] = s; log("[teste] %s", s) end, tickSeconds = 5, path = src,
    apply = function(facts) local n, r = T.applySave(facts); local s = string.format("+%d [%s, etapa mais longa %.1f ms]", n, r, facts.stats.longest); logs[#logs + 1] = s; log("[teste] %s", s) end })
local ticks = 0
while w.parsed == 0 and ticks < 50 do w.tick(); ticks = ticks + 1 end
for _, l in ipairs(logs) do out("vigia:", l) end
out("ticks até ler:", ticks, "ok:", w.ok())
local c = {}
for _, m in ipairs(db.markers) do
    local wd = m.world
    c[wd] = c[wd] or { falta = 0, indisp = 0, pego = 0 }
    local k = T.isDone(m) and "pego" or (T.isBlocked(m) and "indisp" or "falta")
    c[wd][k] = c[wd][k] + 1
end
for wd, v in pairs(c) do out(string.format("  %-14s falta %3d  indisponível %3d  pego %3d", wd, v.falta, v.indisp, v.pego)) end
-- Nada novo: mais ticks não podem ler de novo.
local before = w.parsed
for _ = 1, 5 do w.tick() end
out("sem mudança, leu de novo?", w.parsed ~= before)
os.remove(dir .. "test_state_file.txt")
