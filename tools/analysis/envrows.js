const { load } = require(process.argv[2] + '/tools/tables.js');
const sp = load('ZoneEnvSpawnTable');
const envT = new Map(load('ZoneEnvTable').map((e) => [e._row, e]));
const re = new RegExp(process.argv[3]);
const n = +(process.argv[4] || 3);
const seen = {};
for (const s of sp) {
  if (!re.test(s.EnvAlias)) continue;
  seen[s.EnvAlias] = (seen[s.EnvAlias] || 0) + 1;
  if (seen[s.EnvAlias] > n) continue;
  const o = {};
  for (const [k, v] of Object.entries(s)) if (v && v !== 'None' && v !== '()' && v !== '0' && v !== '0.000000' && v !== 'False' && v !== '""' && !/^(RowIndex|ID|FileSuffix)$/.test(k)) o[k] = v.length > 300 ? v.slice(0, 300) + '…' : v;
  console.log(JSON.stringify(o));
}
for (const a of Object.keys(seen)) { const e = envT.get(a); if (e) console.log('ENVTYPE', a, 'states=', e.StateTagNameList, 'rewards=', e.StateRewardGroupList, 'scan=', e.ScanDisplayType); }
