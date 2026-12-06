// Reads a COPY of a GVAS save and prints the collected state in the same line format the mod
// persists in out/collected.txt (see tracker.lua):
//   I <item>        inventory item, or a completed Acquire_Item_<item> achievement
//   A <achievement> completed Ach_Album_Unlock_* achievement
//   S <env> <state> current object state (EnvStateSlotTag)
//   E <env>         a reward was dropped (bDropedReward in StateInfoList)
//   D <env>         EnvActivate == ESBObject_Disable
//   V 2             cache version with ActorLocation associated to its own entry
//   P <env> x y z   ActorLocation, when the state is not Off and the location is not (0,0,0)
//   A Kill_Character_<alias> / PhotoChallenge_<set>_<n>  other completed achievements the mod uses
//   N <EventSpawnId> <LifeState>  enemy spawn in ZoneNpcStorageList (1 alive, 5 dead)
//   G <spawn point>  loose item already picked up (ZoneEventItemStorageList: bGetStorage)
// Stats go to stderr. Never run it on the original save: copy it first (DEV-WORKFLOW).
// Usage: node tools/debug/savestate.js copy.sav > state.txt
const fs = require('fs');
const b = fs.readFileSync(process.argv[2]);

// FString tokens (same heuristic as savescan.js).
const toks = [];
for (let i = 0; i + 4 < b.length; i++) {
  const L = b.readInt32LE(i);
  if (L < 2 || L > 300 || i + 4 + L > b.length) continue;
  if (b[i + 4 + L - 1] !== 0) continue;
  let ok = true;
  for (let j = i + 4; j < i + 4 + L - 1; j++) { const c = b[j]; if (c < 32 || c > 126) { ok = false; break; } }
  if (!ok) continue;
  toks.push({ o: i, s: b.toString('latin1', i + 4, i + 4 + L - 1), end: i + 4 + L });
  i += 3 + L;
}

const lines = new Set();
const stats = { ach: 0, achDone: 0, acqPending: 0, album: 0, inv: 0, env: 0, activate: {}, states: {} };
let ach = null;                 // current achievement entry
const envs = new Map();
let env = null, pendingState = null, pendingActivate = null;
const npcs = new Map();         // EventSpawnId -> LifeState (dead wins over duplicates)
let npc = null;
let itemSpawn = null;           // current ZoneEventItemStorage entry (EventSpawnAlias)
let gotCount = 0;
function finishEnv() {
  if (!env) return;
  const old = envs.get(env.alias);
  if (old?.real && !env.real) {
    old.dropped ||= env.dropped;
  } else {
    env.dropped ||= old?.dropped ?? false;
    envs.set(env.alias, env);
  }
  env = null;
}
const boolAt = (t) => b[t.end + 8];
for (let k = 0; k < toks.length; k++) {
  const t = toks[k], n = toks[k + 1];
  if (!n) break;
  if (t.s === 'AchievementAlias' && (n.s === 'StrProperty' || n.s === 'NameProperty')) {
    ach = { alias: toks[k + 2].s }; stats.ach++;
  } else if (t.s === 'bCompleted' && n.s === 'BoolProperty' && ach) {
    const done = boolAt(n) !== 0;
    const item = ach.alias.match(/^Acquire_Item_(.+)$/);
    if (done) stats.achDone++;
    if (item) { if (done) lines.add(`I ${item[1]}`); else stats.acqPending++; }
    if (done && ach.alias.startsWith('Ach_Album_Unlock_')) { lines.add(`A ${ach.alias}`); stats.album++; }
    if (done && /^(Kill_Character_|PhotoChallenge_)/.test(ach.alias)) lines.add(`A ${ach.alias}`);
    ach = null;
  } else if (t.s === 'ItemAlias' && (n.s === 'NameProperty' || n.s === 'StrProperty')) {
    const a = toks[k + 2].s;
    if (a && a !== 'None') { lines.add(`I ${a}`); stats.inv++; }
  } else if (t.s === 'EnvStateSlotTag' && n.s === 'NameProperty') {
    finishEnv();
    pendingState = toks[k + 2].s;
  } else if (t.s === 'EnvActivate' && (n.s === 'ByteProperty' || n.s === 'EnumProperty')) {
    // ByteProperty with enum type ESBObjectState: name, type, enum name, value.
    pendingActivate = toks[k + 3] ? toks[k + 3].s : null;
  } else if (t.s === 'EnvAlias' && n.s === 'NameProperty') {
    finishEnv();
    const state = pendingState || '';
    env = { alias: toks[k + 2].s, state, act: pendingActivate, dropped: false, real: false };
    stats.env++;
    stats.states[state] = (stats.states[state] || 0) + 1;
    if (env.act) stats.activate[env.act] = (stats.activate[env.act] || 0) + 1;
    pendingState = pendingActivate = null;
  } else if (t.s === 'EventSpawnAlias' && n.s === 'NameProperty') {
    finishEnv();
    itemSpawn = toks[k + 2].s; npc = null;
  } else if (t.s === 'bGetStorage' && n.s === 'BoolProperty' && itemSpawn) {
    if (boolAt(n) && !lines.has(`G ${itemSpawn}`)) { lines.add(`G ${itemSpawn}`); gotCount++; }
    itemSpawn = null;
  } else if (t.s === 'EventSpawnId' && n.s === 'IntProperty') {
    finishEnv();
    npc = b.readInt32LE(n.end + 9); itemSpawn = null;
  } else if (t.s === 'LifeState' && n.s === 'IntProperty' && npc !== null) {
    const life = b.readInt32LE(n.end + 9);
    if (!npcs.has(npc) || life === 5) npcs.set(npc, life);
    npc = null;
  } else if (t.s === 'bDropedReward' && n.s === 'BoolProperty' && env) {
    if (boolAt(n)) env.dropped = true;
  } else if (t.s === 'ActorLocation' && n.s === 'StructProperty' && env) {
    // ActorLocation follows this entry's EnvAlias and StateInfoList.
    if (toks[k + 2]?.s === 'Vector') {
      const p = toks[k + 2].end + 16 + 1;
      const loc = [b.readFloatLE(p), b.readFloatLE(p + 4), b.readFloatLE(p + 8)];
      env.real = loc.some((value) => value !== 0);
      if (env.real && env.state !== 'Off') env.loc = loc;
    }
    finishEnv();
  }
}
finishEnv();
for (const [alias, fact] of envs) {
  if (fact.state) lines.add(`S ${alias} ${fact.state}`);
  if (fact.act === 'ESBObject_Disable') lines.add(`D ${alias}`);
  if (fact.dropped) lines.add(`E ${alias}`);
  if (fact.loc) lines.add(`P ${alias} ${fact.loc.map((v) => v.toFixed(0)).join(' ')}`);
}
for (const [id, life] of npcs) lines.add(`N ${id} ${life}`);
process.stdout.write('V 2\n' + [...lines].sort().join('\n') + '\n');
const top = (o) => Object.entries(o).sort((a, c) => c[1] - a[1]).slice(0, 12).map(([k, v]) => `${k || '(none)'}=${v}`).join(' ');
console.error(`achievements ${stats.ach} (completed ${stats.achDone}, album ${stats.album}, Acquire_Item not completed ${stats.acqPending})`);
console.error(`inventory items ${stats.inv}, env entries ${stats.env}, picked loose items ${gotCount}, enemy spawns ${npcs.size} (dead ${[...npcs.values()].filter((v) => v === 5).length})`);
console.error(`EnvActivate: ${top(stats.activate)}`);
console.error(`states: ${top(stats.states)}`);
