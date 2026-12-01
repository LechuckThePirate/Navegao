// Reads the terrain texture layers of split ADT tex0 files (Cataclysm and later format, as WoW Forever ships
// them). Exports parseTex0(buffer) -> { textures: [fdid], chunks: [ { layers: [ { tex, alpha: Uint8Array(4096) | null } ] } ] }
// and, run directly, prints how much ground each texture covers in the files given.
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

function chunks(buf, start = 0, end = buf.length) {
    const out = [];
    let p = start;
    while (p + 8 <= end) {
        const id = buf.toString("ascii", p, p + 4).split("").reverse().join("");
        const size = buf.readUInt32LE(p + 4);
        out.push({ id, start: p + 8, end: p + 8 + size });
        p += 8 + size;
    }
    return out;
}

// One alpha map (64 x 64, 0-255) from MCAL at `offset`, `size` bytes, as the layer's flags say it is stored.
function readAlpha(mcal, offset, size, flags) {
    const a = new Uint8Array(4096);
    if (flags & 0x200) { // compressed: runs of a copied or repeated byte
        let i = 0, p = offset;
        while (i < 4096 && p < mcal.length) {
            const head = mcal[p++];
            const count = head & 0x7f;
            if (head & 0x80) {
                const v = mcal[p++];
                for (let k = 0; k < count && i < 4096; k++) a[i++] = v;
            } else {
                for (let k = 0; k < count && i < 4096; k++) a[i++] = mcal[p++];
            }
        }
    } else if (size >= 4096) { // 8 bits a cell
        for (let i = 0; i < 4096; i++) a[i] = mcal[offset + i];
    } else { // 4 bits a cell, low nibble first
        for (let i = 0; i < 2048; i++) {
            const b = mcal[offset + i];
            a[i * 2] = (b & 0x0f) * 17;
            a[i * 2 + 1] = (b >> 4) * 17;
        }
    }
    return a;
}

export function parseTex0(buf) {
    const top = chunks(buf);
    const textures = [];
    for (const c of top) {
        if (c.id === "MDID") for (let p = c.start; p < c.end; p += 4) textures.push(buf.readUInt32LE(p));
    }
    const mcnks = [];
    for (const c of top) {
        if (c.id !== "MCNK") continue;
        const subs = chunks(buf, c.start, c.end);
        const mcly = subs.find((s) => s.id === "MCLY");
        const mcalChunk = subs.find((s) => s.id === "MCAL");
        const mcal = mcalChunk ? buf.subarray(mcalChunk.start, mcalChunk.end) : Buffer.alloc(0);
        const layers = [];
        if (mcly) {
            const n = (mcly.end - mcly.start) / 16;
            const raw = [];
            for (let i = 0; i < n; i++) {
                const p = mcly.start + i * 16;
                raw.push({ tex: buf.readUInt32LE(p), flags: buf.readUInt32LE(p + 4), offset: buf.readUInt32LE(p + 8) });
            }
            raw.forEach((l, i) => {
                let alpha = null;
                if (i > 0 && (l.flags & 0x100)) {
                    const next = raw.slice(i + 1).find((r) => r.flags & 0x100);
                    const size = (next ? next.offset : mcal.length) - l.offset;
                    alpha = readAlpha(mcal, l.offset, size, l.flags);
                }
                layers.push({ tex: l.tex, alpha });
            });
        }
        mcnks.push({ layers });
    }
    return { textures, chunks: mcnks };
}

// Run directly: coverage of each texture (by its FileDataID) over the files in a folder.
if (process.argv[1] === fileURLToPath(import.meta.url)) {
    const dir = process.argv[2] || "tools/local/adt";
    const cover = new Map();
    for (const f of readdirSync(dir).filter((n) => n.endsWith("_tex0.adt"))) {
        const t = parseTex0(readFileSync(`${dir}/${f}`));
        for (const ch of t.chunks) {
            ch.layers.forEach((l, i) => {
                const fdid = t.textures[l.tex];
                let sum = 0;
                if (i === 0) sum = 4096 * 255; else if (l.alpha) for (const v of l.alpha) sum += v;
                cover.set(fdid, (cover.get(fdid) || 0) + sum / 255 / 4096);
            });
        }
    }
    [...cover.entries()].sort((a, b) => b[1] - a[1]).forEach(([fdid, chunksWorth]) => console.log(fdid, chunksWorth.toFixed(1)));
}
