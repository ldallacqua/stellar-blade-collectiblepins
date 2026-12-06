const { load } = require(process.argv[2] + '/tools/tables.js');
const album = load('AlbumTable'), ach = new Map(load('AchievementTable').map((a) => [a._row, a]));
const rewards = load('RewardGroupTable'), sp = load('ZoneEnvSpawnTable'), ev = load('EventItemTable');
const groupsByItem = new Map();
for (const r of rewards) { if (!groupsByItem.has(r.ItemAlias)) groupsByItem.set(r.ItemAlias, new Set()); groupsByItem.get(r.ItemAlias).add(r.Group); }
const envByGroup = new Map();
for (const s of sp) for (let n = 1; n <= 10; n++) { const g = s[`State_RewardGroup${n}`]; if (g && g !== 'None') { if (!envByGroup.has(g)) envByGroup.set(g, []); envByGroup.get(g).push(`${s._row}(${s.EnvAlias.replace('Env_', '')}:${s[`RewardTagName${n}`]})`); } }
const evByItem = new Map(); for (const e of ev) { if (!evByItem.has(e.SpawnItemAlias)) evByItem.set(e.SpawnItemAlias, []); evByItem.get(e.SpawnItemAlias).push(e._row); }
for (const a of album) {
  const t = a.AlbumType.replace('ESBAlbumType_', '');
  if (!/MemoryStick|Document|PassCode/.test(t)) continue;
  const x = ach.get(a.AchievementUnlocked);
  if (!x || !/Complete/.test(x.EventType)) continue;
  const chain = [];
  let cur = x, guard = 0;
  while (cur && /Complete/.test(cur.EventType) && guard++ < 5) { const nx = ach.get(cur.ParamValue1); chain.push(cur.ParamValue1); cur = nx; }
  const leaf = cur ? `${cur.EventType.replace(/^.*_/, '')}/${cur.CategoryType.replace(/^.*_/, '')} ${cur.ParamType1.replace(/^.*_/, '')}=${cur.ParamValue1} ${cur.ParamType2.replace(/^.*_/, '')}=${cur.ParamValue2}` : 'missing';
  const item = cur && cur.ParamValue1;
  const src = [];
  for (const g of (groupsByItem.get(item) || [])) src.push(`grp ${g} -> ${(envByGroup.get(g) || ['(no env)']).join(',')}`);
  for (const e of (evByItem.get(item) || [])) src.push(`event ${e}`);
  console.log(t.padEnd(11), a.Name.replace('_Title', '').padEnd(32), leaf, '|', src.join(' ; ') || '(no source)');
}
