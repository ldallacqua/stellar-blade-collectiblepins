const { load } = require(process.argv[2] + '/tools/tables.js');
const envT = load('ZoneEnvTable');
const sp = load('ZoneEnvSpawnTable');
const typeOf = new Map(envT.map((e) => [e._row, e.EnvType.replace(/^.*::/, '')]));
const c = {};
for (const s of sp) {
  const k = `${typeOf.get(s.EnvAlias) || '?'} | ${s.EnvAlias}`;
  c[k] = (c[k] || 0) + 1;
}
for (const [k, v] of Object.entries(c).sort()) console.log(String(v).padStart(4), k);
