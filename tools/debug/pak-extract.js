// Extracts files from a legacy v11 .pak by path substring, when stored uncompressed or with zlib.
// Usage: node pak-extract.js <file.pak> <outDir> <substring>...
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const [, , pakFile, outDir, ...wanted] = process.argv;

function readFString(buf, o) {
  const len = buf.readInt32LE(o); o += 4;
  if (len === 0) return { s: '', o };
  if (len > 0) return { s: buf.toString('latin1', o, o + len - 1), o: o + len };
  const n = -len; return { s: buf.toString('utf16le', o, o + (n - 1) * 2), o: o + n * 2 };
}

const fd = fs.openSync(pakFile, 'r');
const size = fs.fstatSync(fd).size;
const tail = Buffer.alloc(400);
fs.readSync(fd, tail, 0, 400, size - 400);
const mi = tail.lastIndexOf(Buffer.from([0xE1, 0x12, 0x6F, 0x5A]));
const indexOffset = Number(tail.readBigInt64LE(mi + 8));
const indexSize = Number(tail.readBigInt64LE(mi + 16));
// Compression method names follow the index hash: 5 x 32-byte names.
const methods = ['None'];
for (let i = 0; i < 5; i++) {
  const s = tail.toString('latin1', mi + 44 + i * 32, mi + 44 + (i + 1) * 32).replace(/\0.*$/, '');
  if (s) methods.push(s);
}
console.log('methods', methods.join(','));

const idx = Buffer.alloc(indexSize);
fs.readSync(fd, idx, 0, indexSize, indexOffset);
let p = 0;
let r = readFString(idx, p); const mount = r.s; p = r.o;
p += 4 + 8;
if (idx.readInt32LE(p)) { p += 4 + 8 + 8 + 20; } else p += 4;
if (!idx.readInt32LE(p)) throw new Error('no full directory index');
p += 4;
const fdiOffset = Number(idx.readBigInt64LE(p)); const fdiSize = Number(idx.readBigInt64LE(p + 8)); p += 16 + 20;
const encSize = idx.readInt32LE(p); p += 4;
const enc = idx.subarray(p, p + encSize);

const fdi = Buffer.alloc(fdiSize);
fs.readSync(fd, fdi, 0, fdiSize, fdiOffset);
let q = 0;
const nDirs = fdi.readInt32LE(q); q += 4;
const entries = [];
for (let i = 0; i < nDirs; i++) {
  r = readFString(fdi, q); const dir = r.s; q = r.o;
  const nf = fdi.readInt32LE(q); q += 4;
  for (let j = 0; j < nf; j++) { r = readFString(fdi, q); q = r.o; const loc = fdi.readInt32LE(q); q += 4; entries.push({ name: mount + dir + r.s, loc }); }
}

function decode(o) {
  const v = enc.readUInt32LE(o); o += 4;
  let blockSize;
  if ((v & 0x3f) === 0x3f) { blockSize = enc.readUInt32LE(o); o += 4; } else blockSize = (v & 0x3f) << 11;
  const method = (v >>> 23) & 0x3f;
  const off32 = (v & 0x80000000) !== 0, usize32 = (v & 0x40000000) !== 0, size32 = (v & 0x20000000) !== 0;
  let offset, usize, csize;
  if (off32) { offset = enc.readUInt32LE(o); o += 4; } else { offset = Number(enc.readBigUInt64LE(o)); o += 8; }
  if (usize32) { usize = enc.readUInt32LE(o); o += 4; } else { usize = Number(enc.readBigUInt64LE(o)); o += 8; }
  if (method !== 0) { if (size32) { csize = enc.readUInt32LE(o); o += 4; } else { csize = Number(enc.readBigUInt64LE(o)); o += 8; } } else csize = usize;
  const encrypted = ((v >>> 22) & 1) === 1;
  const nBlocks = (v >>> 6) & 0xffff;
  const blocks = [];
  const header = 8 + 8 + 8 + 4 + 20 + (method !== 0 ? 4 + nBlocks * 16 : 0) + 1 + 4;
  if (nBlocks === 1 && !encrypted) blocks.push([header, header + csize]);
  else { let s = header; for (let i = 0; i < nBlocks; i++) { const b = enc.readUInt32LE(o); o += 4; blocks.push([s, s + b]); s += b; } }
  return { method, offset, usize, csize, encrypted, blocks, blockSize, header };
}

fs.mkdirSync(outDir, { recursive: true });
for (const e of entries) {
  if (!wanted.some(w => e.name.includes(w))) continue;
  if (e.loc < 0) { console.log('SKIP (non-encoded entry)', e.name); continue; }
  const d = decode(e.loc);
  const tag = `${e.name} method=${methods[d.method] || d.method} size=${d.csize}/${d.usize} blocks=${d.blocks.length}${d.encrypted ? ' ENCRYPTED' : ''}`;
  if (d.encrypted) { console.log('SKIP', tag); continue; }
  let data;
  if (d.method === 0) {
    data = Buffer.alloc(d.usize);
    fs.readSync(fd, data, 0, d.usize, d.offset + d.header);
  } else if ((methods[d.method] || '').toLowerCase() === 'zlib') {
    const parts = [];
    for (const [s, t] of d.blocks) { const b = Buffer.alloc(t - s); fs.readSync(fd, b, 0, t - s, d.offset + s); parts.push(zlib.inflateSync(b)); }
    data = Buffer.concat(parts);
  } else { console.log('SKIP', tag); continue; }
  const out = path.join(outDir, e.name.replace(/^(\.\.\/)+/, '').replace(/[\\/:]/g, '_'));
  fs.writeFileSync(out, data);
  console.log('OK', tag, '->', path.basename(out));
}
fs.closeSync(fd);
