// Offline check of the tracker's done/blocked rules: applies them to data/collect_markers.json with
// a state file from tools/debug/savestate.js (or the mod's out/collected.txt), and prints counts
// per world and category. Use it to sanity-check rule changes before testing in game.
// Usage: node tools/analysis/donecheck.js <state.txt> [world] [--list]
const fs = require('fs');
const path = require('path');
const ROOT = path.join(__dirname, '..', '..');
const markers = JSON.parse(fs.readFileSync(path.join(ROOT, 'data', 'collect_markers.json'), 'utf8'));
const [stateFile, worldFilter] = process.argv.slice(2).filter((a) => !a.startsWith('--'));
const list = process.argv.includes('--list');

const items = new Set(), ach = new Set(), opened = new Set(), disabled = new Set(), state = new Map();
for (const l of fs.readFileSync(stateFile, 'utf8').split(/\r?\n/)) {
  const [k, a, b] = l.split(' ');
  if (k === 'I') items.add(a); else if (k === 'A') ach.add(a); else if (k === 'E') opened.add(a);
  else if (k === 'D') disabled.add(a); else if (k === 'S') state.set(a, b);
}

// Same rules as tracker.lua (keep them in sync).
function why(m) {
  const recs = m.records || [];
  if (recs.length && recs.every((r) => ach.has(r.ach))) return 'records';
  if (opened.has(m.id)) return 'opened';
  const st = state.get(m.id);
  if (st && (m.states || []).includes(st)) return 'state';
  const uniq = (m.items || []).filter((i) => i.unique);
  if (uniq.length && uniq.every((i) => items.has(i.alias) || (i.equip && i.equip !== 'None' && items.has(i.equip)))) return 'items';
  return null;
}
function blocked(m) {
  if (m.vending) return null;
  if (disabled.has(m.id)) return 'disabled';
  if (state.get(m.id) === 'Off' && (m.init !== 'Off' || m.reward)) return 'off';
  return null;
}

const rows = {};
const detail = [];
for (const m of markers) {
  if (worldFilter && m.world !== worldFilter) continue;
  const key = `${m.world}\t${m.cat}`;
  const r = rows[key] || (rows[key] = { total: 0, done: 0, blocked: 0, open: 0, disabledOpen: 0, noState: 0, why: {} });
  r.total++;
  const w = why(m);
  if (w) { r.done++; r.why[w] = (r.why[w] || 0) + 1; }
  else if (blocked(m)) r.blocked++;
  else { r.open++; if (disabled.has(m.id)) r.disabledOpen++; if (!state.has(m.id)) r.noState++; }
  if (list) detail.push([m.world, m.cat, m.id, w || (blocked(m) ? 'BLOCKED' : 'open'), state.get(m.id) || '-', disabled.has(m.id) ? 'D' : '', m.init, (m.records || []).map((x) => x.title).join('; ') || (m.items || []).map((x) => x.name).join('; ')].join('\t'));
}
console.log('world\tcat\ttotal\tdone\tblocked\topen\topen+Disable\topen,no state\tdone by');
for (const [k, r] of Object.entries(rows).sort()) {
  console.log(`${k}\t${r.total}\t${r.done}\t${r.blocked}\t${r.open}\t${r.disabledOpen}\t${r.noState}\t${JSON.stringify(r.why)}`);
}
if (list) console.log('\n' + detail.join('\n'));
