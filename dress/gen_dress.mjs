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

const NAVY = '#1f2b5c', BLUE = '#2f6fbe', CREAM = '#dccbb8', ORANGE = '#e0784a', LIGHT_BLUE = '#5b93d6';
// Shape parameters the orbit fit (../level2/fit.mjs) adjusts; DRESS_PARAMS (JSON) overrides any of them.
const P = { puff: 1, sleeveX: 128, sleeveZ: 322, pleat: 1, collar: 1, skirt: 1, flare: 1, shoulderX: 58, cap: 1,
  bod: [1, 1, 1, 1, 1], bodY: 1, sk: [1, 1, 1, 1, 1], skY: 1, sl: [1, 1, 1, 1, 1] };
// DRESS_PARAMS keys: a name, or name.i for one entry of a per-ring list (bod.2 is the third bodice ring).
for (const [k, v] of Object.entries(JSON.parse(process.env.DRESS_PARAMS ?? '{}'))) {
  const [name, i] = k.split('.');
  if (i === undefined) P[name] = v; else P[name][+i] = v;
}
export const PARAMS = P;
const N = 16;  // rings of the bodice, collar and peplum
const NS = 20; // rings of the skirt: ten pleats, as the reference's top view shows

// Every part overlaps the cloth wall of the part it hangs from, or it is not
// welded to the garment and would fall off (the cloth is 2.5 mm thick).
const BODICE = [[300, 55, 42], [340, 59, 45], [385, 66, 52], [420, 61, 47], [440, 55, 42]]
  .map(([z, rx, ry], i) => [z, rx * P.bod[i], ry * P.bod[i] * P.bodY]);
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
// Narrow at the sides (under 55.5 mm), so it never reaches the sleeves (x 58).
const COLLAR = [[438, nx - 0.2, ny - 0.2], [428, 52 * P.collar, 63 * P.collar], [424, 53 * P.collar, 66 * P.collar]];
loftZ('Collar', CREAM, COLLAR.map(([z, rx, ry], i) => [z, ring(N, rx, ry, { amp: i === 2 ? 0.04 : 0 })]));
// A short peplum, close over the skirt's waist (the reference has almost
// none): its top laps the bodice at z 314, its rim stands clear of the skirt.
const [px, py] = bodiceAt(308);
const [qx, qy] = bodiceAt(314);
loftZ('Peplum', NAVY, [
  [314, ring(N, qx + 1, qy + 1)], [300, ring(N, 63, 50)], [292, ring(N, 66, 53, { front: 8, amp: 0.03 })],
]);
// The skirt: a bell, as the reference's front silhouette measures (its
// half-width about 85 mm at z 222, 140 at z 103, curling in to 120 at z 84;
// widened 8 mm below z 180 after the first silhouette check, IoU 0.845):
// ten pleats that deepen towards the hem. Its waist starts 6 mm up inside the
// bodice's wall (1 mm in from the outer surface), so it laps it.
const [wx, wy] = bodiceAt(306);
const SKIRT = [[300, 56, 0], [270, 66, 0.03], [230, 84, 0.06], [180, 96, 0.09], [130, 124, 0.11], [100, 132, 0.12]]
  .map(([z, rx, amp], i) => [z, z === 300 ? rx : rx * P.skirt * P.sk[i - 1] * (z === 180 || z === 130 ? P.flare : 1), amp * P.pleat]);
loftZ('Overskirt', BLUE, [[306, ring(NS, wx - 1, wy - 1)],
  ...SKIRT.map(([z, rx, amp]) => [z, ring(NS, rx, z === 300 ? 43 : (rx - 12) * P.skY, { amp })])]);
// The hem bands follow the skirt's line (above z 100) and curl in below it.
const hr = (z) => P.skirt * P.sk[4] * (z >= 100 ? 132 - (z - 100) * (8 / 30) : 132 - (100 - z) * 0.6);
const HEM = [[100, NAVY], [89, CREAM], [84, ORANGE], [80, NAVY], [70]];
for (let i = 0; i < HEM.length - 1; i++) {
  const [z0, col] = HEM[i], [z1] = HEM[i + 1];
  // Each band starts 3 mm up inside the one above it (1 mm in), so they lap.
  loftZ(`Hem${i + 1}`, col, [
    [z0 + 3, ring(NS, hr(z0 + 3) - 1, hr(z0 + 3) - 13, { amp: 0.12 * P.pleat })],
    [z0, ring(NS, hr(z0), hr(z0) - 12, { amp: 0.12 * P.pleat })],
    [z1, ring(NS, hr(z1), hr(z1) - 12, { amp: 0.12 * P.pleat })],
  ]);
  parts.at(-1).band = [z0, z1]; // its stripe, without the lap
}
// The petticoat is sewn inside the last hem band (its top ring is the band's
// shape scaled 0.99, inside the band's wall) and hangs to a zigzag ruffle.
loftZ('Petticoat', CREAM, [
  [76, ring(NS, 0.99 * hr(76), 0.99 * (hr(76) - 12), { amp: 0.12 * P.pleat })],
  [44, ring(NS, 90, 80, { amp: 0.2, phase: Math.PI / NS })],
]);
// Puffed sleeves hanging from the shoulders, as in the reference: each is
// lofted along its own axis, from inside the bodice at the shoulder down and
// out, with a ruffled cuff sewn over its end. `arm` is the axis ../godot cuts
// the arm's channel along.
function loftAxis(name, color, p0, p1, rows, n = 12) {
  const d = unit(p1.map((v, k) => v - p0[k]));
  const V = [0, 1, 0];
  const U = unit([d[1] * V[2] - d[2] * V[1], d[2] * V[0] - d[0] * V[2], d[0] * V[1] - d[1] * V[0]]);
  const at = (t) => p0.map((v, k) => v + (p1[k] - v) * t);
  const rings = rows.map(([t, r, amp = 0]) => ring(n, r, r, { amp }).map(([a, b]) =>
    at(t).map((v, k) => +(v + U[k] * a + V[k] * b).toFixed(2))));
  parts.push({ name, color, rings, arm: [p0, p1] });
}
const unit = (v) => { const l = Math.hypot(...v); return v.map((x) => x / l); };
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  const p0 = [s * P.shoulderX, 0, 400], p1 = [s * P.sleeveX, 0, P.sleeveZ];
  loftAxis(`Sleeve${side}`, CREAM, p0, p1, [[0, 22 * P.sl[0]], [0.12, 40 * P.puff * P.cap * P.sl[1]], [0.45, 50 * P.puff * P.sl[2]], [0.78, 38 * P.puff * P.sl[3]], [1, 26 * P.sl[4]]]);
  loftAxis(`Cuff${side}`, LIGHT_BLUE, p0, p1, [[0.96, 27.5], [1.04, 31, 0.1], [1.12, 35, 0.18]]);
}
// Four buttons, each starting 1.5 mm inside the bodice's wall.
for (let i = 0; i < 4; i++) {
  const z = 324 + i * 17;
  const yb = +(-(bodiceAt(z)[1] - 1.5)).toFixed(2);
  loftZ(`Button${i + 1}`, ORANGE, [], { body: true });
  parts.pop();
  c('solid.cylinder', { diameter: 7, height: 5.5, base: [0, yb, z], axis: [0, -1, 0],
    operation: 'new', body_name: `Button${i + 1}`, name: `Button${i + 1}` });
  parts.push({ name: `Button${i + 1}`, color: ORANGE, body: true,
    rings: [yb, yb - 5.5].map((y) => ring(12, 3.5, 3.5).map(([a, b]) => [a, y, +(b + z).toFixed(2)])) });
}
// The bow lies on the collar's front slope, as in the reference. Its frame:
// X across, s down the slope, n out of the collar (forward and up). The knot
// sinks 1.2 mm into the collar (sewn); the loops and tails start inside the
// knot (sewn) and keep 1.5 mm off the collar and off each other.
const add = (a, b, k = 1) => a.map((v, i) => +(v + k * b[i]).toFixed(3));
const cTop = [0, -COLLAR[0][2], COLLAR[0][0]], cMid = [0, -COLLAR[1][2], COLLAR[1][0]];
const S = unit([0, cMid[1] - cTop[1], cMid[2] - cTop[2]]); // down the slope
const NRM = [0, S[2], -S[1]];                              // out of it: forward and up
const X = [1, 0, 0];
const C = add(cTop, S, 0.5 * Math.hypot(cMid[1] - cTop[1], cMid[2] - cTop[2]));
// A ring of n points around `centre` in the plane of axes u and v (radii ru, rv).
const ringIn = (n, centre, u, v, ru, rv) => ring(n, ru, rv).map(([a, b]) => add(add(centre, u, a), v, b));
parts.push({ name: 'BowKnot', color: LIGHT_BLUE, body: true,
  rings: [-1.2, 7].map((d) => ringIn(12, add(C, NRM, d), X, S, 8, 8)) });
for (const sx of [1, -1]) {
  const side = sx > 0 ? 'R' : 'L';
  parts.push({ name: `BowLoop${side}`, color: LIGHT_BLUE, body: true,
    rings: [[2, 3, 4], [10, 4, 9], [20, 3, 11], [26, 1.5, 6]]
      .map(([x, rn, rs]) => ringIn(12, add(add(C, X, sx * x), NRM, 5.5), NRM, S, rn, rs)) });
  // A tail: down the slope from under the knot, then hanging straight down.
  const p0 = add(add(C, X, sx * 2.5), NRM, 3);
  const pEnd = add(p0, S, 22);
  const FWD = [0, -1, 0], DOWN = [0, 0, -1];
  parts.push({ name: `BowTail${side}`, color: LIGHT_BLUE, body: true,
    rings: [...[6.5, 14, 22].map((d) => ringIn(8, add(p0, S, d), X, NRM, 2, 1.5)),
      ...[8, 16].map((d) => ringIn(8, add(pEnd, DOWN, d), X, FWD, 2.2, 1.5))] });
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
  { col: 2, colour: CREAM, key: 'z', bands: [['SleeveR', 0, 52 / 64], ['SleeveL', 0, 52 / 64], ['CuffR', 52 / 64, 1], ['CuffL', 52 / 64, 1]] },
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
    const cross = key === 'x' ? 'y' : 'x';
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
