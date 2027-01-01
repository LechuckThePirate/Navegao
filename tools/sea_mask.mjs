// Generates Data/<Flavor>/Land<continent>.png: where a continent's minimap tiles show (white, opaque) and where they
// don't (transparent): the open sea, which the minimap paints almost black. Navegao's map masks the tiles with it, so
// the world map's drawn sea shows there instead. From the tiles of the installed client (tools/casc.mjs). Needs ffmpeg.
//
//   node tools/sea_mask.mjs [--game "D:/Games/World of Warcraft"]
//
// The picture is the whole 64 x 64 tile grid, SIDE pixels a tile, north up. The sea is what is dark and can be
// reached from outside the tiles over dark ground: lakes, caves and dark woods stay.
import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { openCasc } from "./casc.mjs";
import { decodeBlp } from "./blp.mjs";

const args = process.argv.slice(2);
const GAME = args.includes("--game") ? args[args.indexOf("--game") + 1] : "D:/Games/World of Warcraft";
const SIDE = 16, W = 64 * SIDE;
const BLUR = 2; // pixels (33 yards each) round the coast over which the tiles fade out

// Deep water: black (dark green nearer the coast) off the old lands, a flat dark blue off the later ones; and the
// flat grey of unfinished tiles.
function isSea(r, g, b) {
    const light = 0.3 * r + 0.59 * g + 0.11 * b;
    return light < 13 || (r < 24 && light < 38) || (Math.abs(r - g) < 3 && Math.abs(g - b) < 3 && r > 105 && r < 125);
}

const casc = openCasc(GAME, "wowf");
const list = readFileSync("Data/Forever/Minimap.lua", "utf8");
for (const [, c, body] of list.matchAll(/\[(\d+)\] = \{ --[^\n]*\n([\s\S]*?)\n {4}\}/g)) {
    const sea = new Float32Array(W * W).fill(1); // the share of each pixel that is deep water
    for (const [, key, id] of body.matchAll(/\[(\d+)\] = (\d+)/g)) {
        const buf = casc.read(+id);
        if (!buf) continue;
        const t = decodeBlp(buf, { small: true }), n = t.w / SIDE;
        const X = Math.floor(key / 100) * SIDE, Y = (key % 100) * SIDE;
        for (let y = 0; y < SIDE; y++) for (let x = 0; x < SIDE; x++) {
            let count = 0;
            for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
                const o = ((y * n + i) * t.w + x * n + j) * 4;
                if (isSea(t.data[o], t.data[o + 1], t.data[o + 2])) count++;
            }
            sea[(Y + y) * W + X + x] = count / n / n;
        }
    }
    // the open sea: flooded from the grid's edges
    const open = new Uint8Array(W * W), stack = [];
    for (let i = 0; i < W; i++) for (const k of [i, (W - 1) * W + i, i * W, i * W + W - 1]) {
        if (!open[k] && sea[k] > 0.6) { open[k] = 1; stack.push(k); }
    }
    while (stack.length) {
        const k = stack.pop(), x = k % W;
        for (const m of [x > 0 ? k - 1 : -1, x < W - 1 ? k + 1 : -1, k - W, k + W]) {
            if (m >= 0 && m < W * W && !open[m] && sea[m] > 0.6) { open[m] = 1; stack.push(m); }
        }
    }
    const out = Buffer.alloc(W * W * 4, 255);
    for (let y = 0; y < W; y++) for (let x = 0; x < W; x++) {
        let land = 0, n = 0;
        for (let i = -BLUR; i <= BLUR; i++) for (let j = -BLUR; j <= BLUR; j++) {
            const yy = y + i, xx = x + j;
            if (yy < 0 || xx < 0 || yy >= W || xx >= W) continue;
            n++;
            if (!open[yy * W + xx]) land++;
        }
        // (the fade falls on the water's side: the shore itself stays whole)
        out[(y * W + x) * 4 + 3] = open[y * W + x] ? Math.round(Math.min(1, land / n * 1.6) * 255) : 255;
    }
    const file = `Data/Forever/Land${c}.png`;
    const run = spawnSync("ffmpeg", ["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", `${W}x${W}`, "-i", "-",
        "-frames:v", "1", file], { input: out });
    if (run.status !== 0) throw new Error(`ffmpeg: ${run.stderr}`);
    console.log(`${file} written`);
}
