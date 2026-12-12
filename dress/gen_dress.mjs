import { writeFileSync, readFileSync } from 'node:fs';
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

// ---- The person the dress is made for ----
// The ANNY-SOMA-X body sinew-mocap/measure measured (../body: run body/from_measure.py first) and its values
// (../body/measurements.json, cm). Every size below comes from these two and from the style ratios in P, so the
// dress is remade for another body by measuring it.
import { loadBody } from '../body/body.mjs';
import { execFileSync } from 'node:child_process';
// DRESS_BODY names a body of the dataset (../bodies/data/<name>.obj and its .measure.json from measure_guest);
// without it, the reference body (../body).
const BODY_NAME = process.env.DRESS_BODY;
const BODY = BODY_NAME ? loadBody(new URL(`../bodies/data/${BODY_NAME}.obj`, import.meta.url)) : loadBody(new URL('../bodies/data/reference.obj', import.meta.url));
const MSH = new URL(`../bodies/data/${BODY_NAME ?? 'reference'}.msh`, import.meta.url).pathname;
// The tape: sinew-mocap/measure's measure_guest lays it round the torso at each height asked for and returns its
// vertex loop (the guest's own torso loop and ring, `tape <mesh> <z,...>`). MEASURE_GUEST, or measure's flake.
const MEASURE_FLAKE = process.env.MEASURE_FLAKE ?? 'github:sinew-mocap/measure/224a9ae696525fde7ff1d1d8ed6355c92a232bba';
const GUEST = process.env.MEASURE_GUEST ?? execFileSync('nix', ['build', `${MEASURE_FLAKE}#measure-guest-native`,
  '--no-link', '--print-out-paths'], { encoding: 'utf8' }).trim() + '/bin/measure_guest';
function tapes(zs) {
  const out = execFileSync(GUEST, ['tape', MSH, zs.map((z) => z.toFixed(6)).join(',')], { encoding: 'utf8', maxBuffer: 1 << 28 });
  return out.trim().split('\n').filter((l) => l.startsWith('T\t')).map((l) => {
    const [, z, len, ids] = l.split('\t');
    return { z: +z, cm: len === 'none' ? null : +len, pts: ids ? ids.split(',').map((i) => BODY.V[+i]) : [] };
  }).filter((t) => t.pts.length);
}
// The joints the body was exported with (the .msh's own: name and position, metres).
function joints() {
  const b = readFileSync(MSH); let o = 4;
  const nv = b.readUInt32LE(o), nf = b.readUInt32LE(o + 4), nj = b.readUInt32LE(o + 8); o += 12;
  const J = {};
  for (let k = 0; k < nj; k++) { const n = b[o]; const name = b.toString('latin1', o + 1, o + 1 + n); o += 1 + n; J[name] = [0, 1, 2].map((i) => b.readDoubleLE(o + 8 * i)); o += 24; }
  void nv; void nf;
  return J;
}
const JOINTS = joints();
const MEASURE = BODY_NAME ? JSON.parse(readFileSync(new URL(`../bodies/data/${BODY_NAME}.measure.json`, import.meta.url)))
  : JSON.parse(readFileSync(new URL('../bodies/data/reference.measure.json', import.meta.url)));
const M = MEASURE.fields;       // cm, the tape as measure_guest lays it on the body's surface
const TAPE_AT = MEASURE.planes_m; // m, the height each tape is laid at
const mm = (m) => m * 1000;
// Tapes every 5 mm from below the hips to above the neck, laid once by the guest.
const GRID = [];
for (let z = TAPE_AT.hips - 0.01; z <= TAPE_AT.neck_w + 0.006; z += 0.005) GRID.push(+z.toFixed(4));
const TAPES = tapes(GRID);
const SHOULDER_X = M.shoulder_w / 2 / 100; // m, half the shoulder width (measure's shoulder_w)
// The armpit: up from the bust tape, the last height before the tape takes in the arms too.
let zArmpit = TAPE_AT.neck_w;
for (const t of TAPES) if (t.z > TAPE_AT.bust && Math.max(...t.pts.map((q) => Math.abs(q[0]))) > SHOULDER_X + 0.03) { zArmpit = t.z - 0.005; break; }
// Heights where measure laid its tapes, not planes found here.
const zWaist = TAPE_AT.waist, zBust = TAPE_AT.bust, zHips = TAPE_AT.hips, zNeck = TAPE_AT.neck_w;
export const LANDMARKS = { zArmpit, zWaist, zBust, zHips, zNeck, shoulderX: SHOULDER_X };

// ---- Style, as ratios and ease (the reference's proportions; P overrides any) ----
const P = {
  ease: 6.5,        // mm off the body for the bodice, as poseswap's GarmentCodeData drape measured (0.65 cm)
  sleeveEase: 7,    // mm off the arm (poseswap: 0.7 cm)
  skirtEase: 12,    // mm, the least the skirt keeps off the hips and legs
  skirtLength: 230 / 140,  // skirt length per waist-to-neck height: the reference's 230 mm to 140 mm
  bell: [[0, 1], [0.13, 1.18], [0.30, 1.5], [0.52, 1.71], [0.74, 2.21], [0.87, 2.36]], // half-width per waist's, down the skirt
  pleat: 0.12,      // the pleats' alternation at the hem
  sleeveLength: 0.45, // of the upper arm (taken as 0.44 of measure's arm_length)
  puff: [0, 16, 26, 14, 2], // mm the sleeve stands off its ease, top to cuff (the reference's profile)
  collarDrop: 30, collarOut: 10, collarFront: 1.25,
};
for (const [k, v] of Object.entries(JSON.parse(process.env.DRESS_PARAMS ?? '{}'))) P[k] = v;
export const PARAMS = P;
const N = 16;  // rings of the bodice, collar and peplum
const NS = 20; // rings of the skirt: ten pleats, as the reference's top view shows

// A body ring: n radii round the body's vertical axis (i = 0 at the front, -Y) that enclose the body over the band
// of heights [z - below, z + above] (m), every edge outside it, each pushed out by `out` mm. Above the armpit only the
// section within the shoulders counts; below it the torso's loop, not the arms'; below the hands (10 cm under the
// hips line) only the legs are left, and both count, as a skirt goes round both. Returned in mm, about (cx, cy).
let CY = null; // the rings' common centre (m): the waist's, so ruled rows between rings stay radial
function bandPoints(z) {
  // The tapes laid in the band; below the hips the hips tape (the legs hang inside it).
  const zz = Math.max(z, TAPE_AT.hips);
  let near = TAPES.filter((t) => Math.abs(t.z - zz) <= 0.0026);
  if (!near.length) near = [TAPES.reduce((a, t) => (Math.abs(t.z - zz) < Math.abs(a.z - zz) ? t : a))];
  return near.flatMap((t) => t.pts.filter((q) => Math.abs(q[0]) <= SHOULDER_X)).map((q) => [q[0], q[1]]);
}
function bodyRing(z, n, out, { below = 0, above = 0, phase = 0 } = {}) {
  let pts = [];
  for (let k = 0; k <= 8; k++) pts = pts.concat(bandPoints(z - below + (below + above) * k / 8));
  const h = pts;
  if (CY === null) CY = h.reduce((s, q) => s + q[1], 0) / h.length;
  const ang = (i) => (i / n) * 2 * Math.PI + phase - Math.PI / 2;
  // Circumscribe: each edge i..i+1 is a line; push it out until every hull point in its wedge is inside, then each
  // vertex is where its two edges' lines meet (radius r_i). Start from the support distance in each edge's normal.
  const sup = [];
  for (let i = 0; i < n; i++) {
    const a = (ang(i) + ang(i + 1)) / 2, d = [Math.cos(a), Math.sin(a)];
    sup.push(Math.max(...h.map((q) => q[0] * d[0] + (q[1] - CY) * d[1])) + out / 1000);
  }
  const ring = [];
  for (let i = 0; i < n; i++) {
    const a1 = (ang(i - 1) + ang(i)) / 2, a2 = (ang(i) + ang(i + 1)) / 2;
    const s1 = sup[(i - 1 + n) % n], s2 = sup[i];
    // Intersection of x cos a1 + y sin a1 = s1 and x cos a2 + y sin a2 = s2.
    const det = Math.cos(a1) * Math.sin(a2) - Math.sin(a1) * Math.cos(a2);
    const x = (s1 * Math.sin(a2) - s2 * Math.sin(a1)) / det, y = (Math.cos(a1) * s2 - Math.cos(a2) * s1) / det;
    ring.push([+mm(x).toFixed(2), +mm(y + CY).toFixed(2)]);
  }
  return ring;
}
const Z = (z) => +mm(z).toFixed(2);

// Every part overlaps the cloth wall of the part it hangs from, or it is not welded to the garment and would fall
// off (the cloth is 2.5 mm thick, so a part's outer surface sits WALL + ease off the body).
const WALL = 2.5;
// The bodice's rows, low to high; the bust tape can sit at the armpit on some bodies, so rows closer than 1 cm merge.
const bodiceZ = [zWaist - 0.004, (zWaist + zBust) / 2, zBust, zArmpit - 0.01, (zArmpit + zNeck) / 2, zNeck]
  .sort((p, q) => p - q).filter((z, k, a) => k === 0 || z - a[k - 1] >= 0.01);
// A ring grown about its centre until its length is at least `cm` (a garment is the tape plus its ease).
const ringLength = (r) => r.reduce((s, q, i) => s + Math.hypot(q[0] - r[(i + 1) % r.length][0], q[1] - r[(i + 1) % r.length][1]), 0) / 10;
function atLeast(r, cm) {
  const L0 = ringLength(r);
  if (L0 >= cm) return r;
  const cx = r.reduce((s, q) => s + q[0], 0) / r.length, cy = r.reduce((s, q) => s + q[1], 0) / r.length, k = cm / L0;
  return r.map(([x, y]) => [+(cx + (x - cx) * k).toFixed(2), +(cy + (y - cy) * k).toFixed(2)]);
}
const easeCm = (mmOff) => 2 * Math.PI * mmOff / 10; // a ring mmOff further out is this much longer
const TAPE_ROW = { [zWaist - 0.004]: M.waist, [zBust]: M.bust };
loftZ('Bodice', NAVY, bodiceZ.map((z, k) => [Z(z), atLeast(bodyRing(z, N, P.ease + WALL, { below: k ? z - bodiceZ[k - 1] : 0.01, above: k + 1 < bodiceZ.length ? bodiceZ[k + 1] - z : 0 }),
  (TAPE_ROW[z] ?? 0) + easeCm(P.ease + WALL))]));
// The bodice's ring at any height between its rows: its rows are ruled, so linear.
const bodiceAt = (zm) => {
  const rows = part('Bodice').rings;
  for (let k = 0; k + 1 < rows.length; k++) {
    const z0 = rows[k][0][2], z1 = rows[k + 1][0][2];
    if (zm >= z0 && zm <= z1) { const f = (zm - z0) / (z1 - z0); return rows[k].map((q, i) => [q[0] + (rows[k + 1][i][0] - q[0]) * f, q[1] + (rows[k + 1][i][1] - q[1]) * f]); }
  }
  throw new Error(`no bodice at z ${zm}`);
};
const grow = (ringPts, d) => { // push a ring's points d mm out from its centre
  const cx = ringPts.reduce((s, q) => s + q[0], 0) / ringPts.length, cy = ringPts.reduce((s, q) => s + q[1], 0) / ringPts.length;
  return ringPts.map(([x, y]) => { const l = Math.hypot(x - cx, y - cy) || 1; return [+(x + (x - cx) / l * d).toFixed(2), +(y + (y - cy) / l * d).toFixed(2)]; });
};
const zN = Z(zNeck), zW = Z(zWaist);
// A sailor collar: from inside the bodice's neckline, out and down over the shoulders, longer at front and back.
const collarLow = grow(bodiceAt(zN - P.collarDrop), P.collarOut).map(([x, y]) => [x, +(y * P.collarFront).toFixed(2)]);
loftZ('Collar', CREAM, [[zN - 2, grow(bodiceAt(zN - 2), -1)], [zN - P.collarDrop, collarLow]]);
// A short peplum over the waist, its top lapping the bodice.
loftZ('Peplum', NAVY, [[zW + 14, grow(bodiceAt(zW + 14), -1)], [zW, grow(bodiceAt(zW), 8)], [zW - 8, grow(bodiceAt(zW), 13)]]);
// The skirt: the reference's bell, scaled from this waist and as long as the reference's for this torso, and
// never closer than skirtEase to the hips and legs.
const L = (zN - zW) * P.skirtLength;
const bellAt = (t) => { const b = P.bell; for (let k = 0; k + 1 < b.length; k++) if (t <= b[k + 1][0]) { const f = (t - b[k][0]) / (b[k + 1][0] - b[k][0]); return b[k][1] + (b[k + 1][1] - b[k][1]) * f; } return b.at(-1)[1] + (t - b.at(-1)[0]) * ((b.at(-1)[1] - b.at(-2)[1]) / (b.at(-1)[0] - b.at(-2)[0])); };
const waistRing = bodiceAt(zW);
const waistBase = bodyRing(zWaist, NS, P.ease + WALL);
const waistR = Math.max(...waistRing.map(([x, y]) => Math.hypot(x, y)));
// A skirt ring at t down the skirt: the waist's ring scaled by the bell, or the body's own ring plus ease, whichever is
// further out at each angle.
function skirtRing(t, amp, { curl = Math.max(0, t - 0.87) * 1.6 } = {}) {
  const zm = zW - t * L;
  const step = 0.11 * L / 1000; // the rows are about this far apart
  const body = bodyRing(zm / 1000, NS, P.skirtEase + WALL, { below: step, above: step });
  const k = bellAt(t) - curl;
  const ref = waistBase.map(([x, y]) => [x * k, (y - mm(CY)) * k + mm(CY)]);
  return body.map(([bx, by], i) => {
    const [rx, ry] = ref[i];
    const rb = Math.hypot(bx, by - mm(CY)), rr = Math.hypot(rx, ry - mm(CY));
    // The bell's pleat, out on even rings and in on odd ones; never inside the body's ring.
    const r = Math.max(rr * (1 + (i % 2 ? -amp : amp)), rb);
    return [+(rx / rr * r).toFixed(2), +((ry - mm(CY)) / rr * r + mm(CY)).toFixed(2)];
  });
}
const SKIRT_T = [0.13, 0.30, 0.52, 0.74, 0.87];
loftZ('Overskirt', BLUE, [[zW + 6, bodyRing(zWaist + 0.006, NS, P.ease + WALL - 1)], [zW, skirtRing(0, 0)],
  ...SKIRT_T.map((t) => [+(zW - t * L).toFixed(2), skirtRing(t, P.pleat * t / 0.87)])]);
// Hem bands: the reference's stripes at the bottom of the skirt, each lapping the one above it.
const HEM = [[0.87, NAVY], [0.917, CREAM], [0.939, ORANGE], [0.957, NAVY], [1.0]];
for (let i = 0; i < HEM.length - 1; i++) {
  const [t0, col] = HEM[i], [t1] = HEM[i + 1];
  const lap = 3 / L;
  loftZ(`Hem${i + 1}`, col, [
    [+(zW - (t0 - lap) * L).toFixed(2), grow(skirtRing(t0 - lap, P.pleat), -1)],
    [+(zW - t0 * L).toFixed(2), skirtRing(t0, P.pleat)],
    [+(zW - t1 * L).toFixed(2), skirtRing(t1, P.pleat)],
  ]);
  parts.at(-1).band = [+(zW - t0 * L).toFixed(2), +(zW - t1 * L).toFixed(2)];
}
// The petticoat, sewn inside the last hem band, hangs below it to a zigzag ruffle.
loftZ('Petticoat', CREAM, [
  [+(zW - 0.965 * L).toFixed(2), grow(skirtRing(0.965, P.pleat), -2.2)],
  [+(zW - 1.10 * L).toFixed(2), skirtRing(1.10, 0.2, { curl: 0.55 })],
]);
// The arms: each arm's centre line below the armpit, from its own loops, and its radius along that line.
const unit = (v) => { const l = Math.hypot(...v); return v.map((x) => x / l); };
function armAxis(side) {
  // The shoulder joint to the hand joint (the body is symmetric; only the left hand is exported, so the right is its mirror).
  const sh = side > 0 ? JOINTS.RightArm : JOINTS.LeftArm;
  const hand = side > 0 ? [-JOINTS.LeftHand[0], JOINTS.LeftHand[1], JOINTS.LeftHand[2]] : JOINTS.LeftHand;
  const s0 = sh[0] * side > 0 ? sh : [-sh[0], sh[1], sh[2]];
  const h0 = hand[0] * side > 0 ? hand : [-hand[0], hand[1], hand[2]];
  return { c: s0, d: unit(h0.map((v, k) => v - s0[k])) };
}
// The arm's radius round the axis at point q (m): the furthest arm vertex within 1 cm along the axis and 7 cm of it
// (arm vertices: on the arm's side of the shoulder line, so the torso beside the shoulder does not count).
function armRadius(q, d, side) {
  let r = 0;
  for (const v of BODY.V) {
    if (side * v[0] < SHOULDER_X - 0.005) continue;
    const w = v.map((x, k) => x - q[k]);
    const along = w[0] * d[0] + w[1] * d[1] + w[2] * d[2];
    if (Math.abs(along) > 0.01) continue;
    const perp = Math.hypot(w[0] - along * d[0], w[1] - along * d[1], w[2] - along * d[2]);
    if (perp < 0.07 && perp > r) r = perp;
  }
  return r;
}
// Puffed sleeves from the shoulders, round each arm with sleeveEase plus the reference's puff, with a ruffled cuff.
// `arm` is the axis ../godot opens the arm's way along, and `channel` the way's radius (mm).
function loftAxis(name, color, p0, p1, rows, n = 12) {
  const d = unit(p1.map((v, k) => v - p0[k]));
  const V = [0, 1, 0];
  const U = unit([d[1] * V[2] - d[2] * V[1], d[2] * V[0] - d[0] * V[2], d[0] * V[1] - d[1] * V[0]]);
  const W = unit([d[1] * U[2] - d[2] * U[1], d[2] * U[0] - d[0] * U[2], d[0] * U[1] - d[1] * U[0]]);
  const at = (t) => p0.map((v, k) => v + (p1[k] - v) * t);
  const rings = rows.map(([t, r, amp = 0]) => ring(n, r, r, { amp }).map(([a, b]) =>
    at(t).map((v, k) => +(v + U[k] * a + W[k] * b).toFixed(2))));
  parts.push({ name, color, rings, arm: [p0, p1] });
}
const upperArm = 0.44 * M.arm_length / 100; // m
for (const s of [1, -1]) {
  const side = s > 0 ? 'R' : 'L';
  const { c, d } = armAxis(s);
  // Start where the axis crosses the shoulder line (x = shoulder_w / 2), inside the bodice; run sleeveLength down it.
  const back = (c[0] - s * SHOULDER_X) / d[0];
  const q0 = c.map((v, k) => v - back * d[k]);
  const q1 = q0.map((v, k) => v + d[k] * upperArm * P.sleeveLength);
  const p0 = q0.map(mm), p1 = q1.map(mm);
  // The arm's radius along the sleeve, each ring enclosing its stretch of arm to the neighbouring rings.
  const T = [0, 0.25, 0.5, 0.75, 1];
  const local = (t) => mm(armRadius(q0.map((v, k) => v + (q1[k] - v) * t), d, s));
  const radii = T.map((t, i) => Math.max(...[-0.125, 0, 0.125].map((dt) => local(Math.min(1.1, Math.max(0, t + dt))))));
  const circ = 1 / Math.cos(Math.PI / 12); // a 12-gon round its circle
  loftAxis(`Sleeve${side}`, CREAM, p0, p1, T.map((t, i) => [t, (radii[i] + P.sleeveEase + WALL) * circ + P.puff[i]]));
  parts.at(-1).channel = +(Math.max(...radii) + P.sleeveEase).toFixed(2);
  const rc = (radii[4] + P.sleeveEase + WALL) * circ + P.puff[4];
  loftAxis(`Cuff${side}`, LIGHT_BLUE, p0, p1, [[0.96, rc - 1.2], [1.04, rc + 3, 0.1], [1.12, rc + 7, 0.18]]);
}
// Four buttons down the bodice's front, each starting 1.5 mm inside its wall.
for (let i = 0; i < 4; i++) {
  const z = +(zW + 20 + i * (Z(zBust) - zW - 20) / 3.5).toFixed(2);
  const yb = +(bodiceAt(z)[0][1] + 1.5).toFixed(2);
  loftZ(`Button${i + 1}`, ORANGE, [], { body: true });
  parts.pop();
  c('solid.cylinder', { diameter: 10, height: 6, base: [0, yb, z], axis: [0, -1, 0],
    operation: 'new', body_name: `Button${i + 1}`, name: `Button${i + 1}` });
  parts.push({ name: `Button${i + 1}`, color: ORANGE, body: true,
    rings: [yb, yb - 6].map((y) => ring(12, 5, 5).map(([a, b]) => [a, y, +(b + z).toFixed(2)])) });
}
// The bow on the collar's front slope: its frame is X across, s down the slope, n out of the collar.
const add = (a, b, k = 1) => a.map((v, i) => +(v + k * b[i]).toFixed(3));
const colTop = part('Collar').rings[0][0], colLow = part('Collar').rings[1][0];
const S = unit([0, colLow[1] - colTop[1], colLow[2] - colTop[2]]);
const NRM = [0, S[2], -S[1]];
const X = [1, 0, 0];
const C = add(colTop, S, 0.5 * Math.hypot(colLow[1] - colTop[1], colLow[2] - colTop[2]));
const ringIn = (n, centre, u, v, ru, rv) => ring(n, ru, rv).map(([a, b]) => add(add(centre, u, a), v, b));
const BOW = 1.6; // the bow's size against the reference's (a person's collar, not a doll's)
parts.push({ name: 'BowKnot', color: LIGHT_BLUE, body: true,
  rings: [-1.2, 7 * BOW].map((dd) => ringIn(12, add(C, NRM, dd), X, S, 8 * BOW, 8 * BOW)) });
for (const sx of [1, -1]) {
  const side = sx > 0 ? 'R' : 'L';
  parts.push({ name: `BowLoop${side}`, color: LIGHT_BLUE, body: true,
    rings: [[2, 3, 4], [10, 4, 9], [20, 3, 11], [26, 1.5, 6]]
      .map(([x, rn, rs]) => ringIn(12, add(add(C, X, sx * x * BOW), NRM, 5.5 * BOW), NRM, S, rn * BOW, rs * BOW)) });
  const p0 = add(add(C, X, sx * 2.5 * BOW), NRM, 3 * BOW);
  const pEnd = add(p0, S, 22 * BOW);
  const FWD = [0, -1, 0], DOWN = [0, 0, -1];
  parts.push({ name: `BowTail${side}`, color: LIGHT_BLUE, body: true,
    rings: [...[6.5, 14, 22].map((dd) => ringIn(8, add(p0, S, dd * BOW), X, NRM, 2 * BOW, 1.5 * BOW)),
      ...[8, 16].map((dd) => ringIn(8, add(pEnd, DOWN, dd * BOW), X, FWD, 2.2 * BOW, 1.5 * BOW))] });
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
