// Lists file paths from an IoStore .utoc directory index and a legacy v11 .pak full directory index.
// Usage: node list-paks.js <Paks dir> <out.txt>
const fs = require('fs');
const path = require('path');

const [, , paksDir, outFile] = process.argv;

function readFString(buf, o) {
  const len = buf.readInt32LE(o); o += 4;
  if (len === 0) return { s: '', o };
  if (len > 0) { const s = buf.toString('latin1', o, o + len - 1); return { s, o: o + len }; }
  const n = -len; const s = buf.toString('utf16le', o, o + (n - 1) * 2); return { s, o: o + n * 2 };
}

function listUtoc(file) {
  const b = fs.readFileSync(file);
  const magic = b.toString('latin1', 0, 16);
  if (magic !== '-==--==--==--==-') throw new Error('bad utoc magic ' + file);
  const version = b[16];
  const headerSize = b.readUInt32LE(20);
  const entryCount = b.readUInt32LE(24);
  const blockCount = b.readUInt32LE(28);
  const methodCount = b.readUInt32LE(36);
  const methodLen = b.readUInt32LE(40);
  const dirIndexSize = b.readUInt32LE(48);
  const flags = b[80];
  let o = headerSize + entryCount * 12 + entryCount * 10 + blockCount * 12 + methodCount * methodLen;
  if (flags & 4) throw new Error('signed container not handled');
  if (!(flags & 8) || dirIndexSize === 0) return [];
  const d = b.subarray(o, o + dirIndexSize);
  let p = 0;
  let r = readFString(d, p); const mount = r.s; p = r.o;
  const nDirs = d.readInt32LE(p); p += 4;
  const dirs = [];
  for (let i = 0; i < nDirs; i++) { dirs.push([d.readUInt32LE(p), d.readUInt32LE(p + 4), d.readUInt32LE(p + 8), d.readUInt32LE(p + 12)]); p += 16; }
  const nFiles = d.readInt32LE(p); p += 4;
  const files = [];
  for (let i = 0; i < nFiles; i++) { files.push([d.readUInt32LE(p), d.readUInt32LE(p + 4), d.readUInt32LE(p + 8)]); p += 12; }
  const nStr = d.readInt32LE(p); p += 4;
  const strs = [];
  for (let i = 0; i < nStr; i++) { r = readFString(d, p); strs.push(r.s); p = r.o; }
  const NONE = 0xFFFFFFFF;
  const out = [];
  const walk = (di, prefix) => {
    const [name, firstChild, , firstFile] = dirs[di];
    const here = name === NONE ? prefix : prefix + strs[name] + '/';
    for (let f = firstFile; f !== NONE; f = files[f][1]) out.push(here + strs[files[f][0]]);
    for (let c = firstChild; c !== NONE; c = dirs[c][2]) walk(c, here);
  };
  walk(0, mount);
  return out;
}

function listPak(file) {
  const fd = fs.openSync(file, 'r');
  const size = fs.fstatSync(fd).size;
  const tail = Buffer.alloc(300);
  fs.readSync(fd, tail, 0, 300, size - 300);
  const mi = tail.lastIndexOf(Buffer.from([0xE1, 0x12, 0x6F, 0x5A]));
  if (mi < 0) throw new Error('no pak magic');
  const version = tail.readInt32LE(mi + 4);
  const indexOffset = Number(tail.readBigInt64LE(mi + 8));
  const indexSize = Number(tail.readBigInt64LE(mi + 16));
  const encrypted = tail[mi - 1];
  if (encrypted) throw new Error('encrypted pak index');
  const idx = Buffer.alloc(indexSize);
  fs.readSync(fd, idx, 0, indexSize, indexOffset);
  let p = 0;
  let r = readFString(idx, p); const mount = r.s; p = r.o;
  const numEntries = idx.readInt32LE(p); p += 4;
  p += 8; // path hash seed
  const hasPathHash = idx.readInt32LE(p); p += 4;
  if (hasPathHash) p += 8 + 8 + 20;
  const hasFull = idx.readInt32LE(p); p += 4;
  if (!hasFull) { fs.closeSync(fd); return [`(${numEntries} entries, no full directory index)`]; }
  const fdiOffset = Number(idx.readBigInt64LE(p));
  const fdiSize = Number(idx.readBigInt64LE(p + 8));
  const fdi = Buffer.alloc(fdiSize);
  fs.readSync(fd, fdi, 0, fdiSize, fdiOffset);
  fs.closeSync(fd);
  let q = 0;
  const nDirs = fdi.readInt32LE(q); q += 4;
  const out = [];
  for (let i = 0; i < nDirs; i++) {
    r = readFString(fdi, q); const dir = r.s; q = r.o;
    const nf = fdi.readInt32LE(q); q += 4;
    for (let j = 0; j < nf; j++) { r = readFString(fdi, q); q = r.o; q += 4; out.push(mount + dir + r.s); }
  }
  return out;
}

const lines = [];
for (const name of fs.readdirSync(paksDir).sort()) {
  const full = path.join(paksDir, name);
  try {
    if (name.endsWith('.utoc')) { const l = listUtoc(full); lines.push(`### ${name} (${l.length})`); for (const x of l) lines.push(x); }
    else if (name.endsWith('.pak')) { const l = listPak(full); lines.push(`### ${name} (${l.length})`); for (const x of l) lines.push(x); }
  } catch (e) { lines.push(`### ${name} ERROR ${e.message}`); }
}
fs.writeFileSync(outFile, lines.join('\n'));
console.log(lines.filter(l => l.startsWith('###')).join('\n'));
