// Reads FString tokens from a GVAS save and prints, per env storage entry, alias / state tag / dropped flag.
const fs = require('fs');
const b = fs.readFileSync(process.argv[2]);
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
const out = [];
let cur = null, pending = null;
for (let k = 0; k < toks.length; k++) {
  const t = toks[k];
  if (t.s === "EnvAlias" && toks[k + 1] && toks[k + 1].s === "NameProperty") { cur = { alias: toks[k + 2].s, state: pending }; pending = null; out.push(cur); }
  else if (t.s === "EnvStateSlotTag" && toks[k + 1].s === "NameProperty") pending = toks[k + 2].s;
  else if (cur && t.s === 'bDropedReward' && toks[k + 1].s === 'BoolProperty') { const v = b[toks[k + 1].end + 8]; if (v) cur.dropped = true; }
}
for (const e of out) console.log(`${e.alias}\t${e.state || ''}\t${e.dropped ? 1 : 0}`);
