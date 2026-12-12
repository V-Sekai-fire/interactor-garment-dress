// Spike 6011: write the SolidCraft script for the dress, one loft a part.
// Units mm, Z up, the front faces -Y. Sections are closed polylines on
// offset planes (low-poly rings, as the reference's quad rows).
// Run: node gen_dress.mjs > dress.json
//      solidcraft-cli run dress.json --save dress.sc --out dress.obj --chord 1000
//      solidcraft-cli run --in dress.sc --out solidcraft.usda --chord 1000
//      uvx --with usd-core python bake.py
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
  loftRows(name, color, rows.map(([z, pts]) => section('XY', z, pts)));
}
// A sleeve along +X: rings on YZ planes around (y0, z0).
function loftX(name, color, rows, y0, z0) {
  const sections = rows.map(([x, r]) =>
    section('YZ', x, ring(12, r, r).map(([a, b]) => [+(a + y0).toFixed(2), +(b + z0).toFixed(2)])));
  loftRows(name, color, sections);
}

const NAVY = '#1f2b5c', BLUE = '#2f6fbe', CREAM = '#f1e2d3', ORANGE = '#e0784a';
const N = 16;

loftZ('Bodice', NAVY, [
  [300, ring(N, 55, 42)], [340, ring(N, 59, 45)], [385, ring(N, 66, 52)],
  [420, ring(N, 61, 47)], [440, ring(N, 55, 42)],
]);
loftZ('Peplum', NAVY, [
  [308, ring(N, 58, 45)], [262, ring(N, 88, 74, { front: 18 })],
]);
loftZ('Overskirt', BLUE, [
  [300, ring(N, 56, 43)], [230, ring(N, 118, 102, { amp: 0.03 })],
  [150, ring(N, 165, 150, { amp: 0.06 })], [95, ring(N, 190, 176, { amp: 0.08 })],
]);
// Hem bands continue the overskirt's pleats.
const hem = [[95, NAVY], [84, CREAM], [79, ORANGE], [75, NAVY], [64]];
for (let i = 0; i < hem.length - 1; i++) {
  const [z0, col] = hem[i], [z1] = hem[i + 1];
  const r = (z) => 190 + (95 - z) * 0.45;
  loftZ(`Hem${i + 1}`, col, [
    [z0, ring(N, r(z0), r(z0) - 14, { amp: 0.08 })],
    [z1, ring(N, r(z1), r(z1) - 14, { amp: 0.08 })],
  ]);
}
// The petticoat starts tucked inside the last hem band (its pleat troughs
// reach in to about 188 mm there), so only its zigzag shows below the hem.
loftZ('Petticoat', CREAM, [
  [64, ring(N, 176, 162, { phase: Math.PI / N })],
  [48, ring(N, 214, 200, { amp: 0.1, phase: Math.PI / N })],
]);
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  loftX(`Sleeve${side}`, CREAM, [[s * 58, 30], [s * 78, 42], [s * 100, 44], [s * 118, 26]], 0, 418);
  loftX(`Cuff${side}`, BLUE, [[s * 117, 28], [s * 127, 28]], 0, 418);
}
for (let i = 0; i < 4; i++) {
  const z = 316 + i * 18;
  c('solid.cylinder', { diameter: 7, height: 4, base: [0, -47 - (z - 300) * 0.1, z], axis: [0, -1, 0],
    operation: 'new', body_name: `Button${i + 1}`, name: `Button${i + 1}` });
  parts.push({ name: `Button${i + 1}`, color: ORANGE, body: true });
}

console.log(JSON.stringify({ commands: cmds, parts }, null, 1));
