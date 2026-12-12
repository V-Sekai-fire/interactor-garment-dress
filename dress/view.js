// Spike 6011 viewer: dress.usdz, SolidCraft's own OpenUSD export (its UVs, its
// UsdPreviewSurface and our dress.png inside), through three.js's USDLoader,
// drawn with three-vrm's MToonMaterial as the colour checker passed it: the
// texture as map and shadeMultiplyTexture, colour white, one white light at pi.
// ?yaw=DEGREES turns the camera (0 = front); ?uv=mid is the planted lane.
import * as THREE from 'three';
import { USDLoader } from 'three/addons/loaders/USDLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { MToonMaterial } from '@pixiv/three-vrm-materials-mtoon';

const SHADE = new THREE.Color().setRGB(200 / 255, 180 / 255, 210 / 255, THREE.SRGBColorSpace);
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(devicePixelRatio);
renderer.setSize(innerWidth, innerHeight);
document.body.appendChild(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color(0x5a5a5a);
const camera = new THREE.PerspectiveCamera(30, innerWidth / innerHeight, 0.01, 10);
const yaw = THREE.MathUtils.degToRad(+(new URLSearchParams(location.search).get('yaw') ?? 0));
camera.position.set(1.25 * Math.sin(yaw), 0.26, 1.25 * Math.cos(yaw));
const controls = new OrbitControls(camera, renderer.domElement);
controls.target.set(0, 0.25, 0);
controls.update();
const sun = new THREE.DirectionalLight(0xffffff, Math.PI);
sun.position.set(0.4, 0.8, 1);
scene.add(sun);
addEventListener('resize', () => {
  camera.aspect = innerWidth / innerHeight; camera.updateProjectionMatrix();
  renderer.setSize(innerWidth, innerHeight);
});

const planted = new URLSearchParams(location.search).get('uv') === 'mid';
const root = await new USDLoader().loadAsync('./dress.usdz');
root.rotation.x = -Math.PI / 2; // the stage is Z up; three.js is Y up (the front, -Y, comes to +Z)
const seen = [];
root.traverse((m) => {
  if (!m.isMesh) return;
  // The stage's own look: its UsdPreviewSurface's texture (dress.png) through its primvars:st,
  // drawn with MToon set up as the colour checker passed it.
  const map = m.material.map;
  if (map) { map.colorSpace = THREE.SRGBColorSpace; map.magFilter = map.minFilter = THREE.NearestFilter; map.generateMipmaps = false; map.needsUpdate = true; }
  const uv = m.geometry.attributes.uv;
  // ?uv=mid, the planted lane: every vertex of a part at its column's middle row.
  if (uv && planted) { for (let i = 0; i < uv.count; i++) uv.setY(i, 0.5); uv.needsUpdate = true; }
  seen.push(`${m.parent.name}:${map ? 'map' : '-'}:${uv ? 'uv' : '-'}`);
  m.material = new MToonMaterial({ map, shadeMultiplyTexture: map, color: new THREE.Color(1, 1, 1), shadeColorFactor: SHADE, side: THREE.DoubleSide });
});
scene.add(root);
window.parts = seen;
renderer.setAnimationLoop(() => renderer.render(scene, camera));
document.title = 'done';
