// Minimal minidump reader: exception code/address, the module it falls in, and a heuristic
// stack (values on the faulting thread's stack that point into loaded modules).
// Usage: node dmp.js <file.dmp> [maxFrames]
const fs = require('fs');
const buf = fs.readFileSync(process.argv[2]);
const maxFrames = +(process.argv[3] || 40);
const u32 = (o) => buf.readUInt32LE(o);
const u64 = (o) => buf.readBigUInt64LE(o);

if (buf.toString('ascii', 0, 4) !== 'MDMP') throw new Error('not a minidump');
const nStreams = u32(8), dirRva = u32(12);
const streams = {};
for (let i = 0; i < nStreams; i++) {
  const o = dirRva + i * 12;
  streams[u32(o)] = { size: u32(o + 4), rva: u32(o + 8) };
}

function mdString(rva) {
  const len = u32(rva);
  return buf.toString('utf16le', rva + 4, rva + 4 + len);
}

// Modules (stream 4)
const mods = [];
{
  const s = streams[4]; const n = u32(s.rva);
  for (let i = 0; i < n; i++) {
    const o = s.rva + 4 + i * 108;
    const base = u64(o), size = u32(o + 8), name = mdString(u32(o + 20));
    mods.push({ base, end: base + BigInt(size), name: name.split('\\').pop() });
  }
}
const modOf = (a) => mods.find((m) => a >= m.base && a < m.end);
const fmt = (a) => { const m = modOf(a); return m ? `${m.name}+0x${(a - m.base).toString(16)}` : `0x${a.toString(16)}`; };

// Exception (stream 6)
const ex = streams[6];
const tid = u32(ex.rva);
const rec = ex.rva + 8;
const code = u32(rec), addr = u64(rec + 16), nParams = u32(rec + 24);
const params = []; for (let i = 0; i < nParams; i++) params.push(u64(rec + 32 + i * 8));
const ctxRva = u32(ex.rva + 8 + 152 + 4);
console.log(`thread ${tid} code 0x${code.toString(16)} at ${fmt(addr)} params ${params.map((p) => '0x' + p.toString(16)).join(' ')}`);
// CONTEXT (x64): Rsp at 0x98, Rip at 0xF8
const rsp = u64(ctxRva + 0x98), rip = u64(ctxRva + 0xF8);
console.log(`context rip ${fmt(rip)} rsp 0x${rsp.toString(16)}`);

// Threads (stream 3): find the faulting one's stack memory
const memRanges = [];
{
  const s = streams[3]; const n = u32(s.rva);
  for (let i = 0; i < n; i++) {
    const o = s.rva + 4 + i * 48;
    const id = u32(o), stackStart = u64(o + 24), dsz = u32(o + 32), drva = u32(o + 36);
    if (id === tid) memRanges.push({ start: stackStart, size: dsz, rva: drva });
  }
}
let frames = 0;
for (const r of memRanges) {
  const from = rsp > r.start ? Number(rsp - r.start) : 0;
  for (let off = from; off + 8 <= r.size && frames < maxFrames; off += 8) {
    const v = u64(r.rva + off);
    const m = modOf(v);
    if (m && !/\.(dat|mui)$/i.test(m.name)) { console.log(`  [rsp+0x${(off - from).toString(16)}] ${fmt(v)}`); frames++; }
  }
}
console.log('modules of interest:');
for (const m of mods) if (/ue4ss|lua|SB-Win64|dwmapi|xinput|dxgi/i.test(m.name)) console.log(`  ${m.name} 0x${m.base.toString(16)}-0x${m.end.toString(16)}`);
