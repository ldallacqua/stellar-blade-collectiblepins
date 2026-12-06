// Loads the DataTables exported from the running game (data/raw/tbl_*.tsv + rows_*.txt).
const fs = require('fs');
const path = require('path');

const RAW = path.join(__dirname, '..', 'data', 'raw');

function load(name) {
  // Lua on Windows writes text files with CRLF.
  const tsv = fs.readFileSync(path.join(RAW, `tbl_${name}.tsv`), 'utf8').split(/\r?\n/).filter(Boolean);
  const rowNames = fs.readFileSync(path.join(RAW, `rows_${name}.txt`), 'utf8').split(/\r?\n/).filter(Boolean);
  const cols = tsv[0].split('\t');
  const rows = tsv.slice(1).map((line, i) => {
    const cells = line.split('\t');
    const o = { _row: rowNames[i] };
    cols.forEach((c, j) => { o[c] = cells[j] ?? ''; });
    return o;
  });
  if (rows.length !== rowNames.length) throw new Error(`${name}: ${rows.length} rows vs ${rowNames.length} names`);
  return rows;
}

// "(X=1.0,Y=2.0,Z=3.0)" -> {x,y,z}
function vec(s) {
  const m = /X=([-\d.e+]+),Y=([-\d.e+]+),Z=([-\d.e+]+)/.exec(s || '');
  return m ? { x: +m[1], y: +m[2], z: +m[3] } : null;
}

// Strips the enum/namespace noise UE puts on exported values.
function enumTail(s) { return (s || '').replace(/^.*::/, ''); }

module.exports = { load, vec, enumTail, RAW };
