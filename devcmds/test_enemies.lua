-- Pure-Lua test of enemy, loose-item and photo markers through the dev channel. Touches no game
-- object: loads fresh copies of savefile.lua, tracker.lua and collect_db.lua from out\test\ and
-- parses a COPY of a save (default out\test\test.sav; set `testSave` before running for another).
-- Setup (from the repo root):
--   mkdir MOD\out\test; copy CollectiblePins\scripts\{savefile,tracker,collect_db}.lua there;
--   copy MOD\out\test-base\StellarBladeSave00_TerrasAridas.sav MOD\out\test\test.sav
-- Expected with the Terras Áridas checkpoint: the 9 Eidos 7 (DrownedEidosDistrict) enemy markers
-- whose spawns are in the save are done (LifeState 5); the data drone DED20_E_CharS_175 is not in
-- that save (never met) and stays pending; no Wasteland enemy marker done; the Eidos 7 drone module
-- on the ground (DED20_E_ItemS_040) not done; photo markers unavailable.
local dir = outDir .. "test\\"
local SF = loadfile(dir .. "savefile.lua")()
local T = loadfile(dir .. "tracker.lua")()
local db = loadfile(dir .. "collect_db.lua")()
local f = io.open(dir .. (testSave or "test.sav"), "rb")
if not f then out("ABORT: falta out\\test\\test.sav"); return end
local d = f:read("a"); f:close()
local facts = SF.parse(d)
local nNpc, nDead, nGot = 0, 0, 0
for _, n in pairs(facts.npc) do nNpc = nNpc + 1; if n.life == 5 then nDead = nDead + 1 end end
for _ in pairs(facts.got) do nGot = nGot + 1 end
out("save", "válido", tostring(SF.valid(d, facts)), "inimigos", nNpc, "mortos", nDead, "itens soltos pegos", nGot, "conquistas", facts.stats.achDone)

os.remove(dir .. "test_enemies_state.txt")
T.init({ log = function() end, outDir = dir, file = "test_enemies_state.txt", markers = db.markers })
local _, summary = T.applySave(facts)
out("applySave", summary)

local rows, fails = {}, 0
local function check(label, cond)
    if not cond then fails = fails + 1 end
    out(cond and "ok  " or "FALHA", label)
end
local byKind = {}
for _, m in ipairs(db.markers) do
    local kind = (m.npcs and #m.npcs > 0 or (m.ach and m.ach:find("^Kill_Character_"))) and "inimigo"
        or (m.cat == "photo" and "foto") or (m.pickup and "solto") or nil
    if kind then
        local k = m.world .. " " .. kind
        local e = byKind[k] or { n = 0, done = 0, blocked = 0 }
        byKind[k] = e
        e.n = e.n + 1
        if T.isDone(m) then e.done = e.done + 1 end
        if T.isBlocked(m) then e.blocked = e.blocked + 1 end
    end
end
local keys = {}
for k in pairs(byKind) do keys[#keys + 1] = k end
table.sort(keys)
for _, k in ipairs(keys) do local e = byKind[k]; out(k, "total", e.n, "pegos", e.done, "indisponíveis", e.blocked) end

local ded, wla = byKind["DrownedEidosDistrict inimigo"], byKind["WasteLandA inimigo"]
check("Eidos 7: 9 dos 10 inimigos com item mortos", ded and ded.n == 10 and ded.done == 9)
check("Terras Áridas: nenhum inimigo com item morto", wla and wla.done == 0)
local photoW = byKind["WasteLandA foto"]
check("borboletas indisponíveis sem o pedido", photoW and photoW.blocked == photoW.n)
for _, m in ipairs(db.markers) do
    if m.id == "DED20_E_ItemS_040" then check("módulo de drone no chão de Eidos 7 ainda não pego", not T.isDone(m)) end
    if m.id == "DED20_E_CharS_175" then check("drone de dados de Eidos 7 fora do save: pendente", not T.isDone(m)) end
    if m.id == "WLA_10_E_CharS_137" then check("Tumbler de Terras Áridas pendente", not T.isDone(m) and not T.isBlocked(m)) end
end
out(fails == 0 and "TUDO OK" or (fails .. " falha(s)"))
