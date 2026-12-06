const { load } = require(process.argv[2] + '/tools/tables.js');
const cans = load('CanTable'), sp = load('ZoneEnvSpawnTable'), ev = load('EventItemTable'), ach = new Map(load('AchievementTable').map((a) => [a._row, a]));
const spBy = new Map(); for (const s of sp) { spBy.set(s._row, s); if (s.EnvActorName !== 'None') spBy.set(s.EnvActorName, s); }
const evBy = new Map(); for (const e of ev) { if (!evBy.has(e.SpawnItemAlias)) evBy.set(e.SpawnItemAlias, []); evBy.get(e.SpawnItemAlias).push(e); }
for (const c of cans.slice(0, 4)) console.log(JSON.stringify(c));
const k = {};
for (const c of cans) {
  const acq = spBy.get(c.AcquireEnvSpawnAlias), det = spBy.get(c.DetectEnvSpawnAlias);
  const e = evBy.get(c.ItemAlias) || [];
  const key = `acq=${acq ? acq.EnvAlias : c.AcquireEnvSpawnAlias === 'None' ? 'None' : '?' } det=${det ? det.EnvAlias : c.DetectEnvSpawnAlias === 'None' ? 'None' : '?'} ev=${e.length}`;
  k[key] = (k[key] || 0) + 1;
}
console.log(k);
const a = ach.get(cans[0].AchievementAlias); if (a) console.log(JSON.stringify(a));
