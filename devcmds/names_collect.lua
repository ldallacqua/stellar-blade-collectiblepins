-- Localized names for the collect database (current game language).
-- Input:  out/name_keys.tsv  (<StringTable> \t <key>, copied from data/name_keys.tsv)
-- Output: out/names_collect.tsv  (key \t text), merged with what a previous run already found.
--
-- Safety:
--  * Runs only in a world, with the pawn present and no save being loaded/written.
--  * Never loads anything. A string table that is not in memory is skipped (reading from it could
--    make the engine load the asset synchronously). StaticFindObject on a missing path costs
--    ~0.4 s, so at most one probe per table (2 tables).
--  * If a table is skipped, open the in-game "Banco de Dados" menu once and run this again.
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")

local p = getPc()
local pawn = p and p.Pawn
if not (pawn and pawn:IsValid()) then out("ABORT: sem personagem no mapa"); return end
if #tracker.contextSaves() > 0 then out("ABORT: o jogo está carregando/gravando"); return end

local f = io.open(outDir .. "name_keys.tsv", "r")
if not f then out("ABORT: falta out/name_keys.tsv"); return end
local byTable, order = {}, {}
for line in f:lines() do
    local t, k = line:match("^([^\t]+)\t([^\t\r]+)")
    if t then
        if not byTable[t] then byTable[t] = {}; order[#order + 1] = t end
        table.insert(byTable[t], k)
    end
end
f:close()

-- Previous results (so a second run only has to fill the gaps).
local found, foundOrder = {}, {}
local pf = io.open(outDir .. "names_collect.tsv", "r")
if pf then
    for line in pf:lines() do
        local k, v = line:match("^([^\t]+)\t([^\r]*)")
        if k and v ~= "" and v ~= k and not found[k] then found[k] = v; foundOrder[#foundOrder + 1] = k end
    end
    pf:close()
end

local total, new, miss = 0, 0, 0
for _, t in ipairs(order) do
    local path = "/Game/Local/Localize/" .. t .. "." .. t
    local st = StaticFindObject(path)
    local loaded = st and st:IsValid()
    if not loaded then
        out(t, "NÃO CARREGADA (abra o Banco de Dados no jogo e rode de novo)", #byTable[t] .. " chaves")
        miss = miss + #byTable[t]
    else
        local tid = FName(path)
        local okN, badN = 0, 0
        for _, k in ipairs(byTable[t]) do
            total = total + 1
            if not found[k] then
                local ok, r = pcall(function() return ktl:TextFromStringTable(tid, k):ToString() end)
                if ok and r and r ~= "" and r ~= k then
                    found[k] = r; foundOrder[#foundOrder + 1] = k; okN = okN + 1; new = new + 1
                else
                    badN = badN + 1; miss = miss + 1
                    if badN <= 5 then out("  sem texto:", t, k, ok and tostring(r) or ("erro " .. tostring(r))) end
                end
            end
        end
        out(t, "novos", okN, "sem texto", badN)
    end
end

local lines = {}
for _, k in ipairs(foundOrder) do lines[#lines + 1] = k .. "\t" .. found[k] end
writeFile("names_collect.tsv", table.concat(lines, "\n") .. "\n")
out("total no arquivo", #foundOrder, "novos agora", new, "faltando", miss)
for i = 1, math.min(8, #foundOrder) do out(lines[i]) end
