// Map code addresses in SB-Win64-Shipping.exe to UFunction native thunks (execXxx), using
// the {const char* name, FNativeFuncPtr ptr} tables UE4 compiles into every module.
// Usage: node natives.js <exe> <rva-hex> [<rva-hex> ...]
const fs = require('fs');
const buf = fs.readFileSync(process.argv[2]);
const peOff = buf.readUInt32LE(0x3c);
const nSec = buf.readUInt16LE(peOff + 6);
const optSize = buf.readUInt16LE(peOff + 20);
const imageBase = buf.readBigUInt64LE(peOff + 24 + 24);
const secs = [];
for (let i = 0; i < nSec; i++) {
  const o = peOff + 24 + optSize + i * 40;
  secs.push({
    name: buf.toString('ascii', o, o + 8).replace(/\0+$/, ''),
    vsize: buf.readUInt32LE(o + 8), va: buf.readUInt32LE(o + 12),
    rawSize: buf.readUInt32LE(o + 16), raw: buf.readUInt32LE(o + 20), flags: buf.readUInt32LE(o + 36),
  });
}
const isCode = (s) => (s.flags & 0x20) !== 0;
const secOfRva = (rva) => secs.find((s) => rva >= s.va && rva < s.va + Math.max(s.vsize, s.rawSize));
const rvaToOff = (rva) => { const s = secOfRva(rva); return s && rva - s.va < s.rawSize ? s.raw + (rva - s.va) : -1; };
console.error('sections:', secs.map((s) => `${s.name}@${s.va.toString(16)}${isCode(s) ? '(x)' : ''}`).join(' '));

function cstr(rva) {
  const off = rvaToOff(rva);
  if (off < 0) return null;
  let e = off;
  while (e < buf.length && buf[e] !== 0 && e - off < 80) e++;
  if (buf[e] !== 0) return null;
  const s = buf.toString('latin1', off, e);
  return /^[A-Za-z_][A-Za-z0-9_]{2,79}$/.test(s) ? s : null;
}

const pairs = [];
for (const s of secs) {
  if (isCode(s)) continue;
  for (let off = s.raw; off + 16 <= s.raw + s.rawSize; off += 8) {
    const a = buf.readBigUInt64LE(off), b = buf.readBigUInt64LE(off + 8);
    if (a < imageBase || b < imageBase) continue;
    const ra = Number(a - imageBase), rb = Number(b - imageBase);
    const sb = secOfRva(rb);
    if (!sb || !isCode(sb)) continue;
    const sa = secOfRva(ra);
    if (!sa || isCode(sa)) continue;
    const name = cstr(ra);
    if (name) pairs.push({ name, rva: rb, at: s.va + (off - s.raw) });
  }
}
// Group consecutive pairs into tables so we can name the owning class by neighbours.
pairs.sort((x, y) => x.rva - y.rva);
console.error(`native pairs: ${pairs.length}`);

for (const h of process.argv.slice(3)) {
  const rva = parseInt(h, 16);
  let lo = 0, hi = pairs.length - 1, best = -1;
  while (lo <= hi) { const m = (lo + hi) >> 1; if (pairs[m].rva <= rva) { best = m; lo = m + 1; } else hi = m - 1; }
  if (best < 0) { console.log(`${h}: (before first thunk)`); continue; }
  const p = pairs[best], next = pairs[best + 1];
  // Neighbours in the same table (by table address) hint at the class.
  const sameTable = pairs.filter((q) => Math.abs(q.at - p.at) <= 16 * 6).map((q) => q.name).slice(0, 8);
  console.log(`${h}: ${p.name} +0x${(rva - p.rva).toString(16)} (thunk ${p.rva.toString(16)}, next ${next ? next.name + '@' + next.rva.toString(16) : '-'}) table: ${sameTable.join(',')}`);
}
