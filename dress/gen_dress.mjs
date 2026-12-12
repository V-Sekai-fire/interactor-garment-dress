import { writeFileSync } from 'node:fs';
import zlib from 'node:zlib';
// Spike 6011: the dress as data. Units mm, Z up, the front faces -Y. Every
// part is a stack of rings (low-poly, as the reference's quad rows) with a UV
// rule; ../godot builds them as cloth 2.5 mm thick and unions them with CSG.
// The SolidCraft script (commands) is still written, for the record of that
// attempt (README, "Build record").
// Run: node gen_dress.mjs > dress.json   (also writes dress.png)
const cmds = [];
const c = (command, params) => cmds.push({ command, params });
let sk = 0;

// A ring of n points; amp > 0 alternates the radius (pleats, ruffles).
// front: extra reach along -Y at the front point (a pointed peplum).
function ring(n, rx, ry, { amp = 0, front = 0, phase = 0 } = {}) {
  const pts = [];
  for (let i = 0; i < n; i++) {
    const t = (i / n) * 2 * Math.PI + phase - Math.PI / 2; // i = 0 at the front (-Y)
    const k = 1 + (i % 2 ? -amp : amp);
    let x = rx * k * Math.cos(t), y = ry * k * Math.sin(t);
    if (i === 0) y -= front;
    pts.push([+x.toFixed(2), +y.toFixed(2)]);
  }
  return pts;
}

function section(plane, offset, pts) {
  const name = `S${++sk}`;
  c('sketch.create', { plane, offset: String(offset), name });
  c('sketch.line', { points: pts, closed: true });
  c('sketch.finish', {});
  return { sketch: name };
}

const parts = [];
const part = (name) => parts.find((q) => q.name === name);
// One loft a pair of neighbouring sections (ruled rows), sewn into one body.
function loftRows(name, sections) {
  if (sections.length === 2) {
    c('surface.loft', { sections, name, body_name: name });
  } else {
    const rows = [];
    for (let i = 0; i + 1 < sections.length; i++) {
      const row = `${name} row ${i + 1}`;
      c('surface.loft', { sections: sections.slice(i, i + 2), name: row, body_name: row });
      rows.push(row);
    }
    c('surface.stitch', { bodies: rows, body_name: name, allow_open: true, name: `${name} sewn` });
  }
}
// Rings on horizontal planes: rows of [z, points around (cx, cy)].
function loftZ(name, color, rows, { cx = 0, cy = 0, body = false } = {}) {
  const rings = rows.map(([z, pts]) => pts.map(([x, y]) => [+(x + cx).toFixed(2), +(y + cy).toFixed(2), z]));
  loftRows(name, rings.map((r, i) => section('XY', rows[i][0], r.map(([x, y]) => [x, y]))));
  parts.push({ name, color, rings, ...(body ? { body } : {}) });
}
// Rings on YZ planes around (y0, z0): rows of [x, ry, rz, amp] (sleeves, bow loops).
function loftX(name, color, rows, y0, z0, { n = 12, body = false } = {}) {
  const rings = rows.map(([x, ry, rz, amp = 0]) =>
    ring(n, ry, rz, { amp }).map(([a, b]) => [x, +(a + y0).toFixed(2), +(b + z0).toFixed(2)]));
  loftRows(name, rings.map((r) => section('YZ', r[0][0], r.map(([, y, z]) => [y, z]))));
  parts.push({ name, color, rings, ...(body ? { body } : {}) });
}

const NAVY = '#1f2b5c', BLUE = '#2f6fbe', CREAM = '#f1e2d3', ORANGE = '#e0784a', LIGHT_BLUE = '#5b93d6';
const N = 16;  // rings of the bodice, collar and peplum
const NS = 20; // rings of the skirt: ten pleats, as the reference's top view shows

// Every part overlaps the cloth wall of the part it hangs from, or it is not
// welded to the garment and would fall off (the cloth is 2.5 mm thick).
const BODICE = [[300, 55, 42], [340, 59, 45], [385, 66, 52], [420, 61, 47], [440, 55, 42]];
loftZ('Bodice', NAVY, BODICE.map(([z, rx, ry]) => [z, ring(N, rx, ry)]));
// The bodice's outer surface at height z: its rings are ruled, so linear.
const bodiceAt = (z) => {
  for (let i = 0; i + 1 < BODICE.length; i++) {
    const [z0, x0, y0] = BODICE[i], [z1, x1, y1] = BODICE[i + 1];
    if (z >= z0 && z <= z1) { const f = (z - z0) / (z1 - z0); return [x0 + (x1 - x0) * f, y0 + (y1 - y0) * f]; }
  }
  throw new Error(`no bodice at z ${z}`);
};
// A sailor collar over the shoulders, starting inside the bodice's top.
const [nx, ny] = bodiceAt(438);
const COLLAR = [[438, nx - 0.2, ny - 0.2], [428, 78, 63], [424, 82, 66]];
loftZ('Collar', CREAM, COLLAR.map(([z, rx, ry], i) => [z, ring(N, rx, ry, { amp: i === 2 ? 0.04 : 0 })]));
// A fuller, flared peplum with a pointed front.
const [px, py] = bodiceAt(308);
// Its top ring is 1 mm outside the bodice's outer surface at z 314 and runs
// 6 mm down it, so the two walls lap.
const [qx, qy] = bodiceAt(314);
loftZ('Peplum', NAVY, [
  [314, ring(N, qx + 1, qy + 1)], [308, ring(N, px + 2.2, py + 2.2)], [278, ring(N, 92, 78, { front: 16, amp: 0.06 })],
  [258, ring(N, 108, 92, { front: 20, amp: 0.1 })],
]);
// The skirt: deep pleats that widen to a scalloped hem. Its waist starts 6 mm
// up inside the bodice's wall (1 mm in from the outer surface), so it laps it.
const [wx, wy] = bodiceAt(306);
loftZ('Overskirt', BLUE, [
  [306, ring(NS, wx - 1, wy - 1)], [300, ring(NS, 56, 43)], [230, ring(NS, 122, 106, { amp: 0.06 })],
  [150, ring(NS, 170, 155, { amp: 0.12 })], [95, ring(NS, 196, 182, { amp: 0.16 })],
]);
const HEM = [[95, NAVY], [84, CREAM], [79, ORANGE], [75, NAVY], [64]];
const hr = (z) => 196 + (95 - z) * 0.45;
for (let i = 0; i < HEM.length - 1; i++) {
  const [z0, col] = HEM[i], [z1] = HEM[i + 1];
  // Each band starts 3 mm up inside the one above it (1 mm in), so they lap.
  loftZ(`Hem${i + 1}`, col, [
    [z0 + 3, ring(NS, hr(z0 + 3) - 1, hr(z0 + 3) - 15, { amp: 0.16 })],
    [z0, ring(NS, hr(z0), hr(z0) - 14, { amp: 0.16 })],
    [z1, ring(NS, hr(z1), hr(z1) - 14, { amp: 0.16 })],
  ]);
  parts.at(-1).band = [z0, z1]; // its stripe, without the lap
}
// The petticoat is sewn inside the last hem band (its top ring is the band's
// shape scaled 0.99, inside the band's wall) and ends in a zigzag ruffle.
loftZ('Petticoat', CREAM, [
  [70, ring(NS, 0.99 * hr(70), 0.99 * (hr(70) - 14), { amp: 0.16 })],
  [44, ring(NS, 236, 222, { amp: 0.2, phase: Math.PI / NS })],
]);
// Puffed sleeves, starting inside the bodice, with a ruffled cuff sewn over
// each sleeve's end.
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  loftX(`Sleeve${side}`, CREAM, [[58, 28, 28], [68, 44, 44], [88, 52, 52], [106, 42, 42], [116, 25, 25]]
    .map(([x, ry, rz]) => [s * x, ry, rz]), 0, 418);
  loftX(`Cuff${side}`, LIGHT_BLUE, [[112, 29.5, 29.5], [118, 32, 32, 0.1], [124, 36, 36, 0.18]]
    .map(([x, ry, rz, amp]) => [s * x, ry, rz, amp]), 0, 418);
}
// Four buttons, each starting 1.5 mm inside the bodice's wall.
for (let i = 0; i < 4; i++) {
  const z = 316 + i * 18;
  const yb = +(-(bodiceAt(z)[1] - 1.5)).toFixed(2);
  loftZ(`Button${i + 1}`, ORANGE, [], { body: true });
  parts.pop();
  c('solid.cylinder', { diameter: 7, height: 5.5, base: [0, yb, z], axis: [0, -1, 0],
    operation: 'new', body_name: `Button${i + 1}`, name: `Button${i + 1}` });
  parts.push({ name: `Button${i + 1}`, color: ORANGE, body: true,
    rings: [yb, yb - 5.5].map((y) => ring(12, 3.5, 3.5).map(([a, b]) => [a, y, +(b + z).toFixed(2)])) });
}
// The bow at the collar's front: a knot sunk into the collar's wall, two
// loops and two tails, each starting inside the knot.
const BZ = 431, BY = -(COLLAR[0][2] + (COLLAR[1][2] - COLLAR[0][2]) * (438 - BZ) / 10) + 1.2;
parts.push({ name: 'BowKnot', color: LIGHT_BLUE, body: true,
  rings: [BY, BY - 8].map((y) => ring(12, 6, 6).map(([a, b]) => [a, +y.toFixed(2), +(b + BZ).toFixed(2)])) });
c('solid.cylinder', { diameter: 12, height: 8, base: [0, BY, BZ], axis: [0, -1, 0], operation: 'new', body_name: 'BowKnot', name: 'BowKnot' });
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  loftX(`BowLoop${side}`, LIGHT_BLUE, [[1, 3, 4], [10, 4, 9], [20, 3, 11], [26, 1.5, 6]]
    .map(([x, ry, rz]) => [s * x, ry, rz]), BY - 4, BZ, { body: true });
  loftZ(`BowTail${side}`, LIGHT_BLUE, [[BZ - 1, ring(8, 3, 1.5)], [BZ - 14, ring(8, 3.5, 1.5)], [BZ - 26, ring(8, 4, 1.5)]],
    { cx: s * 4, cy: BY - 4, body: true });
}

// Lazy unwrapping, as the reference does it: the 64 x 64 texture is four
// columns of 16 px, and each part is a narrow strip in its column, projected
// from the front (u follows x, or y for the sleeves and bow loops) and running
// down the part (v follows the height, or the length of a sleeve). Strips of
// the same column overlap, as in the reference. The cloth has two sides: the
// outer one reads the left strip of a column, the inner one the right strip,
// painted darker, as the reference's inside reads darker.
// A part's rule: u = (inner ? ui : uo) + su * (p[cross] - c0), c0 the part's middle;
//   t = v0 + (v1 - v0) * (p[key] - top) * dir / len, or a fixed t.
const SIZE = 64, COL = 16, HALF = 3; // a strip is 6 px wide
const OUT = 4.5, IN = 11.5;          // strip centres, px from the column's left edge
const COLUMNS = [
  // column, colour, axis, [part, v0, v1], ...
  { col: 0, colour: NAVY, key: 'z', bands: [['Bodice', 0, 1], ['Peplum', 0, 1]] },
  { col: 1, colour: BLUE, key: 'z', bands: [['Overskirt', 0, 1], ['Hem1', 0, 1], ['Hem2', 0, 1], ['Hem3', 0, 1], ['Hem4', 0, 1]] },
  { col: 2, colour: CREAM, key: 'x', bands: [['SleeveR', 0, 52 / 64], ['SleeveL', 0, 52 / 64], ['CuffR', 52 / 64, 1], ['CuffL', 52 / 64, 1]] },
  { col: 3, colour: CREAM, key: 'z', bands: [['Button1', 0, 8 / 64], ['Button2', 0, 8 / 64], ['Button3', 0, 8 / 64], ['Button4', 0, 8 / 64],
    ['BowKnot', 8 / 64, 16 / 64], ['BowLoopR', 8 / 64, 16 / 64], ['BowLoopL', 8 / 64, 16 / 64], ['BowTailR', 8 / 64, 16 / 64], ['BowTailL', 8 / 64, 16 / 64],
    ['Collar', 16 / 64, 32 / 64], ['Petticoat', 32 / 64, 1]] },
];
const FIXED = new Set(['Hem1', 'Hem2', 'Hem3', 'Hem4', 'Button1', 'Button2', 'Button3', 'Button4', 'BowKnot', 'BowLoopR', 'BowLoopL', 'BowTailR', 'BowTailL']);
const rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
const pix = Array.from({ length: SIZE }, () => Array(SIZE).fill([0, 0, 0]));
const paint = (col, y0, y1, colour) => {
  for (let y = Math.max(0, y0); y < Math.min(SIZE, y1); y++) {
    const k = 1.08 - 0.2 * (y + 0.5) / SIZE; // a vertical gradient, light at the top
    for (let x = col * COL; x < (col + 1) * COL; x++) {
      const dx = x + 0.5 - col * COL;
      const inner = dx > COL / 2;
      const off = Math.abs(dx - (inner ? IN : OUT)) / HALF; // 0 at a strip's centre, 1 at its edge
      const shade = k * (inner ? 0.72 : 1) * (1 - 0.18 * Math.min(1, off) ** 2);
      pix[y][x] = rgb(colour).map((v) => Math.min(255, Math.round(v * shade)));
    }
  }
};
const coord = { x: 0, y: 1, z: 2 };
for (const g of COLUMNS) {
  paint(g.col, 0, SIZE, g.colour);
  for (const [name, v0, v1] of g.bands) {
    const p = part(name);
    if (!p) throw new Error(`no part ${name}`);
    const flat = p.rings.flat();
    const key = g.key;
    // The cross axis: x across the body, y across a sleeve or a bow loop.
    const cross = key === 'x' || name.startsWith('BowLoop') ? 'y' : 'x';
    const cs = flat.map((q) => q[coord[cross]]);
    const c0 = +((Math.max(...cs) + Math.min(...cs)) / 2).toFixed(3);
    const span = (Math.max(...cs) - Math.min(...cs)) / 2;
    const su = (HALF - 0.5) / SIZE / Math.max(span, 1e-3);
    const left = g.col * COL;
    const uo = (left + OUT) / SIZE, ui = (left + IN) / SIZE;
    // The column's own height range: the parts sharing this column and band.
    const mates = g.bands.filter(([, a, b]) => a === v0 && b === v1).map(([m]) => part(m));
    const along = (q) => (key === 'x' ? Math.abs(q[0]) : q[2]);
    const lo = Math.min(...mates.flatMap((m) => m.rings.flat().map(along)));
    const hi = Math.max(...mates.flatMap((m) => m.rings.flat().map(along)));
    const top = key === 'z' ? hi : lo, dir = key === 'z' ? -1 : 1, len = hi - lo;
    if (name.startsWith('Hem')) {
      // A hem band keeps one row of the skirt column: its stripe, painted.
      const zs = p.band;
      const a = v0 + (v1 - v0) * (Math.max(...zs) - top) * dir / len, b = v0 + (v1 - v0) * (Math.min(...zs) - top) * dir / len;
      // Rows by rounding both edges, so neighbouring bands never share a row.
      const r0 = Math.round(a * SIZE), r1 = Math.max(r0 + 1, Math.round(b * SIZE));
      paint(g.col, r0, r1, p.color);
      p.uv = { uo, ui, su, cross, c0, t: (r0 + r1) / 2 / SIZE };
    } else if (FIXED.has(name)) {
      const r0 = Math.round(v0 * SIZE), r1 = Math.round(v1 * SIZE);
      paint(g.col, r0, r1, p.color);
      p.uv = { uo, ui, su, cross, c0, t: (r0 + r1) / 2 / SIZE };
    } else {
      // A part with a band of its own, in another colour, paints it.
      if (p.color !== g.colour && v1 - v0 < 1) paint(g.col, Math.round(v0 * SIZE), Math.round(v1 * SIZE), p.color);
      // Half a texel in from the band's edges, so a vertex on an edge reads its own band.
      const pad = 0.5 / SIZE;
      p.uv = { uo, ui, su, cross, c0, key: key === 'x' ? 'x' : 'z', top: key === 'x' ? Math.sign(flat[0][0]) * lo : top,
        dir: key === 'x' ? Math.sign(flat[0][0]) : dir, len, v0: v0 + pad, v1: v1 - pad };
    }
  }
}
for (const p of parts) if (!p.uv) throw new Error(`no UV rule for ${p.name}`);
// What each part is sewn to: ../godot intersects the two with CSG, and the
// overlap must have volume, or the part would fall off.
const ON = { Collar: 'Bodice', Peplum: 'Bodice', Overskirt: 'Bodice', Hem1: 'Overskirt', Hem2: 'Hem1', Hem3: 'Hem2',
  Hem4: 'Hem3', Petticoat: 'Hem4', SleeveR: 'Bodice', SleeveL: 'Bodice', CuffR: 'SleeveR', CuffL: 'SleeveL',
  Button1: 'Bodice', Button2: 'Bodice', Button3: 'Bodice', Button4: 'Bodice', BowKnot: 'Collar',
  BowLoopR: 'BowKnot', BowLoopL: 'BowKnot', BowTailR: 'BowKnot', BowTailL: 'BowKnot' };
for (const p of parts) if (p.name !== 'Bodice') { if (!ON[p.name]) throw new Error(`${p.name} hangs from nothing`); p.on = ON[p.name]; }
// SolidCraft's planar frames carry the same rule for the outer side:
// p -> ((p - o).u / |u|^2, (p - o).v / |v|^2).
const FAR = 1e6;
const axis = (k, len) => { const v = [0, 0, 0]; v[coord[k]] = len; return v; };
for (let i = 0; i < parts.length; i++) {
  const p = parts[i], uv = p.uv;
  const u = axis(uv.cross, 1 / uv.su);
  const o = [0, 0, 0];
  o[coord[uv.cross]] = uv.c0 - uv.uo / uv.su;
  let v;
  if ('t' in uv) {
    v = axis('z', -FAR);
    o[2] = uv.t * FAR;
  } else {
    const L = uv.dir * uv.len / (uv.v1 - uv.v0);
    v = axis(uv.key, L);
    o[coord[uv.key]] = uv.top - uv.v0 * L;
  }
  c('render.surface.import', {
    name: 'Dress', set: { width: 64, height: 64, job: { method: 'gpu_path', options: {} } },
    body_index: i, body_name: p.name,
    frame: { origin: o.map((x) => +x.toFixed(4)), u: u.map((x) => +x.toFixed(4)), v: v.map((x) => +x.toFixed(4)) },
    maps: { base_color_srgb: { path: 'dress.png' } },
    provenance: { author: 'V-Sekai Fire', source: 'garrison spike 6011 gen_dress.mjs', license: 'MIT' },
  });
}

// dress.png: the texture, written beside the script (standard PNG, 8-bit RGB).
const chunk = (tag, data) => {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(zlib.crc32(Buffer.concat([Buffer.from(tag), data])));
  return Buffer.concat([len, Buffer.from(tag), data, crc]);
};
const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(SIZE, 0); ihdr.writeUInt32BE(SIZE, 4); ihdr.set([8, 2, 0, 0, 0], 8);
const raw = Buffer.concat(pix.map((row) => Buffer.from([0, ...row.flat()])));
writeFileSync(new URL('./dress.png', import.meta.url), Buffer.concat([
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
  chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0)),
]));

console.log(JSON.stringify({ commands: cmds, parts }, null, 1));
