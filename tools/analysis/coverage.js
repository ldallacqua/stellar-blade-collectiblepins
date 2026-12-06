const fs = require('fs'), path = require('path');
const ROOT = process.argv[2];
const { load, RAW } = require(ROOT + '/tools/tables.js');
const sp = load('ZoneEnvSpawnTable'), zones = load('ZoneTable'), worlds = load('WorldTable');
const zoneWorld = new Map(zones.map((z) => [z._row, z.WorldAlias]));
const placed = new Map();
for (const f of fs.readdirSync(RAW).filter((n) => /^harvest_.*\.tsv$/.test(n))) {
  for (const line of fs.readFileSync(path.join(RAW, f), 'utf8').split(/\r?\n/)) {
    let cells = line.split('\t');
    if (/^(ENV|SP) /.test(cells[0])) cells = [...cells[0].split(' '), ...cells.slice(1)];
    const [kind, key, level, x, y, z] = cells;
    if (!key || x === '' || x === undefined) continue;
    if (+x === 0 && +y === 0 && +z === 0) continue;
    if (!placed.has(key)) placed.set(key, f);
  }
}
const re = /^Env_(Can|Can_Item|Can_Nier|CanCollection|VendingMachine_Fake_Can|RecordsObject.*|Corpse_.*|Passcode_Hint|AngelRemains_.*|SupplyBox.*|VendingMachine_NewsPaper|MemoryStick_CallPuzzle|LostItem_Nikke.*)$/;
const tab = {};
const worldSet = new Set();
for (const s of sp) {
  if (!re.test(s.EnvAlias)) continue;
  if (/^(LV_Test|CombatTest|SysTest|Test)/i.test(s._row)) continue;
  const zl = /"?(Zone_[^",)]+)"?/.exec(s.ZoneList || '') || [];
  const zone = s.Zone !== 'None' ? s.Zone : zl[1];
  const w = zoneWorld.get(zone) || '?';
  worldSet.add(w);
  const has = [s.EnvActorName, s.SpawnPointName, s._row].some((k) => k && placed.has(k));
  const k = s.EnvAlias.replace(/^Env_/, '');
  tab[k] = tab[k] || {};
  tab[k][w] = tab[k][w] || [0, 0];
  tab[k][w][0]++; if (has) tab[k][w][1]++;
}
const ws = [...worldSet].sort();
console.log('env'.padEnd(34) + ws.map((w) => w.slice(0, 9).padStart(10)).join(''));
for (const k of Object.keys(tab).sort()) console.log(k.padEnd(34) + ws.map((w) => (tab[k][w] ? `${tab[k][w][1]}/${tab[k][w][0]}` : '').padStart(10)).join(''));
console.log(worlds.map((w) => w._row + '=' + w.UMapPath.replace(/^.*\//, '').replace(/\..*/, '')).join('  '));
