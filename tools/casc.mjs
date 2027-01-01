// Reads files by FileDataID out of an installed World of Warcraft client (its CASC storage, never written to).
//   const casc = openCasc("D:/Games/World of Warcraft", "wowf"); casc.read(fdid) -> Buffer, or null when the client
//   doesn't have the file (casc.has(fdid): whether the build lists it at all).
import { readFileSync, readdirSync, openSync, readSync } from "node:fs";
import { inflateSync } from "node:zlib";

function decodeBlte(buf) {
    if (buf.toString("ascii", 0, 4) !== "BLTE") throw new Error("not BLTE");
    const headerSize = buf.readUInt32BE(4);
    const parts = [];
    if (headerSize === 0) parts.push(buf.subarray(8));
    else {
        const n = buf.readUIntBE(9, 3);
        for (let i = 0, p = headerSize; i < n; i++) {
            const size = buf.readUInt32BE(12 + i * 24);
            parts.push(buf.subarray(p, p + size));
            p += size;
        }
    }
    return Buffer.concat(parts.map((part) => {
        const mode = String.fromCharCode(part[0]);
        if (mode === "N") return part.subarray(1);
        if (mode === "Z") return inflateSync(part.subarray(1));
        throw new Error(`BLTE chunk of kind ${mode}`);
    }));
}

export function openCasc(gameDir, product) {
    const data = `${gameDir}/Data/data`;
    // the build under way of that product
    const [head, ...rows] = readFileSync(`${gameDir}/.build.info`, "utf8").trim().split(/\r?\n/).map((l) => l.split("|"));
    const col = (name) => head.findIndex((h) => h.startsWith(name + "!"));
    const row = rows.find((r) => r[col("Product")] === product);
    if (!row) throw new Error(`no ${product} in ${gameDir}`);
    const key = row[col("Build Key")];
    const config = readFileSync(`${gameDir}/Data/config/${key.slice(0, 2)}/${key.slice(2, 4)}/${key}`, "utf8");
    const setting = (name) => config.match(new RegExp(`^${name} = (.*)$`, "m"))[1].split(" ");

    // where each encoded key lies: the newest index of each of the 16 buckets
    const newest = {};
    for (const f of readdirSync(data).filter((n) => n.endsWith(".idx")).sort()) newest[f.slice(0, 2)] = f;
    const places = new Map();
    for (const f of Object.values(newest)) {
        const b = readFileSync(`${data}/${f}`);
        let p = (8 + b.readUInt32LE(0) + 15) & ~15;
        const end = p + 8 + b.readUInt32LE(p);
        for (p += 8; p + 18 <= end; p += 18) {
            const high = b[p + 9], low = b.readUInt32BE(p + 10);
            places.set(b.toString("hex", p, p + 9),
                { archive: high * 4 + (low >>> 30), offset: low & 0x3fffffff, size: b.readUInt32LE(p + 14) });
        }
    }
    const archives = {};
    function readEncoded(ekey) {
        const at = places.get(ekey.slice(0, 18));
        if (!at) return null;
        archives[at.archive] ??= openSync(`${data}/data.${String(at.archive).padStart(3, "0")}`, "r");
        const buf = Buffer.alloc(at.size);
        readSync(archives[at.archive], buf, 0, at.size, at.offset);
        return decodeBlte(buf.subarray(30)); // (30 bytes of the archive's own header)
    }

    // content key -> encoded key
    const enc = readEncoded(setting("encoding")[1]);
    const pageSize = enc.readUInt16BE(5) * 1024, pages = enc.readUInt32BE(9);
    const first = 22 + enc.readUInt32BE(18) + pages * 32;
    const encoded = new Map();
    for (let i = 0; i < pages; i++) {
        for (let p = first + i * pageSize, end = p + pageSize; p + 22 <= end && enc[p] > 0; p += 22 + enc[p] * 16) {
            encoded.set(enc.toString("latin1", p + 6, p + 22), enc.toString("hex", p + 22, p + 38));
        }
    }

    // FileDataID -> content keys (one a locale)
    const root = readEncoded(encoded.get(Buffer.from(setting("root")[0], "hex").toString("latin1")));
    const files = new Map();
    let p = 12, version = 0;
    if (root.toString("ascii", 0, 4) !== "TSFM") throw new Error("root of another kind");
    if (root.readUInt32LE(4) < 100) { version = root.readUInt32LE(8); p = root.readUInt32LE(4); }
    while (p < root.length) {
        const count = root.readUInt32LE(p);
        const flags = version >= 2 ? root.readUInt32LE(p + 8) | root.readUInt32LE(p + 12) | (root[p + 16] << 17)
            : root.readUInt32LE(p + 4);
        p += version >= 2 ? 17 : 12;
        const keys = p + count * 4;
        for (let i = 0, id = -1; i < count; i++) {
            id += root.readInt32LE(p + i * 4) + 1;
            const k = root.toString("latin1", keys + i * 16, keys + i * 16 + 16);
            if (files.has(id)) files.get(id).push(k); else files.set(id, [k]);
        }
        p = keys + count * 16 + (flags & 0x10000000 ? 0 : count * 8);
    }
    return {
        has: (id) => files.has(id),
        read(id) {
            for (const k of files.get(id) || []) {
                const buf = encoded.has(k) && readEncoded(encoded.get(k));
                if (buf) return buf;
            }
            return null;
        },
    };
}
