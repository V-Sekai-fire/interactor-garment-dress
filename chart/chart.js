// Level 1 of spike 6011: the 24 ColorChecker Classic patches through
// three-vrm's MToonMaterial, read back from the canvas, scored with CIEDE2000.
// Query: light=front|back, intensity=<number>, tex=srgb|linear.
import * as THREE from 'three';
import { MToonMaterial } from '@pixiv/three-vrm-materials-mtoon';

export const SHADE_SRGB = [200, 180, 210]; // the dress's shade colour, #C8B4D2

const q = new URLSearchParams(location.search);
const light = q.get('light') ?? 'front';
const intensity = Number(q.get('intensity') ?? '1');
const tex = q.get('tex') ?? 'srgb';

const toLin = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);

// sRGB (D65) to Lab D50 through Bradford.
function srgbToLab(rgb8) {
  const [r, g, b] = rgb8.map((v) => toLin(v / 255));
  return linToLab([r, g, b]);
}
function linToLab([r, g, b]) {
  const X = 0.4124564 * r + 0.3575761 * g + 0.1804375 * b;
  const Y = 0.2126729 * r + 0.7151522 * g + 0.072175 * b;
  const Z = 0.0193339 * r + 0.119192 * g + 0.9503041 * b;
  const x50 = 1.0478112 * X + 0.0228866 * Y - 0.050127 * Z;
  const y50 = 0.0295424 * X + 0.9904844 * Y - 0.0170491 * Z;
  const z50 = -0.0092345 * X + 0.0150436 * Y + 0.7521316 * Z;
  const f = (t) => (t > 216 / 24389 ? Math.cbrt(t) : (24389 / 27 * t + 16) / 116);
  const fx = f(x50 / 0.96422), fy = f(y50 / 1.0), fz = f(z50 / 0.82521);
  return [116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)];
}

// CIEDE2000 (Sharma, Wu, Dalal 2005), kL = kC = kH = 1.
function de2000([L1, a1, b1], [L2, a2, b2]) {
  const rad = Math.PI / 180;
  const C1 = Math.hypot(a1, b1), C2 = Math.hypot(a2, b2);
  const Cb = (C1 + C2) / 2;
  const G = 0.5 * (1 - Math.sqrt(Cb ** 7 / (Cb ** 7 + 25 ** 7)));
  const ap1 = (1 + G) * a1, ap2 = (1 + G) * a2;
  const Cp1 = Math.hypot(ap1, b1), Cp2 = Math.hypot(ap2, b2);
  const hue = (b, a) => { if (b === 0 && a === 0) return 0; const h = Math.atan2(b, a) / rad; return h < 0 ? h + 360 : h; };
  const hp1 = hue(b1, ap1), hp2 = hue(b2, ap2);
  const dLp = L2 - L1, dCp = Cp2 - Cp1;
  let dhp = 0;
  if (Cp1 * Cp2 !== 0) { dhp = hp2 - hp1; if (dhp > 180) dhp -= 360; else if (dhp < -180) dhp += 360; }
  const dHp = 2 * Math.sqrt(Cp1 * Cp2) * Math.sin((dhp / 2) * rad);
  const Lbp = (L1 + L2) / 2, Cbp = (Cp1 + Cp2) / 2;
  let hbp = hp1 + hp2;
  if (Cp1 * Cp2 !== 0) {
    if (Math.abs(hp1 - hp2) <= 180) hbp /= 2;
    else hbp = hp1 + hp2 < 360 ? (hbp + 360) / 2 : (hbp - 360) / 2;
  }
  const T = 1 - 0.17 * Math.cos((hbp - 30) * rad) + 0.24 * Math.cos(2 * hbp * rad)
    + 0.32 * Math.cos((3 * hbp + 6) * rad) - 0.2 * Math.cos((4 * hbp - 63) * rad);
  const dTh = 30 * Math.exp(-(((hbp - 275) / 25) ** 2));
  const Rc = 2 * Math.sqrt(Cbp ** 7 / (Cbp ** 7 + 25 ** 7));
  const Sl = 1 + (0.015 * (Lbp - 50) ** 2) / Math.sqrt(20 + (Lbp - 50) ** 2);
  const Sc = 1 + 0.045 * Cbp, Sh = 1 + 0.015 * Cbp * T;
  const Rt = -Math.sin(2 * dTh * rad) * Rc;
  return Math.sqrt((dLp / Sl) ** 2 + (dCp / Sc) ** 2 + (dHp / Sh) ** 2 + Rt * (dCp / Sc) * (dHp / Sh));
}

async function main() {
  const csv = (await (await fetch('./colorchecker2005.csv')).text()).trim().split('\n').slice(1);
  const patches = csv.map((line) => {
    const f = line.split(',');
    return { no: +f[0], name: f[1], lab: [+f[2], +f[3], +f[4]], srgb: [+f[5], +f[6], +f[7]] };
  });

  const canvas = document.getElementById('c');
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: false, preserveDrawingBuffer: true });
  renderer.setPixelRatio(1);
  renderer.setClearColor(0x000000, 1);
  const scene = new THREE.Scene();
  const camera = new THREE.OrthographicCamera(0, 6, 4, 0, 0.1, 10);
  camera.position.set(0, 0, 5);
  const sun = new THREE.DirectionalLight(0xffffff, intensity);
  sun.position.set(0, 0, light === 'front' ? 1 : -1);
  scene.add(sun);

  const shade = new THREE.Color().setRGB(...SHADE_SRGB.map((v) => v / 255), THREE.SRGBColorSpace);
  patches.forEach((p, i) => {
    const data = new Uint8Array(4 * 4 * 4);
    for (let k = 0; k < 16; k++) data.set([...p.srgb, 255], k * 4);
    const t = new THREE.DataTexture(data, 4, 4);
    if (tex === 'srgb') t.colorSpace = THREE.SRGBColorSpace;
    t.needsUpdate = true;
    const m = new MToonMaterial({
      map: t, shadeMultiplyTexture: t,
      color: new THREE.Color(1, 1, 1), shadeColorFactor: shade,
    });
    const mesh = new THREE.Mesh(new THREE.PlaneGeometry(0.8, 0.8), m);
    mesh.position.set((i % 6) + 0.5, 3.5 - Math.floor(i / 6), 0);
    scene.add(mesh);
  });
  renderer.render(scene, camera);

  const gl = renderer.getContext();
  const px = new Uint8Array(4);
  const shadeLin = SHADE_SRGB.map((v) => toLin(v / 255));
  const rows = patches.map((p, i) => {
    const x = ((i % 6) + 0.5) * 100, yTop = (0.5 + Math.floor(i / 6)) * 100;
    gl.readPixels(Math.floor(x), Math.floor(400 - yTop), 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, px);
    const got = [px[0], px[1], px[2]];
    const want = light === 'front'
      ? p.lab
      : linToLab(p.srgb.map((v, c) => toLin(v / 255) * shadeLin[c]));
    return { no: p.no, name: p.name, got, de: de2000(want, srgbToLab(got)) };
  });
  const mean = rows.reduce((s, r) => s + r.de, 0) / rows.length;
  const max = Math.max(...rows.map((r) => r.de));
  window.result = { light, intensity, tex, shade: SHADE_SRGB, mean, max, rows, three: THREE.REVISION };
  document.title = 'done';
}
main().catch((e) => { window.result = { error: String(e) }; document.title = 'done'; });
