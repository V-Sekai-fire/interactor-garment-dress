// The measured body (body/anny-soma-x.obj, metres, Z up, front -Y), sliced into horizontal sections for the dress
// generator. A section is the loops where the plane z cuts the body's triangles; the torso's loop is the one round
// the vertical axis, and a tape measure round it follows its convex hull.
import { readFileSync } from 'node:fs';

export function loadBody(path = new URL('./anny-soma-x.obj', import.meta.url)) {
  const V = [], F = [];
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    if (line.startsWith('v ')) V.push(line.slice(2).split(' ').map(Number));
    else if (line.startsWith('f ')) F.push(line.slice(2).split(' ').map((s) => Number(s) - 1));
  }
  return { V, F };
}

// The loops of the body's section at height z, as arrays of [x, y].
export function section(body, z) {
  const { V, F } = body;
  const key = (a, b) => (a < b ? `${a}_${b}` : `${b}_${a}`);
  const point = new Map(), nb = new Map();
  const cut = (a, b) => {
    const k = key(a, b);
    if (!point.has(k)) {
      const t = (z - V[a][2]) / (V[b][2] - V[a][2]);
      point.set(k, [V[a][0] + t * (V[b][0] - V[a][0]), V[a][1] + t * (V[b][1] - V[a][1])]);
    }
    return k;
  };
  const link = (p, q) => { if (!nb.has(p)) nb.set(p, []); nb.get(p).push(q); };
  for (const [a, b, c] of F) {
    const ks = [];
    for (const [i, j] of [[a, b], [b, c], [c, a]]) if ((V[i][2] > z) !== (V[j][2] > z)) ks.push(cut(i, j));
    if (ks.length === 2) { link(ks[0], ks[1]); link(ks[1], ks[0]); }
  }
  // Each cut point has two neighbours on a closed mesh: walk them into loops.
  const loops = [], used = new Set();
  for (const start of nb.keys()) {
    if (used.has(start)) continue;
    const loop = [];
    let prev = null, k = start;
    while (k !== undefined && !used.has(k)) {
      used.add(k); loop.push(point.get(k));
      const [n0, n1] = nb.get(k);
      const n = n0 !== prev && !used.has(n0) ? n0 : n1;
      prev = k; k = used.has(n) ? undefined : n;
    }
    if (loop.length > 2) loops.push(loop);
  }
  return loops;
}

export function hull(pts) {
  const p = [...pts].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const lo = [], up = [];
  for (const q of p) { while (lo.length >= 2 && cross(lo.at(-2), lo.at(-1), q) <= 0) lo.pop(); lo.push(q); }
  for (const q of p.reverse()) { while (up.length >= 2 && cross(up.at(-2), up.at(-1), q) <= 0) up.pop(); up.push(q); }
  return lo.slice(0, -1).concat(up.slice(0, -1));
}

export const perimeter = (h) => h.reduce((s, q, i) => s + Math.hypot(q[0] - h[(i + 1) % h.length][0], q[1] - h[(i + 1) % h.length][1]), 0);

// The torso's loops at z: those whose centre is within `reach` of the vertical axis (the arms hang further out).
// Below the crotch both legs count, so the tape goes round both, as a skirt does.
export function torso(body, z, reach = 0.12) {
  const loops = section(body, z).filter((l) => {
    const cx = l.reduce((s, q) => s + q[0], 0) / l.length;
    return Math.abs(cx) < reach;
  });
  return loops.length ? hull(loops.flat()) : null;
}
