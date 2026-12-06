-- CollectiblePins perf: mede quanto o mod custa ao jogo. Desligado por padrão; liga quando
-- out/perf.txt existe na hora em que o mod carrega.
--
-- O que mede, numa janela de 10 s (linha "desempenho" no UE4SS.log e uma linha em out/perf.tsv):
--   * tempo de frame do jogo: intervalo entre dois Ticks seguidos (o da personagem, ou o do mapa
--     com o menu aberto), com média, p50/p95/p99, máximo e engasgos (frame >= 2x a mediana);
--   * antes/depois: frames em que o mod trabalhou contra frames em que não trabalhou. Se o
--     trabalho do mod pesasse, os frames com trabalho seriam mais longos;
--   * custo de cada parte do mod (vezes, média, máximo, ms por segundo), no game thread e nas
--     threads do LoopAsync;
--   * memória do Lua do mod e quantas coletas de lixo caíram dentro de um frame;
--   * para cada engasgo (até 6 por janela): o que o mod fez naquele frame e se o coletor rodou.
--
-- O relógio do Lua (os.clock) anda de 1 em 1 ms (medido: devcmds/probe_clock.lua) e custa ~80 ns.
-- Com 1 ms de resolução, uma medida isolada de 0,3 ms sai 0 ou 1 ms, mas a média de muitas sai
-- certa (a fase do relógio é aleatória). Máximos ficam arredondados ao ms. Chamar uma função do
-- jogo para ter um relógio melhor custaria ~25 µs por frame, então não.
--
-- Desligado, frame() é uma função vazia e run() é um pcall: nenhum custo a mais.
local M = { on = false, tag = "" }

local clock = os.clock
local WINDOW = 10
local HIST_MAX = 250            -- ms; intervalos maiores caem no último balde
local MAX_HITCH_LOG = 6
local log = function() end
local outDir = ""
local worldName = function() return "" end

-- Partes do mod. Cada uma: n, soma, máx, acima de 1 ms e de 4 ms, e o que fez no frame atual.
-- "async:x" roda nas threads do LoopAsync. "parte:x" (com dois-pontos) é um trecho de outra parte
-- (live:objetos dentro de live) e "perf" é a própria medição: os dois ficam fora do total do mod.
local comps, order = {}, {}
local function comp(name)
    local c = comps[name]
    if not c then
        local async = name:sub(1, 6) == "async:"
        c = { name = name, n = 0, sum = 0, max = 0, over1 = 0, over4 = 0, frameMs = 0, async = async,
            extra = name == "perf" or (not async and name:find(":", 1, true) ~= nil) }
        comps[name] = c
        order[#order + 1] = c
    end
    return c
end

-- Frames.
local lastMark, lastSrc, srcAt = nil, nil, {}
local winStart = nil
local frames, frameSum = 0, 0
local hist, histWork, histIdle = {}, {}, {}
local nWork, sumWork, nIdle, sumIdle = 0, 0, 0, 0
local hitches, hitchWork, hitchGc = 0, 0, 0
local hitchLog = {}
local median = 0.016            -- s; da janela anterior (começa supondo 60 fps)
local touched, nTouched = {}, 0 -- partes que trabalharam desde a última marca
local asyncRuns, nAsync = {}, 0 -- { c, t0, t1 } das partes assíncronas, para cruzar com engasgos
local lastKb, gcFrames, gcFreed, allocKb = nil, 0, 0, 0

local function clearHist(h) for i = 0, HIST_MAX do h[i] = 0 end end
clearHist(hist); clearHist(histWork); clearHist(histIdle)

local function pct(h, n, p)
    if n == 0 then return 0 end
    local want, acc = n * p, 0
    for i = 0, HIST_MAX do
        acc = acc + h[i]
        if acc >= want then return i end
    end
    return HIST_MAX
end

local function rec(c, dt)
    c.n = c.n + 1
    c.sum = c.sum + dt
    if dt > c.max then c.max = dt end
    if dt >= 0.001 then c.over1 = c.over1 + 1 end
    if dt >= 0.004 then c.over4 = c.over4 + 1 end
    if not c.async then
        if c.frameMs == 0 then nTouched = nTouched + 1; touched[nTouched] = c end
        c.frameMs = c.frameMs + dt + 1e-9 -- > 0 mesmo quando o relógio não andou: houve trabalho
    end
end

local function fmtMs(s) return string.format("%.2f", s * 1000) end
local tsv, tsvNew = nil, false -- out/perf.tsv, aberto no primeiro relatório

local function report(now)
    local span = now - winStart
    if span <= 0 or frames == 0 then return end
    local fps = frames / frameSum
    local p50, p95, p99 = pct(hist, frames, 0.5), pct(hist, frames, 0.95), pct(hist, frames, 0.99)
    local maxI = 0
    for i = HIST_MAX, 0, -1 do if hist[i] > 0 then maxI = i; break end end
    local gameMs, asyncMs = 0, 0
    local parts, tsvParts = {}, {}
    for _, c in ipairs(order) do
        if c.n > 0 then
            if c.async then asyncMs = asyncMs + c.sum elseif not c.extra then gameMs = gameMs + c.sum end
            parts[#parts + 1] = string.format("%s %dx %s ms máx %s", c.name, c.n, fmtMs(c.sum / c.n), fmtMs(c.max))
            tsvParts[#tsvParts + 1] = string.format("%s:%d:%.3f:%.1f:%d:%d", c.name, c.n, c.sum / c.n * 1000, c.max * 1000, c.over1, c.over4)
        end
    end
    local kb = collectgarbage("count") or lastKb or 0
    local line = string.format(
        "desempenho %.0f s%s: %.1f fps; frame p50 %d p95 %d p99 %d máx %d ms; engasgos %d (com trabalho do mod %d, com coleta %d); " ..
        "frames com trabalho %d média %s ms p95 %d, sem trabalho %d média %s ms p95 %d; mod no game thread %.2f ms/s (%.2f%% do tempo), assíncrono %.2f ms/s; " ..
        "heap %.0f KB, alocou %.1f KB/s, coletas %d (%.0f KB); %s",
        span, M.tag ~= "" and (" [" .. M.tag .. "]") or "", fps, p50, p95, p99, maxI, hitches, hitchWork, hitchGc,
        nWork, nWork > 0 and fmtMs(sumWork / nWork) or "-", pct(histWork, nWork, 0.95),
        nIdle, nIdle > 0 and fmtMs(sumIdle / nIdle) or "-", pct(histIdle, nIdle, 0.95),
        gameMs * 1000 / span, gameMs / span * 100, asyncMs * 1000 / span,
        kb, allocKb / span, gcFrames, gcFreed, #parts > 0 and table.concat(parts, "; ") or "mod parado")
    log("%s", line)
    for _, h in ipairs(hitchLog) do log("desempenho: engasgo %s", h) end

    -- O arquivo fica aberto: abrir um arquivo no Windows (com o antivírus olhando) custava
    -- milissegundos a cada relatório, no game thread.
    if tsv == nil then
        local path = outDir .. "perf.tsv"
        local exists = io.open(path, "r")
        if exists then exists:close() end
        tsv = io.open(path, "a") or false
        tsvNew = not exists
    end
    local f = tsv
    if f then
        if tsvNew then
            tsvNew = false
            f:write("time\ttag\tworld\tspan_s\tframes\tfps\tp50_ms\tp95_ms\tp99_ms\tmax_ms\thitches\thitch_work\thitch_gc\t" ..
                "work_frames\twork_avg_ms\twork_p95_ms\tidle_frames\tidle_avg_ms\tidle_p95_ms\tmod_game_ms_s\tmod_async_ms_s\theap_kb\talloc_kb_s\tgc_frames\tparts(name:n:avg_us:max_ms:over1ms:over4ms)\n")
        end
        f:write(string.format("%s\t%s\t%s\t%.1f\t%d\t%.2f\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%.3f\t%d\t%d\t%.3f\t%d\t%.3f\t%.3f\t%.0f\t%.2f\t%d\t%s\n",
            os.date("%H:%M:%S"), M.tag, worldName(), span, frames, fps, p50, p95, p99, maxI, hitches, hitchWork, hitchGc,
            nWork, nWork > 0 and sumWork / nWork * 1000 or 0, pct(histWork, nWork, 0.95),
            nIdle, nIdle > 0 and sumIdle / nIdle * 1000 or 0, pct(histIdle, nIdle, 0.95),
            gameMs * 1000 / span, asyncMs * 1000 / span, kb, allocKb / span, gcFrames, table.concat(tsvParts, " ")))
        f:flush()
    end

    if p50 > 0 then median = p50 / 1000 end
    winStart = now
    frames, frameSum = 0, 0
    clearHist(hist); clearHist(histWork); clearHist(histIdle)
    nWork, sumWork, nIdle, sumIdle = 0, 0, 0, 0
    hitches, hitchWork, hitchGc = 0, 0, 0
    for i = #hitchLog, 1, -1 do hitchLog[i] = nil end
    gcFrames, gcFreed, allocKb = 0, 0, 0
    for _, c in ipairs(order) do c.n, c.sum, c.max, c.over1, c.over4 = 0, 0, 0, 0, 0 end
end

-- Início de um frame, chamado no começo do Tick que vem a cada frame. src: "jogo" (Tick da
-- personagem) ou "mapa" (Tick do mapa, com o jogo pausado no menu). Só conta o intervalo da
-- fonte ativa: com o menu aberto o Tick da personagem para, e o do mapa assume.
local function frame(src)
    local now = clock()
    srcAt[src] = now
    if lastSrc and src ~= lastSrc and srcAt[lastSrc] and now - srcAt[lastSrc] < 0.25 then return end
    if src ~= lastSrc then lastSrc, lastMark = src, nil end
    -- collectgarbage("count") devolve nil enquanto o coletor está rodando (ele pode estar no
    -- meio de um passo numa thread do LoopAsync): aí este frame fica sem a conta da memória.
    local kb = collectgarbage("count")
    local freedNow = 0
    if kb then
        if lastKb then
            if kb < lastKb then freedNow = lastKb - kb; gcFrames = gcFrames + 1; gcFreed = gcFreed + freedNow
            else allocKb = allocKb + (kb - lastKb) end
        end
        lastKb = kb
    end
    if not winStart then winStart = now end
    if lastMark then
        local dt = now - lastMark
        local b = math.floor(dt * 1000 + 0.5)
        if b > HIST_MAX then b = HIST_MAX end
        frames, frameSum = frames + 1, frameSum + dt
        hist[b] = hist[b] + 1
        local worked = nTouched > 0
        if worked then nWork, sumWork = nWork + 1, sumWork + dt; histWork[b] = histWork[b] + 1
        else nIdle, sumIdle = nIdle + 1, sumIdle + dt; histIdle[b] = histIdle[b] + 1 end
        if dt >= 2 * median and dt >= 0.010 then
            hitches = hitches + 1
            if worked then hitchWork = hitchWork + 1 end
            if freedNow > 0 then hitchGc = hitchGc + 1 end
            if #hitchLog < MAX_HITCH_LOG then
                local what = {}
                for i = 1, nTouched do what[#what + 1] = string.format("%s %s ms", touched[i].name, fmtMs(touched[i].frameMs)) end
                for i = 1, nAsync do
                    local a = asyncRuns[i]
                    if a.t1 >= lastMark and a.t0 <= now then what[#what + 1] = string.format("%s %s ms (em paralelo)", a.c.name, fmtMs(a.t1 - a.t0)) end
                end
                hitchLog[#hitchLog + 1] = string.format("%s ms às %s%s: %s", fmtMs(dt), os.date("%H:%M:%S"),
                    freedNow > 0 and string.format(", coletor liberou %.0f KB", freedNow) or "",
                    #what > 0 and table.concat(what, ", ") or "mod parado")
            end
        end
    end
    for i = 1, nTouched do touched[i].frameMs = 0; touched[i] = nil end
    nTouched = 0
    -- Corridas assíncronas que já terminaram antes deste frame não interessam mais.
    local k = 0
    for i = 1, nAsync do
        local a = asyncRuns[i]
        if a.t1 >= now - 0.5 then k = k + 1; asyncRuns[k] = a end
    end
    for i = k + 1, nAsync do asyncRuns[i] = nil end
    nAsync = k
    lastMark = now
    if now - winStart >= WINDOW then
        local t0 = clock()
        report(now)
        rec(comp("perf"), clock() - t0)
    end
end

-- Roda fn(...) protegido, como pcall, e mede. Devolve o que o pcall devolveria (até 3 valores).
local function run(name, fn, ...)
    local c = comps[name] or comp(name)
    local t0 = clock()
    local ok, a, b = pcall(fn, ...)
    local t1 = clock()
    rec(c, t1 - t0)
    if c.async and nAsync < 64 then
        nAsync = nAsync + 1
        local slot = asyncRuns[nAsync]
        if slot then slot.c, slot.t0, slot.t1 = c, t0, t1 else asyncRuns[nAsync] = { c = c, t0 = t0, t1 = t1 } end
    end
    return ok, a, b
end

-- Mede um trecho já protegido por quem chama: M.mark("nome", os.clock() - t0).
local function mark(name, dt) rec(comps[name] or comp(name), dt) end

function M.init(opts)
    log = opts.log or log
    outDir = opts.outDir or outDir
    worldName = opts.worldName or worldName
    local f = io.open(outDir .. "perf.txt", "r")
    if f then
        local tag = f:read("l")
        f:close()
        M.on = true
        if tag and tag ~= "" then M.tag = tag end
    end
    if opts.force then M.on = true end -- FrameProbe (devtools/) sempre mede
    if M.on then
        M.frame, M.run, M.mark = frame, run, mark
        log("desempenho: medindo (janela de %d s, linhas \"desempenho\" e out/perf.tsv)%s", WINDOW,
            M.tag ~= "" and (" [" .. M.tag .. "]") or "")
    end
    return M
end

-- Desligado: nada além do pcall que já existia.
M.frame = function() end
M.run = function(_, fn, ...) return pcall(fn, ...) end
M.mark = function() end

return M
