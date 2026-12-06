-- Localized names for the collect database, in the game's current language and in English.
-- Input:  out/name_keys.tsv  (<StringTable> \t <key>, copied from data/name_keys.tsv)
-- Output: out/names_collect.tsv  (key \t current-language text \t English text). Keys of a table
--         that is not in memory keep what a previous run found.
--
-- The English pass switches the culture in memory only (SetCurrentCulture(.., false): not saved)
-- and restores it right after, as devcmds/names2.lua does.
--
-- Safety:
--  * Runs only in a world, with the pawn present and no save being loaded/written.
--  * Never loads anything. A string table that is not in memory is skipped (reading from it could
--    make the engine load the asset synchronously). StaticFindObject on a missing path costs
--    ~0.4 s, so at most one probe per table.
--  * If a table is skipped, open the in-game "Banco de Dados" menu once and run this again.
local ktl = StaticFindObject("/Script/Engine.Default__KismetTextLibrary")
local kil = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")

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

-- Previous results: kept for keys this run cannot read.
local prev, prevOrder = {}, {}
local pf = io.open(outDir .. "names_collect.tsv", "r")
if pf then
    for line in pf:lines() do
        local k, v, e = line:match("^([^\t]+)\t([^\t\r]*)\t?([^\t\r]*)")
        if k and v ~= "" and v ~= k and not prev[k] then prev[k] = { v, e }; prevOrder[#prevOrder + 1] = k end
    end
    pf:close()
end

local function s(v)
    if type(v) == "string" then return v end
    local ok, r = pcall(function() return v:ToString() end)
    return ok and r or tostring(v)
end

-- Tables in memory, probed once.
local tids = {}
for _, t in ipairs(order) do
    local path = "/Game/Local/Localize/" .. t .. "." .. t
    local st = StaticFindObject(path)
    if st and st:IsValid() then tids[t] = FName(path)
    else out(t, "NÃO CARREGADA (abra o Banco de Dados no jogo e rode de novo)", #byTable[t] .. " chaves") end
end

local function pass(field, into)
    local okN, badN = 0, 0
    for _, t in ipairs(order) do
        local tid = tids[t]
        if tid then
            for _, k in ipairs(byTable[t]) do
                local ok, r = pcall(function() return ktl:TextFromStringTable(tid, k):ToString() end)
                if ok and r and r ~= "" and r ~= k then
                    into[k] = into[k] or {}
                    into[k][field] = r
                    okN = okN + 1
                else
                    badN = badN + 1
                    if badN <= 5 then out("  sem texto:", field, t, k, ok and tostring(r) or ("erro " .. tostring(r))) end
                end
            end
        end
    end
    out(field, "lidos", okN, "sem texto", badN)
end

local found = {}
local cur = s(kil:GetCurrentCulture())
out("cultura", cur)
local t0 = os.clock()
pass(1, found)
if cur ~= "en" then
    kil:SetCurrentCulture("en", false)
    local ok, err = pcall(pass, 2, found)
    kil:SetCurrentCulture(cur, false)
    if not ok then out("ERRO no passe em inglês:", tostring(err)) end
else
    for _, v in pairs(found) do v[2] = v[1] end
end
out("cultura depois", s(kil:GetCurrentCulture()), string.format("%.2f s", os.clock() - t0))

-- Write: every key read now, then previous keys this run did not read.
local lines, seen, noEn = {}, {}, 0
for _, t in ipairs(order) do
    for _, k in ipairs(byTable[t]) do
        local v = found[k] or prev[k]
        if v and v[1] and not seen[k] then
            seen[k] = true
            if not v[2] or v[2] == "" then noEn = noEn + 1 end
            lines[#lines + 1] = k .. "\t" .. v[1] .. "\t" .. (v[2] or "")
        end
    end
end
for _, k in ipairs(prevOrder) do
    if not seen[k] then seen[k] = true; lines[#lines + 1] = k .. "\t" .. prev[k][1] .. "\t" .. (prev[k][2] or "") end
end
writeFile("names_collect.tsv", table.concat(lines, "\n") .. "\n")
out("total no arquivo", #lines, "sem inglês", noEn)
for i = 1, math.min(8, #lines) do out(lines[i]) end
