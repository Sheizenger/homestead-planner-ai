// Everything that grows.
//
// Foliage is cards — small painted sprays of leaves standing on the surface of
// a crown — with their normals bent outward from the middle of the crown. That
// one trick is what makes a tree light like a soft round mass instead of like
// a pile of paper.

import * as THREE from 'three';
import { between, dice, pick, plain, surface, copies } from './kit.js';

const TAU = Math.PI * 2;

/// Half the plot's width and depth, for the trees outside it to keep out of
/// the way of.
export const plotBox = { value: new THREE.Vector2(0, 0) };
/// The lowest ground on its edge.
export const plotLow = { value: 0 };

/// A tree between the eye and the plot ducks: it is drawn only as tall as it
/// can be without hiding anything inside the fence. Turn the view, and it
/// stands up again.
export function ducking(material) {
  if (material.userData.ducks) return material;
  material.userData.ducks = true;
  const before = material.onBeforeCompile, key = material.customProgramCacheKey?.() ?? '';
  material.onBeforeCompile = (shader, renderer) => {
    before?.call(material, shader, renderer);
    shader.uniforms.plotBox = plotBox; shader.uniforms.plotLow = plotLow;
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>
        uniform vec2 plotBox; uniform float plotLow;
        float ducked(vec3 foot, float tall) {
          if (plotBox.x <= 0. || all(lessThan(abs(foot.xz), plotBox + .3))) return 1.;
          vec2 ahead = foot.xz - cameraPosition.xz; float away = max(.1, length(ahead)); ahead /= away;
          ahead += vec2(1e-5) * step(abs(ahead), vec2(1e-5));
          vec2 a = (-plotBox - foot.xz) / ahead, b = (plotBox - foot.xz) / ahead, near = min(a, b), far = max(a, b);
          float enter = max(near.x, near.y), leave = min(far.x, far.y);
          if (leave < 0.) enter = 1e4;
          // Up to the line of sight to the near edge of the plot, wherever that
          // lies against the ground this tree stands on.
          float sight = mix(cameraPosition.y, plotLow, away / (away + max(0., enter)));
          float most = clamp((sight - foot.y - .4) / tall, .05, 1.);
          // And one the eye is all but inside of is no view at all.
          float close = mix(.05, 1., smoothstep(tall * .6, tall * 1.6, distance(cameraPosition, foot + vec3(0., tall * .5, 0.))));
          return min(close, mix(1., most, smoothstep(9., 0., enter - leave)));
        }`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        #ifdef USE_INSTANCING
          transformed *= ducked((modelMatrix * instanceMatrix * vec4(0., 0., 0., 1.)).xyz, length(instanceMatrix[1].xyz));
        #endif`);
  };
  material.customProgramCacheKey = () => key + 'ducks';
  return material;
}

function paint(size, draw) {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = size;
  draw(canvas.getContext('2d'), size);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 4;
  return texture;
}

const shade = (value) => { const c = Math.round(255 * value); return `rgb(${c},${c},${c})`; };

function leafSpray(ctx, s) {
  const roll = dice('leaf');
  for (let i = 0; i < 46; i += 1) {
    const a = roll() * TAU, r = Math.sqrt(roll()) * s * 0.36;
    ctx.save();
    ctx.translate(s / 2 + Math.cos(a) * r, s / 2 + Math.sin(a) * r);
    ctx.rotate(roll() * TAU);
    ctx.fillStyle = shade(0.74 + roll() * 0.26);
    ctx.beginPath();
    ctx.ellipse(0, 0, s * 0.085, s * 0.043, 0, 0, TAU);
    ctx.fill();
    ctx.restore();
  }
}

function needleSpray(ctx, s) {
  const roll = dice('needle');
  ctx.lineCap = 'round';
  for (let i = 0; i < 90; i += 1) {
    const t = i / 90, y = s * (0.06 + t * 0.86), reach = s * (0.05 + t * 0.4);
    const side = i % 2 ? 1 : -1;
    ctx.strokeStyle = shade(0.7 + roll() * 0.3);
    ctx.lineWidth = s * 0.022;
    ctx.beginPath();
    ctx.moveTo(s / 2, y);
    ctx.lineTo(s / 2 + side * reach * (0.7 + roll() * 0.3), y + s * (0.05 + roll() * 0.07));
    ctx.stroke();
  }
}

function blades(ctx, s, { count, lean, top, width, ears }) {
  const roll = dice('blade' + count);
  for (let i = 0; i < count; i += 1) {
    const x = s * (0.12 + 0.76 * roll()), h = s * top * (0.55 + 0.45 * roll()), bend = (roll() - 0.5) * s * lean;
    const g = ctx.createLinearGradient(0, s, 0, s - h);
    g.addColorStop(0, shade(ears ? 0.5 : 0.8)); g.addColorStop(1, shade(0.84 + roll() * 0.16));
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.moveTo(x - s * width, s);
    ctx.quadraticCurveTo(x + bend * 0.3, s - h * 0.6, x + bend, s - h);
    ctx.quadraticCurveTo(x + bend * 0.3 + s * width, s - h * 0.5, x + s * width, s);
    ctx.fill();
    if (ears) {
      ctx.fillStyle = shade(0.86 + roll() * 0.14);
      ctx.beginPath();
      ctx.ellipse(x + bend, s - h, s * 0.02, s * 0.085, bend / s, 0, TAU);
      ctx.fill();
    }
  }
}

const foliageCache = new Map();
/// `bent` keeps a card's own outward normal whichever side is seen.
function foliage(name, draw, size = 256, alphaTest = 0.45) {
  if (!foliageCache.has(name)) {
    const material = new THREE.MeshStandardMaterial({
      map: paint(size, draw), alphaTest, side: THREE.DoubleSide, roughness: 0.9, envMapIntensity: 1.1,
      vertexColors: true,
    });
    material.onBeforeCompile = (shader) => {
      shader.fragmentShader = shader.fragmentShader.replace(
        '#include <normal_fragment_begin>',
        '#include <normal_fragment_begin>\n  normal = normalize( vNormal );',
      );
    };
    material.customProgramCacheKey = () => 'bent';
    foliageCache.set(name, material);
  }
  return foliageCache.get(name);
}
const leaves = () => foliage('leaf', leafSpray);
const needles = () => foliage('needle', needleSpray);
const grassBlades = () => foliage('grass', (c, s) => blades(c, s, { count: 15, lean: 0.55, top: 0.92, width: 0.02 }), 128, 0.4);
const wheat = () => foliage('wheat', (c, s) => blades(c, s, { count: 30, lean: 0.16, top: 0.86, width: 0.007, ears: true }), 256, 0.3);

// MARK: - Shapes

/// Cards over the surface of a few overlapping spheres.
function crown(seed, blobs, cards, size) {
  const roll = dice(seed);
  const position = [], normal = [], uv = [], color = [], index = [];
  const total = blobs.reduce((sum, b) => sum + b.r * b.r, 0);
  let low = Infinity, high = -Infinity;
  for (const b of blobs) { low = Math.min(low, b.y - b.r); high = Math.max(high, b.y + b.r); }
  const out = new THREE.Vector3(), right = new THREE.Vector3(), up = new THREE.Vector3(), at = new THREE.Vector3();
  for (const blob of blobs) {
    const count = Math.round(cards * blob.r * blob.r / total);
    for (let i = 0; i < count; i += 1) {
      const y = 1 - 2 * (i + 0.5) / count, ring = Math.sqrt(1 - y * y), a = i * 2.39996 + roll() * 0.5;
      out.set(Math.cos(a) * ring, y, Math.sin(a) * ring);
      const depth = 0.72 + 0.34 * roll();
      at.copy(out).multiplyScalar(blob.r * depth).add(new THREE.Vector3(blob.x, blob.y, blob.z));
      // Facing out, then knocked about.
      const facing = out.clone().add(new THREE.Vector3(roll() - 0.5, roll() - 0.5, roll() - 0.5).multiplyScalar(1.1)).normalize();
      right.crossVectors(facing, new THREE.Vector3(0, 1, 0.01)).normalize();
      up.crossVectors(right, facing).applyAxisAngle(facing, roll() * TAU);
      right.crossVectors(up, facing);
      const half = size * between(roll, 0.75, 1.2) / 2;
      const start = position.length / 3;
      const soft = out.clone().multiplyScalar(0.85).add(new THREE.Vector3(0, 0.3, 0)).normalize();
      // Dark inside and underneath, light on top: what a real crown does to
      // its own light, and far cheaper than asking the renderer for it.
      const level = (at.y - low) / (high - low);
      const light = (0.72 + 0.42 * level) * (0.66 + 0.4 * (depth - 0.72) / 0.34) * between(roll, 0.88, 1.1);
      for (const [u, w] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) {
        position.push(at.x + (right.x * u + up.x * w) * half, at.y + (right.y * u + up.y * w) * half, at.z + (right.z * u + up.z * w) * half);
        normal.push(soft.x, soft.y, soft.z);
        uv.push((u + 1) / 2, (w + 1) / 2);
        color.push(light, light, light);
      }
      index.push(start, start + 1, start + 2, start, start + 2, start + 3);
    }
  }
  return buffers({ position, normal, uv, color, index });
}

function buffers({ position, normal, uv, color, index }) {
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
  geometry.setAttribute('normal', new THREE.Float32BufferAttribute(normal, 3));
  geometry.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  geometry.setAttribute('color', new THREE.Float32BufferAttribute(color, 3));
  geometry.setIndex(index);
  return geometry;
}

/// Tiers of drooping boughs round a stem.
function conifer(seed, height, spread) {
  const roll = dice(seed);
  const position = [], normal = [], uv = [], color = [], index = [];
  const tiers = 11;
  for (let tier = 0; tier < tiers; tier += 1) {
    const t = tier / (tiers - 1);
    const y = height * (0.12 + 0.84 * t), reach = spread * (1 - t) ** 0.85 + 0.16;
    const boughs = Math.round(5 + 9 * (1 - t));
    for (let i = 0; i < boughs; i += 1) {
      const a = (i + roll() * 0.6) / boughs * TAU + tier * 0.7, length = reach * between(roll, 0.85, 1.12);
      const c = Math.cos(a), s = Math.sin(a), half = length * 0.42, drop = length * 0.42;
      const start = position.length / 3;
      const light = (0.75 + 0.45 * t) * between(roll, 0.85, 1.12);
      for (const [side, along] of [[-1, 1], [1, 1], [1, 0], [-1, 0]]) {
        position.push(c * length * along - s * half * side, y - drop * along, s * length * along + c * half * side);
        normal.push(c * 0.72, 0.62, s * 0.72);
        uv.push((side + 1) / 2, 1 - along);
        const l = light * (along ? 1.08 : 0.5);
        color.push(l, l, l);
      }
      index.push(start, start + 1, start + 2, start, start + 2, start + 3);
    }
  }
  return buffers({ position, normal, uv, color, index });
}

/// Upright cards crossed at the middle: grass, wheat, anything rooted.
function clump(width, height, planes, foot = 0.55) {
  const position = [], normal = [], uv = [], color = [], index = [];
  for (let i = 0; i < planes; i += 1) {
    const a = i / planes * Math.PI, c = Math.cos(a) * width / 2, s = Math.sin(a) * width / 2;
    const start = position.length / 3;
    for (const [u, w] of [[-1, 0], [1, 0], [1, 1], [-1, 1]]) {
      position.push(c * u, height * w, s * u);
      normal.push(0, 1, 0);
      uv.push((u + 1) / 2, w);
      const l = foot + (1 - foot) * w;
      color.push(l, l, l);
    }
    index.push(start, start + 1, start + 2, start, start + 2, start + 3);
  }
  return buffers({ position, normal, uv, color, index });
}

function trunk(height, radius, splits) {
  const g = new THREE.CylinderGeometry(radius * 0.55, radius, height, 7, 3);
  g.translate(0, height / 2, 0);
  if (!splits) return g;
  const parts = [g];
  for (let i = 0; i < splits; i += 1) {
    const branch = new THREE.CylinderGeometry(radius * 0.18, radius * 0.45, height * 0.6, 5);
    branch.translate(0, height * 0.3, 0);
    branch.rotateZ(0.6);
    branch.rotateY(i / splits * TAU + 0.4);
    branch.translate(0, height * 0.72, 0);
    parts.push(branch);
  }
  return merge(parts);
}

export function merge(parts) {
  const flat = parts.map((p) => (p.index ? p.toNonIndexed() : p));
  const geometry = new THREE.BufferGeometry();
  for (const [name, size] of [['position', 3], ['normal', 3], ['uv', 2]]) {
    const all = flat.flatMap((p) => Array.from(p.attributes[name].array));
    geometry.setAttribute(name, new THREE.Float32BufferAttribute(all, size));
  }
  return geometry;
}

const bark = () => surface('timber', 0x8a6f55, { turn: true });

// MARK: - Species

const cache = new Map();
const once = (key, make) => { if (!cache.has(key)) cache.set(key, make()); return cache.get(key); };

/// Everything about a species that does not depend on where it stands. Sizes
/// are for one metre of height, so a place's scale is the plant's height.
const SPECIES = {
  fruit: {
    variants: 3,
    trunk: () => trunk(0.4, 0.035, 3),
    crown: (i) => crown('fruit' + i, [{ x: 0, y: 0.64, z: 0, r: 0.31 }, { x: 0.13, y: 0.55, z: 0.1, r: 0.22 }, { x: -0.14, y: 0.57, z: -0.06, r: 0.22 }], 330, 0.17),
    colors: [0x8db254, 0x82aa50, 0x9aba5c],
  },
  broadleaf: {
    variants: 3,
    trunk: () => trunk(0.45, 0.032, 3),
    crown: (i) => crown('broad' + i, [
      { x: 0, y: 0.66, z: 0, r: 0.27 }, { x: 0.17, y: 0.56, z: 0.06, r: 0.2 }, { x: -0.15, y: 0.58, z: 0.1, r: 0.2 },
      { x: 0.02, y: 0.55, z: -0.18, r: 0.19 }, { x: 0.05, y: 0.83, z: 0.03, r: 0.17 }], 420, 0.14),
    colors: [0x6f9a48, 0x7ca54b, 0x8cae50, 0x98b156],
  },
  birch: {
    variants: 2,
    trunk: () => trunk(0.62, 0.018, 2),
    crown: (i) => crown('birch' + i, [{ x: 0, y: 0.72, z: 0, r: 0.2 }, { x: 0.04, y: 0.5, z: 0.03, r: 0.17 }, { x: -0.03, y: 0.88, z: 0, r: 0.12 }], 260, 0.12),
    colors: [0x9db558, 0xa9bc5c, 0x93ad54],
    bark: () => plain(0xe6e2d8, { rough: 0.8 }),
  },
  conifer: {
    variants: 2,
    trunk: () => trunk(0.5, 0.025, 0),
    crown: (i) => conifer('fir' + i, 1, 0.27),
    colors: [0x55835a, 0x5f8d5c, 0x588861],
    leaf: needles,
  },
  bush: {
    variants: 2,
    crown: (i) => crown('bush' + i, [{ x: 0, y: 0.5, z: 0, r: 0.46 }, { x: 0.3, y: 0.4, z: 0.12, r: 0.33 }, { x: -0.28, y: 0.4, z: -0.1, r: 0.33 }], 90, 0.42),
    colors: [0x6f9a45, 0x79a24b, 0x648f42],
  },
  climber: {
    variants: 2,
    crown: (i) => crown('climber' + i, [{ x: 0, y: 0.5, z: 0, r: 0.4 }, { x: 0.12, y: 0.3, z: 0.08, r: 0.28 }, { x: -0.1, y: 0.7, z: -0.06, r: 0.28 }], 120, 0.2),
    colors: [0x5f8f40, 0x6b9a46, 0x578539],
  },
  leafy: {
    variants: 2,
    crown: (i) => crown('leafy' + i, [{ x: 0, y: 0.42, z: 0, r: 0.42 }], 22, 0.62),
    colors: [0x86b14c, 0x79a848, 0x93ba58],
  },
};

/// A metre of clipped hedge: leaves on the faces of a box with its shoulders
/// taken off, dark at the foot where the light does not get.
function clipped(seed) {
  const roll = dice(seed);
  const position = [], normal = [], uv = [], color = [], index = [];
  const wide = 0.36, tall = 1.42;
  const facing = new THREE.Vector3(), right = new THREE.Vector3(), up = new THREE.Vector3(), soft = new THREE.Vector3();
  const leaf = (x, y, z, nx, ny, nz) => {
    facing.set(nx + (roll() - 0.5) * 0.9, ny + (roll() - 0.5) * 0.9, nz + (roll() - 0.5) * 0.9).normalize();
    right.crossVectors(facing, new THREE.Vector3(0.01, 1, 0.02)).normalize();
    up.crossVectors(right, facing).applyAxisAngle(facing, roll() * TAU);
    right.crossVectors(up, facing);
    soft.set(nx, ny + 0.25, nz).normalize();
    const half = between(roll, 0.12, 0.17), light = (0.62 + 0.42 * clamp01(y / tall)) * between(roll, 0.82, 1.12), start = position.length / 3;
    for (const [u, w] of [[-1, -1], [1, -1], [1, 1], [-1, 1]]) {
      position.push(x + (right.x * u + up.x * w) * half, y + (right.y * u + up.y * w) * half, z + (right.z * u + up.z * w) * half);
      normal.push(soft.x, soft.y, soft.z); uv.push((u + 1) / 2, (w + 1) / 2); color.push(light, light, light);
    }
    index.push(start, start + 1, start + 2, start, start + 2, start + 3);
  };
  const jitter = (n, count) => (n + roll()) / count;
  for (const side of [-1, 1]) for (let row = 0; row < 9; row += 1) for (let n = 0; n < 7; n += 1) {
    const y = 0.06 + (tall - 0.1) * jitter(row, 9), lean = Math.max(0, y - tall + 0.14) * 0.7;
    leaf(-0.52 + 1.04 * jitter(n, 7), y, side * (wide - lean + (roll() - 0.5) * 0.05), 0, 0.1, side);
  }
  for (let row = 0; row < 5; row += 1) for (let n = 0; n < 8; n += 1) leaf(-0.52 + 1.04 * jitter(n, 8), tall + (roll() - 0.5) * 0.05, (jitter(row, 5) - 0.5) * wide * 1.9, 0, 1, 0);
  // The ends show only at a gate; everywhere else the next metre covers them.
  for (const side of [-1, 1]) for (let row = 0; row < 7; row += 1) for (let n = 0; n < 3; n += 1) leaf(side * 0.5, 0.06 + (tall - 0.1) * jitter(row, 7), (jitter(n, 3) - 0.5) * wide * 1.9, side, 0.1, 0);
  return buffers({ position, normal, uv, color, index });
}
const clamp01 = (t) => Math.min(1, Math.max(0, t));

/// A clipped hedge, a metre at each of `places`.
export function hedge(places) {
  const group = new THREE.Group(), roll = dice('hedge' + places.length);
  const greens = [0x5f8a3c, 0x68933f, 0x577f38, 0x6f9945];
  for (let i = 0; i < 3; i += 1) {
    const own = places.filter((_, n) => n % 3 === i).map((p) => ({ ...p, color: pick(roll, greens) }));
    if (own.length) group.add(copies(once('hedge' + i, () => clipped('hedge' + i)), ducking(leaves()), own));
  }
  return group;
}

/// Plants of one kind at `places` ({ x, y, z, height, color? }), as a group.
export function plants(kind, places, options) {
  const spec = SPECIES[kind];
  const group = new THREE.Group();
  if (!places.length) return group;
  const roll = dice(kind + places.length);
  const sorted = Array.from({ length: spec.variants }, () => []);
  const stems = [];
  for (const place of places) {
    const ry = roll() * TAU, s = place.height;
    const sway = between(roll, 0.92, 1.1);
    sorted[Math.floor(roll() * spec.variants)].push({
      x: place.x, y: place.y ?? 0, z: place.z, ry, s: s * sway, sy: s, color: place.color ?? pick(roll, spec.colors),
    });
    stems.push({ x: place.x, y: place.y ?? 0, z: place.z, ry, s });
  }
  sorted.forEach((list, i) => {
    if (list.length) group.add(copies(once(kind + i, () => spec.crown(i)), ducking((spec.leaf ?? leaves)()), list, options));
  });
  if (spec.trunk) group.add(copies(once(kind + 'trunk', spec.trunk), ducking((spec.bark ?? bark)()), stems, options));
  return group;
}

export const tufts = (places, options) =>
  copies(once('tuft', () => clump(0.42, 0.26, 3, 0.82)), grassBlades(), places, options);
export const wheatClumps = (places, options) =>
  copies(once('wheat', () => clump(0.75, 0.95, 3)), wheat(), places, options);

const dotGeometry = () => once('dot', () => new THREE.SphereGeometry(1, 8, 6));
/// Fruit, flowers, anything read as a spot of colour.
export const dots = (places, material = plain(0xffffff, { rough: 0.45 })) =>
  copies(dotGeometry(), material, places, { cast: false });

export const rocks = (places) => copies(once('rock', () => {
  const g = new THREE.IcosahedronGeometry(1, 1);
  const roll = dice('rock'), p = g.attributes.position, moved = new Map();
  for (let i = 0; i < p.count; i += 1) {
    const key = [p.getX(i), p.getY(i), p.getZ(i)].map((n) => n.toFixed(3)).join();
    if (!moved.has(key)) moved.set(key, between(roll, 0.72, 1.12));
    const k = moved.get(key);
    p.setXYZ(i, p.getX(i) * k, p.getY(i) * k * 0.62, p.getZ(i) * k);
  }
  g.computeVertexNormals();
  return g;
}), surface('rock', 0xb9b4a8), places);
