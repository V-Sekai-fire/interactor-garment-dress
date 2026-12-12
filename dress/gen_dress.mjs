import { writeFileSync } from 'node:fs';
import zlib from 'node:zlib';
// Spike 6011: write the SolidCraft script for the dress, one loft a part.
// Units mm, Z up, the front faces -Y. Sections are closed polylines on
// offset planes (low-poly rings, as the reference's quad rows).
// Run: node gen_dress.mjs > dress.json   (also writes dress.png)
//      solidcraft-cli run dress.json --save dress.sc --chord 1000
//      solidcraft-cli run export.json --in dress.sc   (writes dress.usdz)
const cmds = [];
const c = (command, params) => cmds.push({ command, params });
let sk = 0;

// A ring of n points; amp > 0 alternates the radius (pleats, jagged hems).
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
const bounds = {}; // part -> { x: [min, max], z: [min, max] } in mm, for its texture frame
const grow = (name, axis, lo, hi) => {
  const b = (bounds[name] ??= {});
  b[axis] = b[axis] ? [Math.min(b[axis][0], lo), Math.max(b[axis][1], hi)] : [lo, hi];
};
// One loft a pair of neighbouring sections, so each row of faces is ruled
// (two triangles a quad at a coarse chord), then the rows sewn into one body
// named after the part.
function loftRows(name, color, sections) {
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
  parts.push({ name, color });
}
function loftZ(name, color, rows) {
  for (const [z] of rows) grow(name, 'z', z, z);
  loftRows(name, color, rows.map(([z, pts]) => section('XY', z, pts)));
  parts.at(-1).rings = rows.map(([z, pts]) => pts.map(([x, y]) => [x, y, z]));
}
// A sleeve along +X: rings on YZ planes around (y0, z0).
function loftX(name, color, rows, y0, z0) {
  for (const [x, r] of rows) { grow(name, 'x', x, x); grow(name, 'z', z0 - r, z0 + r); }
  const sections = rows.map(([x, r]) =>
    section('YZ', x, ring(12, r, r).map(([a, b]) => [+(a + y0).toFixed(2), +(b + z0).toFixed(2)])));
  loftRows(name, color, sections);
  parts.at(-1).rings = rows.map(([x, r]) => ring(12, r, r).map(([a, b]) => [x, +(a + y0).toFixed(2), +(b + z0).toFixed(2)]));
}

const NAVY = '#1f2b5c', BLUE = '#2f6fbe', CREAM = '#f1e2d3', ORANGE = '#e0784a', LIGHT_BLUE = '#5b93d6';
const N = 16;

// Every part must overlap the wall of a part it hangs from, or it is not welded
// to the garment and falls off: the cloth is a shell 2.5 mm thick (../godot).
const BODICE = [[300, 55, 42], [340, 59, 45], [385, 66, 52], [420, 61, 47], [440, 55, 42]];
loftZ('Bodice', NAVY, BODICE.map(([z, rx, ry]) => [z, ring(N, rx, ry)]));
// The bodice's front (x = 0, -Y) at height z: its rings are ruled, so linear.
const bodiceFront = (z) => {
  for (let i = 0; i + 1 < BODICE.length; i++) {
    const [z0, , a] = BODICE[i], [z1, , b] = BODICE[i + 1];
    if (z >= z0 && z <= z1) return a + (b - a) * (z - z0) / (z1 - z0);
  }
  throw new Error(`no bodice at z ${z}`);
};
loftZ('Peplum', NAVY, [
  [308, ring(N, 58, 45)], [262, ring(N, 88, 74, { front: 18 })],
]);
loftZ('Overskirt', BLUE, [
  [300, ring(N, 56, 43)], [230, ring(N, 118, 102, { amp: 0.03 })],
  [150, ring(N, 165, 150, { amp: 0.06 })], [95, ring(N, 190, 176, { amp: 0.08 })],
]);
// Hem bands continue the overskirt's pleats.
const hem = [[95, NAVY], [84, CREAM], [79, ORANGE], [75, NAVY], [64]];
const r = (z) => 190 + (95 - z) * 0.45;
for (let i = 0; i < hem.length - 1; i++) {
  const [z0, col] = hem[i], [z1] = hem[i + 1];
  loftZ(`Hem${i + 1}`, col, [
    [z0, ring(N, r(z0), r(z0) - 14, { amp: 0.08 })],
    [z1, ring(N, r(z1), r(z1) - 14, { amp: 0.08 })],
  ]);
}
// The petticoat is sewn into the last hem band: its top ring is the band's
// own pleat shape at z 70 scaled 0.99 (about 2 mm in, inside the band's
// 2.5 mm wall), so the two overlap and weld; only its zigzag shows below.
loftZ('Petticoat', CREAM, [
  [70, ring(N, 0.99 * r(70), 0.99 * (r(70) - 14), { amp: 0.08 })],
  [48, ring(N, 214, 200, { amp: 0.1, phase: Math.PI / N })],
]);
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  loftX(`Sleeve${side}`, CREAM, [[s * 58, 30], [s * 78, 42], [s * 100, 44], [s * 118, 26]], 0, 418);
  loftX(`Cuff${side}`, BLUE, [[s * 117, 28], [s * 127, 28]], 0, 418);
}
for (let i = 0; i < 4; i++) {
  // Sewn on: the button starts 1.5 mm inside the bodice's 2.5 mm wall and
  // stands 4 mm proud of it.
  const z = 316 + i * 18;
  const yb = +(-(bodiceFront(z) - 1.5)).toFixed(2);
  c('solid.cylinder', { diameter: 7, height: 5.5, base: [0, yb, z], axis: [0, -1, 0],
    operation: 'new', body_name: `Button${i + 1}`, name: `Button${i + 1}` });
  parts.push({ name: `Button${i + 1}`, color: ORANGE, body: true,
    rings: [yb, yb - 5.5].map((y) => ring(12, 3.5, 3.5).map(([a, b]) => [a, y, +(b + z).toFixed(2)])) });
  grow(`Button${i + 1}`, 'z', z - 3.5, z + 3.5);
}

// Lazy unwrapping, done by SolidCraft: each part gets our 64 x 64 texture
// (dress.png, drawn below) through a planar frame (render.surface.import), and
// its OpenUSD export writes the frame as each mesh's primvars:st with a
// UsdPreviewSurface reading the texture. A frame maps p to
// ((p - origin).u / |u|^2, (p - origin).v / |v|^2), v down the image:
//   u: 10^6 mm long, so a part keeps to its colour column's centre (within
//      0.0002 across the dress, a texel is 0.016);
//   v: the part's height along its group's axis, 0 at the group's top.
// Hem bands keep one point of the skirt column: the middle of their stripe.
const SIZE = 64, COL = 8, FAR = 1e6;
const GROUPS = [
  { col: 0, colour: NAVY, axis: 'z', parts: ['Bodice', 'Peplum'] },
  { col: 1, colour: BLUE, axis: 'z', parts: ['Overskirt', 'Hem1', 'Hem2', 'Hem3', 'Hem4'] },
  { col: 2, colour: CREAM, axis: 'z', parts: ['Petticoat'] },
  { col: 3, colour: CREAM, axis: 'x', parts: ['SleeveR'] },
  { col: 3, colour: CREAM, axis: '-x', parts: ['SleeveL'] },
  { col: 4, colour: LIGHT_BLUE, axis: 'z', parts: ['CuffR', 'CuffL'] },
  { col: 5, colour: ORANGE, axis: 'z', parts: ['Button1', 'Button2', 'Button3', 'Button4'] },
];
const HEM = { Hem1: NAVY, Hem2: CREAM, Hem3: ORANGE, Hem4: NAVY };
const rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
const pix = Array.from({ length: SIZE }, () => Array(SIZE).fill([0, 0, 0]));
for (const g of GROUPS) {
  const key = g.axis.replace('-', '');
  const lo = Math.min(...g.parts.map((p) => bounds[p][key][0]));
  const hi = Math.max(...g.parts.map((p) => bounds[p][key][1]));
  const s = (g.col + 0.5) * COL / SIZE;
  // v as a function of the coordinate along the axis: 0 at the top (high z,
  // the shoulder end of a sleeve).
  const top = g.axis === 'z' ? hi : g.axis === 'x' ? lo : hi;
  const dir = g.axis === 'z' ? -1 : g.axis === 'x' ? 1 : -1;
  const len = hi - lo;
  const vOf = (c) => ((c - top) * dir) / len;
  for (let y = 0; y < SIZE; y++) {
    const k = 1.08 - 0.2 * (y + 0.5) / SIZE;
    for (let x = g.col * COL; x < (g.col + 1) * COL; x++) pix[y][x] = rgb(g.colour).map((c) => Math.min(255, Math.round(c * k)));
  }
  for (const p of g.parts) {
    const at = (v) => (key === 'z' ? [0, 0, v] : [v, 0, 0]);
    const across = key === 'z' ? [FAR, 0, 0] : [0, 0, FAR];
    let origin, v, mid;
    if (HEM[p]) {
      // The band's stripe rows, painted, and its frame pinned to their middle.
      const [a, b] = bounds[p].z.map(vOf).sort((m, n) => m - n);
      const r0 = Math.floor(a * SIZE), r1 = Math.ceil(b * SIZE);
      for (let y = r0; y < r1; y++) for (let x = g.col * COL; x < (g.col + 1) * COL; x++) pix[y][x] = rgb(HEM[p]);
      mid = (r0 + r1) / 2 / SIZE;
      v = [0, 0, -FAR];
      origin = [-s * FAR, 0, mid * FAR];
    } else {
      v = at(dir * len);
      origin = key === 'z' ? [-s * FAR, 0, top] : [top, 0, -s * FAR];
    }
    // The same rule as data, for tools that set UVs themselves (../godot):
    // s fixed; t = (coord[key] - top) * dir / len, or fixed for a hem band.
    parts.find((q) => q.name === p).uv = HEM[p]
      ? { s, t: mid }
      : { s, key, top, dir, len };
    c('render.surface.import', {
      name: 'Dress', set: { width: 64, height: 64, job: { method: 'gpu_path', options: {} } },
      body_index: parts.findIndex((q) => q.name === p), body_name: p,
      frame: { origin, u: across, v }, maps: { base_color_srgb: { path: 'dress.png' } },
      provenance: { author: 'V-Sekai Fire', source: 'garrison spike 6011 gen_dress.mjs', license: 'MIT' },
    });
  }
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
