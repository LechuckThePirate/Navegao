// The road network of a continent from its tiles' road masks (tools/terrain_roads.mjs): the masks are put together,
// closed (small holes and cracks filled), thinned to one pixel (Zhang-Suen), traced into lines between junctions and
// ends (a pixel's kind told by its crossing number: 1 an end, 2 a road going on, 3+ a junction), short spurs dropped,
// ends that stop short of another road joined to it, and each line cut into points about SPACING yards apart.
import { readFileSync, writeFileSync, readdirSync } from "node:fs";
import { execFileSync } from "node:child_process";

const TILE = 1600 / 3;
const SPUR = 6;        // a dead-end branch shorter than this (pixels) is dropped
const BRIDGE = 10;     // an end this close (pixels) to another road is joined to it
const SPACING = 30;    // yards between the points kept along a road

export function buildNetwork(c, dir, PX, picture) {
    const side = 16 * PX;
    const tiles = readdirSync(dir).filter((n) => n.endsWith(".mask")).map((n) => {
        const m = n.match(/^(\d+)_(\d+)\.mask$/);
        return { x: +m[1], y: +m[2], file: `${dir}/${n}` };
    });
    const minX = Math.min(...tiles.map((t) => t.x)), minY = Math.min(...tiles.map((t) => t.y));
    const maxX = Math.max(...tiles.map((t) => t.x)), maxY = Math.max(...tiles.map((t) => t.y));
    const W = (maxX - minX + 1) * side, H = (maxY - minY + 1) * side;
    const yardsPerPx = TILE / side;

    let mask = new Uint8Array(W * H);
    for (const t of tiles) {
        const m = readFileSync(t.file);
        if (m.length !== side * side) continue;
        const ox = (t.x - minX) * side, oy = (t.y - minY) * side;
        for (let y = 0; y < side; y++) for (let x = 0; x < side; x++) if (m[y * side + x]) mask[(oy + y) * W + ox + x] = 1;
    }
    const original = mask.slice();

    const morph = (m, grow) => {
        const out = new Uint8Array(W * H);
        for (let y = 1; y < H - 1; y++) for (let x = 1; x < W - 1; x++) {
            let any = 0, all = 1;
            for (let dy = -1; dy <= 1; dy++) {
                const row = (y + dy) * W + x;
                for (let dx = -1; dx <= 1; dx++) { const v = m[row + dx]; any |= v; all &= v; }
            }
            out[y * W + x] = grow ? any : all;
        }
        return out;
    };
    mask = morph(morph(mask, true), false);

    // thinning, looking only at road pixels
    const skel = mask;
    const at = (x, y) => (x >= 0 && y >= 0 && x < W && y < H ? skel[y * W + x] : 0);
    let live = [];
    for (let i = 0; i < W * H; i++) if (skel[i]) live.push(i);
    let changed = true;
    while (changed) {
        changed = false;
        for (const step of [0, 1]) {
            const del = [];
            for (const i of live) {
                if (!skel[i]) continue;
                const x = i % W, y = (i - x) / W;
                const p = [at(x, y - 1), at(x + 1, y - 1), at(x + 1, y), at(x + 1, y + 1), at(x, y + 1), at(x - 1, y + 1), at(x - 1, y), at(x - 1, y - 1)];
                const b = p[0] + p[1] + p[2] + p[3] + p[4] + p[5] + p[6] + p[7];
                if (b < 2 || b > 6) continue;
                let a = 0;
                for (let k = 0; k < 8; k++) if (!p[k] && p[(k + 1) % 8]) a++;
                if (a !== 1) continue;
                if (step === 0 && (p[0] * p[2] * p[4] || p[2] * p[4] * p[6])) continue;
                if (step === 1 && (p[0] * p[2] * p[6] || p[0] * p[4] * p[6])) continue;
                del.push(i);
            }
            for (const i of del) skel[i] = 0;
            if (del.length) changed = true;
        }
        live = live.filter((i) => skel[i]);
    }

    const RING = [[0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1]];
    const kind = new Map();
    for (const i of live) {
        const x = i % W, y = (i - x) / W;
        let cn = 0;
        for (let k = 0; k < 8; k++) {
            const [dx, dy] = RING[k], [ex, ey] = RING[(k + 1) % 8];
            if (!at(x + dx, y + dy) && at(x + ex, y + ey)) cn++;
        }
        kind.set(i, cn);
    }
    const straight = (i, j) => Math.abs(i - j) === 1 || Math.abs(i - j) === W;
    const nbrs = (i) => {
        const x = i % W, y = (i - x) / W, out = [];
        for (const [dx, dy] of RING) if (at(x + dx, y + dy)) out.push((y + dy) * W + x + dx);
        return out.sort((p, q) => (straight(p, i) ? 0 : 1) - (straight(q, i) ? 0 : 1));
    };
    const isNode = (i) => kind.get(i) !== 2;
    const isEnd = (i) => kind.get(i) <= 1;
    const visited = new Set();
    let lines = [];
    const trace = (start, first) => {
        const line = [start, first], inLine = new Set(line);
        let prev = start, cur = first;
        while (!isNode(cur)) {
            visited.add(cur);
            const next = nbrs(cur).find((k) => k !== prev && !visited.has(k) && !inLine.has(k));
            if (next === undefined) break;
            prev = cur; cur = next;
            line.push(cur); inLine.add(cur);
        }
        return line;
    };
    for (const i of live) {
        if (!isNode(i)) continue;
        for (const n of nbrs(i)) {
            if (visited.has(n) || (isNode(n) && n < i)) continue;
            lines.push(trace(i, n));
        }
    }
    for (const i of live) {
        if (!visited.has(i) && !isNode(i)) {
            const n = nbrs(i)[0];
            if (n !== undefined) lines.push(trace(i, n));
        }
    }
    lines = lines.filter((l) => !(l.length < SPUR && isEnd(l[0]) !== isEnd(l[l.length - 1])));

    const owner = new Map();
    lines.forEach((l, k) => l.forEach((i) => owner.set(i, k)));
    const bridges = [];
    lines.forEach((l, k) => {
        for (const end of [l[0], l[l.length - 1]]) {
            if (!isEnd(end)) continue;
            const ex = end % W, ey = (end - ex) / W;
            let best, bd = Infinity;
            for (let y = Math.max(0, ey - BRIDGE); y <= Math.min(H - 1, ey + BRIDGE); y++) {
                for (let x = Math.max(0, ex - BRIDGE); x <= Math.min(W - 1, ex + BRIDGE); x++) {
                    const o = owner.get(y * W + x);
                    if (o === undefined || o === k) continue;
                    const d = (x - ex) ** 2 + (y - ey) ** 2;
                    if (d < bd) { bd = d; best = y * W + x; }
                }
            }
            if (best !== undefined && bd <= BRIDGE * BRIDGE) bridges.push([end, best]);
        }
    });

    const nodes = [], edges = [], nodeOf = new Map();
    const node = (i) => {
        if (!nodeOf.has(i)) {
            const x = i % W, y = (i - x) / W;
            nodeOf.set(i, nodes.length);
            nodes.push([c, Math.round(((32 - minY) * TILE - (y + 0.5) * yardsPerPx) * 10) / 10,
                Math.round(((32 - minX) * TILE - (x + 0.5) * yardsPerPx) * 10) / 10]);
        }
        return nodeOf.get(i);
    };
    // a point of a line onto the line's end, if it is the very same pixel the next one would be: no doubled points
    const step = Math.max(1, Math.round(SPACING / yardsPerPx));
    for (const l of lines) {
        if (l.length < 2) continue;
        let prev = node(l[0]);
        for (let k = step; k < l.length - 1; k += step) {
            const n = node(l[k]);
            if (n !== prev) edges.push([prev, n]);
            prev = n;
        }
        const last = node(l[l.length - 1]);
        if (last !== prev) edges.push([prev, last]);
    }
    for (const [a, b] of bridges) {
        const na = node(a), nb = node(b);
        if (na !== nb) edges.push([na, nb]);
    }

    if (picture) {
        // a picture: the painted roads grey, the network red (at a quarter of the size)
        const img = Buffer.alloc(W * H * 3, 15);
        for (let i = 0; i < W * H; i++) if (original[i]) { img[i * 3] = 90; img[i * 3 + 1] = 90; img[i * 3 + 2] = 90; }
        const pixelOf = new Map([...nodeOf.entries()].map(([i, n]) => [n, i]));
        for (const [a, b] of edges) {
            const pa = pixelOf.get(a), pb = pixelOf.get(b);
            const [x0, y0, x1, y1] = [pa % W, Math.floor(pa / W), pb % W, Math.floor(pb / W)];
            const n = Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0), 1);
            for (let s = 0; s <= n; s++) {
                for (let t = -1; t <= 1; t++) {
                    const x = Math.round(x0 + (x1 - x0) * s / n) + t, y = Math.round(y0 + (y1 - y0) * s / n);
                    if (x < 0 || x >= W) continue;
                    const o = (y * W + x) * 3; img[o] = 255; img[o + 1] = 50; img[o + 2] = 40;
                }
            }
        }
        writeFileSync(`${picture}.ppm`, Buffer.concat([Buffer.from(`P6 ${W} ${H} 255\n`), img]));
        execFileSync("ffmpeg", ["-loglevel", "error", "-y", "-i", `${picture}.ppm`, "-vf", "scale=iw/4:-1:flags=area", `${picture}.png`]);
    }
    return { nodes, edges };
}
