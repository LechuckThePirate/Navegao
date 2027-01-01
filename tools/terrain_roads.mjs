// Generates Data/<Flavor>/RoadGrid.lua: where roads run, from where the client paints road textures on the terrain.
// The game has no road data an addon can read; its terrain (the split ADT "_tex0" files) says, chunk by chunk (33.3
// yards), which textures are painted and how strongly (64 x 64 alpha cells). Textures whose name says road
// (ROAD_TEXTURES) make a mask, and the chunks the mask runs through are the road chunks (the grid the planner walks). Node 18+.
//
//   node tools/terrain_roads.mjs fetch [--continent id] [--first regex]
//                                                            downloads each tile's _tex0.adt from wago.tools (one a
//                                                            second), keeps the masks of its CANDIDATES textures, the
//                                                            ground apart (tools/local/terrain/<continent>_layers/),
//                                                            deletes the file; resumes where it stopped; --first: the
//                                                            tiles with such a texture before the rest
//   node tools/terrain_roads.mjs build [--picture]           Data/Forever/RoadGrid.lua from the masks (and a picture
//                                                            of the roads per continent, tools/local/terrain/roads_<c>.png)
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync } from "node:fs";
import { parseTex0 } from "./terrain_adt.mjs";

const BUILD = "1.60.1.71139";
const CONTINENTS = { 0: { folder: "azeroth", wdt: 775971 }, 1: { folder: "kalimdor", wdt: 782779 },
    2991: { folder: "2991", wdt: 7198644 } }; // (Zephras Isle, a continent of its own)
const CACHE = "tools/local/terrain";
const TILE = 1600 / 3;
const PX = 8;          // mask pixels a chunk side: 4.2 yards a pixel, 128 a tile side
const THRESHOLD = 110; // alpha (0-255) a road texture needs to count
// The textures roads and trails are painted with: named so, the cobblestones (Gilneas' too), the trodden dirt Kalimdor's
// trails share ("footprints"), Stonetalon's trail sand, the Badlands' sand, Winterspring's dirt and the Western
// Plaguelands' (checked by eye: thin lines that branch, tools/local/trail_census.mjs). Not the Hinterlands' or Arathi's
// dirt: the zone's own ground over half of it, a road on it can't be told from the rest.
const ROAD_TEXTURES = /cobblestone(base|2|f)?_s|road|footprint|stonetalonsand|badlandssand_s|winterspringdirt|westplaguedbasedirt/;
// Roads only where painted over another ground: textures that are also a zone's ground elsewhere.
const PAINTED_ROADS = /aeriepeaksrockymudbase|arathihighlandsdirt/;
// The textures each tile keeps a mask of (tools/local/terrain/<continent>_tex/), so trying another as a road needs no
// new download: every kind of road, path, dirt, sand, gravel, mud...
const CANDIDATES = /road|cobble|brick|street|path|footprint|dirt|sand|gravel|smooth|mud|track/;
const DELAY_MS = 1000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
mkdirSync(CACHE, { recursive: true });

async function download(fdid) {
    for (let attempt = 1; ; attempt++) {
        const res = await fetch(`https://wago.tools/api/casc/${fdid}?version=${BUILD}`, { headers: { "User-Agent": "Navegao data generator" } });
        if (res.ok) return Buffer.from(await res.arrayBuffer());
        if (res.status === 404) return null;
        if (attempt >= 4) throw new Error(`file ${fdid}: ${res.status}`);
        await sleep(DELAY_MS * 5 * attempt);
    }
}

// The tiles of a continent and their _tex0 files, from its WDT (MAID: 64 x 64 entries of 8 FileDataIDs, the 4th
// being the tex0 file).
async function tilesOf(c) {
    const file = `${CACHE}/${CONTINENTS[c].folder}.wdt`;
    if (!existsSync(file)) writeFileSync(file, await download(CONTINENTS[c].wdt));
    const buf = readFileSync(file);
    const out = [];
    for (let p = 0; p + 8 <= buf.length;) {
        const id = buf.toString("ascii", p, p + 4).split("").reverse().join("");
        const size = buf.readUInt32LE(p + 4);
        if (id === "MAID") {
            for (let i = 0; i < 4096; i++) {
                const tex0 = buf.readUInt32LE(p + 8 + i * 32 + 12);
                if (tex0) out.push({ x: i % 64, y: Math.floor(i / 64), tex0 });
            }
        }
        p += 8 + size;
    }
    return out;
}

// Texture names, by FileDataID: looked up at wago.tools as new ones turn up, kept in a file.
const NAMES_FILE = `${CACHE}/texture_names.json`;
const names = existsSync(NAMES_FILE) ? JSON.parse(readFileSync(NAMES_FILE, "utf8")) : {};
const decode = (s) => s.replace(/&quot;/g, '"').replace(/&#039;/g, "'").replace(/&amp;/g, "&");
async function nameOf(fdid) {
    if (names[fdid] !== undefined) return names[fdid];
    const res = await fetch(`https://wago.tools/files?search=${fdid}`, { headers: { "User-Agent": "Navegao data generator" } });
    const m = (await res.text()).match(/data-page="([^"]*)"/);
    let name = "";
    if (m) {
        const hit = (JSON.parse(decode(m[1])).props.files.data || []).find((f) => String(f.fdid) === String(fdid));
        if (hit) name = hit.filename;
    }
    names[fdid] = name;
    writeFileSync(NAMES_FILE, JSON.stringify(names));
    await sleep(DELAY_MS);
    return name;
}

// A tile's masks of every candidate texture: { name: base64 of (16 * PX)^2 bits }, the ones painted somewhere only:
// where it is painted over another (`name`) apart from where it is a chunk's ground (`name|base`, the whole chunk).
async function candidatesOf(buf) {
    const tex = parseTex0(buf);
    const side = 16 * PX, B = 64 / PX;
    const masks = {};
    const nameAt = [];
    for (let k = 0; k < tex.textures.length; k++) nameAt[k] = await nameOf(tex.textures[k]);
    tex.chunks.forEach((ch, i) => {
        const row = Math.floor(i / 16), col = i % 16;
        ch.layers.forEach((l, li) => {
            const name = nameAt[l.tex];
            if (!name || !CANDIDATES.test(name)) return;
            const k = li > 0 ? name : `${name}|base`;
            const m = masks[k] || (masks[k] = new Uint8Array(side * side));
            for (let py = 0; py < PX; py++) for (let px = 0; px < PX; px++) {
                let a = 255;
                if (li > 0) {
                    a = 0;
                    if (l.alpha) for (let dy = 0; dy < B; dy++) for (let dx = 0; dx < B; dx++) a += l.alpha[(py * B + dy) * 64 + px * B + dx];
                    a /= B * B;
                }
                if (a > THRESHOLD) m[(row * PX + py) * side + col * PX + px] = 1;
            }
        });
    });
    const out = {};
    for (const [name, m] of Object.entries(masks)) {
        if (!m.some((v) => v)) continue;
        const bits = Buffer.alloc(m.length / 8);
        for (let i = 0; i < m.length; i++) if (m[i]) bits[i >> 3] |= 1 << (i & 7);
        out[name] = bits.toString("base64");
    }
    return out;
}

// A tile's road mask from its kept candidate masks: those of the road textures, put together; of PAINTED_ROADS only
// where painted over another ground (kept apart since the second download, `_layers`).
function roadMaskOf(candidates) {
    const side = 16 * PX;
    const mask = new Uint8Array(side * side);
    const painted = new Uint8Array(side * side);
    for (const [key, b64] of Object.entries(candidates)) {
        const [name, base] = key.split("|");
        const road = ROAD_TEXTURES.test(name), paint = !base && PAINTED_ROADS.test(name);
        if (!(road || paint)) continue;
        const bits = Buffer.from(b64, "base64");
        const into = road ? mask : painted;
        for (let i = 0; i < mask.length; i++) if (bits[i >> 3] & (1 << (i & 7))) into[i] = 1;
    }
    const lines = thinLines(painted, side);
    for (let i = 0; i < mask.length; i++) if (lines[i]) mask[i] = 1;
    return mask;
}

// What of a mask is thin lines: less the patches it covers whole (a square of OPEN_RADIUS round a pixel fits in
// them: a morphological opening), and less the specks left (fewer than MIN_LINE pixels together). A road painted
// over another ground stays; the ground's ragged edges and patches go.
const OPEN_RADIUS = 2, MIN_LINE = 60;
function thinLines(m, side) {
    const at = (a, x, y) => (x < 0 || y < 0 || x >= side || y >= side ? 1 : a[y * side + x]); // off the tile: set
    const eroded = new Uint8Array(side * side), opened = new Uint8Array(side * side);
    const r = OPEN_RADIUS;
    for (let y = 0; y < side; y++) for (let x = 0; x < side; x++) {
        let all = m[y * side + x];
        for (let dy = -r; all && dy <= r; dy++) for (let dx = -r; all && dx <= r; dx++) if (!at(m, x + dx, y + dy)) all = 0;
        eroded[y * side + x] = all;
    }
    for (let y = 0; y < side; y++) for (let x = 0; x < side; x++) {
        if (!eroded[y * side + x]) continue;
        for (let dy = -r; dy <= r; dy++) for (let dx = -r; dx <= r; dx++) {
            const nx = x + dx, ny = y + dy;
            if (nx >= 0 && ny >= 0 && nx < side && ny < side) opened[ny * side + nx] = 1;
        }
    }
    const thin = new Uint8Array(side * side);
    for (let i = 0; i < thin.length; i++) thin[i] = m[i] && !opened[i] ? 1 : 0;
    // the specks: pieces (8-connected) under MIN_LINE pixels
    const seen = new Uint8Array(side * side);
    for (let i = 0; i < thin.length; i++) {
        if (!thin[i] || seen[i]) continue;
        const piece = [i];
        seen[i] = 1;
        for (let k = 0; k < piece.length; k++) {
            const x = piece[k] % side, y = (piece[k] - x) / side;
            for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
                const nx = x + dx, ny = y + dy, j = ny * side + nx;
                if (nx >= 0 && ny >= 0 && nx < side && ny < side && thin[j] && !seen[j]) { seen[j] = 1; piece.push(j); }
            }
        }
        if (piece.length < MIN_LINE) for (const j of piece) thin[j] = 0;
    }
    return thin;
}

// Fetches every tile again into `<continent>_layers/` (the masks with the ground apart); `first`: the tiles whose
// first download has a texture matching it go first.
async function fetchContinent(c, first) {
    const dir = `${CACHE}/${CONTINENTS[c].folder}_layers`, old = `${CACHE}/${CONTINENTS[c].folder}_tex`;
    mkdirSync(dir, { recursive: true });
    const tiles = await tilesOf(c);
    if (first) {
        const wanted = (t) => {
            const f = `${old}/${t.x}_${t.y}.json`;
            return existsSync(f) && Object.keys(JSON.parse(readFileSync(f, "utf8"))).some((n) => first.test(n)) ? 0 : 1;
        };
        const rank = new Map(tiles.map((t) => [t, wanted(t)]));
        tiles.sort((a, b) => rank.get(a) - rank.get(b));
    }
    let done = 0;
    for (const t of tiles) {
        const out = `${dir}/${t.x}_${t.y}.json`;
        done++;
        if (existsSync(out)) continue;
        const buf = await download(t.tex0);
        await sleep(DELAY_MS);
        const candidates = buf ? await candidatesOf(buf) : {};
        writeFileSync(out, JSON.stringify(candidates));
        console.log(`${CONTINENTS[c].folder} ${done}/${tiles.length} ${t.x}_${t.y} ${Object.keys(candidates).length} textures`);
    }
}

const cmd = process.argv[2];
const only = process.argv.includes("--continent") ? [Number(process.argv[process.argv.indexOf("--continent") + 1])] : Object.keys(CONTINENTS).map(Number);
if (cmd === "fetch") {
    const fi = process.argv.indexOf("--first");
    const first = fi > 0 ? new RegExp(process.argv[fi + 1]) : null;
    for (const c of only) await fetchContinent(c, first);
    console.log("fetched");
} else if (cmd === "build") {
    // the chunks (33.3 yards) a road runs through: at least ROAD_PIXELS of the chunk's mask pixels, as rows of bits in
    // base64 over the box of the continent's tiles (the format of Steep.lua); and a picture of the roads as lines
    const ROAD_PIXELS = 3;
    const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const picture = process.argv.includes("--picture");
    const { buildNetwork } = picture ? await import("./terrain_network.mjs") : {};
    const out = [];
    out.push(`-- Generated by tools/terrain_roads.mjs from where the client (build ${BUILD}) paints road textures on its terrain.`);
    out.push("-- Never hand-edit: regenerate.");
    out.push("local _, ns = ...");
    out.push("");
    out.push("-- [continent] = { tileX, tileY (the box's first tile), w, h (chunks), rows (base64, 6 chunks a character, bit 1 =");
    out.push("-- the first of them; a chunk is 33.3 yards, a road runs through it where its bit is set) }");
    out.push("ns.ROAD_GRID = {");
    for (const c of only) {
        // each tile's road mask: from its candidate masks when kept, else from the road mask of the first download
        // (the newest download of each tile: `_layers`, else `_tex`)
        const dir = `${CACHE}/${CONTINENTS[c].folder}`;
        const byTile = new Map();
        for (const n of existsSync(dir) ? readdirSync(dir) : []) {
            const m = n.match(/^(\d+)_(\d+)\.mask$/);
            if (m) byTile.set(`${m[1]}_${m[2]}`, { x: +m[1], y: +m[2], data: readFileSync(`${dir}/${n}`) });
        }
        for (const texDir of [`${dir}_tex`, `${dir}_layers`]) {
            for (const n of existsSync(texDir) ? readdirSync(texDir) : []) {
                const m = n.match(/^(\d+)_(\d+)\.json$/);
                if (m) byTile.set(`${m[1]}_${m[2]}`, { x: +m[1], y: +m[2], data: roadMaskOf(JSON.parse(readFileSync(`${texDir}/${n}`, "utf8"))) });
            }
        }
        const tiles = [...byTile.values()].filter((t) => t.data.some((v) => v)); // only tiles with a road: outside the
        // box, none (and far-off islands of the developers' don't stretch it)
        if (tiles.length === 0) continue; // nothing fetched yet (the build works on what has been, so far)
        const minX = Math.min(...tiles.map((t) => t.x)), minY = Math.min(...tiles.map((t) => t.y));
        const maxX = Math.max(...tiles.map((t) => t.x)), maxY = Math.max(...tiles.map((t) => t.y));
        const W = (maxX - minX + 1) * 16, H = (maxY - minY + 1) * 16, side = 16 * PX;
        const grid = new Uint8Array(W * H);
        let roads = 0;
        for (const t of tiles) {
            if (t.data.length !== side * side) continue;
            for (let row = 0; row < 16; row++) for (let col = 0; col < 16; col++) {
                let n = 0;
                for (let py = 0; py < PX; py++) for (let px = 0; px < PX; px++) n += t.data[(row * PX + py) * side + col * PX + px];
                if (n >= ROAD_PIXELS) { grid[((t.y - minY) * 16 + row) * W + (t.x - minX) * 16 + col] = 1; roads++; }
            }
        }
        out.push(`    [${c}] = { ${minX}, ${minY}, ${W}, ${H}, {`);
        for (let y = 0; y < H; y++) {
            let r = "";
            for (let x = 0; x < W; x += 6) {
                let v = 0;
                for (let k = 0; k < 6; k++) if (x + k < W && grid[y * W + x + k]) v |= 1 << k;
                r += B64[v];
            }
            out.push(`        "${r}",`);
        }
        out.push("    } },");
        console.log(`continent ${c}: ${W} x ${H} chunks, ${roads} with a road`);
        if (picture) { // the picture from the very masks the grid was made of
            const pic = `${dir}_roads`;
            mkdirSync(pic, { recursive: true });
            for (const t of tiles) writeFileSync(`${pic}/${t.x}_${t.y}.mask`, t.data);
            buildNetwork(c, pic, PX, `${CACHE}/roads_${c}`);
        }
    }
    out.push("}");
    out.push("");
    writeFileSync("Data/Forever/RoadGrid.lua", out.join("\n"));
    console.log("Data/Forever/RoadGrid.lua written");
} else {
    console.log("usage: node tools/terrain_roads.mjs fetch|build [--continent id]");
}
