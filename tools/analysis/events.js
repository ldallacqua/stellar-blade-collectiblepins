const { load } = require(process.argv[2] + '/tools/tables.js');
const items = new Map(load('ItemTable').map((i) => [i._row, i]));
const ev = load('EventItemTable');
const c = {};
for (const e of ev) {
  const it = items.get(e.SpawnItemAlias);
  const cat = it ? it.Category.replace('ESBItemCategory_', '') : '(none:' + e.SpawnItemAlias + ')';
  const k = `${cat} | ${e.SpawnType.replace(/^.*::/, '')} | ${e.ControlType.replace(/^.*::/, '')} | ${e.SaveType.replace(/^.*::/, '')}`;
  c[k] = (c[k] || 0) + 1;
}
for (const [k, v] of Object.entries(c).sort()) console.log(String(v).padStart(4), k);
console.log(Object.keys(ev[0]).join(' '));
for (const e of ev.slice(0, 3)) console.log(JSON.stringify(e));
