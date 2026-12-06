-- Pure-Lua test of labels.lua (names per category) through the dev channel, with the modules and
-- state file in out\test\ (same setup as test_tracker.lua, plus labels.lua). No hooks, no game
-- objects. Writes every marker's label to out\test\labels.tsv and prints a summary.
local dir = outDir .. "test\\"
for _, f in ipairs({ "main.lua", "tracker.lua", "labels.lua", "ui.lua", "mappins.lua", "collect_db.lua" }) do
    local chunk, err = loadfile(dir .. f)
    out("compila", f, chunk and "ok" or ("ERRO " .. tostring(err)))
end
local db = loadfile(dir .. "collect_db.lua")()
local T = loadfile(dir .. "tracker.lua")()
local L = loadfile(dir .. "labels.lua")()
T.init({ log = function() end, outDir = dir, file = "test_state.txt", markers = db.markers })

local lines, empty, fallback, perCat = {}, 0, {}, {}
local leaks = 0
for _, m in ipairs(db.markers) do
    local cat = L.category(m)
    local n = L.name(m, T)
    if not n or n == "" then empty = empty + 1 end
    if n == L.word(cat) and cat ~= "box" and cat ~= "chest" then fallback[cat] = (fallback[cat] or 0) + 1 end
    if n and n:find("<") then leaks = leaks + 1 end
    -- Uma senha nunca pode mostrar o código (o título do registro).
    if m.records then
        for _, r in ipairs(m.records) do
            if r.kind == "passcode" and r.title ~= "" and n:find(r.title, 1, true) then leaks = leaks + 1 end
        end
    end
    perCat[cat] = perCat[cat] or n
    local st = T.isDone(m) and "pego" or (T.isBlocked(m) and "indisponivel" or "falta")
    lines[#lines + 1] = table.concat({ m.world, cat, m.id, st, n or "" }, "\t")
end
writeFile("test\\labels.tsv", table.concat(lines, "\n") .. "\n")
out("marcadores", #db.markers, "sem nome", empty, "vazamentos (<tag> ou senha)", leaks)
for cat, c in pairs(fallback) do out("  só a palavra da categoria:", cat, c) end
for cat, n in pairs(perCat) do
    local c = L.color(cat)
    out("exemplo", cat, L.word(cat), string.format("cor %.2f,%.2f,%.2f", c[1], c[2], c[3]), n)
end
-- Banco antigo: sem categoria, tudo é roupa.
local old = loadfile(scriptDir .. "outfit_db.lua")()
out("outfit_db", #old.markers, L.category(old.markers[1]), L.name(old.markers[1], T))
