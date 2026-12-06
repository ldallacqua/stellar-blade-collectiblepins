const fs = require('fs');
const { load } = require(process.argv[2] + '/tools/tables.js');
const sp = new Map(load('ZoneEnvSpawnTable').map((s) => [s._row, s]));
const rows = fs.readFileSync(process.argv[3], 'utf8').split(/\r?\n/).filter(Boolean).map((l) => l.split('\t'));
const tab = {};
for (const [alias, st, dr] of rows) {
  const s = sp.get(alias);
  const t = s ? s.EnvAlias : '(not in table)';
  const k = `${t}  init=${s ? s.InitStateTag : '?'}`;
  tab[k] = tab[k] || {};
  const v = `${st}${dr === '1' ? '+drop' : ''}`;
  tab[k][v] = (tab[k][v] || 0) + 1;
}
for (const k of Object.keys(tab).sort()) if (new RegExp(process.argv[4] || '.').test(k)) console.log(k.padEnd(52), JSON.stringify(tab[k]));
