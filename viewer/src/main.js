// The window onto a plan. Talks to the app in one JSON message each way:
// `homestead.setPlan(plan)` in, `{ type: 'select' | 'move' | … }` out.

import * as THREE from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { Build, attachWaiting, dice, between, lightUp, surface, whenTexturesReady } from './kit.js';
import { harvestMonth, setSeason, snow } from './seasons.js';
import { caught, gaps, pulled, step } from './hands.js';
import { Land, edgeDistance, footprint, inside } from './land.js';
import { bales, buildObject, car, solarOnRoof, tractor } from './objects.js';
import { KINDS, Underground, glassy } from './underground.js';
import { surroundings } from './around.js';
import { plotBox, plotLow } from './plants.js';
import { asSeen, LATITUDE, daylight, light, skyDome, sunDirection, sunPosition } from './sky.js';

const $ = (id) => document.getElementById(id);
const post = (message) => window.webkit?.messageHandlers?.homestead?.postMessage(message);
const report = (error) => post({ type: 'error', message: String(error?.stack ?? error).slice(0, 2000) });
window.addEventListener('error', (e) => report(e.error ?? e.message));
window.addEventListener('unhandledrejection', (e) => report(e.reason));
// A shader the graphics card will not take is only ever said here.
const complain = console.error;
console.error = (...words) => { complain(...words); report(words.join(' ')); };

const state = {
  plan: null, selected: null, hovered: null, warned: new Set(), names: false, editable: true, top: false,
  // The ground taken off: how far, which services show, and which is picked.
  under: false, share: 1, service: null, hiddenKinds: new Set(),
  incoming: { w: 3, d: 3 }, perMetre: 1, controls: true, hour: 0.62, month: null, strings: {
    north: 'North up', fit: 'Fit the plot', top: 'From above', names: 'Names', months: null, locked: 'Locked', drag: 'Drag to move',
    under: 'Under the ground', cut: 'Section', stretch: 'Depth is drawn ×3', frost: 'Freezes to here', noFrost: 'The ground hardly freezes here',
    tape: 'Measure', frozen: 'So cold that the ground may never thaw: pipes need their own calculation', deep: 'deep', pumped: 'needs a pump: too far to run downhill', m: 'm', m2: 'm²', mm: 'mm',
  },
};

// MARK: - Stage

const canvas = $('view');
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance', preserveDrawingBuffer: false });
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFShadowMap;
// Shadows fade out where the lit square ends instead of stopping at a line.
THREE.ShaderChunk.shadowmap_pars_fragment = THREE.ShaderChunk.shadowmap_pars_fragment.replace('return mix( 1.0, shadow, shadowIntensity );', `
  vec2 rim = smoothstep(0., .14, min(shadowCoord.xy, 1. - shadowCoord.xy));
  return mix(1.0, shadow, shadowIntensity * rim.x * rim.y);`);
renderer.shadowMap.autoUpdate = false;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 0.92;

const scene = new THREE.Scene();
scene.fog = new THREE.Fog(0xd8e6ea, 100, 600);
const camera = new THREE.PerspectiveCamera(30, 1, 1, 3000);
const controls = new OrbitControls(camera, canvas);
Object.assign(controls, { enableDamping: true, dampingFactor: 0.09, zoomToCursor: true, maxPolarAngle: 1.45, screenSpacePanning: false, zoomSpeed: 0.9, rotateSpeed: 0.75 });
controls.mouseButtons = { LEFT: THREE.MOUSE.ROTATE, MIDDLE: THREE.MOUSE.PAN, RIGHT: THREE.MOUSE.PAN };

const sun = new THREE.DirectionalLight(0xffffff, 3);
sun.castShadow = true;
sun.shadow.mapSize.setScalar(4096);
sun.shadow.normalBias = 0.05; sun.shadow.bias = -0.0002; sun.shadow.radius = 2.2;
const fill = new THREE.HemisphereLight(0xffffff, 0x8d9a6c, 0.5);
const sky = skyDome();
scene.add(sun, sun.target, fill, sky);
const pmrem = new THREE.PMREMGenerator(renderer);
const envScene = new THREE.Scene(), envSky = skyDome();
envSky.scale.setScalar(50);
envScene.add(envSky);
let environment = null;
let litBy = '';

const uniforms = { clock: { value: 0 } };
let world = new THREE.Group(), land = null, underground = null, extras = [], enclosures = [], pieces = new Map(), spinning = [], smoke = [];
scene.add(world);

// MARK: - Building the plan

function dispose(root) {
  root.traverse((node) => {
    // Materials, textures and plant shapes are shared and stay cached; only
    // what was made for this plan goes.
    if (node.isInstancedMesh) node.dispose();
    else if (node.isMesh) node.geometry.dispose();
    if (node.userData.own) { node.material.dispose(); for (const t of node.userData.own) t.dispose(); }
  });
}

function roofSide(host, plan) {
  // The slope whose face looks nearest to the noon sun.
  const total = -host.rot * Math.PI / 180 + ({ s: 0, e: 1, n: 2, w: 3 }[host.front] ?? 0) * (host.type === 'house-l' ? 0 : Math.PI / 2);
  const south = sunDirection({ altitude: 0, azimuth: (plan.latitude ?? 1) < 0 ? 0 : Math.PI }, plan.northDeg);
  return Math.sin(total) * south.x + Math.cos(total) * south.z >= -0.01 ? 1 : -1;
}

function build(plan) {
  const next = new THREE.Group();
  land = new Land(plan);
  plotBox.value.set(land.w / 2, land.d / 2);
  plotLow.value = Math.min(...plan.boundary.map((p) => land.height(p.x, p.y)));
  const cover = land.paintCover();
  const ground = land.ground(plan.climate);
  ground.userData.own = [cover.maps];
  next.add(ground);
  const water = land.waterSurface(uniforms);
  if (water) { water.name = 'water'; water.userData.own = []; next.add(water); }

  pieces = new Map(); spinning = []; smoke = [];
  const byID = new Map(plan.objects.map((o) => [o.id, o]));
  const carries = new Map();
  for (const o of plan.objects) if (o.roofOf && byID.has(o.roofOf)) carries.set(o.roofOf, roofSide(byID.get(o.roofOf), plan));
  for (const o of plan.objects) {
    if (o.roofOf && byID.has(o.roofOf)) continue;
    pieces.set(o.id, buildObject(o, land, uniforms, carries.get(o.id) ?? 0));
  }
  for (const o of plan.objects) {
    const host = o.roofOf && pieces.get(o.roofOf);
    if (!host?.userData.solarRoof) continue;
    const b = new Build();
    solarOnRoof(b, host.userData.solarRoof, o.w * o.d, carries.get(o.roofOf));
    const group = b.finish();
    group.position.copy(host.position); group.rotation.copy(host.rotation);
    group.userData = { id: o.id, object: o, host: o.roofOf };
    pieces.set(o.id, group);
  }
  for (const group of pieces.values()) {
    next.add(group);
    group.traverse((node) => { if (node.userData.spin) spinning.push(node); });
    if (group.userData.smoke) smoke.push(chimneySmoke(group));
  }
  const scatter = land.scatter(plan.climate), parked = machinery(plan);
  const fences = land.fences();
  fences.name = 'fences';
  next.add(fences, scatter, parked);
  if (land.region) next.add(country(plan));
  $('credit').hidden = !land.region;
  enclosures = fences.children.filter((f) => f.userData.along);
  extras = [scatter.children.find((c) => c.name === 'yard'), parked];
  // Everything sits in plan coordinates; the camera's world is centred.
  next.position.set(-land.cx, 0, -land.cz);
  return next;
}

/// The neighbourhood takes a while to plant and does not change with the plan.
let kept = null;
function country(plan) {
  const key = [plan.around.id, plan.gate?.x, plan.gate?.y, plan.climate].join('|');
  if (kept?.key !== key) { if (kept) dispose(kept.group); kept = { key, group: surroundings(land, plan.climate) }; }
  return kept.group;
}

/// The things that show a place is lived in: parked where there is room for
/// them, and left out where there is not.
function machinery(plan) {
  const group = new THREE.Group();
  const roll = dice(plan.frameKey);
  const solid = plan.objects.filter((o) => !o.roofOf);
  const park = (host, forward, aside, turn, w, d, draw) => {
    const home = pieces.get(host.id);
    if (!home) return false;
    const angle = home.userData.facing;
    const ahead = (host.front === 'e' || host.front === 'w' ? host.w : host.d) / 2 + forward;
    const x = host.x + Math.sin(angle) * ahead + Math.cos(angle) * aside, z = host.y + Math.cos(angle) * ahead - Math.sin(angle) * aside;
    const spot = { x, y: z, w, d, rot: -(angle + turn) * 180 / Math.PI };
    const corners = [...footprint(spot, 0.3), { x, y: z }];
    if (corners.some((p) => !inside(plan.boundary, p.x, p.y) || land.depth(p.x, p.y) > -2.5 || edgeDistance(plan.boundary, p.x, p.y) < 0.4)) return false;
    for (const o of solid) {
      const other = footprint(o, 0.2);
      if (corners.some((p) => inside(other, p.x, p.y)) || other.some((p) => inside(footprint(spot, 0.3), p.x, p.y))) return false;
    }
    for (const fence of plan.fences) if (corners.some((p) => edgeDistance(fence.points, p.x, p.y, fence.closed) < 0.5)) return false;
    const b = new Build();
    b.at(x, land.height(x, z), z, angle + turn, () => draw(b));
    group.add(b.finish());
    return true;
  };
  for (const o of solid) {
    if (o.type === 'garage') for (const forward of [3.4, 4.6, 6]) if (park(o, forward, 0, 0, 1.9, 4.4, (b) => car(b, [0x9c3f36, 0x3e6a8a, 0xdfe2e0][Math.floor(roll() * 3)]))) break;
    if (o.type === 'barn') {
      const wide = (o.front === 'e' || o.front === 'w' ? o.d : o.w) / 2;
      for (const [f, a] of [[2.6, wide * 0.72], [2.6, -wide * 0.72], [3.4, wide * 0.4], [-2.5, wide + 1.8], [-2.5, -wide - 1.8]]) if (park(o, f, a, between(roll, -0.3, 0.3), 2.1, 3.9, (b) => tractor(b))) break;
      for (const a of [-wide * 0.72, wide * 0.72]) if (park(o, 1.1, a, 0, 2.4, 1, (b) => bales(b, 0, 0, 0, 3))) break;
    }
  }
  return group;
}

let puff = null;
function chimneySmoke(group) {
  if (!puff) {
    const c = document.createElement('canvas'); c.width = c.height = 64;
    const x = c.getContext('2d'), g = x.createRadialGradient(32, 32, 2, 32, 32, 31);
    g.addColorStop(0, 'rgba(255,255,255,.75)'); g.addColorStop(1, 'rgba(255,255,255,0)');
    x.fillStyle = g; x.fillRect(0, 0, 64, 64);
    puff = new THREE.CanvasTexture(c);
  }
  const { x, y, z } = group.userData.smoke, sprites = [];
  for (let i = 0; i < 9; i += 1) {
    const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: puff, transparent: true, depthWrite: false, opacity: 0 }));
    s.raycast = () => {};
    s.userData.own = [];
    group.add(s); sprites.push(s);
  }
  return { sprites, at: new THREE.Vector3(x, y, z) };
}

// MARK: - Under the ground

let quarter = 0;
function dig() {
  const theta = controls.getAzimuthalAngle();
  quarter = Math.round(theta / (Math.PI / 2));
  underground.open(state.share, theta);
  const opened = underground.opened;
  for (const group of pieces.values()) {
    const o = group.userData.object, clear = opened.length > 2 && inside(opened, o.x, o.y);
    if (clear === !!group.userData.clear) continue;
    group.userData.clear = clear;
    group.traverse((node) => {
      if (node.isInstancedMesh || node.isSprite) node.visible = !clear;
      else if (node.isMesh) { node.userData.solid ??= node.material; node.material = clear ? glassy : node.userData.solid; node.userData.casts ??= node.castShadow; node.castShadow = !clear && node.userData.casts; }
    });
  }
  for (const part of extras) if (part) part.visible = !opened.length;
  for (const fence of enclosures) fence.visible = !(opened.length > 2 && fence.userData.along.some((p) => inside(opened, p.x, p.y)));
  renderer.shadowMap.needsUpdate = true;
  draw();
}

function setUnder(on) {
  if (on && state.tape) setTape(false);
  state.under = on;
  $('under').setAttribute('aria-pressed', on);
  $('sun').hidden = on || !state.controls; $('pipes').hidden = !on || !state.controls;
  if (underground) { world.remove(underground.group); underground.dispose(); underground = null; }
  state.service = null;
  if (!land) return;
  if (on) {
    underground = new Underground(state.plan, land);
    world.add(underground.group);
    for (const kind of state.hiddenKinds) underground.show(kind, false);
    dig(); legend();
  } else {
    for (const group of pieces.values()) if (group.userData.clear) {
      group.userData.clear = false;
      group.traverse((node) => { if (node.isInstancedMesh || node.isSprite) node.visible = true; else if (node.isMesh) { node.material = node.userData.solid; node.castShadow = node.userData.casts; } });
    }
    for (const part of [...extras, ...enclosures]) if (part) part.visible = true;
    renderer.shadowMap.needsUpdate = true;
  }
  depthMarks(); mark();
}

/// The layers, how much of each there is, and a switch for every one.
function legend() {
  const totals = new Map();
  for (const line of state.plan.services ?? []) { const t = totals.get(line.kind) ?? { label: line.label, length: 0 }; t.length += line.length; totals.set(line.kind, t); }
  $('kinds').replaceChildren(...[...totals].map(([kind, { label, length }]) => {
    const chip = document.createElement('button');
    chip.className = 'kind'; chip.dataset.kind = kind; chip.setAttribute('aria-pressed', !state.hiddenKinds.has(kind));
    const dot = document.createElement('i'), text = document.createElement('span'), size = document.createElement('small');
    dot.style.background = '#' + KINDS[kind].toString(16).padStart(6, '0'); text.textContent = label; size.textContent = `${Math.round(length * state.perMetre)} ${state.strings.m}`;
    chip.append(dot, text, size);
    chip.addEventListener('click', () => {
      const on = state.hiddenKinds.has(kind);
      if (on) state.hiddenKinds.delete(kind); else state.hiddenKinds.add(kind);
      chip.setAttribute('aria-pressed', on); underground.show(kind, on);
      if (!on && state.plan.services.find((s) => s.id === state.service)?.kind === kind) pickService(null);
      draw();
    });
    return chip;
  }));
  $('frost').textContent = state.plan.isFrozenGround ? state.strings.frozen : state.plan.frost < 0.1 ? state.strings.noFrost : state.strings.stretch;
}

function pickService(id) {
  state.service = id;
  underground?.highlight(id);
  if (id) { state.selected = null; post({ type: 'select', id: null }); }
  mark();
}

let marks = [];
function depthMarks() {
  marks.forEach(({ tag }) => tag.remove());
  if (!underground) { marks = []; return; }
  marks = underground.marks({ x: camera.position.x + land.cx, z: camera.position.z + land.cz }).map(({ depth, frost, at }) => {
    const tag = document.createElement('div');
    tag.className = 'mark' + (frost ? ' frost' : '');
    tag.textContent = frost ? `${state.strings.frost} · ${metres(frost)} ${state.strings.m}` : `${metres(depth)} ${state.strings.m}`;
    $('marks').append(tag);
    return { tag, at };
  });
}
function placeMarks() {
  let last = -1e9;
  for (const { tag, at } of marks) {
    seat.copy(at); seat.x -= land.cx; seat.z -= land.cz; seat.project(camera);
    // From far off the half metres would sit on top of each other.
    const y = (1 - seat.y) / 2 * canvas.clientHeight, crowded = !tag.classList.contains('frost') && Math.abs(y - last) < 15;
    if (!crowded && !tag.classList.contains('frost')) last = y;
    tag.style.visibility = seat.z < 1 && !crowded ? '' : 'hidden';
    tag.style.transform = `translate(${((seat.x + 1) / 2 * canvas.clientWidth).toFixed(1)}px, ${((1 - seat.y) / 2 * canvas.clientHeight).toFixed(1)}px) translate(-50%, -50%)`;
  }
  const line = underground && state.plan.services.find((s) => s.id === state.service);
  if (!line) return;
  const mid = line.points[Math.floor(line.points.length / 2)], box = $('card');
  seat.set(mid.x - land.cx, underground.under(mid.x, mid.y, mid.depth) + 1.2, mid.y - land.cz).project(camera);
  box.style.transform = `translate(${Math.round(Math.min(canvas.clientWidth - box.offsetWidth - 64, Math.max(10, (seat.x + 1) / 2 * canvas.clientWidth - box.offsetWidth / 2)))}px, ${Math.round(Math.max(10, (1 - seat.y) / 2 * canvas.clientHeight - box.offsetHeight))}px)`;
}

// MARK: - Light

function relight() {
  const plan = state.plan;
  const latitude = plan?.latitude ?? LATITUDE[plan?.climate] ?? 48;
  // Until somebody picks a month it is harvest, whenever that is there.
  const month = state.month ?? harvestMonth(plan?.warmth);
  $('month').value = month;
  setSeason(plan?.warmth, month);
  const [rise, set] = daylight(month, latitude);
  const hour = rise + 0.35 + (set - rise + 0.25) * state.hour;
  const position = sunPosition(hour, month, latitude), look = light(position.altitude, snow.value);
  // Shadows of a sun that has gone are nobody's: at dusk they stay long and fade.
  const to = sunDirection({ ...position, altitude: Math.max(position.altitude, 0.05) }, plan?.northDeg ?? 0);
  lightUp(look.dusk);
  sun.color.copy(look.sun); sun.intensity = look.power;
  const size = land ? Math.hypot(land.w, land.d) / 2 + 10 : 50;
  sun.position.copy(to).multiplyScalar(size * 2.2); sun.target.position.set(0, 0, 0);
  Object.assign(sun.shadow.camera, { left: -size, right: size, top: size, bottom: -size, near: 1, far: size * 5 });
  sun.shadow.camera.updateProjectionMatrix();
  fill.color.copy(look.horizon); fill.groundColor.copy(look.ground); fill.intensity = look.ambient;
  // Fog is laid over the finished picture, so it has to be the finished colour.
  scene.fog.color.copy(asSeen(look.horizon, renderer.toneMappingExposure));
  for (const dome of [sky, envSky]) {
    const u = dome.material.uniforms;
    u.zenith.value.copy(look.zenith); u.horizon.value.copy(look.horizon); u.ground.value.copy(dome === sky ? look.horizon : look.ground); u.glow.value.copy(look.sun); u.toSun.value.copy(to);
  }
  // The sky's own light changes slowly, and is dear to work out: by the degree
  // is enough while the hour is being dragged.
  const lit = [Math.round(position.altitude * 57.3), Math.round(snow.value * 8), Math.round(Math.atan2(to.x, to.z) * 57.3 / 4)].join();
  if (lit !== litBy) {
    litBy = lit;
    environment?.dispose();
    environment = pmrem.fromScene(envScene, 0.02, 0.1, 100);
  }
  scene.environment = environment.texture;
  scene.environmentIntensity = 0.52 * (1 + look.dusk * 0.8);
  renderer.shadowMap.needsUpdate = true;
  const minutes = Math.round(hour * 60);
  $('clock').textContent = `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;
  draw();
}

// MARK: - Camera

let flight = null;
function fly(target, offset, seconds = 0.7) {
  if (seconds === 0) { flight = null; controls.target.copy(target); camera.position.copy(target).add(offset); controls.update(); draw(); return; }
  const from = new THREE.Spherical().setFromVector3(camera.position.clone().sub(controls.target)), to = new THREE.Spherical().setFromVector3(offset);
  to.theta = from.theta + Math.atan2(Math.sin(to.theta - from.theta), Math.cos(to.theta - from.theta));
  flight = { start: performance.now(), seconds, from, to, a: controls.target.clone(), b: target.clone() };
  draw();
}

function stepFlight(now) {
  if (!flight) return;
  const t = Math.min(1, (now - flight.start) / flight.seconds / 1000), k = t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2;
  const at = new THREE.Spherical(...['radius', 'phi', 'theta'].map((n) => flight.from[n] + (flight.to[n] - flight.from[n]) * k));
  controls.target.lerpVectors(flight.a, flight.b, k);
  camera.position.setFromSpherical(at).add(controls.target);
  if (t >= 1) flight = null;
}

/// Close enough that the plot fills the window, whatever its shape.
function frame(theta, phi, seconds) {
  if (!land) return;
  const direction = new THREE.Vector3().setFromSphericalCoords(1, phi, theta);
  const right = new THREE.Vector3(Math.cos(theta), 0, -Math.sin(theta)), up = new THREE.Vector3().crossVectors(direction, right);
  const tan = Math.tan(camera.fov * Math.PI / 360), aspect = camera.aspect;
  const centre = new THREE.Vector3(0, land.grade(land.cx, land.cz), 0);
  let distance = 10;
  for (const p of state.plan.boundary) for (const h of [0, 4]) {
    const q = new THREE.Vector3(p.x - land.cx, land.grade(p.x, p.y) + h, p.y - land.cz).sub(centre);
    const near = q.dot(direction);
    distance = Math.max(distance, near + Math.abs(q.dot(right)) / (tan * aspect) * 1.06, near + Math.abs(q.dot(up)) / tan * 1.12);
  }
  fly(centre, direction.multiplyScalar(distance), seconds);
}
/// Where a plan is first looked at from. On a hillside that is from below:
/// from above there is only the slope to see.
const HOME = {
  phi: 0.98,
  get theta() {
    if (!land) return 0.62;
    const { x0, x1, z0, z1, cx, cz } = land;
    const east = (land.height(x1, cz) - land.height(x0, cz)) / land.w, south = (land.height(cx, z1) - land.height(cx, z0)) / land.d;
    if (Math.hypot(east, south) < 0.08) return 0.62;
    const below = (t) => -(Math.sin(t) * east + Math.cos(t) * south);
    return [0, 1, 2, 3].map((k) => 0.62 + k * Math.PI / 2).reduce((a, b) => (below(b) > below(a) + 1e-9 ? b : a));
  },
};
function setTop(on, seconds = 0.7) {
  state.top = on;
  $('top').setAttribute('aria-pressed', on);
  const theta = Math.atan2(camera.position.x - controls.target.x, camera.position.z - controls.target.z);
  if (on) frame(0, 0.001, seconds); else frame(Math.abs(theta) < 0.01 ? HOME.theta : theta, HOME.phi, seconds);
}

// MARK: - Selecting

const ray = new THREE.Raycaster(), pointer = new THREE.Vector2();
const plane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);

function aim(event) {
  const box = canvas.getBoundingClientRect();
  pointer.set((event.clientX - box.left) / box.width * 2 - 1, 1 - (event.clientY - box.top) / box.height * 2);
  ray.setFromCamera(pointer, camera);
}

/// Where the pointer meets the ground, in plan coordinates.
function groundPoint(height = null) {
  if (height !== null) {
    plane.constant = -height;
    const p = ray.ray.intersectPlane(plane, new THREE.Vector3());
    return p && { x: p.x + land.cx, y: p.z + land.cz };
  }
  // Walk down the ray: the ground is a height field, not a plane.
  const { origin, direction } = ray.ray;
  if (direction.y >= -1e-4) return null;
  let t = Math.max(0, (origin.y - 30) / -direction.y);
  for (let i = 0; i < 60; i += 1) {
    const gap = origin.y + direction.y * t - land.grade(origin.x + direction.x * t + land.cx, origin.z + direction.z * t + land.cz);
    if (gap < 0.01) break;
    t += gap / -direction.y * 0.9;
  }
  return { x: origin.x + direction.x * t + land.cx, y: origin.z + direction.z * t + land.cz };
}

/// What was drawn, or failing that the ground it owns: every square metre of
/// a footprint answers a click, not only the pixels something happens to cover.
function hit() {
  if (!land) return null;
  const solids = [];
  for (const group of pieces.values()) for (const child of group.children) if (child.isMesh && !child.isInstancedMesh) solids.push(child);
  const first = ray.intersectObjects(solids, false)[0];
  if (first) return first.object.parent.userData.id;
  const p = groundPoint();
  if (!p) return null;
  let best = null;
  for (const o of state.plan.objects) if (!o.roofOf && inside(footprint(o, 0.15), p.x, p.y) && (!best || o.w * o.d < best.w * best.d)) best = o;
  return best?.id ?? null;
}

/// The outline an object has on the ground.
function outline(o) {
  if (o.type !== 'house-l') return footprint(o, 0.22);
  const wing = Math.min(o.w, o.d) * 0.45, g = 0.22, a = o.rot * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), w = o.w / 2 + g, d = o.d / 2 + g;
  return [[-w, -d], [w, -d], [w, -o.d / 2 + wing + g], [-o.w / 2 + wing + g, -o.d / 2 + wing + g], [-o.w / 2 + wing + g, d], [-w, d]].map(([x, y]) => ({ x: o.x + x * c - y * s, y: o.y + x * s + y * c }));
}

const ribbons = new Map();
/// A band laid along the ground, that shows through whatever is in front.
function ribbon(key, o, colour, width = 0.16) {
  const old = ribbons.get(key);
  if (old) { scene.remove(old); old.children.forEach((m) => { m.geometry.dispose(); m.material.dispose(); }); ribbons.delete(key); }
  if (!o || !land) return;
  const points = outline(o), n = points.length, position = [], index = [];
  for (let i = 0; i < n; i += 1) {
    const a = points[i], b = points[(i + 1) % n], z = points[(i + n - 1) % n];
    const e1 = Math.hypot(a.x - z.x, a.y - z.y) || 1, e2 = Math.hypot(b.x - a.x, b.y - a.y) || 1;
    // Mitred at the corners, turning whichever way the outline does.
    const m = { x: (a.x - z.x) / e1 - (b.x - a.x) / e2, y: (a.y - z.y) / e1 - (b.y - a.y) / e2 };
    const turn = Math.sign((a.x - z.x) * (b.y - a.y) - (a.y - z.y) * (b.x - a.x)) || 1;
    for (const k of [0, width * turn]) {
      const x = a.x + m.x * k, y = a.y + m.y * k;
      position.push(x - land.cx, land.grade(x, y) + 0.09, y - land.cz);
    }
    const p = i * 2, q = (i + 1) % n * 2;
    index.push(p, p + 1, q, q, p + 1, q + 1);
  }
  const group = new THREE.Group();
  for (const [depthTest, opacity] of [[false, 0.35], [true, 1]]) {
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3)); geometry.setIndex(index);
    const mesh = new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({ color: colour, side: THREE.DoubleSide, transparent: true, opacity, depthTest, depthWrite: false, toneMapped: false, fog: false }));
    mesh.renderOrder = 20; group.add(mesh);
  }
  ribbons.set(key, group); scene.add(group);
}

/// Thin lines on the ground with how long they are, over whatever is there.
let guides = null;
const written = [];
function measure(lines, colour = 0xffffff) {
  if (guides) { scene.remove(guides); guides.geometry.dispose(); guides.material.dispose(); guides = null; }
  written.splice(0).forEach(({ tag }) => tag.remove());
  if (!lines?.length || !land) return;
  const position = [], index = [], wide = Math.max(0.05, camera.position.distanceTo(controls.target) * 0.0011);
  for (const { a, b, length } of lines) {
    const l = Math.hypot(b.x - a.x, b.y - a.y) || 1, n = { x: -(b.y - a.y) / l * wide, y: (b.x - a.x) / l * wide }, pieces = Math.max(1, Math.ceil(l / 2)), start = position.length / 3;
    for (let i = 0; i <= pieces; i += 1) for (const k of [1, -1]) {
      const x = a.x + (b.x - a.x) * i / pieces, y = a.y + (b.y - a.y) * i / pieces;
      position.push(x + n.x * k - land.cx, land.grade(x, y) + 0.14, y + n.y * k - land.cz);
    }
    for (let i = 0; i < pieces; i += 1) { const p = start + i * 2; index.push(p, p + 1, p + 2, p + 2, p + 1, p + 3); }
    const tag = Object.assign(document.createElement('div'), { className: 'length', textContent: `${metres(length)} ${state.strings.m}` }), x = (a.x + b.x) / 2, y = (a.y + b.y) / 2;
    $('marks').append(tag);
    written.push({ tag, at: new THREE.Vector3(x - land.cx, land.grade(x, y) + 0.2, y - land.cz) });
  }
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3)); geometry.setIndex(index);
  guides = new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({ color: colour, side: THREE.DoubleSide, transparent: true, opacity: 0.95, depthTest: false, depthWrite: false, toneMapped: false, fog: false }));
  guides.renderOrder = 21; scene.add(guides);
}

// Four corners to pull a thing larger or smaller by.
const corners = [0, 1, 2, 3].map((k) => { const tag = Object.assign(document.createElement('div'), { className: 'corner', hidden: true }); tag.dataset.corner = k; $('hands').append(tag); return tag; });
const canPull = () => { const o = find(state.selected); return o && state.editable && state.controls && !o.locked && !o.roofOf && !state.under && !state.tape && land ? o : null; };
const screen = (v) => { seat.copy(v).project(camera); return seat.z < 1 ? [(seat.x + 1) / 2 * canvas.clientWidth, (1 - seat.y) / 2 * canvas.clientHeight] : null; };
function placeHands() {
  const o = canPull(), shown = o && moved(o);
  footprintsOf(shown).forEach((p, k) => {
    const at = p && screen(new THREE.Vector3(p.x - land.cx, land.grade(p.x, p.y) + 0.1, p.y - land.cz));
    corners[k].hidden = !at;
    if (at) corners[k].style.transform = `translate(${at[0].toFixed(1)}px, ${at[1].toFixed(1)}px) translate(-50%, -50%)`;
  });
  for (const { tag, at } of written) {
    const p = screen(at);
    tag.style.visibility = p ? '' : 'hidden';
    if (p) tag.style.transform = `translate(${p[0].toFixed(1)}px, ${p[1].toFixed(1)}px) translate(-50%, -50%)`;
  }
}
const footprintsOf = (o) => (o ? footprint(o, 0.22) : [null, null, null, null]);

const find = (id) => state.plan?.objects.find((o) => o.id === id);
function mark() {
  const selected = find(state.selected), hovered = state.hovered !== state.selected && find(state.hovered);
  for (const key of [...ribbons.keys()]) if (key.startsWith('warn:')) ribbon(key, null);
  for (const id of state.warned) if (id !== state.selected && find(id)) ribbon('warn:' + id, find(id), 0xe2702c, 0.13);
  ribbon('selected', selected && moved(selected), 0xffc83d, 0.2);
  ribbon('hovered', hovered, 0xffffff, 0.1);
  if (state.service && !selected) serviceCard(state.plan.services.find((s) => s.id === state.service)); else card(selected ?? hovered);
  draw();
}

/// A length as it is read here: in metres, or in feet.
const metres = (n) => (n * state.perMetre).toFixed(1).replace(/\.0$/, '');
function card(o) {
  const box = $('card');
  box.hidden = !o;
  if (!o) return;
  const area = o.type === 'house-l' ? o.w * Math.min(o.w, o.d) * 0.45 + Math.min(o.w, o.d) * 0.45 * (o.d - Math.min(o.w, o.d) * 0.45) : o.w * o.d;
  box.replaceChildren(Object.assign(document.createElement('b'), { textContent: o.label }), Object.assign(document.createElement('span'), { textContent: `${metres(o.w)} × ${metres(o.d)} ${state.strings.m} · ${Math.round(area * state.perMetre ** 2)} ${state.strings.m2}${o.locked ? ' · ' + state.strings.locked : ''}` }));
}

function serviceCard(line) {
  const box = $('card'), depths = line.points.map((p) => p.depth), low = Math.min(...depths), high = Math.max(...depths), { m, mm, deep, pumped } = state.strings;
  const range = high - low < 0.06 ? metres(high) : `${metres(low)}–${metres(high)}`;
  box.hidden = false;
  const row = (tag, text) => Object.assign(document.createElement(tag), { textContent: text });
  box.replaceChildren(row('b', `${line.from} → ${line.to}`), row('span', `${line.label} · ⌀ ${line.diameter} ${mm} · ${metres(line.length)} ${m} · ${range} ${m} ${deep}`));
  if (line.pumped) box.append(document.createElement('br'), row('span', pumped));
}

// Dragging ------------------------------------------------------------------

let drag = null, press = null;
/// What is being dragged is let go of where it was: the hand was taken away by
/// the system, or the plan under it is another one.
function drop() {
  const id = drag?.id;
  if (!id) return;
  drag = press = null; controls.enabled = true; measure(null);
  const o = find(id);
  if (o && pieces.has(id)) carry(id, o);
  measure(null); mark();
}
const moved = (o) => (drag?.id !== o.id ? o : drag.shape ?? { ...o, x: drag.x, y: drag.y });
/// Half-metre steps; hold Option for anywhere.
const halves = (event) => (n) => (event.altKey ? n : Math.round(n * 2) / 2);

/// Puts what is drawn of a thing where `to` says, without building it again.
function carry(id, to) {
  const o = find(id);
  for (const [other, group] of pieces) if (other === id || group.userData.host === id) {
    group.position.set(to.x, group.position.y + land.grade(to.x, to.y) - land.grade(group.position.x, group.position.z), to.y);
    if (other === id) group.scale.set(to.w / o.w, 1, to.d / o.d);
  }
  ribbon('selected', to, 0xffc83d, 0.2);
  measure(gaps(state.plan, to));
  renderer.shadowMap.needsUpdate = true;
  draw();
}

for (const tag of corners) {
  tag.addEventListener('pointerdown', (event) => {
    const o = canPull();
    if (!o || event.button !== 0) return;
    event.preventDefault(); event.stopPropagation(); settle();
    tag.setPointerCapture(event.pointerId);
    drag = { id: o.id, x: o.x, y: o.y, corner: Number(tag.dataset.corner), height: land.grade(o.x, o.y), going: true, shape: { ...o } };
    controls.enabled = false;
  });
  tag.addEventListener('pointermove', (event) => {
    if (drag?.corner === undefined) return;
    aim(event);
    const at = groundPoint(drag.height), o = find(drag.id);
    if (!at) return;
    // As far as the plot goes, and no further.
    const to = { x: Math.min(land.x1, Math.max(land.x0, at.x)), y: Math.min(land.z1, Math.max(land.z0, at.y)) };
    drag.shape = pulled(o, drag.corner, to, halves(event));
    carry(o.id, drag.shape); card(drag.shape);
  });
  tag.addEventListener('pointerup', (event) => {
    if (drag?.corner === undefined) return;
    event.stopPropagation(); controls.enabled = true;
    const { id, shape } = drag, o = find(id);
    drag = press = null; measure(null);
    if (shape.w !== o.w || shape.d !== o.d) { Object.assign(o, { x: shape.x, y: shape.y, w: shape.w, d: shape.d }); post({ type: 'resize', id, x: shape.x, y: shape.y, w: shape.w, d: shape.d }); }
    mark();
  });
  tag.addEventListener('pointercancel', drop);
}
canvas.addEventListener('pointercancel', () => { press = null; drop(); });
window.addEventListener('blur', drop);

// A tap on an arrow is half a metre. The app hears of it once the taps stop:
// one move to undo, and the plan is not drawn anew for each.
let nudged = null;
function settle() {
  if (!nudged) return;
  const { id, timer } = nudged, o = find(id);
  clearTimeout(timer); nudged = null; measure(null);
  if (o) post({ type: 'move', id, x: o.x, y: o.y });
}
function nudge(event) {
  const o = canPull(), size = event.shiftKey ? 2 : event.altKey ? 0.1 : 0.5;
  if (!o) return false;
  if (nudged && nudged.id !== o.id) settle();
  const by = step(event.key, controls.getAzimuthalAngle()), to = { x: Math.min(land.x1, Math.max(land.x0, o.x + by.x * size)), y: Math.min(land.z1, Math.max(land.z0, o.y + by.y * size)) };
  carry(o.id, { ...o, ...to });
  Object.assign(o, to);
  clearTimeout(nudged?.timer);
  nudged = { id: o.id, timer: setTimeout(settle, 500) };
  return true;
}

// The tape: one end, the other end, and it stays until the next.
function setTape(on) {
  state.tape = on ? { a: null, b: null, isDone: false } : null;
  $('tape').setAttribute('aria-pressed', on); canvas.style.cursor = on ? 'crosshair' : '';
  if (on) { settle(); state.hovered = null; }
  measure(null); ribbon('tape', null); mark();
}
const span = ({ a, b }) => [{ a, b, length: Math.hypot(b.x - a.x, b.y - a.y) }];
function layTape(event, isPut) {
  const p = groundPoint(), at = p && (event.altKey ? p : caught(state.plan, p)), tape = state.tape;
  if (!at) return;
  if (isPut) {
    if (!tape.a || tape.isDone) Object.assign(tape, { a: at, b: null, isDone: false }); else Object.assign(tape, { b: at, isDone: true });
  }
  if (!tape.isDone) ribbon('tape', { id: 'tape', type: '', rot: 0, w: 0.1, d: 0.1, ...at }, 0xffc83d, 0.16);
  if (tape.a) measure(span({ a: tape.a, b: tape.isDone ? tape.b : at }), 0xffc83d);
  draw();
}

canvas.addEventListener('pointerdown', (event) => {
  flight = null;
  if (event.button !== 0) return;
  aim(event);
  settle();
  if (state.tape) { press = { x: event.clientX, y: event.clientY, isTape: true }; return; }
  const service = underground?.pick(ray) ?? null, id = service ? null : hit(), o = find(id);
  press = { x: event.clientX, y: event.clientY, id, service };
  if (o && id === state.selected && state.editable && !o.locked && !o.roofOf) {
    const height = land.grade(o.x, o.y), at = groundPoint(height);
    if (at) { drag = { id, x: o.x, y: o.y, dx: o.x - at.x, dy: o.y - at.y, height, going: false }; controls.enabled = false; canvas.setPointerCapture(event.pointerId); }
  }
}, { capture: true });

canvas.addEventListener('pointermove', (event) => {
  aim(event);
  if (drag && event.buttons & 1) {
    if (!drag.going && Math.hypot(event.clientX - press.x, event.clientY - press.y) < 4) return;
    drag.going = true;
    const at = groundPoint(drag.height);
    if (!at) return;
    const snap = halves(event), o = find(drag.id);
    drag.x = Math.min(land.x1, Math.max(land.x0, snap(at.x + drag.dx))); drag.y = Math.min(land.z1, Math.max(land.z0, snap(at.y + drag.dy)));
    carry(o.id, { ...o, x: drag.x, y: drag.y });
    return;
  }
  if (event.buttons || event.pointerType === 'touch') return;
  if (state.tape) return layTape(event, false);
  if (underground?.pick(ray)) { canvas.style.cursor = 'pointer'; if (state.hovered) { state.hovered = null; mark(); } return; }
  const id = hit();
  if (!id) canvas.style.cursor = '';
  if (id !== state.hovered) { state.hovered = id; canvas.style.cursor = id ? (id === state.selected && state.editable && !find(id)?.locked ? 'grab' : 'pointer') : ''; mark(); }
});

window.addEventListener('pointerup', (event) => {
  controls.enabled = true;
  if (drag?.going) {
    measure(null);
    const { id, x, y } = drag, o = find(id);
    if (x !== o.x || y !== o.y) { o.x = x; o.y = y; post({ type: 'move', id, x, y }); }
    drag = press = null; mark(); return;
  }
  drag = null;
  if (press && Math.hypot(event.clientX - press.x, event.clientY - press.y) < 5 && event.target === canvas) {
    if (press.isTape) { aim(event); layTape(event, true); }
    else if (press.service) pickService(press.service);
    else {
      if (state.service) { state.service = null; underground?.highlight(null); }
      state.selected = press.id ?? null;
      post({ type: 'select', id: state.selected });
      mark();
    }
  }
  press = null;
});
// Something out of the list of things to add, let go over the ground. What it
// is cannot be read before that; how large it is the app says beforehand.
const isIncoming = (event) => state.editable && state.plan && event.target === canvas && event.dataTransfer?.types.includes('text/plain');
function leave() { ribbon('incoming', null); draw(); }
window.addEventListener('dragover', (event) => {
  // Without this the page would leave the plan for any file dropped on it.
  event.preventDefault();
  if (!isIncoming(event)) { event.dataTransfer.dropEffect = 'none'; return leave(); }
  event.dataTransfer.dropEffect = 'copy';
  aim(event);
  const at = groundPoint();
  if (at) { ribbon('incoming', { id: 'incoming', type: '', rot: 0, ...state.incoming, ...at }, 0xffc83d, 0.2); draw(); }
});
window.addEventListener('dragleave', leave);
window.addEventListener('drop', (event) => {
  event.preventDefault();
  leave();
  const what = isIncoming(event) && /^homestead:([a-z0-9-]+)$/.exec(event.dataTransfer.getData('text/plain').trim());
  if (!what) return;
  aim(event);
  const at = groundPoint(), snap = halves(event);
  if (at) post({ type: 'drop', what: what[1], x: snap(at.x), y: snap(at.y) });
});

// The app owns the plan, so the keys that change it are only passed on.
window.addEventListener('keydown', (event) => {
  if (event.metaKey || event.ctrlKey || /^(INPUT|SELECT)$/.test(event.target.tagName)) return;
  if (state.tape && event.key === 'Escape') { event.preventDefault(); return setTape(false); }
  if (/^Arrow/.test(event.key) && nudge(event)) return event.preventDefault();
  settle();
  const key = { Backspace: 'delete', Delete: 'delete', Escape: 'escape', r: 'rotate', R: 'rotate', l: 'lock', L: 'lock' }[event.key];
  if (key === 'escape' || (key && state.selected && state.editable)) { event.preventDefault(); post({ type: 'key', key }); }
});
canvas.addEventListener('dblclick', () => { const o = find(state.selected); if (o) focus(o); });
canvas.addEventListener('pointerleave', () => { if (state.hovered) { state.hovered = null; mark(); } });

function focus(o) {
  const offset = camera.position.clone().sub(controls.target).setLength(Math.max(o.w, o.d) * 2.2 + 14);
  fly(new THREE.Vector3(o.x - land.cx, land.grade(o.x, o.y) + 1, o.y - land.cz), offset);
}

// MARK: - Names

const tags = new Map();
function retag() {
  $('labels').replaceChildren(); tags.clear();
  if (!state.plan || !state.names) return;
  for (const o of state.plan.objects) {
    const tag = document.createElement('div');
    tag.className = 'label' + (state.warned.has(o.id) ? ' warn' : ''); tag.textContent = o.label;
    $('labels').append(tag);
    tags.set(o.id, { tag, w: tag.offsetWidth, h: tag.offsetHeight });
  }
}
const seat = new THREE.Vector3();
function project(id, lift = 0.6) {
  const group = pieces.get(id);
  if (!group) return null;
  if (group.userData.top === undefined) group.userData.top = new THREE.Box3().setFromObject(group).max.y;
  seat.set(group.position.x - land.cx, group.userData.top + lift, group.position.z - land.cz).project(camera);
  if (seat.z > 1) return null;
  return [(seat.x + 1) / 2 * canvas.clientWidth, (1 - seat.y) / 2 * canvas.clientHeight];
}
function placeNames() {
  // Nearest first; a name that would cover another waits its turn.
  const taken = [];
  const order = [...tags].map(([id, t]) => ({ id, t, at: project(id) })).map((e) => ({ ...e, z: seat.z }));
  for (const { t, at } of order) {
    let show = at !== null;
    if (show) {
      const box = [at[0] - t.w / 2 - 3, at[1] - t.h - 3, at[0] + t.w / 2 + 3, at[1] + 3];
      show = !taken.some((b) => box[0] < b[2] && box[2] > b[0] && box[1] < b[3] && box[3] > b[1]);
      if (show) { taken.push(box); t.tag.style.transform = `translate(${Math.round(at[0] - t.w / 2)}px, ${Math.round(at[1] - t.h)}px)`; }
    }
    t.tag.style.visibility = show ? '' : 'hidden';
  }
  const box = $('card'), id = state.selected ?? state.hovered;
  if (!box.hidden && id) {
    const at = project(id, 1.2);
    if (at) {
      const x = Math.min(canvas.clientWidth - box.offsetWidth - 64, Math.max(10, at[0] - box.offsetWidth / 2)), y = Math.max(10, at[1] - box.offsetHeight);
      box.style.transform = `translate(${Math.round(x)}px, ${Math.round(y)}px)`;
    }
  }
}

// MARK: - Drawing

let wanted = true, last = 0, frames = 0;
function draw() { wanted = true; }

function resize() {
  const w = window.innerWidth, h = window.innerHeight;
  if (!w || !h) return;
  renderer.setPixelRatio(Math.min(2, window.devicePixelRatio));
  renderer.setSize(w, h, false);
  camera.aspect = w / h; camera.updateProjectionMatrix();
  draw();
}

function animate(now) {
  for (const wheel of spinning) wheel.rotation.x = now / 1000 * wheel.userData.spin;
  for (const { sprites, at } of smoke) sprites.forEach((s, i) => {
    const t = (now / 5200 + i / sprites.length) % 1;
    s.position.set(at.x + t * 1.1 + Math.sin(t * 7 + i) * 0.12, at.y + t * 2.6, at.z + t * 0.5);
    s.scale.setScalar(0.25 + t * 1.3); s.material.opacity = Math.sin(Math.PI * Math.min(1, t * 1.15)) ** 1.5 * 0.42;
  });
}

let still = false;
function render(now = performance.now()) {
  uniforms.clock.value = now / 1000 % 3600;
  animate(now);
  underground?.flow(now / 1000 % 3600);
  const distance = camera.position.distanceTo(controls.target);
  sky.position.copy(camera.position); sky.scale.setScalar(camera.far * 0.9);
  const size = land?.size ?? 60;
  const wide = land?.region?.reach;
  scene.fog.near = distance + (wide ? wide * 0.55 : size * 1.1); scene.fog.far = distance + (wide ? wide * 1.45 : size * 5 + 120);
  camera.near = Math.max(0.3, distance * 0.02); camera.far = distance + (wide ? wide * 3 : size * 8 + 400); camera.updateProjectionMatrix();
  renderer.render(scene, camera);
  if (land) { placeNames(); placeMarks(); }
  placeHands();
  $('needle').setAttribute('transform', `rotate(${((controls.getAzimuthalAngle() * 180 / Math.PI) + (state.plan?.northDeg ?? 0)).toFixed(1)} 20 20)`);
  frames += 1;
}

function loop(now) {
  requestAnimationFrame(loop);
  if (document.hidden || still) return;
  stepFlight(now);
  const moving = controls.update() || flight || drag?.going;
  // Water and smoke do not need sixty frames a second; the camera does.
  const lively = land && (land.water || spinning.length || smoke.length || land.pools.length || underground);
  if (!moving && !wanted && !(lively && now - last > 48)) return;
  wanted = false; last = now;
  render(now);
}

controls.addEventListener('change', () => {
  // Never under the ground, however the hills lie.
  if (land) {
    const p = camera.position, floor = land.height(p.x + land.cx, p.z + land.cz) + 1.2;
    if (p.y < floor) p.y = floor;
    const t = controls.target, reach = land.size * 0.75;
    t.x = Math.min(reach, Math.max(-reach, t.x)); t.z = Math.min(reach, Math.max(-reach, t.z));
    controls.minDistance = 5; controls.maxDistance = Math.max(land.size * 3.6 + 40, (land.region?.reach ?? 0) * 0.9);
  }
  if (underground && Math.round(controls.getAzimuthalAngle() / (Math.PI / 2)) !== quarter) { if (state.share < 0.995) dig(); quarter = Math.round(controls.getAzimuthalAngle() / (Math.PI / 2)); depthMarks(); }
  if (state.top && controls.getPolarAngle() > 0.12 && !flight) { state.top = false; $('top').setAttribute('aria-pressed', false); }
  draw();
});

// MARK: - The app's side

const homestead = window.homestead = {
  setPlan(plan) {
    const fresh = plan && state.plan?.frameKey !== plan.frameKey;
    // A plan comes with everything the app has heard of; a tap it has not yet
    // is let go of, not put into a plan it may have nothing to do with.
    clearTimeout(nudged?.timer); nudged = null; drag = press = null; controls.enabled = true; measure(null);
    if (state.tape) setTape(true);
    state.plan = plan;
    if (underground) { world.remove(underground.group); underground.dispose(); underground = null; }
    if (kept) world.remove(kept.group);
    scene.remove(world); dispose(world);
    pieces = new Map(); extras = [];
    if (!plan) { setUnder(false); world = new THREE.Group(); land = null; scene.add(world); mark(); return; }
    world = build(plan);
    scene.add(world);
    if (!find(state.selected)) state.selected = null;
    state.hovered = null;
    resize(); relight(); retag();
    if (fresh) { state.top = false; $('top').setAttribute('aria-pressed', false); frame(HOME.theta, HOME.phi, 0); }
    if (state.under) setUnder(true); else mark();
  },
  select(id) { if (state.selected !== (id ?? null)) { state.selected = id ?? null; if (id && state.service) { state.service = null; underground?.highlight(null); } mark(); } },
  focus(id) { const o = find(id); if (o) { state.selected = id; mark(); focus(o); } },
  setWarnings(ids) { state.warned = new Set(ids); retag(); mark(); },
  setOptions(options) {
    if (options.names !== undefined) { state.names = options.names; $('names').setAttribute('aria-pressed', state.names); retag(); }
    if (options.editable !== undefined) state.editable = options.editable;
    if (options.perMetre) state.perMetre = options.perMetre;
    if (options.incoming) state.incoming = options.incoming;
    if (options.strings) { Object.assign(state.strings, options.strings); localise(); }
    if (options.hour !== undefined) { state.hour = options.hour; $('hour').value = state.hour; }
    if (options.month !== undefined) state.month = options.month;
    if (options.controls !== undefined) { state.controls = options.controls; $('tools').hidden = !options.controls; $('sun').hidden = !options.controls || state.under; $('pipes').hidden = !options.controls || !state.under; }
    if (options.share !== undefined) { state.share = options.share; $('share').value = state.share; if (underground) { dig(); depthMarks(); } }
    if (options.message !== undefined) $('empty').textContent = options.message;
    if (options.hour !== undefined || options.month !== undefined) relight();
    draw();
  },
  /// Whose plan this is, for a page that stands on its own.
  about({ title, facts = [], note = '' }) {
    const make = (tag, text, ...inner) => { const e = document.createElement(tag); if (text) e.textContent = text; e.append(...inner); return e; };
    const box = $('about');
    box.replaceChildren(make('h1', title), make('dl', '', ...facts.map(([name, value]) => make('div', '', make('dt', name), make('dd', value)))), make('p', note));
    box.hidden = false;
  },
  view(theta, phi, seconds = 0) { frame(theta, phi, seconds); },
  fit: () => setTop(state.top),
  top: (on = !state.top) => setTop(on),
  underground: (on = !state.under) => setUnder(on),
  tape(on = !state.tape) { if (on && state.under) setUnder(false); setTape(on); },
  /// The current view as a PNG data URL, without the controls over it.
  picture(width = 2400) {
    const w = window.innerWidth, h = window.innerHeight, marks = [...ribbons.values(), ...(guides ? [guides] : [])];
    marks.forEach((m) => { m.visible = false; });
    renderer.setPixelRatio(1); renderer.setSize(width, Math.round(width * h / w), false);
    render();
    const url = canvas.toDataURL('image/png');
    marks.forEach((m) => { m.visible = true; });
    resize(); render();
    return url;
  },
  // For the checks that run outside the app.
  freeze(on, at = 4000) { still = on; if (on) render(at); },
  probe: { THREE, scene, camera, renderer, controls, get plan() { return state.plan; }, get land() { return land; }, get pieces() { return pieces; }, get frames() { return frames; }, get underground() { return underground; }, aim, hit, ray },
};

function localise() {
  $('cut').textContent = state.strings.cut;
  if (underground) { legend(); depthMarks(); }
  for (const button of document.querySelectorAll('[data-tip]')) { button.title = state.strings[button.dataset.tip]; button.setAttribute('aria-label', button.title); }
  const names = state.strings.months ?? Array.from({ length: 12 }, (_, i) => new Intl.DateTimeFormat(undefined, { month: 'long' }).format(new Date(2024, i, 15)));
  $('month').replaceChildren(...names.map((n, i) => Object.assign(document.createElement('option'), { value: i, textContent: n })));
  $('month').value = state.month ?? harvestMonth(state.plan?.warmth);
}
$('hour').value = state.hour;
$('hour').addEventListener('input', () => { state.hour = Number($('hour').value); relight(); });
$('month').addEventListener('change', () => { state.month = Number($('month').value); relight(); });
$('fit').addEventListener('click', homestead.fit);
$('top').addEventListener('click', () => homestead.top());
$('tape').addEventListener('click', () => { if (!state.tape && state.under) setUnder(false); setTape(!state.tape); });
$('under').addEventListener('click', () => homestead.underground());
$('share').addEventListener('input', () => homestead.setOptions({ share: Number($('share').value) }));
$('names').addEventListener('click', () => homestead.setOptions({ names: !state.names }));
$('compass').addEventListener('click', () => { const offset = camera.position.clone().sub(controls.target), at = new THREE.Spherical().setFromVector3(offset); at.theta = -(state.plan?.northDeg ?? 0) * Math.PI / 180; fly(controls.target.clone(), new THREE.Vector3().setFromSpherical(at)); });
canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); post({ type: 'error', message: 'WebGL context lost' }); });
canvas.addEventListener('webglcontextrestored', () => state.plan && homestead.setPlan(state.plan));
window.addEventListener('resize', resize);
document.addEventListener('visibilitychange', draw);
localise(); resize();
surface('grass');
whenTexturesReady(() => { attachWaiting(); draw(); relight(); post({ type: 'ready' }); homestead.ready = true; });
requestAnimationFrame(loop);
