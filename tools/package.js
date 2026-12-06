// Builds the release archive: dist/CollectiblePins-<version>.zip, dist/SHA256SUMS.txt and
// dist/RELEASE_NOTES.md. No dependencies (Node 22.2+ for zlib.crc32).
//
// Usage: node tools/package.js [--tag v1.2.3]
//   --tag  fails unless it matches the VERSION in CollectiblePins/scripts/main.lua (used by CI).
//
// The archive is reproducible: entries are sorted, text is LF (see .gitattributes), and every
// entry carries the commit time of HEAD. Rebuilding the same commit gives the same bytes as long
// as Node's bundled zlib produces the same deflate output (same Node major as the release
// workflow).
//
// Layout (extract into <game>\SB\Binaries\Win64\ue4ss\Mods\):
//   CollectiblePins/enabled.txt        UE4SS loads the mod without editing mods.txt
//   CollectiblePins/README.txt         install and use
//   CollectiblePins/LICENSE.txt        copy of LICENSE, when the repo has one
//   CollectiblePins/out/about-this-folder.txt   keeps out\ in the archive; the mod writes here
//   CollectiblePins/scripts/*.lua
"use strict";
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const crypto = require("crypto");
const { execFileSync } = require("child_process");

const ROOT = path.resolve(__dirname, "..");
const MOD = "CollectiblePins";
const SCRIPTS = path.join(ROOT, MOD, "scripts");
const DIST = path.join(ROOT, "dist");

function fail(msg) { console.error("package: " + msg); process.exit(1); }

const mainLua = fs.readFileSync(path.join(SCRIPTS, "main.lua"), "utf8");
const vm = mainLua.match(/^local VERSION = "(\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?)"/m);
if (!vm) fail('main.lua has no line: local VERSION = "x.y.z"');
const version = vm[1];
const ti = process.argv.indexOf("--tag");
if (ti > 0) {
    const tag = process.argv[ti + 1] || "";
    if (tag !== "v" + version) fail(`tag ${tag} does not match VERSION ${version} in main.lua`);
}

// The commit time of HEAD, so a rebuild of the same commit gets the same timestamps.
let epoch;
try { epoch = Number(execFileSync("git", ["log", "-1", "--format=%ct"], { cwd: ROOT }).toString().trim()); }
catch { epoch = 0; }
if (!epoch) epoch = Date.UTC(2026, 11, 6) / 1000;
const d = new Date(epoch * 1000);
const dosTime = (d.getUTCHours() << 11) | (d.getUTCMinutes() << 5) | (d.getUTCSeconds() >> 1);
const dosDate = ((d.getUTCFullYear() - 1980) << 9) | ((d.getUTCMonth() + 1) << 5) | d.getUTCDate();

function text(s) { return Buffer.from(s.replace(/\r\n/g, "\n"), "utf8"); }
function readText(p) { return text(fs.readFileSync(p, "utf8")); }

const fillVersion = (s) => s.split("{VERSION}").join(version);
const entries = []; // { name, data } ; data null for a directory
entries.push({ name: MOD + "/", data: null });
entries.push({ name: MOD + "/enabled.txt", data: Buffer.alloc(0) });
entries.push({ name: MOD + "/README.txt", data: text(fillVersion(fs.readFileSync(path.join(ROOT, "release", "README.txt"), "utf8"))) });
if (fs.existsSync(path.join(ROOT, "LICENSE"))) entries.push({ name: MOD + "/LICENSE.txt", data: readText(path.join(ROOT, "LICENSE")) });
entries.push({ name: MOD + "/out/", data: null });
entries.push({ name: MOD + "/out/about-this-folder.txt", data: readText(path.join(ROOT, "release", "out-folder.txt")) });
entries.push({ name: MOD + "/scripts/", data: null });
const luaFiles = fs.readdirSync(SCRIPTS).filter((f) => f.endsWith(".lua")).sort();
if (!luaFiles.includes("main.lua")) fail("main.lua missing");
for (const f of luaFiles) entries.push({ name: `${MOD}/scripts/${f}`, data: readText(path.join(SCRIPTS, f)) });
entries.sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));

const u16 = (n) => { const b = Buffer.alloc(2); b.writeUInt16LE(n); return b; };
const u32 = (n) => { const b = Buffer.alloc(4); b.writeUInt32LE(n >>> 0); return b; };

const chunks = [];
const central = [];
let offset = 0;
for (const e of entries) {
    const name = Buffer.from(e.name, "utf8");
    const isDir = e.data === null;
    const raw = isDir ? Buffer.alloc(0) : e.data;
    const crc = isDir ? 0 : zlib.crc32(raw);
    const deflated = isDir || raw.length === 0 ? null : zlib.deflateRawSync(raw, { level: 9 });
    const method = deflated && deflated.length < raw.length ? 8 : 0;
    const body = method === 8 ? deflated : raw;
    const local = Buffer.concat([
        u32(0x04034b50), u16(20), u16(0), u16(method), u16(dosTime), u16(dosDate),
        u32(crc), u32(body.length), u32(raw.length), u16(name.length), u16(0), name,
    ]);
    chunks.push(local, body);
    central.push(Buffer.concat([
        u32(0x02014b50), u16(20), u16(20), u16(0), u16(method), u16(dosTime), u16(dosDate),
        u32(crc), u32(body.length), u32(raw.length), u16(name.length), u16(0), u16(0),
        u16(0), u16(0), u32(isDir ? 0x10 : 0x20), u32(offset), name,
    ]));
    offset += local.length + body.length;
}
const cd = Buffer.concat(central);
const eocd = Buffer.concat([
    u32(0x06054b50), u16(0), u16(0), u16(entries.length), u16(entries.length),
    u32(cd.length), u32(offset), u16(0),
]);
const zip = Buffer.concat([...chunks, cd, eocd]);

fs.mkdirSync(DIST, { recursive: true });
const zipName = `${MOD}-${version}.zip`;
fs.writeFileSync(path.join(DIST, zipName), zip);
const sha256 = crypto.createHash("sha256").update(zip).digest("hex");
const md5 = crypto.createHash("md5").update(zip).digest("hex");
fs.writeFileSync(path.join(DIST, "SHA256SUMS.txt"), `${sha256}  ${zipName}\n`);

// Release notes: the CHANGELOG section of this version, then install and verification.
const changelog = fs.readFileSync(path.join(ROOT, "CHANGELOG.md"), "utf8").replace(/\r\n/g, "\n");
const sec = changelog.match(new RegExp(`^## \\[?v?${version.replace(/\./g, "\\.")}\\]?[^\\n]*\\n([\\s\\S]*?)(?=^## |(?![\\s\\S]))`, "m"));
if (!sec) fail(`CHANGELOG.md has no section for ${version}`);
const repo = process.env.GITHUB_REPOSITORY || "ldallacqua/stellar-blade-collectiblepins";
const notes = `${sec[1].trim()}

## Install

1. Install UE4SS for Stellar Blade (tested with [UE4SS 3.1.0 for StellarBlade](https://www.nexusmods.com/stellarblade/mods/148)).
2. Extract \`${zipName}\` into \`<Steam library>\\steamapps\\common\\StellarBlade\\SB\\Binaries\\Win64\\ue4ss\\Mods\\\`.
   You should end up with \`...\\ue4ss\\Mods\\CollectiblePins\\enabled.txt\`.
3. Start the game. **F6** shows or hides the compass and the map pins.

Updating: extract over the old folder and keep \`out\\\` (it holds what the mod has seen you collect).

## Verify the download

| File | SHA-256 |
|---|---|
| \`${zipName}\` | \`${sha256}\` |

\`\`\`powershell
Get-FileHash .\\${zipName} -Algorithm SHA256
\`\`\`

The archive is built by GitHub Actions from the tagged commit, with a signed build provenance attestation:

\`\`\`
gh attestation verify ${zipName} --repo ${repo}
\`\`\`

The file on [Nexus Mods](https://www.nexusmods.com/stellarblade/mods/4280) is this same archive, with the same hash.
`;
fs.writeFileSync(path.join(DIST, "RELEASE_NOTES.md"), notes);

console.log(`${zipName}  ${zip.length} bytes, ${entries.length} entries`);
console.log(`sha256 ${sha256}`);
console.log(`md5    ${md5}`);
if (process.env.GITHUB_OUTPUT) {
    fs.appendFileSync(process.env.GITHUB_OUTPUT, `version=${version}\nzip=dist/${zipName}\nsha256=${sha256}\nmd5=${md5}\n`);
}
