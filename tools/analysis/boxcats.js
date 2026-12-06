const { load } = require(process.argv[2] + '/tools/tables.js');
const items = new Map(load('ItemTable').map((i) => [i._row, i]));
const rewards = load('RewardGroupTable'), sp = load('ZoneEnvSpawnTable');
const grp = new Map(); for (const r of rewards) { if (!grp.has(r.Group)) grp.set(r.Group, []); grp.get(r.Group).push(r); }
const tab = {};
for (const s of sp) {
  if (/^(LV_Test|CombatTest|SysTest|Test)/i.test(s._row)) continue;
  const cats = new Set();
  let any = false;
  for (let n = 1; n <= 10; n++) {
    const g = s[`State_RewardGroup${n}`]; if (!g || g === 'None') continue;
    for (const r of grp.get(g) || []) { any = true; const it = items.get(r.ItemAlias); const c = it ? it.Category.replace('ESBItemCategory_', '') + (it.Category.endsWith('Core') ? ':' + it._row : '') : 'none:' + r.ItemAlias; cats.add(c); }
  }
  if (!any) continue;
  const k = s.EnvAlias.replace('Env_', '');
  tab[k] = tab[k] || {};
  for (const c of cats) tab[k][c] = (tab[k][c] || 0) + 1;
  tab[k]._n = (tab[k]._n || 0) + 1;
}
for (const [k, v] of Object.entries(tab).sort()) console.log(k.padEnd(36), JSON.stringify(v));
