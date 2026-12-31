// The parts everything else is built from: surfaces, and a builder that
// assembles solid shapes out of them at real size.
//
// Texture coordinates are always metres. A plank is a plank's width on a barn
// and on a hen house alike, because no builder is ever asked how many times a
// texture should repeat — it says how long the wall is.

import * as THREE from 'three';
import images from './textures.js';
import { forFairWeather, snowy } from './seasons.js';

const loader = new THREE.TextureLoader();
const base = new Map();
let pending = 0;
let onReady = () => {};
export function whenTexturesReady(callback) {
  onReady = callback;
  if (pending === 0) callback();
}

function image(name, srgb) {
  if (!base.has(name)) {
    pending += 1;
    const done = () => { pending -= 1; if (pending === 0) onReady(); };
    const texture = loader.load(images[name], done, undefined, done);
    texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
    texture.anisotropy = 8;
    texture.colorSpace = srgb ? THREE.SRGBColorSpace : THREE.NoColorSpace;
    base.set(name, texture);
  }
  return base.get(name);
}

export const texture = (name) => image(name, true);
export const normalTexture = (name) => image(name + '_n', false);
// All of them before the first plan, which would otherwise open on black paths.
for (const name of Object.keys(images)) image(name, !name.endsWith('_n'));

// How many metres one tile of each texture covers.
const TILE = {
  grass: 4.5, gravel: 2.2, soil: 3, cobble: 2.4, asphalt: 5, patio: 2.6, plaster: 2.5,
  siding: 1.9, roof: 2.6, metal: 2.4, planks: 1.8, timber: 1.6, stone: 2.2, brick: 1.3,
  concrete: 3, tile: 1.6, rock: 2,
};
export const tileOf = (name) => TILE[name];

const surfaces = new Map();

let sheltered = false, fair = false;
/// Whatever `draw` uses stays dry: under a roof, or alive and warm.
export function indoors(draw) { const was = sheltered; sheltered = true; try { return draw(); } finally { sheltered = was; } }
/// And this is put away when it turns cold.
export function summerOnly(draw) { const was = fair; fair = true; try { return draw(); } finally { fair = was; } }
function weathered(material) {
  if (!sheltered && !material.transparent) snowy(material);
  return fair ? forFairWeather(material) : material;
}

/// A textured surface in a colour. Same arguments, same material — which is
/// what lets a building's hundred boxes end up as half a dozen draw calls.
export function surface(name, color = 0xffffff, options = {}) {
  const key = JSON.stringify([name, color, options, sheltered, fair]);
  if (surfaces.has(key)) return surfaces.get(key);
  const { rough = 0.85, metal = 0, bump = 1, env = 1, turn = false } = options;
  const make = (source) => {
    const copy = source.clone();
    copy.repeat.setScalar(1 / TILE[name]);
    if (turn) copy.rotation = Math.PI / 2;
    copy.needsUpdate = true;
    return copy;
  };
  const material = weathered(new THREE.MeshStandardMaterial({
    color, roughness: rough, metalness: metal, envMapIntensity: env,
    normalScale: new THREE.Vector2(bump, bump),
  }));
  // A clone of an image that has not arrived yet would be an empty texture.
  const attach = () => {
    material.map = make(texture(name));
    material.normalMap = make(normalTexture(name));
    material.needsUpdate = true;
  };
  texture(name); normalTexture(name);
  if (pending === 0) attach(); else waiting.push(attach);
  surfaces.set(key, material);
  return material;
}
const waiting = [];
export function attachWaiting() { waiting.splice(0).forEach((attach) => attach()); }

/// Several painted maps of the same ground as one texture. A Mac's graphics
/// card takes sixteen textures at a time and refuses the whole material at the
/// seventeenth.
export function layered(paintings, size) {
  const data = new Uint8Array(size * size * 4 * paintings.length);
  paintings.forEach((painting, i) => data.set(painting, i * size * size * 4));
  const t = new THREE.DataArrayTexture(data, size, size, paintings.length);
  t.wrapS = t.wrapT = THREE.ClampToEdgeWrapping;
  t.magFilter = THREE.LinearFilter; t.minFilter = THREE.LinearMipmapLinearFilter;
  t.generateMipmaps = true; t.anisotropy = 4; t.needsUpdate = true;
  return t;
}

const plains = new Map();
/// An untextured surface: paint, metal, glass.
export function plain(color, options = {}) {
  const key = JSON.stringify([color, options, sheltered, fair]);
  if (!plains.has(key)) {
    const { rough = 0.6, metal = 0, ...rest } = options;
    plains.set(key, weathered(new THREE.MeshStandardMaterial({ color, roughness: rough, metalness: metal, ...rest })));
  }
  return plains.get(key);
}

export const glass = () => indoors(() => plain(0x35505f, { rough: 0.06, metal: 0.35, envMapIntensity: 1.7 }));
let panes = null;
let isHome = false;
/// Everything `draw` puts up is lived in.
export function livedIn(draw) { isHome = true; try { return draw(); } finally { isHome = false; } }
/// A pane of a window: with somebody at home behind it, it lights up as the
/// sun goes.
export function pane() {
  if (!isHome) return glass();
  if (!panes) panes = new THREE.MeshStandardMaterial({ color: 0x35505f, roughness: 0.06, metalness: 0.35, envMapIntensity: 1.7, emissive: 0xffa94e, emissiveIntensity: dark * 1.5 });
  return panes;
}
let dark = 0;
export function lightUp(value) { dark = value; if (panes) panes.emissiveIntensity = dark * 1.5; }
export const clearGlass = () => plain(0xd9f0ee, {
  rough: 0.05, metal: 0, transparent: true, opacity: 0.24, depthWrite: false, side: THREE.DoubleSide, envMapIntensity: 2,
});
export const white = () => plain(0xf4f1ea, { rough: 0.55 });

// MARK: - Building

const v = (x, y, z) => new THREE.Vector3(x, y, z);

/// Collects shapes and hands back one mesh per material.
export class Build {
  constructor() {
    this.parts = new Map();
    this.matrix = new THREE.Matrix4();
  }

  bucket(material) {
    if (!this.parts.has(material)) this.parts.set(material, { position: [], normal: [], uv: [] });
    return this.parts.get(material);
  }

  /// Runs `draw` with everything in it moved, and turned about the vertical.
  at(x, y, z, turn, draw) {
    const saved = this.matrix.clone();
    this.matrix.multiply(new THREE.Matrix4().makeTranslation(x, y, z));
    if (turn) this.matrix.multiply(new THREE.Matrix4().makeRotationY(turn));
    draw(this);
    this.matrix.copy(saved);
    return this;
  }

  /// The same, about any axis.
  tilt(x, y, z, rx, ry, rz, draw) {
    const saved = this.matrix.clone();
    this.matrix.multiply(new THREE.Matrix4().makeTranslation(x, y, z));
    this.matrix.multiply(new THREE.Matrix4().makeRotationFromEuler(new THREE.Euler(rx, ry, rz)));
    draw(this);
    this.matrix.copy(saved);
    return this;
  }

  /// A flat polygon, wound anticlockwise from the side it is seen from.
  /// Texture runs along the first edge.
  face(material, points) {
    const world = points.map((p) => p.clone().applyMatrix4(this.matrix));
    const along = points[1].clone().sub(points[0]).normalize();
    const normal = new THREE.Vector3();
    for (let i = 1; i + 1 < points.length && normal.lengthSq() < 1e-12; i += 1) {
      normal.crossVectors(points[i].clone().sub(points[0]), points[i + 1].clone().sub(points[0]));
    }
    normal.normalize();
    const up = new THREE.Vector3().crossVectors(normal, along);
    const facing = normal.clone().transformDirection(this.matrix);
    const uv = points.map((p) => {
      const d = p.clone().sub(points[0]);
      return [d.dot(along), d.dot(up)];
    });
    const into = this.bucket(material);
    for (let i = 1; i + 1 < points.length; i += 1) {
      for (const k of [0, i, i + 1]) {
        into.position.push(world[k].x, world[k].y, world[k].z);
        into.normal.push(facing.x, facing.y, facing.z);
        into.uv.push(uv[k][0], uv[k][1]);
      }
    }
    return this;
  }

  /// A box standing on `y`, centred on x and z.
  box(material, w, h, d, x = 0, y = 0, z = 0) {
    const x0 = x - w / 2, x1 = x + w / 2, y1 = y + h, z0 = z - d / 2, z1 = z + d / 2;
    this.face(material, [v(x0, y, z1), v(x1, y, z1), v(x1, y1, z1), v(x0, y1, z1)]);
    this.face(material, [v(x1, y, z0), v(x0, y, z0), v(x0, y1, z0), v(x1, y1, z0)]);
    this.face(material, [v(x1, y, z1), v(x1, y, z0), v(x1, y1, z0), v(x1, y1, z1)]);
    this.face(material, [v(x0, y, z0), v(x0, y, z1), v(x0, y1, z1), v(x0, y1, z0)]);
    this.face(material, [v(x0, y1, z1), v(x1, y1, z1), v(x1, y1, z0), v(x0, y1, z0)]);
    this.face(material, [v(x0, y, z0), v(x1, y, z0), v(x1, y, z1), v(x0, y, z1)]);
    return this;
  }

  /// A straight stick between two points: posts, rails, rafters, braces.
  bar(material, from, to, w, d = w) {
    const a = v(...from), b = v(...to);
    const length = a.distanceTo(b);
    if (length < 1e-6) return this;
    const saved = this.matrix.clone();
    const turn = new THREE.Quaternion().setFromUnitVectors(v(0, 1, 0), b.clone().sub(a).normalize());
    this.matrix.multiply(new THREE.Matrix4().compose(a, turn, v(1, 1, 1)));
    this.box(material, w, length, d);
    this.matrix.copy(saved);
    return this;
  }

  /// A side view pushed along z: `profile` is [x, y] pairs, anticlockwise,
  /// convex, and the solid runs from z0 to z1.
  extrude(material, profile, z0, z1, caps = material) {
    const n = profile.length;
    for (let i = 0; i < n; i += 1) {
      const [ax, ay] = profile[i], [bx, by] = profile[(i + 1) % n];
      this.face(material, [v(ax, ay, z1), v(ax, ay, z0), v(bx, by, z0), v(bx, by, z1)]);
    }
    if (caps) {
      this.face(caps, profile.map(([x, y]) => v(x, y, z1)));
      this.face(caps, [...profile].reverse().map(([x, y]) => v(x, y, z0)));
    }
    return this;
  }

  /// Any three.js geometry, in place.
  add(material, geometry, x = 0, y = 0, z = 0, scale = null, metres = 1) {
    const source = geometry.index ? geometry.toNonIndexed() : geometry;
    const local = new THREE.Matrix4().makeTranslation(x, y, z);
    if (scale) local.scale(v(...scale));
    const matrix = this.matrix.clone().multiply(local);
    const normals = new THREE.Matrix3().getNormalMatrix(matrix);
    const into = this.bucket(material);
    const p = v(0, 0, 0);
    const { position, normal, uv } = source.attributes;
    for (let i = 0; i < position.count; i += 1) {
      p.fromBufferAttribute(position, i).applyMatrix4(matrix);
      into.position.push(p.x, p.y, p.z);
      p.fromBufferAttribute(normal, i).applyMatrix3(normals).normalize();
      into.normal.push(p.x, p.y, p.z);
      into.uv.push(uv ? uv.getX(i) * metres : 0, uv ? uv.getY(i) * metres : 0);
    }
    return this;
  }

  tube(material, top, bottom, h, x = 0, y = 0, z = 0, sides = 20, open = false) {
    const circumference = 2 * Math.PI * Math.max(top, bottom);
    return this.add(material, new THREE.CylinderGeometry(top, bottom, h, sides, 1, open), x, y + h / 2, z, null, Math.max(circumference, h));
  }

  ball(material, r, x, y, z, scale = [1, 1, 1], detail = 12) {
    return this.add(material, new THREE.SphereGeometry(r, detail, Math.max(6, detail * 0.7 | 0)), x, y, z, scale);
  }

  finish({ cast = true, receive = true } = {}) {
    const group = new THREE.Group();
    for (const [material, part] of this.parts) {
      const geometry = new THREE.BufferGeometry();
      geometry.setAttribute('position', new THREE.Float32BufferAttribute(part.position, 3));
      geometry.setAttribute('normal', new THREE.Float32BufferAttribute(part.normal, 3));
      geometry.setAttribute('uv', new THREE.Float32BufferAttribute(part.uv, 2));
      const mesh = new THREE.Mesh(geometry, material);
      mesh.castShadow = cast && !material.transparent;
      mesh.receiveShadow = receive;
      group.add(mesh);
    }
    return group;
  }
}

/// Deterministic scatter: the same plan always grows the same garden.
export function dice(seed) {
  let h = 2166136261;
  for (const c of String(seed)) h = Math.imul(h ^ c.charCodeAt(0), 16777619);
  return () => {
    h = Math.imul(h ^ (h >>> 15), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    h ^= h >>> 16;
    return (h >>> 0) / 4294967296;
  };
}
export const between = (roll, low, high) => low + (high - low) * roll();
export const pick = (roll, list) => list[Math.floor(roll() * list.length) % list.length];

/// Many copies of one mesh, with their own place and tint.
export function copies(geometry, material, places, { cast = true, receive = true } = {}) {
  const mesh = new THREE.InstancedMesh(geometry, material, Math.max(1, places.length));
  mesh.count = places.length;
  const matrix = new THREE.Matrix4(), turn = new THREE.Quaternion(), euler = new THREE.Euler();
  const colour = new THREE.Color();
  places.forEach((place, i) => {
    const { x, y = 0, z, ry = 0, rx = 0, rz = 0, s = 1, sy = s, color } = place;
    turn.setFromEuler(euler.set(rx, ry, rz));
    mesh.setMatrixAt(i, matrix.compose(v(x, y, z), turn, v(s, sy, s)));
    if (color !== undefined) mesh.setColorAt(i, colour.set(color));
  });
  mesh.castShadow = cast;
  mesh.receiveShadow = receive;
  // Leaves that have fallen throw no shadow.
  if (material.userData.shadow) mesh.customDepthMaterial = material.userData.shadow;
  mesh.computeBoundingSphere();
  return mesh;
}
