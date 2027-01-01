// Generates Data/<Flavor>/Steep.lua: where the ground is too steep to walk, from the client's terrain heights (the
// root ADT files: per chunk of 33.3 yards, 9 x 9 heights at its corners and 8 x 8 at the middles of its cells, MCVT).
// Each of a chunk's 8 x 8 cells is steep when its slope passes MAX_SLOPE; a chunk too steep to cross is one where
// more than STEEP_SHARE of its cells are. Node 18+.
//
//   node tools/terrain_slopes.mjs fetch [--continent id]    downloads each tile's root ADT from wago.tools (one a
//                                                            second), keeps the share of steep cells of each of its
//                                                            256 chunks, deletes the file; resumes where it stopped
//   node tools/terrain_slopes.mjs build                      Data/Forever/Steep.lua and a picture per continent
import { readFileSync, writeFileSync, existsSync, mkdirSync, readdirSync } from "node:fs";
import { execFileSync } from "node:child_process";

const BUILD = "1.60.1.71139";
const CONTINENTS = { 0: { folder: "azeroth", wdt: 775971 }, 1: { folder: "kalimdor", wdt: 782779 },
    // (Zephras Isle, a continent of its own, floats: the ground under this height (yards) is the void round it)
    2991: { folder: "2991", wdt: 7198644, abyss: 100 } };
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

// The slope (whole degrees, rounded up) of each of the 8 x 8 cells (4.2 yards) of a tile's 256 chunks: chunk k = row * 16 + col
// from the north-west, its cell (r, c) at k * 64 + r * 8 + c. A chunk the file lacks is flat (as it always was).
// Under the height `abyss`, if any, a cell is a drop into the void: ABYSS degrees, never crossed.
const ABYSS = 90;
function cellsOf(buf, abyss = -Infinity) {
    const out = new Uint8Array(256 * 64);
    for (const ch of chunksOf(buf)) {
        if (ch.id !== "MCNK") continue;
        const k = buf.readUInt32LE(ch.start + 8) * 16 + buf.readUInt32LE(ch.start + 4); // its header: indexY, indexX
        const subs = chunksOf(buf, ch.start + 128, ch.end); // the chunk's header is 128 bytes
        const mcvt = subs.find((s) => s.id === "MCVT");
        if (!mcvt) continue;
        const base = buf.readFloatLE(ch.start + 0x70); // the header's position: the heights are from it
        const h = [];
        for (let i = 0; i < 145; i++) h.push(buf.readFloatLE(mcvt.start + i * 4));
        // rows of 9 corners then 8 middles: corner (r, c) at 17 r + c, middle (r, c) at 17 r + 9 + c
        const corner = (r, c) => h[17 * r + c], middle = (r, c) => h[17 * r + 9 + c];
        for (let r = 0; r < 8; r++) for (let c = 0; c < 8; c++) {
            const m = middle(r, c), half = CELL * Math.SQRT2 / 2;
            const rise = Math.max(Math.abs(corner(r, c) - m), Math.abs(corner(r, c + 1) - m),
                Math.abs(corner(r + 1, c) - m), Math.abs(corner(r + 1, c + 1) - m));
            out[k * 64 + r * 8 + c] = Math.ceil(Math.atan(rise / half) * 180 / Math.PI); // (up: over 50 iff steeper than 50)
            if (base + m < abyss) out[k * 64 + r * 8 + c] = ABYSS;
        }
    }
    return out;
}

// Whether a cell is too steep to walk up.
const MAX_DEGREES = Math.atan(MAX_SLOPE) * 180 / Math.PI;
const isSteep = (deg) => deg > MAX_DEGREES;

// The share (0-255) of steep cells in each of a tile's 256 chunks, row by row from the north-west.
function steepOfCells(cells) {
    const out = new Uint8Array(256);
    for (let k = 0; k < 256; k++) {
        let steep = 0;
        for (let i = 0; i < 64; i++) if (isSteep(cells[k * 64 + i])) steep++;
        out[k] = Math.round(steep / 64 * 255);
    }
    return out;
}
function steepOf(buf) {
    return steepOfCells(cellsOf(buf));
}

// Each tile's cells' slopes (`<continent>_cells/x_y.cells`, 16 KB) and its chunks' steep shares (`_steep/x_y.steep`).
async function fetchContinent(c) {
    const dir = `${CACHE}/${CONTINENTS[c].folder}_steep`, cellDir = `${CACHE}/${CONTINENTS[c].folder}_cells`;
    mkdirSync(dir, { recursive: true });
    mkdirSync(cellDir, { recursive: true });
    const tiles = await tilesOf(c);
    let done = 0;
    for (const t of tiles) {
        done++;
        const out = `${cellDir}/${t.x}_${t.y}.cells`;
        if (existsSync(out)) continue;
        const buf = await download(t.root);
        await sleep(DELAY_MS);
        const cells = buf ? cellsOf(buf, CONTINENTS[c].abyss) : new Uint8Array(0);
        const steep = buf ? steepOfCells(cells) : new Uint8Array(0);
        writeFileSync(`${dir}/${t.x}_${t.y}.steep`, steep);
        writeFileSync(out, cells);
        let blocked = 0;
        for (const v of steep) if (v > STEEP_SHARE * 255) blocked++;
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
    // only stretch the box. Tiles within 3 of each other are one group; groups under 20 tiles go
    // (but the biggest: an isle can be small).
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
    const least = Math.min(20, Math.max(...sizes));
    for (let i = tiles.length - 1; i >= 0; i--) if (sizes[groupOf.get(tiles[i])] < least) tiles.splice(i, 1);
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
    return { minX, minY, W, H, rows, grid };
}

// Which ways out of each rough chunk the ground lets one walk (the planner's fine grid only knows whole chunks: a
// narrow ramp winding between cliffs, a pass two cells wide, would be lost in them). A chunk's way is its biggest
// patch of walkable cells (4-connected; MIN_PATCH at least); a way out to a neighbour is one of the patch's cells by
// the side (or the corner) with a walkable cell of the neighbour across it, in the neighbour's own patch when that is
// rough too; out by a corner, also a walkable cell of one of the two chunks beside the corner (no squeezing between
// two cliffs). Bits in the order of the planner's steps: east, west, south, north, south-east, north-east, south-west,
// north-west. Only rough chunks have an entry, and not those open every way unless steep (a steep one without is one with no cells known yet: blocked).
const MIN_PATCH = 3;
const STEPS = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]];
function buildExits(c, rough) {
    const cellDir = `${CACHE}/${CONTINENTS[c].folder}_cells`;
    const cells = new Map(); // "x_y" -> Uint8Array, loaded as needed
    const tileCells = (tx, ty) => {
        const k = `${tx}_${ty}`;
        if (!cells.has(k)) {
            const f = `${cellDir}/${k}.cells`;
            const d = existsSync(f) ? readFileSync(f) : null;
            cells.set(k, d && d.length === 256 * 64 ? d : null);
        }
        return cells.get(k);
    };
    const { minX, minY, W, H, grid } = rough;
    // a cell of the whole continent (8 a chunk side): walkable? (unknown: walkable)
    const walkable = (cx, cy) => {
        if (cx < 0 || cy < 0) return true;
        const gx = Math.floor(cx / 8), gy = Math.floor(cy / 8);
        const d = tileCells(minX + Math.floor(gx / 16), minY + Math.floor(gy / 16));
        if (!d) return true;
        const k = (gy % 16) * 16 + (gx % 16);
        return !isSteep(d[k * 64 + (cy % 8) * 8 + (cx % 8)]);
    };
    const isRough = (gx, gy) => gx >= 0 && gy >= 0 && gx < W && gy < H && grid[gy * W + gx] === 1;
    // steep as Steep.lua's STEEP says it (over STEEP_SHARE of its cells)
    const steepChunk = (gx, gy) => {
        let n = 0;
        for (let i = 0; i < 64; i++) if (!walkable(gx * 8 + (i % 8), gy * 8 + Math.floor(i / 8))) n++;
        return Math.round(n / 64 * 255) > STEEP_SHARE * 255;
    };
    const allAbyss = (gx, gy) => {
        const d = tileCells(minX + Math.floor(gx / 16), minY + Math.floor(gy / 16));
        const k = ((gy % 16) * 16 + (gx % 16)) * 64;
        return d.subarray(k, k + 64).every((v) => v === ABYSS);
    };
    // each rough chunk's patch: a Set of its cells (r * 8 + c), or null when it has none
    const patches = new Map();
    const patchOf = (gx, gy) => {
        const key = gy * W + gx;
        if (patches.has(key)) return patches.get(key);
        let best = null;
        const seen = new Uint8Array(64);
        for (let i = 0; i < 64; i++) {
            if (seen[i] || !walkable(gx * 8 + (i % 8), gy * 8 + Math.floor(i / 8))) continue;
            const piece = [i];
            seen[i] = 1;
            for (let p = 0; p < piece.length; p++) {
                const r = Math.floor(piece[p] / 8), cc = piece[p] % 8;
                for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
                    const nr = r + dy, nc = cc + dx, j = nr * 8 + nc;
                    if (nr < 0 || nc < 0 || nr > 7 || nc > 7 || seen[j]) continue;
                    if (!walkable(gx * 8 + nc, gy * 8 + nr)) continue;
                    seen[j] = 1;
                    piece.push(j);
                }
            }
            if (!best || piece.length > best.length) best = piece;
        }
        const patch = best && best.length >= MIN_PATCH ? new Set(best) : null;
        patches.set(key, patch);
        return patch;
    };
    // a cell (r, c) of chunk (gx, gy), c and r possibly off its edge: in the way of that chunk?
    const onWay = (gx, gy, r, cc) => {
        const ox = Math.floor(cc / 8), oy = Math.floor(r / 8);
        const hx = gx + ox, hy = gy + oy, lr = r - oy * 8, lc = cc - ox * 8;
        if (!walkable(hx * 8 + lc, hy * 8 + lr)) return false;
        if (!isRough(hx, hy)) return true;
        const p = patchOf(hx, hy);
        return p !== null && p.has(lr * 8 + lc);
    };
    const exitsOf = (gx, gy) => {
        const p = patchOf(gx, gy);
        if (!p) return 0;
        let bits = 0;
        STEPS.forEach(([dx, dy], b) => {
            let open = false;
            if (dx === 0 || dy === 0) { // a side: any of its 8 cells
                for (let i = 0; i < 8 && !open; i++) {
                    const r = dy === 0 ? i : (dy > 0 ? 7 : 0), cc = dx === 0 ? i : (dx > 0 ? 7 : 0);
                    open = p.has(r * 8 + cc) && onWay(gx, gy, r + dy, cc + dx);
                }
            } else { // a corner: its cell, the one across, and one of the two beside
                const r = dy > 0 ? 7 : 0, cc = dx > 0 ? 7 : 0;
                open = p.has(r * 8 + cc) && onWay(gx, gy, r + dy, cc + dx)
                    && (onWay(gx, gy, r, cc + dx) || onWay(gx, gy, r + dy, cc));
            }
            if (open) bits |= 1 << b;
        });
        return bits;
    };
    const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const rows = [];
    let entries = 0, known = 0;
    for (let gy = 0; gy < H; gy++) {
        let s = "";
        for (let gx = 0; gx < W; gx++) {
            if (!isRough(gx, gy)) continue;
            if (!tileCells(minX + Math.floor(gx / 16), minY + Math.floor(gy / 16))) continue; // no cells (yet)
            if (allAbyss(gx, gy)) continue; // (steep without an entry: blocked, as it should)
            const e = exitsOf(gx, gy);
            if (e === 255 && !steepChunk(gx, gy)) continue; // open every way, as with no entry (not so a steep one)
            s += B64[gx & 63] + B64[gx >> 6] + B64[e & 63] + B64[e >> 6];
            entries++;
            if (e) known++;
        }
        rows.push(s);
    }
    return { minX, minY, W, H, rows, entries, known };
}

const cmd = process.argv[2];
const only = process.argv.includes("--continent") ? [Number(process.argv[process.argv.indexOf("--continent") + 1])] : Object.keys(CONTINENTS).map(Number);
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
    const roughOf = {};
    for (const [name, share] of [["STEEP", STEEP_SHARE], ["ROUGH", ROUGH_SHARE]]) {
        out.push(`ns.${name} = {`);
        for (const c of only) {
            const g = buildContinent(c, share, name === "STEEP");
            if (!g) continue;
            if (name === "ROUGH") roughOf[c] = g;
            out.push(`    [${c}] = { ${g.minX}, ${g.minY}, ${g.W}, ${g.H}, {`);
            for (const r of g.rows) out.push(`        "${r}",`);
            out.push("    } },");
            console.log(`${name} continent ${c}: ${g.W} x ${g.H} chunks`);
        }
        out.push("}");
        out.push("");
    }
    out.push("-- [continent] = { tileX, tileY, w, h (the box of ROUGH), rows: per row, 4 characters a rough chunk (column, then");
    out.push("-- its ways out: bits east, west, south, north, south-east, north-east, south-west, north-west; both base64, low");
    out.push("-- digit first). A rough chunk without an entry is open every way, or, when steep, has no cells known (blocked).");
    out.push("ns.EXITS = {");
    for (const c of only) {
        if (!roughOf[c]) continue;
        const e = buildExits(c, roughOf[c]);
        out.push(`    [${c}] = { ${e.minX}, ${e.minY}, ${e.W}, ${e.H}, {`);
        for (const r of e.rows) out.push(`        "${r}",`);
        out.push("    } },");
        console.log(`EXITS continent ${c}: ${e.entries} rough chunks, ${e.known} with a way out`);
    }
    out.push("}");
    out.push("");
    writeFileSync("Data/Forever/Steep.lua", out.join("\n"));
    console.log("Data/Forever/Steep.lua written");
} else {
    console.log("usage: node tools/terrain_slopes.mjs fetch|build [--continent id]");
}
export { steepOf, tilesOf, download };
