// Generates Data/<Flavor>/Steep.lua: where the ground is too steep to walk, from the client's terrain heights (the
// root ADT files: per chunk of 33.3 yards, 9 x 9 heights at its corners and 8 x 8 at the middles of its cells, MCVT).
// Each of a chunk's 8 x 8 cells is steep when its slope passes MAX_SLOPE; a chunk too steep to cross is one where
// more than STEEP_SHARE of its cells are. Node 18+.
//
//   node tools/terrain_slopes.mjs fetch [--continent 0|1]   downloads each tile's root ADT from wago.tools (one a
//                                                            second), keeps the share of steep cells of each of its
//                                                            256 chunks, deletes the file; resumes where it stopped
//   node tools/terrain_slopes.mjs build                      Data/Forever/Steep.lua and a picture per continent
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync } from "node:fs";
import { execFileSync } from "node:child_process";

const BUILD = "1.60.1.71139";
const CONTINENTS = { 0: { folder: "azeroth", wdt: 775971 }, 1: { folder: "kalimdor", wdt: 782779 } };
const CACHE = "tools/local/terrain";
const TILE = 1600 / 3, CHUNK = TILE / 16, CELL = CHUNK / 8;
const MAX_SLOPE = Math.tan(50 * Math.PI / 180); // the steepest a character walks up
const STEEP_SHARE = 0.4; // (half let too many ridges through: Stonetalon's, for one)
// A chunk is rough from ROUGH_SHARE: crossable, but dearly (a thin cliff band, a hillside), so the way takes the ramp.
const ROUGH_SHARE = 0.2;
const DELAY_MS = 1000;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function download(fdid) {
    for (let attempt = 1; ; attempt++) {
        const res = await fetch(`https://wago.tools/api/casc/${fdid}?version=${BUILD}`, { headers: { "User-Agent": "Navegao data generator" } });
        if (res.ok) return Buffer.from(await res.arrayBuffer());
        if (res.status === 404) return null;
        if (attempt >= 4) throw new Error(`file ${fdid}: ${res.status}`);
        await sleep(DELAY_MS * 5 * attempt);
    }
}

function chunksOf(buf, start = 0, end = buf.length) {
    const out = [];
    for (let p = start; p + 8 <= end;) {
        const id = buf.toString("ascii", p, p + 4).split("").reverse().join("");
        const size = buf.readUInt32LE(p + 4);
        out.push({ id, start: p + 8, end: p + 8 + size });
        p += 8 + size;
    }
    return out;
}

// The root files of a continent's tiles, from its WDT (MAID: the 1st of each tile's 8 FileDataIDs).
async function tilesOf(c) {
    const file = `${CACHE}/${CONTINENTS[c].folder}.wdt`;
    if (!existsSync(file)) writeFileSync(file, await download(CONTINENTS[c].wdt));
    const buf = readFileSync(file);
    const maid = chunksOf(buf).find((ch) => ch.id === "MAID");
    const out = [];
    for (let i = 0; i < 4096; i++) {
        const root = buf.readUInt32LE(maid.start + i * 32);
        if (root) out.push({ x: i % 64, y: Math.floor(i / 64), root });
    }
    return out;
}

// The share (0-255) of steep cells in each of a tile's 256 chunks, row by row from the north-west.
function steepOf(buf) {
    const out = new Uint8Array(256);
    for (const ch of chunksOf(buf)) {
        if (ch.id !== "MCNK") continue;
        const k = buf.readUInt32LE(ch.start + 8) * 16 + buf.readUInt32LE(ch.start + 4); // its header: indexY, indexX
        const subs = chunksOf(buf, ch.start + 128, ch.end); // the chunk's header is 128 bytes
        const mcvt = subs.find((s) => s.id === "MCVT");
        if (!mcvt) continue;
        const h = [];
        for (let i = 0; i < 145; i++) h.push(buf.readFloatLE(mcvt.start + i * 4));
        // rows of 9 corners then 8 middles: corner (r, c) at 17 r + c, middle (r, c) at 17 r + 9 + c
        const corner = (r, c) => h[17 * r + c], middle = (r, c) => h[17 * r + 9 + c];
        let steep = 0;
        for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) {
            const m = middle(r, c), half = CELL * Math.SQRT2 / 2;
            const rise = Math.max(Math.abs(corner(r, c) - m), Math.abs(corner(r, c + 1) - m),
                Math.abs(corner(r + 1, c) - m), Math.abs(corner(r + 1, c + 1) - m));
            if (rise / half > MAX_SLOPE) steep++;
        }
        out[k] = Math.round(steep / 64 * 255);
    }
    return out;
}

async function fetchContinent(c) {
    const dir = `${CACHE}/${CONTINENTS[c].folder}_steep`;
    mkdirSync(dir, { recursive: true });
    const tiles = await tilesOf(c);
    let done = 0;
    for (const t of tiles) {
        done++;
        const out = `${dir}/${t.x}_${t.y}.steep`;
        if (existsSync(out)) continue;
        const buf = await download(t.root);
        await sleep(DELAY_MS);
        const steep = buf ? steepOf(buf) : new Uint8Array(0);
        writeFileSync(out, steep);
        let blocked = 0;
        for (const v of steep) if (v > share * 255) blocked++;
        console.log(`${CONTINENTS[c].folder} ${done}/${tiles.length} ${t.x}_${t.y} ${buf ? buf.length : 0} bytes, ${blocked} steep chunks`);
    }
}

// A continent's chunks steeper than `share` as rows of bits, base64 (6 chunks a character), over the box of its tiles.
function buildContinent(c, share, picture) {
    const dir = `${CACHE}/${CONTINENTS[c].folder}_steep`;
    let tiles = (existsSync(dir) ? readdirSync(dir) : []).filter((n) => n.endsWith(".steep")).map((n) => {
        const m = n.match(/^(\d+)_(\d+)\.steep$/);
        return { x: +m[1], y: +m[2], data: readFileSync(`${dir}/${n}`) };
    }).filter((t) => t.data.length === 256 && t.data.some((v) => v > share * 255)); // only tiles with steep
    // ground: outside the box nothing is (and far-off islands of the developers' don't stretch it)
    if (tiles.length === 0) return null; // nothing fetched yet (the build works on what has been, so far)
    // islands of a few tiles far from the rest (the developers' own, in a corner of the map) are left out: they would
    // only stretch the box. Tiles within 3 of each other are one group; groups under 20 tiles go.
    const groupOf = new Map();
    let groups = 0;
    for (const t of tiles) {
        if (groupOf.has(t)) continue;
        const g = groups++, stack = [t];
        groupOf.set(t, g);
        while (stack.length) {
            const a = stack.pop();
            for (const b of tiles) {
                if (!groupOf.has(b) && Math.abs(a.x - b.x) <= 3 && Math.abs(a.y - b.y) <= 3) { groupOf.set(b, g); stack.push(b); }
            }
        }
    }
    const sizes = new Array(groups).fill(0);
    for (const g of groupOf.values()) sizes[g]++;
    for (let i = tiles.length - 1; i >= 0; i--) if (sizes[groupOf.get(tiles[i])] < 20) tiles.splice(i, 1);
    const minX = Math.min(...tiles.map((t) => t.x)), minY = Math.min(...tiles.map((t) => t.y));
    const maxX = Math.max(...tiles.map((t) => t.x)), maxY = Math.max(...tiles.map((t) => t.y));
    const W = (maxX - minX + 1) * 16, H = (maxY - minY + 1) * 16;
    const grid = new Uint8Array(W * H);
    for (const t of tiles) {
        for (let i = 0; i < 256; i++) {
            const row = Math.floor(i / 16), col = i % 16;
            if (t.data[i] > share * 255) grid[((t.y - minY) * 16 + row) * W + (t.x - minX) * 16 + col] = 1;
        }
    }
    const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const rows = [];
    for (let y = 0; y < H; y++) {
        let s = "";
        for (let x = 0; x < W; x += 6) {
            let v = 0;
            for (let b = 0; b < 6; b++) if (x + b < W && grid[y * W + x + b]) v |= 1 << b;
            s += B64[v];
        }
        rows.push(s);
    }
    if (picture) { // steep chunks white
        const img = Buffer.alloc(W * H, 20);
        for (let i = 0; i < W * H; i++) if (grid[i]) img[i] = 235;
        writeFileSync(`${CACHE}/steep_${c}.pgm`, Buffer.concat([Buffer.from(`P5 ${W} ${H} 255\n`), img]));
        execFileSync("ffmpeg", ["-loglevel", "error", "-y", "-i", `${CACHE}/steep_${c}.pgm`, `${CACHE}/steep_${c}.png`]);
    }
    return { minX, minY, W, H, rows };
}

const cmd = process.argv[2];
const only = process.argv.includes("--continent") ? [Number(process.argv[process.argv.indexOf("--continent") + 1])] : [0, 1];
if (cmd === "fetch") {
    for (const c of only) await fetchContinent(c);
    console.log("fetched");
} else if (cmd === "build") {
    const out = [];
    out.push(`-- Generated by tools/terrain_slopes.mjs from the client's terrain heights (build ${BUILD}). Never hand-edit.`);
    out.push("local _, ns = ...");
    out.push("");
    out.push("-- [continent] = { tileX, tileY (the box's first tile), w, h (chunks), rows (base64, 6 chunks a character, bit 1 =");
    out.push("-- the first of them; a chunk is 33.3 yards) }. STEEP: too steep to cross (over STEEP_SHARE of it); ROUGH:");
    out.push("-- crossable but dearly (over ROUGH_SHARE).");
    for (const [name, share] of [["STEEP", STEEP_SHARE], ["ROUGH", ROUGH_SHARE]]) {
        out.push(`ns.${name} = {`);
        for (const c of only) {
            const g = buildContinent(c, share, name === "STEEP");
            if (!g) continue;
            out.push(`    [${c}] = { ${g.minX}, ${g.minY}, ${g.W}, ${g.H}, {`);
            for (const r of g.rows) out.push(`        "${r}",`);
            out.push("    } },");
            console.log(`${name} continent ${c}: ${g.W} x ${g.H} chunks`);
        }
        out.push("}");
        out.push("");
    }
    writeFileSync("Data/Forever/Steep.lua", out.join("\n"));
    console.log("Data/Forever/Steep.lua written");
} else {
    console.log("usage: node tools/terrain_slopes.mjs fetch|build [--continent 0|1]");
}
export { steepOf, tilesOf, download };
