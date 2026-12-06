// Reads a COPY of a GVAS save and prints the collected state in the same line format the mod
// persists in out/collected.txt (see tracker.lua):
//   I <item>        inventory item, or a completed Acquire_Item_<item> achievement
//   A <achievement> completed Ach_Album_Unlock_* achievement
//   S <env> <state> current object state (EnvStateSlotTag)
//   E <env>         a reward was dropped (bDropedReward in StateInfoList)
//   D <env>         EnvActivate == ESBObject_Disable
//   P <env> x y z   ActorLocation, when the state is not Off and the location is not (0,0,0)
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
let env = null, pendingState = null, pendingActivate = null, pendingLoc = null;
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
    ach = null;
  } else if (t.s === 'ItemAlias' && (n.s === 'NameProperty' || n.s === 'StrProperty')) {
    const a = toks[k + 2].s;
    if (a && a !== 'None') { lines.add(`I ${a}`); stats.inv++; }
  } else if (t.s === 'EnvStateSlotTag' && n.s === 'NameProperty') {
    pendingState = toks[k + 2].s;
  } else if (t.s === 'EnvActivate' && (n.s === 'ByteProperty' || n.s === 'EnumProperty')) {
    // ByteProperty with enum type ESBObjectState: name, type, enum name, value.
    pendingActivate = toks[k + 3] ? toks[k + 3].s : null;
  } else if (t.s === 'ActorLocation' && n.s === 'StructProperty' && toks[k + 2] && toks[k + 2].s === 'Vector') {
    const p = toks[k + 2].end + 16 + 1;
    pendingLoc = [b.readFloatLE(p), b.readFloatLE(p + 4), b.readFloatLE(p + 8)];
  } else if (t.s === 'EnvAlias' && n.s === 'NameProperty') {
    // In the file EnvStateSlotTag/EnvActivate/ActorLocation may come before EnvAlias: attach the
    // pending values to this entry (savescan.js does the same for the state).
    env = toks[k + 2].s; stats.env++;
    const st = pendingState || '';
    stats.states[st] = (stats.states[st] || 0) + 1;
    if (st) lines.add(`S ${env} ${st}`);
    if (pendingActivate) {
      stats.activate[pendingActivate] = (stats.activate[pendingActivate] || 0) + 1;
      if (pendingActivate === 'ESBObject_Disable') lines.add(`D ${env}`);
    }
    if (pendingLoc && st !== 'Off' && (pendingLoc[0] || pendingLoc[1] || pendingLoc[2])) {
      lines.add(`P ${env} ${pendingLoc.map((v) => v.toFixed(0)).join(' ')}`);
    }
    pendingState = pendingActivate = pendingLoc = null;
  } else if (t.s === 'bDropedReward' && n.s === 'BoolProperty' && env) {
    if (boolAt(n)) lines.add(`E ${env}`);
  }
}
process.stdout.write([...lines].sort().join('\n') + '\n');
const top = (o) => Object.entries(o).sort((a, c) => c[1] - a[1]).slice(0, 12).map(([k, v]) => `${k || '(none)'}=${v}`).join(' ');
console.error(`achievements ${stats.ach} (completed ${stats.achDone}, album ${stats.album}, Acquire_Item not completed ${stats.acqPending})`);
console.error(`inventory items ${stats.inv}, env entries ${stats.env}`);
console.error(`EnvActivate: ${top(stats.activate)}`);
console.error(`states: ${top(stats.states)}`);
