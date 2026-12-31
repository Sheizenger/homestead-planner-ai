// The real country round a real plot, off the open map: its hills, roads,
// rivers, woods, fields and the houses next door, in the same materials as
// everything else. The neighbours are kept plain so the plot stays the
// subject of the picture.

import * as THREE from 'three';
import { between, copies, dice, layered, pick, plain } from './kit.js';
import { ducking, merge, plants } from './plants.js';
import { snowy, turning } from './seasons.js';

const clamp = (t, a = 0, b = 1) => Math.min(b, Math.max(a, t));

/// Everything about the ground out there on two square pictures of it, and how
/// far every point is from water.
export class Region {
  constructor(around, boundary, center) {
    this.around = around; this.reach = around.reach; this.boundary = boundary;
    this.x0 = center[0] - this.reach; this.z0 = center[1] - this.reach; this.span = this.reach * 2;
    this.measureWater();
    this.paint();
  }

  // Heights ------------------------------------------------------------------

  ground(x, z) {
    const t = this.around.terrain;
    if (!t) return 0;
    const n = t.columns, rows = t.heights.length / n;
    const u = clamp((x - t.x) / t.step, 0, n - 1), v = clamp((z - t.y) / t.step, 0, rows - 1);
    const i = Math.min(n - 2, Math.floor(u)), j = Math.min(rows - 2, Math.floor(v)), a = u - i, b = v - j, h = t.heights;
    return (h[j * n + i] * (1 - a) + h[j * n + i + 1] * a) * (1 - b) + (h[(j + 1) * n + i] * (1 - a) + h[(j + 1) * n + i + 1] * a) * b;
  }

  // Water --------------------------------------------------------------------

  /// Fills a grid with how far each cell is from the nearest shore, less than
  /// nothing on land, and the level of the water that is nearest.
  measureWater() {
    const { water, streams } = this.around, rivers = streams.filter((s) => s.kind === 'river');
    this.hasWater = water.length > 0 || rivers.length > 0;
    if (!this.hasWater) return;
    const n = this.cells = 512, cell = this.cell = this.span / n;
    const canvas = document.createElement('canvas'); canvas.width = canvas.height = n;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    const level = new Float32Array(n * n).fill(NaN);
    const stamp = (draw, levelAt) => {
      ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.fillStyle = '#000'; ctx.fillRect(0, 0, n, n);
      ctx.setTransform(1 / cell, 0, 0, 1 / cell, -this.x0 / cell, -this.z0 / cell);
      ctx.fillStyle = ctx.strokeStyle = '#fff'; ctx.lineJoin = ctx.lineCap = 'round';
      draw();
      const { data } = ctx.getImageData(0, 0, n, n);
      for (let i = 0; i < n * n; i += 1) if (data[i * 4] > 127) level[i] = levelAt(this.x0 + (i % n + 0.5) * cell, this.z0 + (Math.floor(i / n) + 0.5) * cell);
    };
    const trace = (points, close) => { ctx.beginPath(); points.forEach((p, i) => (i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y))); if (close) ctx.closePath(); };
    for (const river of rivers) {
      // Level across, falling along: every cell takes the height of the middle.
      stamp(() => { trace(river.points); ctx.lineWidth = Math.max(river.width, cell * 2); ctx.stroke(); }, (x, z) => {
        let best = Infinity, h = 0;
        for (let i = 0; i + 1 < river.points.length; i += 1) {
          const a = river.points[i], b = river.points[i + 1], dx = b.x - a.x, dz = b.y - a.y, l = dx * dx + dz * dz || 1;
          const t = clamp(((x - a.x) * dx + (z - a.y) * dz) / l), px = a.x + dx * t, pz = a.y + dz * t, d = Math.hypot(x - px, z - pz);
          if (d < best) { best = d; h = this.ground(px, pz); }
        }
        return h - 0.5;
      });
    }
    for (const lake of water) {
      const shore = lake.points.map((p) => this.ground(p.x, p.y)).sort((a, b) => a - b);
      const flat = shore[Math.floor(shore.length * 0.85)] - shore[0] < 3, still = shore[Math.floor(shore.length * 0.3)] - 0.5;
      stamp(() => { trace(lake.points, true); ctx.fill(); }, (x, z) => (flat ? still : this.ground(x, z) - 0.5));
    }
    // Two sweeps each way of nearest-neighbour passing: near enough to exact.
    const nearest = (seed) => {
      const from = new Int32Array(n * n).fill(-1);
      for (let i = 0; i < n * n; i += 1) if (seed(i)) from[i] = i;
      const away = (i, s) => (s < 0 ? Infinity : ((i % n) - (s % n)) ** 2 + (Math.floor(i / n) - Math.floor(s / n)) ** 2);
      const pass = (order, near) => { for (const i of order()) { let best = away(i, from[i]); const x = i % n; for (const [dx, dz] of near) { const j = i + dx + dz * n; if (x + dx < 0 || x + dx >= n || j < 0 || j >= n * n) continue; const d = away(i, from[j]); if (d < best) { best = d; from[i] = from[j]; } } } };
      const forth = function* () { for (let i = 0; i < n * n; i += 1) yield i; }, back = function* () { for (let i = n * n - 1; i >= 0; i -= 1) yield i; };
      for (let k = 0; k < 2; k += 1) { pass(forth, [[-1, 0], [0, -1], [-1, -1], [1, -1]]); pass(back, [[1, 0], [0, 1], [1, 1], [-1, 1]]); }
      return [from, (i) => Math.sqrt(away(i, from[i]))];
    };
    const wet = (i) => !Number.isNaN(level[i]);
    const [toWater, dry] = nearest(wet), [, deep] = nearest((i) => !wet(i));
    this.shore = new Float32Array(n * n); this.level = new Float32Array(n * n);
    for (let i = 0; i < n * n; i += 1) {
      this.shore[i] = clamp(wet(i) ? (deep(i) - 0.5) * cell : (0.5 - dry(i)) * cell, -60, 60);
      this.level[i] = toWater[i] >= 0 ? level[toWater[i]] : 0;
    }
  }

  sample(grid, x, z) {
    const n = this.cells, u = clamp((x - this.x0) / this.cell - 0.5, 0, n - 1.001), v = clamp((z - this.z0) / this.cell - 0.5, 0, n - 1.001);
    const i = Math.floor(u), j = Math.floor(v), a = u - i, b = v - j, k = j * n + i;
    return (grid[k] * (1 - a) + grid[k + 1] * a) * (1 - b) + (grid[k + n] * (1 - a) + grid[k + n + 1] * a) * b;
  }
  depth(x, z) { return this.hasWater ? this.sample(this.shore, x, z) : -Infinity; }
  waterLevel(x, z) { return this.sample(this.level, x, z); }

  // Cover --------------------------------------------------------------------

  paint() {
    const n = this.pixels = 2048, k = n / this.span;
    const layer = () => {
      const canvas = document.createElement('canvas'); canvas.width = canvas.height = n;
      const ctx = canvas.getContext('2d', { willReadFrequently: true });
      ctx.fillStyle = '#000'; ctx.fillRect(0, 0, n, n);
      ctx.setTransform(k, 0, 0, k, -this.x0 * k, -this.z0 * k);
      ctx.globalCompositeOperation = 'lighten'; ctx.lineJoin = ctx.lineCap = 'round';
      return [canvas, ctx];
    };
    const [, a] = layer();   // red asphalt, green bare earth, blue little streams
    const [, b] = layer();   // red under trees, green ploughland, blue sand
    const trace = (ctx, points, close) => { ctx.beginPath(); points.forEach((p, i) => (i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y))); if (close) ctx.closePath(); };
    const roll = dice('fields');
    this.fields = [];
    for (const area of this.around.cover) {
      const colour = { wood: '#c00', conifer: '#f00', broadleaf: '#c00', scrub: '#600', field: `rgb(0,${Math.round(between(roll, 90, 255))},0)`, orchard: '#300', sand: '#00f' }[area.kind];
      if (!colour) continue;
      trace(b, area.points, true); b.fillStyle = colour; b.fill();
    }
    for (const house of this.around.buildings) { trace(a, house.points, true); a.strokeStyle = '#050'; a.lineWidth = 3; a.stroke(); }
    for (const s of this.around.streams) if (s.kind !== 'river') { trace(a, s.points); a.strokeStyle = '#00f'; a.lineWidth = Math.max(1.6, s.width); a.stroke(); }
    for (const road of this.around.roads) {
      const earth = road.kind === 'track' || road.kind === 'path';
      trace(a, road.points); a.strokeStyle = road.kind === 'rail' ? '#0a0' : earth ? '#0f0' : '#f00'; a.lineWidth = Math.max(1.5, road.width); a.stroke();
    }
    if (this.drive) { trace(a, this.drive); a.strokeStyle = '#0f0'; a.lineWidth = 3.2; a.stroke(); }
    this.dataA = a.getImageData(0, 0, n, n).data; this.dataB = b.getImageData(0, 0, n, n).data;
    this.maps?.dispose();
    this.maps = layered([this.dataA, this.dataB], n);
  }

  /// The way out to the road goes on past what is painted close up.
  setDrive(points) {
    const key = JSON.stringify(points ?? null);
    if (key === this.driveKey) return;
    this.driveKey = key; this.drive = points;
    this.paint();
  }

  /// [asphalt, earth, stream, trees, ploughland, sand] at a point, 0 to 255.
  cover(x, z) {
    const k = this.pixels / this.span, px = Math.floor((x - this.x0) * k), pz = Math.floor((z - this.z0) * k);
    if (px < 0 || pz < 0 || px >= this.pixels || pz >= this.pixels) return [0, 0, 0, 0, 0, 0];
    const i = (pz * this.pixels + px) * 4, { dataA: a, dataB: b } = this;
    return [a[i], a[i + 1], a[i + 2], b[i], b[i + 1], b[i + 2]];
  }
}

// MARK: - What stands on it

const WALLS = [0xe9e2d2, 0xd9cdb4, 0xc9b79a, 0xb8a184, 0xdfe0da, 0xcdbfae], ROOFS = [0x7c4a3c, 0x5b5a5e, 0x6b4a3a, 0x4f5b57, 0x8a5a45, 0x70706c];

function turned(points) {
  // The box with the least area that is square to one of the sides.
  let best = null;
  points.forEach((p, i) => {
    const q = points[(i + 1) % points.length], l = Math.hypot(q.x - p.x, q.y - p.y);
    if (l < 0.5) return;
    const c = (q.x - p.x) / l, s = (q.y - p.y) / l;
    const us = points.map((r) => r.x * c + r.y * s), vs = points.map((r) => -r.x * s + r.y * c);
    const u0 = Math.min(...us), u1 = Math.max(...us), v0 = Math.min(...vs), v1 = Math.max(...vs), area = (u1 - u0) * (v1 - v0);
    if (!best || area < best.area) best = { area, c, s, u0, u1, v0, v1 };
  });
  return best;
}

/// Every house next door in one mesh: walls, and a pitched roof on whatever is
/// near enough a rectangle to have one.
function houses(buildings, height) {
  const position = [], colour = [], roll = dice('next door' + buildings.length), tint = new THREE.Color();
  const face = (hex, shade, ...points) => {
    tint.set(hex).multiplyScalar(shade);
    for (let i = 1; i + 1 < points.length; i += 1) for (const p of [points[0], points[i], points[i + 1]]) { position.push(...p); colour.push(tint.r, tint.g, tint.b); }
  };
  for (const b of buildings) {
    let points = b.points;
    const area = points.reduce((s, p, i) => { const q = points[(i + 1) % points.length]; return s + p.x * q.y - q.x * p.y; }, 0) / 2;
    if (Math.abs(area) < 6) continue;
    if (area < 0) points = [...points].reverse();
    const wall = pick(roll, WALLS), roof = pick(roll, ROOFS);
    const feet = points.map((p) => height(p.x, p.y)), low = Math.min(...feet) - 0.4, base = Math.max(...feet);
    const box = turned(points), pitched = box && Math.abs(area) > box.area * 0.8 && Math.abs(area) < 420 && b.height < 11;
    const eaves = base + (pitched ? Math.max(2.3, b.height * 0.6) : b.height);
    points.forEach((p, i) => { const q = points[(i + 1) % points.length]; face(wall, 1, [p.x, low, p.y], [p.x, eaves, p.y], [q.x, eaves, q.y], [q.x, low, q.y]); });
    if (!pitched) {
      const shape = points.map((p) => new THREE.Vector2(p.x, p.y));
      for (const [i, j, k] of THREE.ShapeUtils.triangulateShape(shape, [])) face(roof, 1.1, ...[i, k, j].map((m) => [points[m].x, eaves, points[m].y]));
      continue;
    }
    let { u0, u1, v0, v1 } = box;
    const { c, s } = box, swap = v1 - v0 > u1 - u0, over = 0.45;
    const at = (u, v, y) => { const [m, n] = swap ? [v, u] : [u, v]; return [m * c - n * s, y, m * s + n * c]; };
    if (swap) [u0, u1, v0, v1] = [v0, v1, u0, u1];
    const mid = (v0 + v1) / 2, ridge = eaves + Math.min(4.2, (v1 - v0) * 0.36), drop = eaves - (ridge - eaves) * over / ((v1 - v0) / 2);
    const quad = (hex, shade, ...p) => { face(hex, shade, ...p); face(hex, shade * 0.8, ...[...p].reverse()); };
    quad(roof, 1.1, at(u0 - over, v0 - over, drop), at(u0 - over, mid, ridge), at(u1 + over, mid, ridge), at(u1 + over, v0 - over, drop));
    quad(roof, 1, at(u1 + over, v1 + over, drop), at(u1 + over, mid, ridge), at(u0 - over, mid, ridge), at(u0 - over, v1 + over, drop));
    for (const u of [u0, u1]) quad(wall, 1, at(u, v0, eaves), at(u, v1, eaves), at(u, mid, ridge - 0.05));
  }
  if (!position.length) return null;
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
  g.setAttribute('color', new THREE.Float32BufferAttribute(colour, 3));
  g.computeVertexNormals();
  const m = new THREE.Mesh(g, snowy(new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.9 })));
  m.castShadow = m.receiveShadow = true;
  m.userData.own = [];
  return m;
}

/// A tree far enough off to be a few facets.
const FAR = {
  conifer: () => merge([new THREE.ConeGeometry(0.21, 0.5, 7).translate(0, 0.36, 0), new THREE.ConeGeometry(0.16, 0.42, 7).translate(0, 0.6, 0), new THREE.ConeGeometry(0.1, 0.32, 7).translate(0, 0.84, 0), new THREE.CylinderGeometry(0.02, 0.03, 0.2, 5).translate(0, 0.06, 0)]),
  broadleaf: () => merge([
    new THREE.IcosahedronGeometry(0.27, 1).scale(1, 1.1, 1).translate(0, 0.68, 0), new THREE.IcosahedronGeometry(0.2, 0).translate(0.17, 0.52, 0.05),
    new THREE.IcosahedronGeometry(0.2, 0).translate(-0.14, 0.5, 0.1), new THREE.IcosahedronGeometry(0.18, 0).translate(0, 0.48, -0.17), new THREE.CylinderGeometry(0.02, 0.035, 0.45, 5).translate(0, 0.2, 0),
  ]),
};
const GREENS = { conifer: [0x2f5a45, 0x35614a, 0x2a5140], broadleaf: [0x5d8238, 0x6b8f40, 0x547a35, 0x7a9a48] };

export function surroundings(land, climate) {
  const { region } = land, { around } = region, group = new THREE.Group(), roll = dice('around' + around.id);
  const height = (x, z) => land.height(x, z);
  const next = houses(around.buildings, height);
  if (next) group.add(next);

  const cx = land.cx, cz = land.cz, close = land.size * 0.7 + 110;
  const near = { broadleaf: [], birch: [], conifer: [], bush: [] }, far = { broadleaf: [], conifer: [] };
  const free = (x, z, wood) => {
    if (Math.abs(x - cx) > region.reach - 4 || Math.abs(z - cz) > region.reach - 4) return false;
    const [road, earth, stream, , field, sand] = region.cover(x, z);
    return road < 60 && earth < 60 && stream < 60 && sand < 60 && (wood || field < 60) && land.depth(x, z) < -2.5 && !land.within(x, z, 3.5) && !land.onDrive(x, z, 3);
  };
  const cold = climate === 'cold' || climate === 'continental';
  const trees = [];
  const plant = (kind, x, z, size) => {
    trees.push({ kind, x, z, size, d: Math.hypot(x - cx, z - cz) });
  };
  const inside = (points, x, z) => { let hit = false; for (let i = 0, j = points.length - 1; i < points.length; j = i, i += 1) { const a = points[i], b = points[j]; if ((a.y > z) !== (b.y > z) && x < (b.x - a.x) * (z - a.y) / (b.y - a.y) + a.x) hit = !hit; } return hit; };
  const woods = around.cover.filter((c) => ['wood', 'conifer', 'broadleaf', 'scrub', 'orchard'].includes(c.kind));
  const size = (p) => Math.abs(p.reduce((s, a, i) => { const b = p[(i + 1) % p.length]; return s + a.x * b.y - b.x * a.y; }, 0) / 2);
  const total = woods.reduce((s, w) => s + size(w.points), 0), each = Math.max(55, total / 6500);
  for (const w of woods) {
    const xs = w.points.map((p) => p.x), zs = w.points.map((p) => p.y), x0 = Math.min(...xs), x1 = Math.max(...xs), z0 = Math.min(...zs), z1 = Math.max(...zs);
    if (w.kind === 'orchard') {
      for (let x = x0 + 3; x < x1; x += 6) for (let z = z0 + 3; z < z1; z += 6) if (inside(w.points, x, z) && free(x, z, true)) plant('broadleaf', x, z, between(roll, 3.2, 4.2));
      continue;
    }
    // On a loose grid, so there is neither a clump nor a hole.
    const step = Math.sqrt(each) * (w.kind === 'scrub' ? 1.5 : 1);
    for (let x = x0; x < x1; x += step) for (let z = z0; z < z1; z += step) {
      const px = x + between(roll, 0, step), pz = z + between(roll, 0, step);
      if (!inside(w.points, px, pz) || !free(px, pz, true)) continue;
      if (w.kind === 'scrub') { if (Math.hypot(px - cx, pz - cz) < close) near.bush.push({ x: px, y: height(px, pz), z: pz, height: between(roll, 1, 2.4) }); else plant('broadleaf', px, pz, between(roll, 2, 3.5)); continue; }
      const kind = w.kind === 'conifer' || (w.kind === 'wood' && roll() < (cold ? 0.6 : 0.3)) ? 'conifer' : roll() < 0.3 ? 'birch' : 'broadleaf';
      plant(kind, px, pz, between(roll, 9, 15) * (kind === 'conifer' ? 1.12 : 1));
    }
  }
  // Gardens and roadsides have trees no map shows.
  for (const b of around.buildings.slice(0, 260)) for (let i = 0; i < 2; i += 1) {
    const p = pick(roll, b.points), a = roll() * 6.3, d = between(roll, 5, 13), x = p.x + Math.cos(a) * d, z = p.y + Math.sin(a) * d;
    if (free(x, z) && !around.buildings.some((o) => Math.abs(o.points[0].x - x) < 40 && inside(o.points, x, z))) plant(roll() < 0.25 ? 'conifer' : 'broadleaf', x, z, between(roll, 4, 8));
  }
  for (let i = 0; i < 220; i += 1) {
    const x = cx + between(roll, -1, 1) * region.reach, z = cz + between(roll, -1, 1) * region.reach;
    if (free(x, z) && !around.buildings.some((o) => Math.abs(o.points[0].x - x) < 40 && inside(o.points, x, z))) plant(roll() < 0.3 ? 'conifer' : roll() < 0.4 ? 'birch' : 'broadleaf', x, z, between(roll, 5, 10));
  }
  // The nearest are trees; further out a shape and a colour will do.
  trees.sort((a, b) => a.d - b.d).forEach(({ kind, x, z, size, d }, i) => {
    const y = height(x, z) - 0.1, shape = kind === 'conifer' ? kind : 'broadleaf';
    if (d < close && i < 420) near[kind].push({ x, y, z, height: size });
    else far[shape].push({ x, y, z, s: size, ry: roll() * 6.3, color: pick(roll, GREENS[shape]) });
  });
  for (const [kind, places] of Object.entries(near)) group.add(plants(kind, places));
  for (const [kind, places] of Object.entries(far)) if (places.length) {
    const m = copies(FAR[kind](), farLeaf(kind), places, { cast: false });
    m.userData.own = [];
    group.add(m);
  }

  // Poles and wires.
  const wire = [], poles = [];
  for (const line of around.lines) {
    let last = null, left = 0;
    line.points.forEach((p, i) => {
      const q = line.points[i + 1];
      if (!q) return;
      const l = Math.hypot(q.x - p.x, q.y - p.y);
      for (let d = left; d < l; d += 38) {
        const x = p.x + (q.x - p.x) * d / l, z = p.y + (q.y - p.y) * d / l;
        const top = [x, height(x, z) + 8.3, z];
        if (!land.within(x, z, 1)) poles.push({ x, y: height(x, z) - 0.3, z, s: 1 });
        if (last) for (let k = 0; k < 6; k += 1) for (const t of [k / 6, (k + 1) / 6]) wire.push(last[0] + (top[0] - last[0]) * t, last[1] + (top[1] - last[1]) * t - 1.4 * 4 * t * (1 - t), last[2] + (top[2] - last[2]) * t);
        last = top;
        left = d + 38 - l;
      }
      if (l <= left && left > 0 && !(l > 0 && left < 38)) left -= l;
    });
  }
  if (poles.length) {
    const post = merge([new THREE.CylinderGeometry(0.1, 0.14, 8.8, 6).translate(0, 4.4, 0), new THREE.BoxGeometry(1.5, 0.12, 0.12).translate(0, 8.3, 0)]);
    const m = copies(post, plain(0x6f5d49, { rough: 0.95 }), poles); m.userData.own = []; group.add(m);
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(wire, 3));
    const lines = new THREE.LineSegments(g, new THREE.LineBasicMaterial({ color: 0x33383b, transparent: true, opacity: 0.6 }));
    lines.userData.own = []; group.add(lines);
  }
  group.name = 'around';
  return group;
}

let leaf = null;
/// Far off, a wood in autumn is a colour and a wood in winter a grey-brown haze.
const farLeaf = (shape) => {
  if (!leaf) {
    const plainLeaf = () => new THREE.MeshStandardMaterial({ roughness: 0.95, flatShading: true });
    leaf = { conifer: ducking(snowy(plainLeaf())), broadleaf: ducking(snowy(turning(plainLeaf()))) };
  }
  return leaf[shape];
};
