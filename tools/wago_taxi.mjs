// Generates Data/<Flavor>/Taxi.lua from the client's own flight tables (TaxiNodes, TaxiPath, TaxiPathNode), as the
// public DB2 browser at wago.tools exports them for a build. Node 18+ (global fetch).
//
//   node tools/wago_taxi.mjs [--build 1.60.1.71139] [--flavor forever]
//
// What is kept: every flight master either faction can use (MountCreatureID_0 is the Horde's mount, _1 the
// Alliance's), its world position and continent, and every direct leg between two of them with its price and its
// length in yards along the flight's own spline (TaxiPathNode), plus the seconds it stops on the way (Delay).
import { writeFileSync, mkdirSync } from "node:fs";

const args = process.argv.slice(2);
const opt = (name, dflt) => {
    const i = args.indexOf(`--${name}`);
    return i >= 0 ? args[i + 1] : dflt;
};
const BUILD = opt("build", "1.60.1.71139");
const FLAVOR = opt("flavor", "forever");
const FOLDER = { forever: "Forever" }[FLAVOR];
if (!FOLDER) throw new Error(`unknown flavor ${FLAVOR}`);

// A CSV line: commas outside double quotes split, "" inside quotes is a quote.
function parseLine(line) {
    const out = [];
    let cur = "", quoted = false;
    for (let i = 0; i < line.length; i++) {
        const ch = line[i];
        if (quoted) {
            if (ch === '"' && line[i + 1] === '"') { cur += '"'; i++; }
            else if (ch === '"') quoted = false;
            else cur += ch;
        } else if (ch === '"') quoted = true;
        else if (ch === ",") { out.push(cur); cur = ""; }
        else cur += ch;
    }
    out.push(cur);
    return out;
}

async function table(name) {
    const url = `https://wago.tools/db2/${name}/csv?build=${BUILD}`;
    const res = await fetch(url, { headers: { "User-Agent": "Navegao data generator" } });
    if (!res.ok) throw new Error(`${url}: ${res.status}`);
    const lines = (await res.text()).split(/\r?\n/).filter((l) => l.length > 0);
    const head = parseLine(lines[0]);
    return lines.slice(1).map((l) => {
        const cells = parseLine(l);
        const row = {};
        head.forEach((h, i) => { row[h] = cells[i]; });
        return row;
    });
}

const num = (s) => Number(s);
const round1 = (v) => Math.round(v * 10) / 10;
const luaString = (s) => '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';

const nodesCsv = await table("TaxiNodes");
const pathsCsv = await table("TaxiPath");
const pointsCsv = await table("TaxiPathNode");

// the continents of the open world: Eastern Kingdoms, Kalimdor (Outland and Northrend for the clients that have them)
const OPEN_WORLD = new Set([0, 1, 530, 571]);
const nodes = new Map();
for (const r of nodesCsv) {
    const id = num(r.ID);
    const horde = num(r.MountCreatureID_0) !== 0, alliance = num(r.MountCreatureID_1) !== 0;
    if (!horde && !alliance) continue; // no mount for anyone: not a flight master players use
    if (!OPEN_WORLD.has(num(r.ContinentID))) continue; // a battleground's own masters (Alterac Valley)
    nodes.set(id, { id, name: r.Name_lang, c: num(r.ContinentID), x: num(r.Pos_0), y: num(r.Pos_1), horde, alliance });
}

// each path's spline, in order
const splines = new Map();
for (const r of pointsCsv) {
    const id = num(r.PathID);
    if (!splines.has(id)) splines.set(id, []);
    splines.get(id).push({ i: num(r.NodeIndex), c: num(r.ContinentID), x: num(r.Loc_0), y: num(r.Loc_1), z: num(r.Loc_2), delay: num(r.Delay) });
}

// A flight's line, simplified (Douglas-Peucker, LINE_TOLERANCE yards): the points where it turns, ends kept.
const LINE_TOLERANCE = 25;
function simplify(pts) {
    if (pts.length < 3) return pts;
    const keep = new Array(pts.length).fill(false);
    keep[0] = keep[pts.length - 1] = true;
    const stack = [[0, pts.length - 1]];
    while (stack.length) {
        const [a, b] = stack.pop();
        const A = pts[a], Bp = pts[b];
        const dx = Bp.x - A.x, dy = Bp.y - A.y, len = Math.hypot(dx, dy) || 1;
        let worst = -1, wd = 0;
        for (let k = a + 1; k < b; k++) {
            const d = Math.abs(dy * (pts[k].x - A.x) - dx * (pts[k].y - A.y)) / len;
            if (d > wd) { wd = d; worst = k; }
        }
        if (worst >= 0 && wd > LINE_TOLERANCE) {
            keep[worst] = true;
            stack.push([a, worst], [worst, b]);
        }
    }
    return pts.filter((_, k) => keep[k]);
}

const paths = [];
const seen = new Set();
const flightPaths = new Set(); // the paths between two flight masters (the rest are boats, zeppelins, scripted rides)
for (const r of pathsCsv) {
    const from = num(r.FromTaxiNode), to = num(r.ToTaxiNode);
    if (!nodes.has(from) || !nodes.has(to) || from === to) continue;
    flightPaths.add(num(r.ID));
    const key = `${from}-${to}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const pts = (splines.get(num(r.ID)) || []).sort((a, b) => a.i - b.i);
    let len = 0, delay = 0;
    for (let k = 1; k < pts.length; k++) {
        const a = pts[k - 1], b = pts[k];
        if (a.c === b.c) len += Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z);
    }
    for (const p of pts) delay += p.delay || 0;
    if (len === 0) { // no spline: the straight line between the two masters
        const a = nodes.get(from), b = nodes.get(to);
        len = Math.hypot(b.x - a.x, b.y - a.y);
    }
    paths.push({ from, to, cost: num(r.Cost), len: round1(len), delay, line: simplify(pts.filter((q) => q.c === pts[0].c)) });
}
paths.sort((a, b) => a.from - b.from || a.to - b.to);

// only the masters some leg reaches
const used = new Set(paths.flatMap((p) => [p.from, p.to]));
const kept = [...nodes.values()].filter((n) => used.has(n.id)).sort((a, b) => a.id - b.id);

const out = [];
out.push(`-- Generated by tools/wago_taxi.mjs from the client's TaxiNodes, TaxiPath and TaxiPathNode tables, build ${BUILD}.`);
out.push("-- Never hand-edit: regenerate.");
out.push("local _, ns = ...");
out.push("");
out.push(`ns.TAXI_BUILD = "${BUILD}"`);
out.push("");
out.push("-- [nodeID] = { continent, world x (north), world y (west), Horde can use it, Alliance can use it, English name }");
out.push("ns.TAXI_NODES = {");
for (const n of kept) {
    out.push(`    [${n.id}] = { ${n.c}, ${round1(n.x)}, ${round1(n.y)}, ${n.horde}, ${n.alliance}, ${luaString(n.name)} },`);
}
out.push("}");
out.push("");
out.push("-- direct legs: { from node, to node, price in copper, length in yards, seconds stopped on the way }");
out.push("ns.TAXI_PATHS = {");
for (const p of paths) out.push(`    { ${p.from}, ${p.to}, ${p.cost}, ${p.len}, ${p.delay} },`);
out.push("}");
out.push("");
out.push(`-- the way each leg flies: ["from-to"] = { x1, y1, x2, y2, ... } (world yards, the points where it turns, ${LINE_TOLERANCE} yards off at most)`);
out.push("ns.TAXI_LINES = {");
for (const p of paths) {
    if (!p.line || p.line.length < 2) continue;
    out.push(`    ["${p.from}-${p.to}"] = { ${p.line.map((q) => `${Math.round(q.x)}, ${Math.round(q.y)}`).join(", ")} },`);
}
out.push("}");
out.push("");

// Boats and zeppelins: in this client they ride paths of the same table, ones between no two flight masters (the old
// ones name dummy taxi nodes of their own), stopping (Delay) at each dock. Every such path with two docks or more is one. Which are zeppelins and whose docks they are is not in
// the tables: TRANSPORT_KINDS says it for the known ones (Horde zeppelins, the Alliance's boats); any other is a boat
// anyone may take.
const TRANSPORT_KINDS = {
    285: ["zeppelin", "horde"], 301: ["zeppelin", "horde"], 302: ["zeppelin", "horde"],
    292: ["boat", "alliance"], 293: ["boat", "alliance"], 295: ["boat", "alliance"], 303: ["boat", "alliance"],
    11167: ["boat", "alliance"], 11616: ["boat", "alliance"],
};
const transports = [];
for (const [id, raw] of splines) {
    if (flightPaths.has(id)) continue;
    const pts = [...raw].sort((a, b) => a.i - b.i);
    const docks = [];
    pts.forEach((p, k) => { if (p.delay > 0) docks.push(k); });
    if (docks.length < 2) continue;
    // yards from each dock to the next one along the path, round the loop (the jumps between continents count 0)
    const between = docks.map((from, d) => {
        const to = docks[(d + 1) % docks.length];
        let len = 0;
        for (let k = from; k !== to; k = (k + 1) % pts.length) {
            const a = pts[k], b = pts[(k + 1) % pts.length];
            if (a.c === b.c) len += Math.hypot(b.x - a.x, b.y - a.y, b.z - a.z);
        }
        return round1(len);
    });
    const [kind, side] = TRANSPORT_KINDS[id] || ["boat", "both"];
    transports.push({ id, kind, side, docks: docks.map((k, d) => ({ ...pts[k], next: between[d] })) });
}
transports.sort((a, b) => a.id - b.id);
out.push("-- boats and zeppelins: { path, kind, Horde can use it, Alliance can use it, docks = { { continent, world x, world y,");
out.push("-- yards to the next dock, seconds stopped there }, ... } } (the docks in the order the transport calls at them)");
out.push("ns.TRANSPORTS = {");
for (const t of transports) {
    const docks = t.docks.map((d) => `{ ${d.c}, ${round1(d.x)}, ${round1(d.y)}, ${d.next}, ${d.delay} }`).join(", ");
    out.push(`    { ${t.id}, "${t.kind}", ${t.side !== "alliance"}, ${t.side !== "horde"}, { ${docks} } },`);
}
out.push("}");
out.push("");

mkdirSync(`Data/${FOLDER}`, { recursive: true });
writeFileSync(`Data/${FOLDER}/Taxi.lua`, out.join("\n"));
console.log(`Data/${FOLDER}/Taxi.lua: ${kept.length} flight masters, ${paths.length} legs, ${transports.length} boats and zeppelins (build ${BUILD})`);
