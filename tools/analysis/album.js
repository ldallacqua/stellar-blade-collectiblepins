const { load } = require(process.argv[2] + '/tools/tables.js');
const album = load('AlbumTable'), ach = new Map(load('AchievementTable').map((a) => [a._row, a]));
const c = {};
for (const a of album) { const k = a.AlbumType.replace('ESBAlbumType_', '') + ' ' + a.GroupName; c[k] = (c[k] || 0) + 1; }
for (const [k, v] of Object.entries(c).sort()) console.log(String(v).padStart(4), k);
for (const name of ['Ach_Album_Unlock_Item_Records_DED10_Memory_11', 'Ach_Album_Unlock_Item_Records_DED20_Memory_13', 'Ach_Album_Unlock_Item_Records_DED10_Passcode_03']) {
  const a = ach.get(name); if (!a) { console.log('no', name); continue; }
  const o = {}; for (const [k, v] of Object.entries(a)) if (v && v !== 'None' && v !== '0' && v !== 'False' && v !== '()') o[k] = v; console.log(JSON.stringify(o));
}
