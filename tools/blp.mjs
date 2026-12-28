// Reads BLP2 textures as the client ships its maps (DXT1/3/5; their alpha is left out): decodeBlp(buf) -> the whole
// picture { w, h, data: RGBA }, or with { small: true } a quarter of its size, each 4 x 4 block's mean (far quicker).
export function decodeBlp(buf, { small = false } = {}) {
    if (buf.toString("ascii", 0, 4) !== "BLP2" || buf[8] !== 2) throw new Error("not a DXT BLP2");
    const dxt1 = buf[10] === 0; // (no alpha)
    const width = buf.readUInt32LE(12), height = buf.readUInt32LE(16);
    const w = small ? width / 4 : width, h = small ? height / 4 : height;
    const size = dxt1 ? 8 : 16, data = Buffer.alloc(w * h * 4, 255);
    const c = new Float64Array(12);
    let p = buf.readUInt32LE(20);
    for (let by = 0; by < height; by += 4) for (let bx = 0; bx < width; bx += 4, p += size) {
        const q = p + size - 8;
        const c0 = buf.readUInt16LE(q), c1 = buf.readUInt16LE(q + 2), bits = buf.readUInt32LE(q + 4);
        c[0] = (c0 >> 11) * 255 / 31; c[1] = ((c0 >> 5) & 63) * 255 / 63; c[2] = (c0 & 31) * 255 / 31;
        c[3] = (c1 >> 11) * 255 / 31; c[4] = ((c1 >> 5) & 63) * 255 / 63; c[5] = (c1 & 31) * 255 / 31;
        const four = !dxt1 || c0 > c1;
        for (let i = 0; i < 3; i++) {
            c[6 + i] = four ? (2 * c[i] + c[3 + i]) / 3 : (c[i] + c[3 + i]) / 2;
            c[9 + i] = four ? (c[i] + 2 * c[3 + i]) / 3 : 0;
        }
        if (small) {
            let r = 0, g = 0, b = 0;
            for (let i = 0; i < 16; i++) {
                const k = ((bits >>> (i * 2)) & 3) * 3;
                r += c[k]; g += c[k + 1]; b += c[k + 2];
            }
            const o = (by / 4 * w + bx / 4) * 4;
            data[o] = r / 16; data[o + 1] = g / 16; data[o + 2] = b / 16;
            continue;
        }
        for (let i = 0; i < 16; i++) {
            const x = bx + (i & 3), y = by + (i >> 2);
            if (x >= w || y >= h) continue;
            const k = ((bits >>> (i * 2)) & 3) * 3, o = (y * w + x) * 4;
            data[o] = c[k]; data[o + 1] = c[k + 1]; data[o + 2] = c[k + 2];
        }
    }
    return { w, h, data };
}
