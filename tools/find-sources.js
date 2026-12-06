// For every cosmetic item, finds where the game hands it out:
// world boxes (ZoneEnvSpawnTable -> RewardGroupTable), items placed by zone events
// (EventItemTable), and shop entries (ShopItemTable).
// Usage: node tools/find-sources.js [--json out.json]
const fs = require('fs');
const { load, vec } = require('./tables.js');

const COSMETIC = new Set([
  'ESBItemCategory_NanoSuit', 'ESBItemCategory_Recipe', 'ESBItemCategory_EarRing',
  'ESBItemCategory_FaceAccessory', 'ESBItemCategory_Drone', 'ESBItemCategory_Hair',
  'ESBItemCategory_Adam', 'ESBItemCategory_Lily',
]);

const items = load('ItemTable');
const rewards = load('RewardGroupTable');
const envs = load('ZoneEnvSpawnTable');
const events = load('EventItemTable');
const shopItems = load('ShopItemTable');
const zones = load('ZoneTable');

const zoneWorld = new Map(zones.map((z) => [z._row, z.WorldAlias]));

const targets = items.filter((i) => COSMETIC.has(i.Category) && (i.Category !== 'ESBItemCategory_Recipe' || i.CategoryTag === 'CostumeDesign'));

// reward group name -> item aliases in it
const groupItems = new Map();
for (const r of rewards) {
  if (!r.Group || r.Group === 'None') continue;
  if (!groupItems.has(r.Group)) groupItems.set(r.Group, []);
  groupItems.get(r.Group).push(r.ItemAlias);
}

// item alias -> boxes
const boxesByItem = new Map();
for (const e of envs) {
  for (let n = 1; n <= 10; n++) {
    const g = e[`State_RewardGroup${n}`];
    if (!g || g === 'None' || !groupItems.has(g)) continue;
    for (const alias of groupItems.get(g)) {
      if (!boxesByItem.has(alias)) boxesByItem.set(alias, []);
      boxesByItem.get(alias).push({
        env: e._row, zone: e.Zone, world: zoneWorld.get(e.Zone) || '?', group: g,
        rewardTag: e[`RewardTagName${n}`], pos: vec(e.SpawnPosition), spawnPoint: e.SpawnPointName,
        actor: e.EnvActorName, bp: (e.EnvBPPath || '').replace(/^.*\//, ''), condition: e.SpawnConditionGroup,
        ngPlus: e.bMaintainNewGamePlus,
      });
    }
  }
}

const eventsByItem = new Map();
for (const ev of events) {
  if (!eventsByItem.has(ev.SpawnItemAlias)) eventsByItem.set(ev.SpawnItemAlias, []);
  eventsByItem.get(ev.SpawnItemAlias).push({ row: ev._row, zone: ev.Zone, world: ev.World, spawnPoint: ev.SpawnPointName, type: ev.SpawnType });
}

const shopByItem = new Map();
for (const s of shopItems) {
  for (const alias of [s.ItemAlias, s.NanosuitAliasForRecipe]) {
    if (!alias || alias === 'None') continue;
    if (!shopByItem.has(alias)) shopByItem.set(alias, []);
    shopByItem.get(alias).push({ row: s._row, shop: s.ShopType, price: `${s.MoneyItemCount1} ${s.MoneyItemAlias1}`, check: s.CheckAchievement, cond: s.CheckConditionGroup });
  }
}

const result = targets.map((t) => ({
  alias: t._row, category: t.Category.replace('ESBItemCategory_', ''), nameKey: t.Name, equip: t.EquipmentAlias,
  boxes: boxesByItem.get(t._row) || [], events: eventsByItem.get(t._row) || [], shop: shopByItem.get(t._row) || [],
}));

const outIdx = process.argv.indexOf('--json');
if (outIdx > 0) fs.writeFileSync(process.argv[outIdx + 1], JSON.stringify(result, null, 1));

const summary = {};
for (const r of result) {
  const k = `${r.category}: ${r.boxes.length ? 'box' : ''}${r.events.length ? '+event' : ''}${r.shop.length ? '+shop' : ''}` || 'none';
  summary[k] = (summary[k] || 0) + 1;
}
console.log(summary);
for (const r of result.filter((x) => x.boxes.length || x.events.length)) {
  const b = r.boxes.map((x) => `${x.env}@${x.zone}[${x.world}] pos=${x.pos ? `${x.pos.x.toFixed(0)},${x.pos.y.toFixed(0)},${x.pos.z.toFixed(0)}` : '-'} sp=${x.spawnPoint}`).join(' ; ');
  const e = r.events.map((x) => `${x.row}@${x.zone} sp=${x.spawnPoint}`).join(' ; ');
  console.log(`${r.alias.padEnd(26)} ${b}${e ? ' EVENT ' + e : ''}`);
}
