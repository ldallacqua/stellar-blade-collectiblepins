-- Pure-Lua test of tracker.lua through the dev channel. Touches no game object and registers no
-- hook: it loads fresh copies of the modules from out\test\ (NOT the running mod's scripts) and
-- uses a state file in the collected.txt format.
-- Setup (from the repo root):
--   mkdir MOD\out\test; copy CollectiblePins\scripts\{tracker,collect_db,main}.lua there;
--   node tools/debug/savestate.js <save copy> > MOD\out\test\test_state.txt
-- Output: per world+category counts in out\test\result.tsv (compare with
-- `node tools/analysis/donecheck.js <state>`), plus live-rule checks in cmd_result.txt.
local dir = outDir .. "test\\"
for _, f in ipairs({ "main.lua", "tracker.lua", "collect_db.lua" }) do
    local chunk, err = loadfile(dir .. f)
    out("compila", f, chunk and "ok" or ("ERRO " .. tostring(err)))
end
local db = loadfile(dir .. "collect_db.lua")()
local T = loadfile(dir .. "tracker.lua")()
local logs = {}
T.init({ log = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end, outDir = dir, file = "test_state.txt", markers = db.markers })
local s = T.stats()
out("estado", "itens", s.items, "registros", s.ach, "abertos", s.opened, "estados", s.states, "desativados", s.disabled)

local rows, keys = {}, {}
for _, m in ipairs(db.markers) do
    local k = m.world .. "\t" .. m.cat
    local r = rows[k]
    if not r then r = { 0, 0, 0, 0 }; rows[k] = r; keys[#keys + 1] = k end
    r[1] = r[1] + 1
    if T.isDone(m) then r[2] = r[2] + 1 elseif T.isBlocked(m) then r[3] = r[3] + 1 else r[4] = r[4] + 1 end
end
table.sort(keys)
local lines = { "world\tcat\ttotal\tdone\tblocked\topen" }
for _, k in ipairs(keys) do local r = rows[k]; lines[#lines + 1] = table.concat({ k, r[1], r[2], r[3], r[4] }, "\t") end
writeFile("test\\result.tsv", table.concat(lines, "\n") .. "\n")
out("resultado", #keys, "linhas em out\\test\\result.tsv")

-- Live rules on copies of real markers.
local byId = {}
for _, m in ipairs(db.markers) do byId[m.id] = m end
local function check(name, cond) out(cond and "OK  " or "FALHOU", name) end
local function find(pred) for _, m in ipairs(db.markers) do if pred(m) then return m end end end

local rec = find(function(m) return m.records and #m.records == 1 and not T.isDone(m) and not T.isBlocked(m) end)
if rec then
    T.envChanged(rec.id, "CallPuzzle")
    check("registro: CallPuzzle ao vivo marca como lido (" .. rec.id .. ")", T.isDone(rec))
end
local nier = find(function(m) return m.nier end)
if nier then
    T.envChanged(nier.id, "On")
    check("lata NieR: On não conta como pega (" .. nier.id .. ")", not T.isDone(nier))
    T.envChanged(nier.id, "GetCan")
    check("lata NieR: GetCan conta como pega", T.isDone(nier))
end
local core = find(function(m) return m.cat == "bodycore" and not T.isDone(m) end)
if core then
    check("núcleo: Off não está pego (" .. core.id .. ")", not T.isDone(core))
    T.envChanged(core.id, "On")
    check("núcleo: On conta como pego", T.isDone(core))
end
local box = find(function(m) return m.cat == "box" and not T.isDone(m) and #m.items == 0 end)
if box then
    check("caixa sem itens não começa pega (" .. box.id .. ")", not T.isDone(box))
    T.envChanged(box.id, "Open")
    check("caixa: Open conta como aberta", T.isDone(box))
end
local dis = find(function(m) return T.isBlocked(m) and not T.isDone(m) and m.init == "Off" and not m.reward end)
if dis then
    T.envChanged(dis.id, "On")
    check("desativado: mudar de estado ao vivo desbloqueia (" .. dis.id .. ")", not T.isBlocked(dis))
end
local rew = find(function(m) return m.reward end)
if rew then
    T.envChanged(rew.id, "Off")
    check("recompensa (reward) Off fica indisponível (" .. rew.id .. ")", T.isBlocked(rew))
end
local can = find(function(m) return m.cat == "can" and not m.nier and not T.isDone(m) end)
if can then
    T.markItem(can.items[1].alias, "teste")
    check("lata: ter o item conta como pega (" .. can.id .. ")", T.isDone(can))
end
out("log do tracker", #logs, logs[1] or "")
