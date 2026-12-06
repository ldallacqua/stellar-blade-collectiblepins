const { load } = require(process.argv[2] + '/tools/tables.js');
const album = load('AlbumTable'), ach = new Map(load('AchievementTable').map((a) => [a._row, a]));
const sp = load('ZoneEnvSpawnTable');
const spBy = new Map(); for (const s of sp) { spBy.set(s._row, s); if (s.EnvActorName !== 'None') spBy.set(s.EnvActorName, s); }
const c = {};
for (const a of album) {
  const t = a.AlbumType.replace('ESBAlbumType_', '');
  if (!/MemoryStick|Document|PassCode|Nier|ETC/.test(t)) continue;
  const x = ach.get(a.AchievementUnlocked);
  const k = x ? `${t} ${x.EventType.replace(/^.*_/, '')} ${x.CategoryType.replace(/^.*_/, '')} ${x.ParamType1.replace(/^.*_/, '')}=${x.ParamType2.replace(/^.*_/, '')}:${x.ParamValue2}` : `${t} (no ach ${a.AchievementUnlocked})`;
  c[k] = c[k] || { n: 0, inSp: 0, ex: [] };
  c[k].n++;
  if (x && spBy.has(x.ParamValue1)) { c[k].inSp++; } else if (x && c[k].ex.length < 3) c[k].ex.push(x.ParamValue1 + '/' + a.Name);
  const s = x && spBy.get(x.ParamValue1);
  if (s) { c[k].env = c[k].env || {}; c[k].env[s.EnvAlias] = (c[k].env[s.EnvAlias] || 0) + 1; }
}
for (const [k, v] of Object.entries(c).sort()) console.log(String(v.n).padStart(4), k, 'inSpawnTable=' + v.inSp, v.ex.join(' '), JSON.stringify(v.env || {}));
