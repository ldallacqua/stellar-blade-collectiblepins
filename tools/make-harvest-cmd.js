// Builds an in-game command (cmd.lua) that loads the level-design sublevels of one
// world folder, records every actor that has an EnvActorName or SpawnPointName with
// its location, and writes out/harvest_<tag>.tsv.
// Usage: node tools/make-harvest-cmd.js <paklist.txt> <folderRegex> <tag> <out cmd.lua>
const fs = require('fs');

const [, , paklist, folderRe, tag, outFile] = process.argv;
const re = new RegExp(folderRe);
const levels = fs.readFileSync(paklist, 'utf8').split(/\r?\n/)
  .filter((l) => l.endsWith('.umap') && re.test(l))
  .filter((l) => /_LD|Respawn|_P\.umap$|Level_P|Dungeon_P/i.test(l.split('/').pop()))
  .map((l) => l.replace(/^.*\/Content\//, '/Game/').replace(/\.umap$/, ''));

const lua = `
local pkgs = ${JSON.stringify(levels).replace(/^\[/, '{').replace(/\]$/, '}')}
local tag = ${JSON.stringify(tag)}
local loaded, failed = 0, {}
local levelNames = {}
for _, p in ipairs(pkgs) do
  local name = p:match("([^/]+)$")
  levelNames[name] = true
  local ok, w = pcall(function() return LoadAsset(p .. "." .. name) end)
  if ok and w and w:IsValid() then loaded = loaded + 1 else failed[#failed + 1] = name end
end
out("pkgs", #pkgs, "loaded", loaded, "failed", table.concat(failed, ","))
local rows = {}
ForEachUObject(function(obj, idx)
  local ok, full = pcall(function() return obj:GetFullName() end)
  if not ok or not full then return end
  local lvl, rest = full:match("/([^/%.]+)%.[^:/]+:PersistentLevel%.(.+)$")
  if not lvl or not levelNames[lvl] or rest:find("%.") then return end
  local okE, en = pcall(function() return obj.EnvActorName:ToString() end)
  local okS, sp = pcall(function() return obj.SpawnPointName:ToString() end)
  local kind, key
  if okE and en and en ~= "None" then kind, key = "ENV", en
  elseif okS and sp and sp ~= "None" then kind, key = "SP", sp end
  if not key then return end
  local rc = obj.RootComponent
  local r = rc and rc:IsValid() and rc.RelativeLocation
  rows[#rows + 1] = table.concat({ kind, key, lvl,
    r and string.format("%.1f", r.X) or "", r and string.format("%.1f", r.Y) or "", r and string.format("%.1f", r.Z) or "",
    obj:GetClass():GetFName():ToString() }, "\\t")
end)
writeFile("harvest_" .. tag .. ".tsv", table.concat(rows, "\\n") .. "\\n")
out("named actors", #rows)
local pc = FindFirstOf("PlayerController")
local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
local okGC, errGC = pcall(function() ksl:ExecuteConsoleCommand(pc, "obj gc", nil) end)
out("gc", okGC, tostring(errGC))
`;
fs.writeFileSync(outFile, lua);
console.log(`${tag}: ${levels.length} levels`);
