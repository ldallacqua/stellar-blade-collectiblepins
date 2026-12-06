// Builds the collectibles database for the mod from the game's own tables and the level harvests.
//
// What counts as a collectible (everything the game does not already show on its map):
//   * Database records (AlbumTable): memory sticks, documents and passcodes. Each one is unlocked by an
//     achievement that fires when a world object (ZoneEnvSpawnAlias) changes to a state (usually
//     CallPuzzle): that object is the marker, and the achievement tells when it was collected.
//   * Cans (CanTable): the world object where the can is picked up; collected = owning the can item.
//   * Boxes (ZoneEnvSpawnTable with reward groups, plus every supply box): categorised by their best
//     content (outfit > exospine > cores/modules > gear > can > record); plain ones are supply boxes or
//     chests (locked/puzzle boxes). Collected = opened (reward dropped / state Open) or, for boxes with
//     unique items, owning all of them.
//   * Angel remains (body and beta cores): collected = state On.
//   * Loose world pickups (EventItemTable, ItemSpawnTable) of gear, exospines and cores.
//   * Enemy drops (EventSpawnTable): treasure drones with modules or records, bosses with weapon cores.
//   * Photo challenges (PhotoChallenge_* achievements): the spot to photograph, done by its achievement,
//     unavailable until the request that starts the challenge was accepted.
//
// Output: CollectiblePins/scripts/collect_db.lua, data/collect_markers.json and data/name_keys.tsv (the
// string keys whose text has to be read from the running game, see devcmds/names_collect.lua).
// Usage: node tools/build-collect-db.js
const fs = require('fs');
const path = require('path');
const { load, RAW } = require('./tables.js');

const ROOT = path.join(__dirname, '..');
const T = (n) => load(n);
const items = new Map(T('ItemTable').map((i) => [i._row, i]));
const spawns = T('ZoneEnvSpawnTable');
const zones = T('ZoneTable');
const worlds = T('WorldTable');
const rewards = T('RewardGroupTable');
const album = T('AlbumTable');
const ach = new Map(T('AchievementTable').map((a) => [a._row, a]));
const cans = T('CanTable');
const events = T('EventItemTable');

const isTest = (s) => /^(LV_Test|CombatTest|SysTest|Test|TestEnv)/i.test(s || '');
const zoneWorld = new Map(zones.map((z) => [z._row, z.WorldAlias]));
const spawnBy = new Map();
for (const s of spawns) {
  spawnBy.set(s._row, s);
  if (s.EnvActorName && s.EnvActorName !== 'None' && !spawnBy.has(s.EnvActorName)) spawnBy.set(s.EnvActorName, s);
}

// Names read from the game, in its language (pt-BR here) and in English. names.tsv: cosmetics
// (alias, key, cat, local, en); names_collect.tsv: key \t text \t English text for everything else.
const text = new Map();
const textEn = new Map();
const nm1 = path.join(RAW, 'names.tsv');
if (fs.existsSync(nm1)) for (const l of fs.readFileSync(nm1, 'utf8').split(/\r?\n/)) {
  const [, key, , local, en] = l.split('\t');
  if (key && local) text.set(key, local);
  if (key && en) textEn.set(key, en);
}
const nm2 = path.join(RAW, 'names_collect.tsv');
if (fs.existsSync(nm2)) for (const l of fs.readFileSync(nm2, 'utf8').split(/\r?\n/)) {
  const [key, local, en] = l.split('\t');
  if (key && local && local !== key) text.set(key, local);
  if (key && en && en !== key) textEn.set(key, en);
}
const needKeys = new Map(); // key -> string table, for keys with no text yet
const usedKeys = new Map(); // every key the database names, for devcmds/names_collect.lua
// Game text can carry rich-text markup ("Capítulo 1-<StoryTitle_1>β</>") or be an unfilled
// placeholder ("<Item_Records_WLB_Memory_40_Name>"). Keep only plain text; '' means "no name".
function cleanText(t) {
  if (!t || /^<[^<>]*>$/.test(t)) return '';
  return t.replace(/<[^<>]*>/g, '').trim();
}
function str(table, key) {
  if (!key || key === 'None') return '';
  usedKeys.set(key, table);
  if (!text.has(key)) needKeys.set(key, table);
  return cleanText(text.get(key) || '');
}
// The English text of the same key; '' when unknown, and the mod then shows the game's language.
let missingEn = 0;
function strEn(table, key) {
  if (!key || key === 'None') return '';
  if (text.has(key) && !textEn.has(key)) missingEn++;
  return cleanText(textEn.get(key) || '');
}
const itemName = (alias) => {
  const it = items.get(alias);
  return it ? str('ItemStringTable', it.Name) : '';
};
const itemNameEn = (alias) => {
  const it = items.get(alias);
  return it ? strEn('ItemStringTable', it.Name) : '';
};

// Positions from the level harvests (harvest_*.tsv: kind, key, level, x, y, z, class).
const placed = new Map();
for (const f of fs.readdirSync(RAW).filter((n) => /^harvest_.*\.tsv$/.test(n))) {
  for (const line of fs.readFileSync(path.join(RAW, f), 'utf8').split(/\r?\n/)) {
    if (!line.trim()) continue;
    let cells = line.split('\t');
    if (/^(ENV|SP) /.test(cells[0])) cells = [...cells[0].split(' '), ...cells.slice(1)];
    const [kind, key, level, x, y, z] = cells;
    if (x === '' || x === undefined) continue;
    if (+x === 0 && +y === 0 && +z === 0) continue; // template copies sit at the origin
    if (!placed.has(key)) placed.set(key, { kind, level, x: +x, y: +y, z: +z });
  }
}

function spawnWorld(s) {
  const zl = /"?(Zone_[^",)]+)"?/.exec(s.ZoneList || '') || [];
  const zone = s.Zone !== 'None' ? s.Zone : zl[1];
  return zoneWorld.get(zone) || null;
}
function spawnPos(s) {
  for (const k of [s.EnvActorName, s.SpawnPointName, s._row]) if (k && k !== 'None' && placed.has(k)) return placed.get(k);
  return null;
}

// Reward groups, resolved through nested groups (rows with ItemAlias None point to GroupAlias).
const groupRows = new Map();
for (const r of rewards) {
  if (!groupRows.has(r.Group)) groupRows.set(r.Group, []);
  groupRows.get(r.Group).push(r);
}
function groupItems(g, depth = 0, seen = new Set()) {
  if (!g || g === 'None' || depth > 4 || seen.has(g)) return [];
  seen.add(g);
  const outItems = [];
  for (const r of groupRows.get(g) || []) {
    if (r.ItemAlias && r.ItemAlias !== 'None') outItems.push({ alias: r.ItemAlias, direct: depth === 0 && /All/.test(r.DropType) });
    else if (r.GroupAlias && r.GroupAlias !== 'None') outItems.push(...groupItems(r.GroupAlias, depth + 1, seen));
  }
  return outItems;
}

// Categories, best first. The mod knows the colours and Portuguese names.
const COSMETIC = new Set(['NanoSuit', 'EarRing', 'FaceAccessory', 'Drone', 'Hair', 'Adam', 'Lily']);
const CORE_CAT = { BodyCore: 'bodycore', betacore: 'betacore', WeaponCore: 'weaponcore', WeaponCore_Damaged: 'weaponcore', DroneCore: 'dronecore', TumblerCore: 'tumblercore' };
const RANK = ['outfit', 'exospine', 'weaponcore', 'bodycore', 'betacore', 'dronecore', 'tumblercore', 'gear', 'passcode', 'can', 'document', 'memory', 'photo', 'chest', 'box'];
const SKIP_WORLDS = new Set(['None', 'SysTest_P']);
function itemCat(alias) {
  const it = items.get(alias);
  if (!it) return null;
  const c = it.Category.replace('ESBItemCategory_', '');
  if (COSMETIC.has(c) || (c === 'Recipe' && it.CategoryTag === 'CostumeDesign')) return 'outfit';
  if (c === 'ExoSpine') return 'exospine';
  if (c === 'Core') return CORE_CAT[alias] || null;
  if (c === 'Gear') return 'gear';
  if (c === 'Can') return 'can';
  if (c === 'Record') return 'document';
  return null;
}
// Items you only ever get once: owning one means that box/pickup is done.
const UNIQUE = new Set(['outfit', 'exospine', 'gear', 'can', 'document']);

const markers = new Map(); // id -> marker
function markerFor(s) {
  let m = markers.get(s._row);
  if (m) return m;
  const p = spawnPos(s);
  m = {
    id: s._row, world: spawnWorld(s), env: s.EnvAlias, x: p ? Math.round(p.x) : null, y: p ? Math.round(p.y) : null, z: p ? Math.round(p.z) : null,
    init: s.InitStateTag, cats: new Set(), items: [], states: new Set(), records: [], names: new Set([s._row]),
  };
  if (s.EnvActorName && s.EnvActorName !== 'None') m.names.add(s.EnvActorName);
  markers.set(s._row, m);
  return m;
}
const recordKind = { MemoryStick: 'memory', Document: 'document', PassCode: 'passcode' };

// 1. Database records unlocked by a world object.
let nRecords = 0;
for (const a of album) {
  const kind = recordKind[a.AlbumType.replace('ESBAlbumType_', '')];
  if (!kind) continue;
  let x = ach.get(a.AchievementUnlocked);
  // Some unlocks go through a "_Popup" achievement first.
  for (let i = 0; i < 4 && x && /Complete/.test(x.EventType); i++) x = ach.get(x.ParamValue1);
  if (!x || !/ChangeState/.test(x.EventType) || !/ZoneEnvSpawnAlias/.test(x.ParamType1)) continue;
  const s = spawnBy.get(x.ParamValue1);
  if (!s || isTest(s._row)) continue;
  const m = markerFor(s);
  m.cats.add(kind);
  m.names.add(x.ParamValue1);
  if (x.ParamValue2) m.states.add(x.ParamValue2);
  // One object can unlock more than one record (a corpse with a memory stick and a passcode).
  m.records.push({ kind, ach: a.AchievementUnlocked, title: str('StringTable_Records', a.Name), title_en: strEn('StringTable_Records', a.Name) });
  nRecords++;
}
// Best kind first, so the label starts with it.
const KIND_RANK = { passcode: 0, document: 1, memory: 2 };
for (const m of markers.values()) m.records.sort((a, b) => KIND_RANK[a.kind] - KIND_RANK[b.kind]);

// 2. Cans.
let nCans = 0;
const canItems = new Set();
for (const c of cans) {
  const detect = spawnBy.get(c.DetectEnvSpawnAlias);
  const s = spawnBy.get(c.AcquireEnvSpawnAlias) || detect;
  if (!s || isTest(s._row)) continue;
  const m = markerFor(s);
  m.cats.add('can');
  if (detect?.EnvAlias === 'Env_VendingMachine_Fake_Can' && detect.InitActivate === 'ESBObject_Enable' && s !== detect) {
    // The hidden can is disabled until the machine dispenses it. The machine is the map location.
    const p = spawnPos(detect);
    m.vending = true;
    m.x = p ? Math.round(p.x) : null;
    m.y = p ? Math.round(p.y) : null;
    m.z = p ? Math.round(p.z) : null;
  }
  if (/Nier/.test(c._row)) {
    // NieR cans all give the same currency item, so only the object's state says it was picked.
    // Env_Can_Nier starts On (InitStateTag) and drops its reward on GetCan: On is NOT "picked".
    m.nier = true;
    m.states.add('GetCan');
    m.items.push({ alias: c.ItemAlias, cat: 'can', unique: false, name: itemName(c.ItemAlias), name_en: itemNameEn(c.ItemAlias) });
  } else {
    canItems.add(c.ItemAlias);
    m.items.push({ alias: c.ItemAlias, cat: 'can', unique: true, name: str('ItemStringTable', c.StringKeyTitle), name_en: strEn('ItemStringTable', c.StringKeyTitle) });
  }
  nCans++;
}

// 3. Boxes and other objects with rewards; 4. angel remains.
const BOX_RE = /^Env_SupplyBox/;
// Boxes whose reward is not in the table. Xion_10_EnvS_235 is CG_Christmas_BoxSpawn_NanoSuit, next to
// Xion_10_EnvS_236 (CG_Christmas_BoxSpawn_DroneSeal = b_Xion_Box12). Its reward column is empty, and
// b_Xion_Box11 (the Santa Dress, BS_Christmas_01) is used nowhere else: guides confirm the two presents
// under the Xion tree give the Santa Dress and the Rudolph drone pack.
const REWARD_OVERRIDE = { Xion_10_EnvS_235: "b_Xion_Box11" };
const CHEST_RE = /^Env_SupplyBox_(Display|Countdown|\d+Countdown)|_Lock$/;
for (const s of spawns) {
  if (isTest(s._row) || isTest(s.Zone) || /LV_Test/.test(s.ZoneList)) continue;
  if (/^Env_AngelRemains_(BodyCore|BetaCore)$/.test(s.EnvAlias)) {
    const m = markerFor(s);
    const core = /BodyCore/.test(s.EnvAlias) ? 'BodyCore' : 'betacore';
    m.cats.add(CORE_CAT[core]);
    m.states.add('On');
    m.items.push({ alias: core, cat: CORE_CAT[core], unique: false, name: itemName(core), name_en: itemNameEn(core) });
    continue;
  }
  const isBox = BOX_RE.test(s.EnvAlias);
  const found = [];
  for (let n = 1; n <= 10; n++) for (const it of groupItems(s[`State_RewardGroup${n}`])) found.push(it);
  if (REWARD_OVERRIDE[s._row]) for (const it of groupItems(REWARD_OVERRIDE[s._row])) found.push(it);
  // A can that has its own marker (CanTable) is not repeated on the box or switch that releases it.
  const notable = found.filter((it) => itemCat(it.alias) && !canItems.has(it.alias));
  if (found.some((it) => canItems.has(it.alias)) && !notable.length && !markers.has(s._row)) continue;
  if (!isBox && !notable.length) continue;
  if (!isBox && /^Env_(Can|Can_Item|Can_Nier)$/.test(s.EnvAlias)) continue; // cans come from CanTable
  if (!isBox && /^Env_Corpse_/.test(s.EnvAlias)) continue; // skill points only; memory sticks come from the album
  const m = markerFor(s);
  const seen = new Set(m.items.map((i) => i.alias));
  for (const it of notable) {
    if (seen.has(it.alias)) continue;
    seen.add(it.alias);
    const cat = itemCat(it.alias);
    m.cats.add(cat);
    const i = items.get(it.alias);
    m.items.push({ alias: it.alias, cat, unique: UNIQUE.has(cat) && it.direct, equip: i && i.EquipmentAlias !== 'None' ? i.EquipmentAlias : '', name: itemName(it.alias), name_en: itemNameEn(it.alias) });
  }
  if (isBox) {
    m.cats.add(CHEST_RE.test(s.EnvAlias) ? 'chest' : 'box');
    m.states.add('Open');
  } else {
    // A switch that grants items in some state (Env_EnvState_*Phase). Two kinds:
    //   * started by a level sequence (a TagEventList with E_Seq_*): the player can do it on the
    //     spot. The Christmas target drones in Xion fly in when you get close (Off -> A) and drop
    //     their present when shot (-> B). Off only means "not started yet": available, and the
    //     reward states count as collected.
    //   * everything else: epilogue NPCs and request rewards (no event lists), sub-quest 039 drones
    //     in WasteLandB (started by E_EnvC_*, quest objects per the Korean Description). While it
    //     is Off the reward is not available, so the mod counts it as unavailable (m.reward).
    let world = false; // started by a level sequence
    for (let n = 1; n <= 10; n++) if (/E_Seq_/.test(s[`TagEventList${n}`] || '')) world = true;
    if (world) {
      for (let n = 1; n <= 10; n++) {
        const tag = s[`RewardTagName${n}`];
        if (tag && tag !== 'None' && s[`State_RewardGroup${n}`] !== 'None') m.states.add(tag);
      }
    } else {
      m.reward = true;
    }
  }
}

// 5. Loose pickups of gear, exospines and cores that the game saves.
let nPickups = 0;
for (const e of events) {
  if (!/_Save$/.test(e.SaveType)) continue;
  const cat = itemCat(e.SpawnItemAlias);
  if (!cat || !/^(gear|exospine|weaponcore|bodycore|betacore|dronecore|tumblercore)$/.test(cat)) continue;
  if (isTest(e.Zone) || isTest(e._row)) continue;
  const p = placed.get(e.SpawnPointName);
  const id = e.SpawnPointName !== 'None' ? e.SpawnPointName : e._row;
  if (markers.has(id)) continue;
  markers.set(id, {
    id, world: zoneWorld.get(e.Zone) || (e.World !== 'None' ? e.World : null), env: 'Pickup', x: p ? Math.round(p.x) : null, y: p ? Math.round(p.y) : null, z: p ? Math.round(p.z) : null,
    init: '', cats: new Set([cat]), states: new Set(), records: [], names: new Set([id]), pickup: e.SpawnItemAlias,
    items: [{ alias: e.SpawnItemAlias, cat, unique: UNIQUE.has(cat), name: itemName(e.SpawnItemAlias), name_en: itemNameEn(e.SpawnItemAlias) }],
  });
  nPickups++;
}

// 5b. Item spawn points placed in the levels (ItemSpawnTable: row = spawn point name, e.g.
//     WLA_30_E_ItemS_015). Most are materials and ammo; the notable ones are drone modules on the
//     ground. The save keeps them in ZoneEventItemStorageList (EventSpawnAlias + bGetStorage).
for (const r of T('ItemSpawnTable')) {
  const cat = itemCat(r.ItemAlias);
  if (!cat || !/^(gear|exospine|weaponcore|bodycore|betacore|dronecore|tumblercore)$/.test(cat)) continue;
  if (isTest(r._row) || markers.has(r._row)) continue;
  const zone = 'Zone_' + r._row.replace(/_E_ItemS_\d+$/, '');
  const p = placed.get(r._row);
  markers.set(r._row, {
    id: r._row, world: zoneWorld.get(zone) || null, env: 'Pickup', x: p ? Math.round(p.x) : null, y: p ? Math.round(p.y) : null, z: p ? Math.round(p.z) : null,
    init: '', cats: new Set([cat]), states: new Set(), records: [], names: new Set([r._row]), pickup: r.ItemAlias,
    items: [{ alias: r.ItemAlias, cat, unique: UNIQUE.has(cat), name: itemName(r.ItemAlias), name_en: itemNameEn(r.ItemAlias) }],
  });
  nPickups++;
}

// 6. Enemy drops (EventSpawnTable + CharacterTable): treasure drones that carry a drone module, a
//    tumbler module or a record, and bosses/elites that drop a weapon core (and gear). The reward group is the
//    spawn's own (RewardGroup) or else each character's (RewardGroupAlias). Only guaranteed drops
//    count (DropType All all the way down). ResetZone spawns come back after a zone reset, so they
//    are farmable, not collectibles; demo and test worlds are skipped.
//    Done: the save's ZoneNpcStorageList says the spawn is dead (LifeState 5, m.npcs). Spawns the game
//    does not save (SaveType None: one-off bosses) use the Kill_Character_<alias> achievement instead
//    (m.ach), and records also use their album achievement.
const evSpawns = T('EventSpawnTable');
const chars = new Map(T('CharacterTable').map((c) => [c._row, c]));
const albumByItem = new Map();
for (const a of album) {
  const x = /^Ach_Album_Unlock_(.+)$/.exec(a.AchievementUnlocked || '');
  if (x) albumByItem.set(x[1], a);
}
function guaranteedItems(g, depth = 0, seen = new Set()) {
  if (!g || g === 'None' || depth > 4 || seen.has(g)) return [];
  seen.add(g);
  const outItems = [];
  for (const r of groupRows.get(g) || []) {
    if (!/All/.test(r.DropType)) continue;
    if (r.ItemAlias && r.ItemAlias !== 'None') outItems.push(r.ItemAlias);
    else if (r.GroupAlias && r.GroupAlias !== 'None') outItems.push(...guaranteedItems(r.GroupAlias, depth + 1, seen));
  }
  return outItems;
}
const charList = (s) => [...(s.CharacterAlias || '').matchAll(/"([^"]+)"/g)].map((x) => x[1]);
const ENEMY_SKIP_WORLDS = new Set([...SKIP_WORLDS, 'MatrixEleven_Demo']);
const ENEMY_MERGE = 15000; // the same boss placed twice close by (story and rematch) is one marker
let nEnemies = 0;
const enemyByKey = new Map(); // world|characters|items -> [markers]
for (const s of evSpawns) {
  if (isTest(s.Zone) || isTest(s._row) || /ResetZone/.test(s.SaveType)) continue;
  const world = zoneWorld.get(s.Zone);
  if (!world || ENEMY_SKIP_WORLDS.has(world)) continue;
  const cs = charList(s);
  const groups = s.RewardGroup !== 'None' ? [s.RewardGroup] : cs.map((c) => chars.get(c)?.RewardGroupAlias).filter((g) => g && g !== 'None');
  const got = [...new Set(groups.flatMap((g) => guaranteedItems(g)))];
  const recs = got.filter((a) => albumByItem.has(a));
  const notable = got.filter((a) => /^(weaponcore|dronecore|tumblercore|gear)$/.test(itemCat(a) || ''));
  if (!recs.length && !notable.length) continue;
  const p = placed.get(s.SpawnPointName);
  const saved = /_Save/.test(s.SaveType);
  const kill = saved ? '' : cs.map((c) => `Kill_Character_${c}`).find((a) => ach.has(a)) || '';
  if (!saved && !kill) { console.warn('enemy without a way to tell it was beaten:', s._row, cs.join('+')); continue; }
  const key = [world, cs.join('+'), got.slice().sort().join('+')].join('|');
  // Only a boss or elite is the same fight twice; two treasure drones close by are two drops.
  const ch = chars.get(cs[0]);
  const boss = cs.length === 1 && /^(Boss|Elite)/.test(ch?.Rank || '');
  const near = boss && (enemyByKey.get(key) || []).find((m) => p && m.x !== null && Math.hypot(m.x - p.x, m.y - p.y) < ENEMY_MERGE);
  if (near) {
    near.npcs.push(+s.ID);
    near.names.add(s.SpawnPointName);
    // The arena fight (EventOnDead opens the way) is where the boss really is.
    if (s.EventOnDead && p) { near.x = Math.round(p.x); near.y = Math.round(p.y); near.z = Math.round(p.z); }
    continue;
  }
  const id = s.SpawnPointName;
  if (markers.has(id)) continue;
  const m = {
    id, world, env: 'Enemy', x: p ? Math.round(p.x) : null, y: p ? Math.round(p.y) : null, z: p ? Math.round(p.z) : null,
    init: '', cats: new Set(), states: new Set(), records: [], names: new Set([id]), items: [],
    npcs: saved ? [+s.ID] : [], ach: kill,
    // Treasure drones have no name in the game; "drone" tells the player who carries the item.
    enemy: (ch && str('CharacterStringTable', ch.Name)) || (/^N_\w*Drone/.test(cs[0]) ? 'drone' : ''),
    enemy_en: (ch && strEn('CharacterStringTable', ch.Name)) || '',
  };
  for (const a of recs) {
    const al = albumByItem.get(a);
    const kind = recordKind[al.AlbumType.replace('ESBAlbumType_', '')] || 'document';
    m.cats.add(kind);
    m.records.push({ kind, ach: al.AchievementUnlocked, title: str('StringTable_Records', al.Name), title_en: strEn('StringTable_Records', al.Name) });
  }
  m.records.sort((a, b) => KIND_RANK[a.kind] - KIND_RANK[b.kind]);
  for (const a of notable) {
    const cat = itemCat(a);
    m.cats.add(cat);
    // Every boss/elite that drops gear also drops a weapon core, which names the marker; the gear
    // only joins m.cats (collect_markers.json, for comparisons) and needs no name of its own.
    if (cat === 'gear' && notable.some((b) => itemCat(b) !== 'gear')) continue;
    m.items.push({ alias: a, cat, unique: false, name: itemName(a), name_en: itemNameEn(a) });
  }
  markers.set(id, m);
  if (!enemyByKey.has(key)) enemyByKey.set(key, []);
  enemyByKey.get(key).push(m);
  nEnemies++;
}

// 7. Photo challenges. Each PhotoChallenge_<Set>_<n> achievement completes when a decal object
//    (Env_PhotoChallengeDecal, a ZoneEnvSpawnAlias) is photographed; PhotoChallenge_<Set>_Acquire is
//    accepting the request that starts the set. The album entry PhotoChallenge_<Set>_<nn> has the title.
let nPhotos = 0;
const photoAlbum = new Map(album.filter((a) => /PhotoChallenge/.test(a.AlbumType)).map((a) => [a._row, a]));
for (const a of ach.values()) {
  const x = /^PhotoChallenge_(\w+?)_(\d+|Complete)$/.exec(a._row);
  if (!x || !/Complete/.test(a.EventType) || !/ZoneEnvSpawnAlias/.test(a.ParamType1)) continue;
  const id = a.ParamValue1;
  if (isTest(id) || markers.has(id)) continue;
  const al = photoAlbum.get(`PhotoChallenge_${x[1]}_${x[2] === 'Complete' ? '01' : x[2].padStart(2, '0')}`);
  const p = placed.get(id);
  const need = `PhotoChallenge_${x[1]}_Acquire`;
  markers.set(id, {
    id, world: zoneWorld.get('Zone_' + id.replace(/_EnvS_\d+$/, '')) || null, env: 'Photo', x: p ? Math.round(p.x) : null, y: p ? Math.round(p.y) : null, z: p ? Math.round(p.z) : null,
    init: '', cats: new Set(['photo']), states: new Set(), records: [], names: new Set([id]), ach: a._row, need: ach.has(need) ? need : '',
    items: [{ alias: '', cat: 'photo', unique: false, name: al ? str('StringTable_Records', al.Name) : '', name_en: al ? strEn('StringTable_Records', al.Name) : '' }],
  });
  nPhotos++;
}

// Final category and the list the mod gets.
const list = [];
const dropped = { noWorld: 0, noPos: 0 };
for (const m of markers.values()) {
  if (!m.world || SKIP_WORLDS.has(m.world)) { dropped.noWorld++; continue; }
  m.cat = RANK.find((c) => m.cats.has(c)) || 'box';
  // Items that decide "done" and the label: only those of the marker's category (a gear box that
  // also drops random cores is a gear box).
  m.items = m.items.filter((i) => i.cat === m.cat || (m.cat === 'can' && i.cat === 'can'));
  if (!m.x) dropped.noPos++;
  list.push(m);
}
list.sort((a, b) => a.world.localeCompare(b.world) || a.cat.localeCompare(b.cat) || a.id.localeCompare(b.id));

const worldPaths = worlds.map((w) => [w.UMapPath.replace(/\..*$/, ''), w._row]);
const L = (s) => JSON.stringify(s ?? '');
const luaItems = (m) => m.items.map((i) => `{ alias = ${L(i.alias)}, unique = ${i.unique ? 'true' : 'false'}, equip = ${L(i.equip || '')}, name = ${L(i.name)}${i.name_en && i.name_en !== i.name ? `, name_en = ${L(i.name_en)}` : ''} }`).join(', ');
const lua = [
  "-- Generated by tools/build-collect-db.js from the game's own tables. Do not edit by hand.",
  '-- cat: categoria; ach: conquista que marca como pego; states: estados do objeto que contam como pego;',
  '-- init: estado inicial do objeto; names: outros nomes do mesmo objeto (save e ganchos);',
  '-- items: itens que decidem o nome e, se unique, contam como pego quando você já tem todos.',
  '-- pickup: item solto no chão; nier: lata NieR (só o estado diz se foi pega);',
  '-- vending: mostra a máquina enquanto a lata ainda não foi coletada;',
  '-- reward: recompensa de uma ação em outro lugar (drone, NPC): desligada = indisponível.',
  '-- npcs: spawns de inimigo (EventSpawnId) que carregam o item: morto no save (LifeState 5) = pego;',
  '-- ach: conquista que marca como pego (Kill_Character_* de um chefe que o save não guarda, foto tirada);',
  '-- need: conquista sem a qual não dá para pegar ainda (pedido aceito): indisponível; enemy: nome do inimigo.',
  'return {',
  '  worlds = {',
  ...worldPaths.map(([p, a]) => `    [${L(p)}] = ${L(a)},`),
  '  },',
  '  markers = {',
  ...list.map((m) => `    { id = ${L(m.id)}, world = ${L(m.world)}, cat = ${L(m.cat)}, x = ${m.x ?? 'nil'}, y = ${m.y ?? 'nil'}, z = ${m.z ?? 'nil'}, init = ${L(m.init)}`
    + (m.records.length ? `, records = { ${m.records.map((r) => `{ kind = ${L(r.kind)}, ach = ${L(r.ach)}, title = ${L(r.title)}${r.title_en && r.title_en !== r.title ? `, title_en = ${L(r.title_en)}` : ''} }`).join(', ')} }` : '')
    + (m.states.size ? `, states = { ${[...m.states].map(L).join(', ')} }` : '')
    + (m.names.size > 1 ? `, names = { ${[...m.names].filter((n) => n !== m.id).map(L).join(', ')} }` : '')
    + (m.pickup ? `, pickup = ${L(m.pickup)}` : '')
    + (m.nier ? ', nier = true' : '')
    + (m.vending ? ', vending = true' : '')
    + (m.reward && !m.records.length ? ', reward = true' : '')
    + (m.npcs && m.npcs.length ? `, npcs = { ${m.npcs.join(', ')} }` : '')
    + (m.ach ? `, ach = ${L(m.ach)}` : '')
    + (m.need ? `, need = ${L(m.need)}` : '')
    + (m.enemy ? `, enemy = ${L(m.enemy)}` : '')
    + (m.enemy_en && m.enemy_en !== m.enemy ? `, enemy_en = ${L(m.enemy_en)}` : '')
    + `, items = { ${luaItems(m)} } },`),
  '  },',
  '}',
  '',
].join('\n');
fs.writeFileSync(path.join(ROOT, 'CollectiblePins', 'scripts', 'collect_db.lua'), lua);
fs.writeFileSync(path.join(ROOT, 'data', 'collect_markers.json'), JSON.stringify(list.map((m) => ({ ...m, cats: [...m.cats], states: [...m.states], names: [...m.names] })), null, 1));
// All keys, not only the missing ones: names_collect.lua reads each in two languages (~0.1 s).
fs.writeFileSync(path.join(ROOT, 'data', 'name_keys.tsv'), [...usedKeys].map(([k, t]) => `${t}\t${k}`).join('\n') + '\n');

const perCat = {};
const perWorld = {};
for (const m of list) {
  perCat[m.cat] = (perCat[m.cat] || 0) + 1;
  perWorld[m.world] = perWorld[m.world] || {};
  perWorld[m.world][m.cat] = (perWorld[m.world][m.cat] || 0) + 1;
}
console.log('markers:', list.length, 'records', nRecords, 'cans', nCans, 'pickups', nPickups, 'enemies', nEnemies, 'photos', nPhotos, dropped);
console.log(perCat);
for (const [w, c] of Object.entries(perWorld)) console.log(' ', w.padEnd(22), JSON.stringify(c));
console.log('name keys still needed:', needKeys.size);
console.log('names without English text (run devcmds/names_collect.lua again):', missingEn);
