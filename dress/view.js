// Spike 6011 viewer: the baked dress (dress.gltf: SolidCraft geometry, rule UVs,
// our 64 x 64 texture) drawn with three-vrm's MToonMaterial set up as the
// colour checker passed it: the texture as map and shadeMultiplyTexture, colour
// white, the dress's shade colour as shadeColorFactor, one white light at pi.
// ?yaw=DEGREES turns the camera about the dress (0 = front). Drag to orbit.
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { MToonMaterial } from '@pixiv/three-vrm-materials-mtoon';

const q = new URLSearchParams(location.search);
const yaw = THREE.MathUtils.degToRad(+(q.get('yaw') ?? 0));
const SHADE = new THREE.Color().setRGB(200 / 255, 180 / 255, 210 / 255, THREE.SRGBColorSpace);
const renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
renderer.setPixelRatio(devicePixelRatio);
renderer.setSize(innerWidth, innerHeight);
document.body.appendChild(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color(0x5a5a5a);
const camera = new THREE.PerspectiveCamera(30, innerWidth / innerHeight, 0.01, 10);
camera.position.set(1.25 * Math.sin(yaw), 0.26, 1.25 * Math.cos(yaw)); // glTF: the front faces +Z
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

const gltf = await new GLTFLoader().loadAsync('./dress.gltf');
const seen = [];
gltf.scene.traverse((m) => {
  if (!m.isMesh) return;
  const map = m.material.map; // sRGB, nearest: one texel a stripe
  seen.push(`${m.name}:${map ? 'map' : '-'}`);
  m.material = new MToonMaterial({
    map, shadeMultiplyTexture: map, color: new THREE.Color(1, 1, 1),
    shadeColorFactor: SHADE, side: THREE.DoubleSide,
  });
});
scene.add(gltf.scene);
window.parts = seen;
renderer.setAnimationLoop(() => renderer.render(scene, camera));
document.title = 'done';
