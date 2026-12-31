// The ground: lawn, soil, gravel, water, the lane outside, and the fences.
//
// One height field and one painted map of what covers it. Nothing here is a
// slab laid on another slab, so there is nothing to float, sink or fight over
// the same millimetre — which is where every earlier version of this went
// wrong.

import * as THREE from 'three';
import { field, ice, riverIce, snow, turf } from './seasons.js';
import { between, dice, layered, normalTexture, texture, tileOf } from './kit.js';
import { plants, rocks, tufts, dots } from './plants.js';
import { openGround } from './underground.js';
import { Region } from './around.js';
import { fences } from './fences.js';

const clamp = (t, a = 0, b = 1) => Math.min(b, Math.max(a, t));
const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t); };

export function inside(points, x, z) {
  let hit = false;
  for (let i = 0, j = points.length - 1; i < points.length; j = i, i += 1) {
    const a = points[i], b = points[j];
    if ((a.y > z) !== (b.y > z) && x < ((b.x - a.x) * (z - a.y)) / (b.y - a.y) + a.x) hit = !hit;
  }
  return hit;
}

export function edgeDistance(points, x, z, closed = true) {
  let best = Infinity;
  const n = points.length;
  for (let i = 0; i < (closed ? n : n - 1); i += 1) {
    const a = points[i], b = points[(i + 1) % n];
    const dx = b.x - a.x, dz = b.y - a.y, l = dx * dx + dz * dz;
    const t = l > 0 ? clamp(((x - a.x) * dx + (z - a.y) * dz) / l) : 0;
    best = Math.min(best, Math.hypot(x - a.x - dx * t, z - a.y - dz * t));
  }
  return best;
}

/// The footprint of an object in plan coordinates, optionally grown.
export function footprint(o, grow = 0) {
  const a = o.rot * Math.PI / 180, c = Math.cos(a), s = Math.sin(a);
  const hw = o.w / 2 + grow, hd = o.d / 2 + grow;
  return [[-hw, -hd], [hw, -hd], [hw, hd], [-hw, hd]].map(([x, y]) => ({ x: o.x + x * c - y * s, y: o.y + x * s + y * c }));
}

/// The site, in the engine's own plan coordinates throughout. Only the scene
/// root is offset, so a number here is a number in the plan.
export class Land {
  constructor(plan) {
    this.plan = plan;
    const xs = plan.boundary.map((p) => p.x), ys = plan.boundary.map((p) => p.y);
    this.x0 = Math.min(...xs); this.x1 = Math.max(...xs);
    this.z0 = Math.min(...ys); this.z1 = Math.max(...ys);
    this.w = this.x1 - this.x0; this.d = this.z1 - this.z0;
    this.cx = (this.x0 + this.x1) / 2; this.cz = (this.z0 + this.z1) / 2;
    this.size = Math.max(this.w, this.d);
    if (plan.around) this.region = Region.last?.around.id === plan.around.id && Region.last.reach === plan.around.reach ? Region.last : (Region.last = new Region(plan.around, plan.boundary, [this.cx, this.cz]));
    this.prepareWater();
    this.prepareLane();
    this.pools = plan.objects.filter((o) => o.type === 'pool');
  }

  // Heights ----------------------------------------------------------------

  grade(x, z) {
    if (this.region?.around.terrain) return this.region.ground(x, z);
    const slope = this.plan.slope;
    if (!slope) return 0;
    const t = { south: (z - this.z0) / this.d, north: (this.z1 - z) / this.d, east: (x - this.x0) / this.w, west: (this.x1 - x) / this.w }[slope.highEdge];
    return slope.drop * clamp(t);
  }

  /// Rolls away once it is no longer the plot.
  beyond(x, z) {
    if (this.region) return 0;
    const out = Math.max(this.x0 - x, x - this.x1, this.z0 - z, z - this.z1, 0);
    if (out < 14) return 0;
    const k = smooth(14, this.size * 1.6, out);
    return k * (Math.sin(x * 0.021 + 1.3) * Math.cos(z * 0.018 - 0.4) * 4.5 + 2.5 + out * 0.035);
  }

  height(x, z) {
    const land = this.grade(x, z) + this.beyond(x, z);
    if (!this.water && !this.region?.hasWater) return land;
    const depth = this.depth(x, z);
    if (this.region) {
      if (depth < -14) return land;
      // Banks as long as they are high, so a river in a cutting is not a slot.
      const level = this.waterLevel(x, z), run = 2 + Math.min(11, Math.max(0, land - level - 0.6) * 1.6);
      const bed = level - 0.35 - Math.min(1.5, Math.max(0, depth) * 0.45);
      return land + (Math.min(bed, land) - land) * smooth(-run, 1.1, depth);
    }
    if (depth < -2.4) return land;
    const bed = this.level - 0.35 - Math.min(1.5, Math.max(0, depth) * 0.45);
    return land + (Math.min(bed, land) - land) * smooth(-2.0, 1.1, depth);
  }

  // Water ------------------------------------------------------------------

  prepareWater() {
    const water = this.plan.water;
    if (!water || water.bank.length < 2) return;
    this.water = water;
    const { x0, x1, z0, z1 } = this;
    // u runs along the frontage, v into the plot from the property line.
    this.frame = {
      north: (x, z) => [x - x0, z - z0], south: (x, z) => [x - x0, z1 - z],
      west: (x, z) => [z - z0, x - x0], east: (x, z) => [z - z0, x1 - x],
    }[water.edge];
    this.unframe = {
      north: (u, v) => [x0 + u, z0 + v], south: (u, v) => [x0 + u, z1 - v],
      west: (u, v) => [x0 + v, z0 + u], east: (u, v) => [x1 - v, z0 + u],
    }[water.edge];
    this.bank = water.bank.map((p) => this.frame(p.x, p.y)).sort((a, b) => a[0] - b[0]);
    this.run = water.edge === 'north' || water.edge === 'south' ? this.w : this.d;
    this.level = Math.min(...water.bank.map((p) => this.grade(p.x, p.y))) - 0.38;
  }

  bankAt(u) {
    const bank = this.bank;
    // Folded back on itself past the ends of the plot, so the river goes on.
    const period = 2 * this.run;
    let t = ((u % period) + period) % period;
    if (t > this.run) t = period - t;
    let i = 1;
    while (i < bank.length - 1 && bank[i][0] < t) i += 1;
    const [a, b] = [bank[i - 1], bank[i]];
    return a[1] + (b[1] - a[1]) * clamp((t - a[0]) / Math.max(1e-6, b[0] - a[0]));
  }

  waterLevel(x, z) {
    const strip = this.water ? this.stripDepth(x, z) : -Infinity;
    return this.region?.hasWater && strip < this.region.depth(x, z) + 1 ? this.region.waterLevel(x, z) : this.level;
  }

  /// Metres past the waterline; negative on dry land.
  depth(x, z) {
    if (!this.region) return this.stripDepth(x, z);
    const strip = this.water ? this.stripDepth(x, z) : -Infinity;
    return Math.max(strip, this.region.depth(x, z), -1e6);
  }

  /// Within `grow` metres of the plot.
  within(x, z, grow) { return inside(this.plan.boundary, x, z) || edgeDistance(this.plan.boundary, x, z) < grow; }
  onDrive(x, z, grow) { return !!this.drive && edgeDistance(this.drive, x, z, false) < grow; }

  stripDepth(x, z) {
    if (!this.water) return -Infinity;
    const [u, v] = this.frame(x, z);
    // Only the plot's own share: what lies beyond is on the map.
    if (this.region) return Math.min(this.bankAt(clamp(u, 0, this.run)) - v, v + 9, u + 9, this.run + 9 - u);
    if (this.water.type === 'lake') return this.bankAt(u) - v;
    if (this.water.type === 'river') {
      const far = Math.max(7, this.water.width * 0.7) + Math.sin(u * 0.07) * 1.6;
      return Math.min(this.bankAt(u) - v, v + far);
    }
    const past = Math.max(-u, u - this.run, 0);
    let reach = this.bankAt(clamp(u, 0, this.run));
    if (past > 0) reach = past < reach ? Math.sqrt(reach * reach - past * past) : reach - past;
    return Math.min(reach - v, reach + v);
  }

  waterSurface(uniforms) {
    if (this.region) return this.realWater(uniforms);
    if (!this.water) return null;
    // A little past the waterline everywhere; the bank rises through it.
    const margin = this.size * 2.2;
    const step = Math.max(0.8, this.size / 110);
    const across = this.water.type === 'lake' ? margin : this.water.width * 2.6 + 12;
    const position = [], shore = [], index = [];
    const us = [], vs = [];
    for (let u = -margin; u <= this.run + margin; u += (u > -12 && u < this.run + 12) ? step : step * 3) us.push(u);
    for (let v = -across; v <= this.water.width + 3; v += v > -this.water.width * 1.6 - 6 ? step : step * 4) vs.push(v);
    us.forEach((u) => vs.forEach((v) => {
      const [x, z] = this.unframe(u, v);
      position.push(x, this.level, z);
      shore.push(this.depth(x, z));
    }));
    const n = vs.length;
    const flip = { north: true, south: false, west: false, east: true }[this.water.edge];
    for (let i = 0; i + 1 < us.length; i += 1) {
      for (let j = 0; j + 1 < n; j += 1) {
        const a = i * n + j, b = a + n;
        const wet = [a, a + 1, b, b + 1].some((k) => shore[k] > -1.6);
        if (!wet) continue;
        if (flip) index.push(a, a + 1, b, b, a + 1, b + 1); else index.push(a, b, a + 1, b, b + 1, a + 1);
      }
    }
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
    geometry.setAttribute('normal', new THREE.Float32BufferAttribute(position.map((_, i) => (i % 3 === 1 ? 1 : 0)), 3));
    geometry.setAttribute('shore', new THREE.Float32BufferAttribute(shore, 1));
    geometry.setIndex(index);
    const look = { river: [0x4fa3a5, 0x1d5b70], lake: [0x58a9b5, 0x174f73], pond: [0x7aa37a, 0x2f5f52] }[this.water.type];
    const along = this.unframe(1, 0), origin = this.unframe(0, 0);
    const speed = this.water.type === 'river' ? 0.35 + (this.water.flow ?? 0) * 0.35 : 0.05;
    const mesh = new THREE.Mesh(geometry, waterMaterial(uniforms, look, [(along[0] - origin[0]) * speed, (along[1] - origin[1]) * speed]));
    mesh.receiveShadow = true;
    return mesh;
  }

  realWater(uniforms) {
    if (!this.water && !this.region.hasWater) return null;
    const { x0, z0, span } = this.region, n = Math.ceil(span / 3), step = span / n;
    const position = [], shore = [], index = [], ids = new Int32Array((n + 1) * (n + 1)).fill(-1), deep = new Float32Array((n + 1) * (n + 1));
    for (let j = 0; j <= n; j += 1) for (let i = 0; i <= n; i += 1) deep[j * (n + 1) + i] = this.depth(x0 + i * step, z0 + j * step);
    const at = (k) => {
      if (ids[k] < 0) {
        const x = x0 + (k % (n + 1)) * step, z = z0 + Math.floor(k / (n + 1)) * step;
        ids[k] = shore.length; position.push(x, this.waterLevel(x, z), z); shore.push(deep[k]);
      }
      return ids[k];
    };
    for (let j = 0; j < n; j += 1) for (let i = 0; i < n; i += 1) {
      const a = j * (n + 1) + i, b = a + 1, c = a + n + 1, d = c + 1;
      if (![a, b, c, d].some((k) => deep[k] > -2.5)) continue;
      index.push(at(a), at(c), at(b), at(b), at(c), at(d));
    }
    if (!index.length) return null;
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
    geometry.setAttribute('normal', new THREE.Float32BufferAttribute(position.map((_, i) => (i % 3 === 1 ? 1 : 0)), 3));
    geometry.setAttribute('shore', new THREE.Float32BufferAttribute(shore, 1));
    geometry.setIndex(index);
    const mesh = new THREE.Mesh(geometry, waterMaterial(uniforms, [0x4fa3a5, 0x1d5b70], [0.12, 0.08]));
    mesh.receiveShadow = true;
    return mesh;
  }

  // The lane ---------------------------------------------------------------

  prepareLane() {
    const gate = this.plan.gate;
    if (!gate) return;
    // Which way is out of the gate.
    let best = null;
    const b = this.plan.boundary;
    for (let i = 0; i < b.length; i += 1) {
      const p = b[i], q = b[(i + 1) % b.length];
      const d = edgeDistance([p, q], gate.x, gate.y, false);
      if (!best || d < best.d) best = { d, p, q };
    }
    const dx = best.q.x - best.p.x, dy = best.q.y - best.p.y, l = Math.hypot(dx, dy) || 1;
    let out = { x: dy / l, y: -dx / l };
    if (inside(b, gate.x + out.x * 0.5, gate.y + out.y * 0.5)) out = { x: -out.x, y: -out.y };
    if (this.region?.around.roads.some((r) => r.kind !== 'rail' && r.kind !== 'path')) {
      // The road is where it is; the drive goes out to it.
      let near = null;
      for (const r of this.region.around.roads) if (r.kind !== 'rail' && r.kind !== 'path') for (let i = 0; i + 1 < r.points.length; i += 1) {
        const a = r.points[i], c = r.points[i + 1], ex = c.x - a.x, ey = c.y - a.y, t = clamp(((gate.x - a.x) * ex + (gate.y - a.y) * ey) / (ex * ex + ey * ey || 1));
        const p = { x: a.x + ex * t, y: a.y + ey * t }, d = Math.hypot(p.x - gate.x, p.y - gate.y);
        if (!near || d < near.d) near = { d, p };
      }
      const step = Math.min(4, near.d / 2);
      if (near.d < 400) this.drive = [gate, { x: gate.x + out.x * step, y: gate.y + out.y * step }, near.p];
      const { wicket } = this.plan;
      // Along the outside to the drive: how far the road is, is its own affair.
      if (wicket && this.drive) { const aside = (p) => ({ x: p.x + out.x * Math.min(1.7, step), y: p.y + out.y * Math.min(1.7, step) }); this.walk = [wicket, aside(wicket), aside(gate)]; }
      this.region.setDrive(this.drive);
      return;
    }
    this.lane = { gate, out, along: { x: dx / l, y: dy / l }, offset: 7.5, width: 4.6 };
    const { wicket } = this.plan;
    if (wicket) this.walk = [wicket, { x: wicket.x + out.x * 7.5, y: wicket.y + out.y * 7.5 }];
  }

  // What covers it ----------------------------------------------------------

  /// Two images of the plot from above, one ground cover per channel.
  paintCover() {
    const margin = 24;
    const span = this.size + margin * 2;
    const pixels = clamp(Math.round(span * 20), 1024, 3072);
    const k = pixels / span;
    const ox = this.cx - span / 2, oz = this.cz - span / 2;
    const layer = () => {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = pixels;
      const ctx = canvas.getContext('2d', { willReadFrequently: true });
      ctx.fillStyle = '#000';
      ctx.fillRect(0, 0, pixels, pixels);
      ctx.setTransform(k, 0, 0, k, -ox * k, -oz * k);
      ctx.globalCompositeOperation = 'lighter';
      ctx.lineJoin = ctx.lineCap = 'round';
      return [canvas, ctx];
    };
    const [, a] = layer();   // red gravel, green soil, blue cobble
    const [, b] = layer();   // red lane, green worn earth, blue mown lawn
    const [, c] = layer();   // red: how much sky a building hides, green: stubble
    const line = (ctx, colour, points, width, soft, cap = 'round') => {
      ctx.lineCap = cap;
      ctx.strokeStyle = colour;
      for (let i = 0; i < 4; i += 1) {
        ctx.globalAlpha = 0.26;
        ctx.lineWidth = Math.max(0.05, width + soft * (1 - i * 0.66));
        ctx.beginPath();
        points.forEach((p, n) => (n ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y)));
        ctx.stroke();
      }
      ctx.globalAlpha = 1;
    };
    const area = (ctx, colour, points, alpha = 1, soft = 0.3) => {
      ctx.fillStyle = ctx.strokeStyle = colour;
      ctx.beginPath();
      points.forEach((p, n) => (n ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y)));
      ctx.closePath();
      ctx.globalAlpha = alpha;
      ctx.fill();
      ctx.globalAlpha = alpha * 0.4;
      ctx.lineWidth = soft;
      ctx.stroke();
      ctx.globalAlpha = 1;
    };

    area(b, '#00f', this.plan.boundary, 1, 1);
    // Mown where people walk, and let stand everywhere else.
    for (const o of this.plan.objects) if (!o.roofOf && !WILD.has(o.type)) {
      // Round the corners, and thinning out: a scythe leaves no rectangles.
      const round = footprint(o, 0.5);
      area(c, '#00f', round, 1, 0);
      line(c, '#00f', [...round, round[0]], 8, 5);
    }
    for (const path of this.plan.paths) if (path.points.length > 1) line(c, '#00f', path.points, path.width + 2.4, 1);
    // Whatever is laid here stops at the fence.
    a.save(); b.save();
    for (const ctx of [a, b]) { ctx.beginPath(); this.plan.boundary.forEach((p, n) => (n ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y))); ctx.closePath(); ctx.clip(); }
    for (const path of this.plan.paths) {
      if (path.points.length < 2) continue;
      if (path.surface === 'paved') line(a, '#00f', path.points, path.width, 0.12, 'square');
      else line(a, '#f00', path.points, path.width, 0.45);
    }
    a.restore(); b.restore();
    if (this.lane) {
      const { gate, out, along, offset, width } = this.lane;
      const far = span * 2, mid = { x: gate.x + out.x * offset, y: gate.y + out.y * offset };
      line(b, '#f00', [{ x: mid.x - along.x * far, y: mid.y - along.y * far }, { x: mid.x + along.x * far, y: mid.y + along.y * far }], width, 0.5);
      line(a, '#00f', [gate, mid], 3.2, 0.2, 'butt');
      if (this.walk) line(a, '#00f', this.walk, 1.4, 0.15, 'butt');
    }
    if (this.region) {
      // The same roads as further out, only sharper this near.
      for (const r of this.region.around.roads) {
        const earth = r.kind === 'track' || r.kind === 'path' || r.kind === 'rail';
        line(earth ? a : b, '#f00', r.points, Math.max(1.2, r.width), 0.5);
      }
      if (this.drive) line(a, '#f00', this.drive, 3.2, 0.4, 'butt');
      if (this.walk) line(a, '#f00', this.walk, 1.2, 0.3, 'butt');
    }
    const TILLED = { 'vegetable-area': 0.95, 'potato-area': 1, 'berry-rows': 0.9 };
    const WORN = { 'goat-paddock': 0.45, 'poultry-coop': 0.8, 'cow-pasture': 0.3, pigsty: 1, 'cow-byre': 0.8, 'rabbit-hutches': 0.5, compost: 0.8, woodshed: 0.6, barn: 0.6, workshop: 0.4, 'goat-shelter': 0.8, apiary: 0.15, generator: 0.6 };
    for (const o of this.plan.objects) {
      if (o.roofOf) continue;
      if (TILLED[o.type]) area(a, '#0f0', footprint(o), TILLED[o.type], 0.5);
      if (o.type === 'grain-field') area(c, '#0f0', footprint(o), 1, 0.4);
      if (o.type === 'hay-meadow') {
        // Bleached where it is down, a ripe green where it stands, and a pale
        // line under every row that was raked up.
        const long = o.w >= o.d, L = (long ? o.w : o.d) / 2, W = (long ? o.d : o.w) / 2, a = -(o.rot || 0) * Math.PI / 180;
        const spot = (u, v) => { const [x, z] = long ? [u, v] : [v, u]; return { x: o.x + x * Math.cos(a) + z * Math.sin(a), y: o.y - x * Math.sin(a) + z * Math.cos(a) }; };
        const { cut, rows } = hayRows(W * 2);
        area(c, '#0f0', [spot(-L, -W), spot(L, -W), spot(L, cut), spot(-L, cut)], 0.40, 0.4);
        area(c, '#0f0', [spot(-L, cut), spot(L, cut), spot(L, W), spot(-L, W)], 0.45, 0.4);
        rows.forEach((v, n) => line(c, '#0f0', [spot(n ? -L + 0.7 : 0.2, v), spot(L - 0.6, v)], 0.7, 0.4));
      }
      if (o.type === 'woodlot') area(b, '#0f0', footprint(o, -0.6), 0.42, 2.4);
      if (WORN[o.type]) area(b, '#0f0', footprint(o, 0.4), WORN[o.type], 1.4);
    }
    // Where a wall meets the ground is always darker than the ground beside it;
    // without that everything looks set down on top rather than standing there.
    for (const o of this.plan.objects) {
      if (o.roofOf || OPEN.has(o.type)) continue;
      const shape = footprint(o, -0.25);
      c.fillStyle = c.strokeStyle = '#f00';
      const trace = () => { c.beginPath(); shape.forEach((p, n) => (n ? c.lineTo(p.x, p.y) : c.moveTo(p.x, p.y))); c.closePath(); };
      trace(); c.globalAlpha = 0.7; c.fill();
      for (let i = 1; i <= 8; i += 1) { trace(); c.globalAlpha = 0.085; c.lineWidth = i * 0.42; c.stroke(); }
      c.globalAlpha = 1;
    }
    const [dataA, dataB, dataC] = [a, b, c].map((ctx) => ctx.getImageData(0, 0, pixels, pixels).data);
    const maps = layered([dataA, dataB, dataC], pixels);
    // Made anew with every plan, and large: once on the card, not here as well.
    maps.onUpdate = () => { maps.image.data = null; };
    this.cover = { maps, span, ox, oz, k, pixels, dataA, dataB, dataC };
    return this.cover;
  }

  /// Bare lawn or meadow here: no path, no soil, no lane.
  isGrass(x, z) {
    const { ox, oz, k, pixels, dataA, dataB } = this.cover;
    const px = Math.floor((x - ox) * k), pz = Math.floor((z - oz) * k);
    if (px < 0 || pz < 0 || px >= pixels || pz >= pixels) return !this.region || this.region.cover(x, z).every((c) => c < 60);
    const i = (pz * pixels + px) * 4;
    return dataA[i] + dataA[i + 1] + dataA[i + 2] + dataB[i] < 40;
  }

  /// Kept short: near something, inside the fence.
  isMown(x, z) {
    const { ox, oz, k, pixels, dataC } = this.cover;
    const px = Math.floor((x - ox) * k), pz = Math.floor((z - oz) * k);
    return px >= 0 && pz >= 0 && px < pixels && pz < pixels && dataC[(pz * pixels + px) * 4 + 2] > 128;
  }

  ground(climate) {
    const widest = this.region ? Math.max(3, this.region.span / 340) : Infinity;
    // The far bank is looked at as closely as the near one.
    const most = (out) => (this.water && !this.region ? (out < 45 ? 1.4 : out < 160 ? 2.8 : Infinity) : widest);
    const lines = (a, b, from, to, fine) => {
      const list = [];
      for (let x = a; x <= b + 1e-6; x += fine) list.push(x);
      let step = fine;
      for (let x = b; x < to;) { step = Math.min(most(x - b), step * 1.22); x = Math.min(x + step, to); list.push(x); }
      step = fine;
      for (let x = a; x > from;) { step = Math.min(most(a - x), step * 1.22); x = Math.max(x - step, from); list.unshift(x); }
      return list;
    };
    const reach = this.size * 2.4 + 170, all = this.region, fine = clamp(this.size / 170, 0.35, 0.9), pad = 14;
    const xs = lines(this.x0 - pad, this.x1 + pad, all ? all.x0 : this.x0 - reach, all ? all.x0 + all.span : this.x1 + reach, fine);
    const zs = lines(this.z0 - pad, this.z1 + pad, all ? all.z0 : this.z0 - reach, all ? all.z0 + all.span : this.z1 + reach, fine);
    const position = new Float32Array(xs.length * zs.length * 3), shore = new Float32Array(xs.length * zs.length);
    let i = 0;
    for (const z of zs) for (const x of xs) {
      position[i * 3] = x; position[i * 3 + 1] = this.height(x, z); position[i * 3 + 2] = z;
      shore[i] = Math.max(-50, this.depth(x, z));
      i += 1;
    }
    const index = [], n = xs.length;
    for (let r = 0; r + 1 < zs.length; r += 1) for (let c = 0; c + 1 < n; c += 1) {
      const a = r * n + c;
      index.push(a, a + n, a + 1, a + 1, a + n, a + n + 1);
    }
    const geometry = new THREE.BufferGeometry();
    geometry.setAttribute('position', new THREE.BufferAttribute(position, 3));
    geometry.setAttribute('shore', new THREE.BufferAttribute(shore, 1));
    geometry.setIndex(index);
    geometry.computeVertexNormals();
    const mesh = new THREE.Mesh(geometry, groundMaterial(this.cover, this.pools, climate, this.region));
    mesh.receiveShadow = true;
    mesh.name = 'ground';
    return mesh;
  }

  // Wild things --------------------------------------------------------------

  scatter(climate) {
    const group = new THREE.Group();
    const roll = dice('meadow' + this.size);
    const blocks = this.plan.objects.filter((o) => !o.roofOf).map((o) => footprint(o, 0.25));
    const free = (x, z) => this.depth(x, z) < -1.4 && this.isGrass(x, z) && !blocks.some((b) => inside(b, x, z));

    const grass = [], flowers = [], stones = [];
    const pad = 10, area = (this.w + pad * 2) * (this.d + pad * 2);
    const wanted = Math.min(26000, area * 5);
    const greens = GRASS[climate] ?? GRASS.temperate;
    for (let i = 0; i < wanted; i += 1) {
      const x = between(roll, this.x0 - pad, this.x1 + pad), z = between(roll, this.z0 - pad, this.z1 + pad);
      const yard = inside(this.plan.boundary, x, z) && this.isMown(x, z);
      // Drifts, not an even sprinkle.
      const drift = Math.sin(x * 0.31 + 1) + Math.sin(z * 0.27 + x * 0.13) + Math.cos(z * 0.41 - 2);
      if (roll() * 3.4 > drift + (yard ? 1 : 2.4)) continue;
      if (!free(x, z)) continue;
      const y = this.height(x, z) - 0.02, s = yard ? between(roll, 0.4, 0.85) : between(roll, 0.8, 1.7);
      grass.push({ x, y, z, ry: roll() * 6.3, s, sy: s * between(roll, 0.8, 1.15), color: greens[Math.floor(roll() * greens.length)] });
      if (roll() < (yard ? 0.018 : 0.05)) {
        const c = [0xf6f1e2, 0xf2cf4a, 0xb9a2dc, 0xe98f86][Math.floor(roll() * 4)];
        for (let k = 0; k < 4; k += 1) flowers.push({ x: x + between(roll, -0.4, 0.4), y: y + between(roll, 0.12, 0.3), z: z + between(roll, -0.4, 0.4), s: between(roll, 0.03, 0.055), color: c });
      }
      if (!yard && roll() < 0.004) stones.push({ x, y, z, ry: roll() * 6, s: between(roll, 0.18, 0.55) });
    }
    // On the plot and off it apart: the plot's own goes when the ground opens.
    for (const yard of [true, false]) {
      const own = (p) => inside(this.plan.boundary, p.x, p.z) === yard;
      const part = new THREE.Group();
      part.name = yard ? 'yard' : 'meadow';
      part.add(tufts(grass.filter(own), { cast: false }), dots(flowers.filter(own), 'flower'));
      group.add(part);
    }
    if (this.water && !this.region) {
      // Stones along the waterline.
      for (let u = -20; u < this.run + 20; u += between(roll, 1.2, 4.5)) {
        const [x, z] = this.unframe(u, this.bankAt(u) + between(roll, -0.6, 0.7));
        stones.push({ x, y: this.height(x, z), z, ry: roll() * 6, s: between(roll, 0.12, 0.42) });
      }
    }
    group.add(rocks(stones));
    if (this.region) return group;

    // Trees outside: thick far off, open near the gate and the view.
    const kinds = { broadleaf: [], birch: [], conifer: [], bush: [] };
    const cold = climate === 'cold' || climate === 'continental';
    const reach = this.size * 1.15 + 45;
    // Their own dice: moving a shed must not move the wood.
    const chance = dice('wood' + Math.round(this.size));
    for (let i = 0; i < 2600 && kinds.broadleaf.length + kinds.birch.length + kinds.conifer.length < 340; i += 1) {
      const x = between(chance, this.x0 - reach, this.x1 + reach), z = between(chance, this.z0 - reach, this.z1 + reach);
      const out = Math.max(this.x0 - x, x - this.x1, this.z0 - z, z - this.z1);
      if (out < 7 || this.depth(x, z) > -3) continue;
      const wood = Math.sin(x * 0.045 + 2) + Math.cos(z * 0.052 - 1) + out / this.size;
      if (chance() * 2.4 > wood + 0.7) continue;
      if (this.lane) {
        const { gate, out: o, offset } = this.lane;
        const from = (x - gate.x) * o.x + (z - gate.y) * o.y;
        if (Math.abs(from - offset) < 6 || (from > 0 && from < 22 && Math.abs((x - gate.x) * o.y - (z - gate.y) * o.x) < 14)) continue;
      }
      const kind = chance() < (cold ? 0.5 : 0.18) ? 'conifer' : chance() < 0.25 ? 'birch' : 'broadleaf';
      kinds[kind].push({ x, y: this.height(x, z) - 0.05, z, height: between(chance, 6, 11) * (kind === 'conifer' ? 1.15 : 1) });
      if (chance() < 0.4) kinds.bush.push({ x: x + between(chance, -4, 4), y: this.height(x, z), z: z + between(chance, -4, 4), height: between(chance, 0.9, 1.8) });
    }
    for (const [kind, places] of Object.entries(kinds)) group.add(plants(kind, places.filter((p) => this.depth(p.x, p.z) < -1.5 && !inside(this.plan.boundary, p.x, p.z))));
    return group;
  }

  // Fences -------------------------------------------------------------------

  fences() { return fences(this); }
}

/// Nothing here stands tall enough to darken the ground round it.
/// How far a meadow is mown, and where the hay lies in rows on it.
export function hayRows(width) {
  const cut = -width / 2 + width * 0.42, pitch = 2.6;
  return { cut, rows: Array.from({ length: Math.max(0, Math.floor((cut + width / 2 - 0.8) / pitch)) }, (_, i) => -width / 2 + 1.2 + i * pitch) };
}

/// Where nobody walks up to mow round it.
const WILD = new Set(['hay-meadow', 'woodlot', 'grain-field', 'goat-paddock', 'cow-pasture']);
const OPEN = new Set(['hay-meadow', 'woodlot', 'goat-paddock', 'cow-pasture', 'pigsty', 'vegetable-area', 'potato-area', 'grain-field', 'vineyard', 'berry-rows', 'orchard-trees', 'raised-beds', 'apiary', 'septic', 'pool', 'patio', 'dock', 'solar-array', 'poultry-coop', 'house-l']);

const GRASS = {
  temperate: [0x86a84e, 0x7a9f48, 0x93b257, 0x9ab35f], continental: [0x8ba650, 0x9aad5a, 0x7e9c49],
  mediterranean: [0xa3aa5c, 0xb3ae66, 0x8f9d50], arid: [0xb9ad6c, 0xc7b777, 0xa79f60],
  subtropical: [0x74a546, 0x82b04c, 0x6a9a42], cold: [0x829a5c, 0x90a366, 0x768f55],
};
const LAWN = {
  temperate: 0x86a252, continental: 0x909f57, mediterranean: 0xa59f60, arid: 0xb9a56f, subtropical: 0x76a04a, cold: 0x86985f,
};

// MARK: - Materials

const NOISE = /* glsl */`
float hash21(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise2(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.-2.*f);
  return mix(mix(hash21(i), hash21(i+vec2(1,0)), f.x), mix(hash21(i+vec2(0,1)), hash21(i+vec2(1,1)), f.x), f.y); }
float fbm(vec2 p){ return noise2(p)*.55 + noise2(p*2.1+7.)*.3 + noise2(p*4.3+3.)*.15; }
`;

function groundMaterial(cover, pools, climate, region) {
  const material = new THREE.MeshStandardMaterial({ roughness: 0.96, envMapIntensity: 0.6 });
  const uniforms = {
    cover: { value: cover.maps },
    coverFrame: { value: new THREE.Vector3(cover.ox, cover.oz, 1 / cover.span) },
    lawn: { value: new THREE.Color(LAWN[climate] ?? LAWN.temperate) },
    pools: { value: Array.from({ length: 4 }, (_, i) => {
      const o = pools[i];
      return o ? new THREE.Vector4(o.x, o.y, o.w / 2 - 0.25, o.d / 2 - 0.25) : new THREE.Vector4(1e6, 1e6, 0, 0);
    }) },
    regionOn: { value: region ? 1 : 0 }, region: { value: region?.maps ?? cover.maps },
    regionFrame: { value: region ? new THREE.Vector3(region.x0, region.z0, 1 / region.span) : new THREE.Vector3(0, 0, 1) },
    openCount: openGround.count, openShape: openGround.shape,
    poolTurn: { value: Array.from({ length: 4 }, (_, i) => (pools[i]?.rot ?? 0) * Math.PI / 180) },
  };
  for (const name of ['grass', 'gravel', 'soil', 'cobble']) {
    uniforms[name] = { value: texture(name) };
    uniforms[name + 'N'] = { value: normalTexture(name) };
  }
  uniforms.asphalt = { value: texture('asphalt') };
  Object.assign(uniforms, { snow, turf, field });
  material.userData.uniforms = uniforms;
  material.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, uniforms);
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nattribute float shore; varying float vShore; varying vec3 vPlace;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\n vShore = shore; vPlace = position;');
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>
        varying float vShore; varying vec3 vPlace;
        uniform mediump sampler2DArray cover, region;
        uniform sampler2D grass, grassN, gravel, gravelN, soil, soilN, cobble, cobbleN, asphalt;
        uniform vec3 coverFrame, lawn, turf, field; uniform float snow; uniform vec4 pools[4]; uniform float poolTurn[4]; uniform int openCount; uniform vec2 openShape[24]; uniform float regionOn; uniform vec3 regionFrame;
        vec3 bumped; ${NOISE}`)
      .replace('#include <map_fragment>', `
        vec2 g = vPlace.xz;
        if (openCount > 0) {
          bool dug = false; vec2 b = openShape[openCount - 1];
          for (int i = 0; i < 24; i++) {
            if (i >= openCount) break;
            vec2 a = openShape[i];
            if ((a.y > g.y) != (b.y > g.y) && g.x < (b.x - a.x) * (g.y - a.y) / (b.y - a.y) + a.x) dug = !dug;
            b = a;
          }
          if (dug) discard;
        }
        for (int i = 0; i < 4; i++) {
          vec2 q = g - pools[i].xy; float c = cos(poolTurn[i]), s = sin(poolTurn[i]);
          q = vec2(q.x * c + q.y * s, -q.x * s + q.y * c);
          if (abs(q.x) < pools[i].z && abs(q.y) < pools[i].w) discard;
        }
        float broad = fbm(g * .07), mid = fbm(g * .45);
        // Edges wander a little; nobody lays gravel with a ruler.
        vec2 frayed = g + (vec2(noise2(g * 2.7), noise2(g * 2.7 + 31.)) - .5) * .22;
        vec2 at = (frayed - coverFrame.xy) * coverFrame.z;
        vec4 A = texture(cover, vec3(at, 0.));
        vec4 B = texture(cover, vec3(at, 1.));
        vec4 straight = texture(cover, vec3((g - coverFrame.xy) * coverFrame.z, 0.));
        // Past the painted area only the lane carries on.
        vec2 past = step(vec2(0.), at) * step(at, vec2(1.)); float painted = past.x * past.y;
        A *= painted; straight *= painted; B.gb *= painted;

        vec2 gu = g / ${tileOf('grass').toFixed(2)};
        vec3 t1 = texture2D(grass, gu).rgb, t2 = texture2D(grass, gu * .37 + .31).rgb;
        float lum = dot(mix(t1, t2, .45), vec3(.33)) * 5.2;
        // Beyond the fence: rough pasture, in patches of different growth.
        float patches = smoothstep(.35, .7, fbm(g * .022 + 5.));
        vec3 meadow = lawn * mix(vec3(.74, .80, .62), vec3(1.12, .98, .72), patches);
        // Clover, sorrel and dry grass come up in drifts of their own.
        float drifts = fbm(g * .05 + 40.), seed = fbm(g * .11 + 90.);
        meadow = mix(meadow, lawn * vec3(1.32, 1.12, .72), smoothstep(.52, .72, drifts) * .75);
        meadow = mix(meadow, lawn * vec3(.60, .86, .58), smoothstep(.56, .74, seed) * .7);
        // Inside the fence it is mown, up and down, and clover gets in anyway.
        float swath = sin((g.x * .94 + g.y * .34) * 3.6 + noise2(g * .3) * 1.2);
        vec3 mown = lawn * (1. + .045 * smoothstep(-.35, .35, swath) * smoothstep(120., 40., length(vViewPosition)));
        mown = mix(mown, lawn * vec3(.76, .95, .74), smoothstep(.56, .70, fbm(g * .23 + 17.)) * .6);
        vec2 strayed = g + (vec2(fbm(g * .16 + 60.), fbm(g * .16 + 80.)) - .5) * 9.;
        float cut = texture(cover, vec3((strayed - coverFrame.xy) * coverFrame.z, 2.)).b * painted;
        vec3 col = mix(meadow, mown, B.b * smoothstep(.15, .85, cut + (mid - .5) * .5)) * turf * mix(.62, 1.12, clamp(lum, 0., 1.4));
        col *= mix(vec3(.86, .92, .84), vec3(1.1, 1.06, .96), broad) * mix(.93, 1.06, mid);
        vec3 n = mix(texture2D(grassN, gu).xyz, vec3(.5,.5,1.), .35);

        vec3 F = vec3(0.), G = vec3(0.);
        if (regionOn > .5) {
          vec2 rt = (g + (vec2(noise2(g * .6), noise2(g * .6 + 31.)) - .5) * .9 - regionFrame.xy) * regionFrame.z;
          F = texture(region, vec3(rt, 0.)).rgb * (1. - painted); G = texture(region, vec3(rt, 1.)).rgb * (1. - B.b);
          // The floor of a wood, then ploughland in its furrows, then sand.
          col = mix(col, vec3(.17, .20, .09) * mix(.8, 1.2, mid), smoothstep(.15, .7, G.r) * .85);
          float ripe = fract(G.g * 7.3), rows = .5 + .5 * sin((g.x * cos(ripe * 3.) + g.y * sin(ripe * 3.)) * 2.1);
          vec3 crop = mix(mix(vec3(.42, .36, .15), vec3(.30, .22, .13), step(.5, ripe)), vec3(.27, .36, .11), step(.75, ripe));
          col = mix(col, crop * mix(.84, 1.08, rows * smoothstep(400., 60., length(vViewPosition))) * mix(.9, 1.1, broad), smoothstep(.25, .45, G.g) * .85);
          col = mix(col, vec3(.55, .47, .34) * mix(.85, 1.1, mid), smoothstep(.3, .6, G.b));
        }
        float worn = clamp(B.g * smoothstep(.12, .75, mid + B.g * .4), 0., 1.);
        vec2 su = g / ${tileOf('soil').toFixed(2)};
        vec3 earth = texture2D(soil, su).rgb * vec3(1.5, 1.38, 1.25);
        col = mix(col, earth * 1.12, worn);
        float s = smoothstep(.2, .7, A.g + (mid - .5) * .3) * clamp(A.g * 1.3, 0., 1.);
        col = mix(col, earth * vec3(.72, .66, .6), s);
        n = mix(n, texture2D(soilN, su).xyz, max(s, worn));

        float straw = smoothstep(.3, .7, texture(cover, vec3(at, 2.)).g * painted);
        col = mix(col, vec3(.60, .43, .17) * field * mix(.75, 1.1, mid), straw);

        vec2 pu = g / ${tileOf('gravel').toFixed(2)};
        float p = smoothstep(.3, .62, A.r + (noise2(g * 6.) - .5) * .25);
        col = mix(col, texture2D(gravel, pu).rgb * vec3(.80, .70, .55), p);
        n = mix(n, texture2D(gravelN, pu).xyz, p);
        vec2 ku = g / ${tileOf('cobble').toFixed(2)};
        float k = smoothstep(.42, .55, straight.b);
        col = mix(col, texture2D(cobble, ku).rgb * vec3(1.42, 1.36, 1.26), k);
        n = mix(n, texture2D(cobbleN, ku).xyz, k);
        float lane = smoothstep(.35, .6, B.r + (noise2(g * 3.) - .5) * .2) * smoothstep(-1.2, -3., vShore);
        // The verge is gravel thrown off the road, and thins out into the grass.
        float verge = smoothstep(.02, .22, B.r * (.5 + noise2(g * 1.7))) * smoothstep(-1.2, -3., vShore) * (1. - lane) * (1. - k);
        col = mix(col, texture2D(gravel, pu).rgb * vec3(.62, .55, .44), verge * .8);
        // Old asphalt: patched, darker where the wheels run dry, dusty at the edges.
        float mend = step(.66, noise2(floor(g * .33 + noise2(g * .2) * .6) + 3.)) * .10;
        vec3 road = texture2D(asphalt, g / ${tileOf('asphalt').toFixed(2)}).rgb * vec3(.40, .39, .38) * (mix(.82, 1.14, fbm(g * .16 + 60.)) - mend);
        float crack = smoothstep(.045, .0, abs(fbm(g * .9 + 11.) - .5)) * smoothstep(.5, .62, fbm(g * .12 + 5.));
        road = mix(road * (1. - crack * .35), vec3(.42, .37, .29), .35 * (1. - smoothstep(.55, .95, B.r)));
        col = mix(col, road, lane);

        if (regionOn > .5) {
          col = mix(col, texture2D(gravel, pu).rgb * vec3(.74, .64, .48), smoothstep(.3, .6, F.g));
          col = mix(col, vec3(.10, .24, .27) + .04 * mid, smoothstep(.3, .6, F.b));
          col = mix(col, texture2D(asphalt, g / ${tileOf('asphalt').toFixed(2)}).rgb * vec3(.40, .39, .38), smoothstep(.3, .6, F.r));
        }

        // Sand at the waterline, mud under it.
        float beach = smoothstep(-1.5, -1.05, vShore + (noise2(g * .3) - .5) * .8 + (noise2(g * 2.3) - .5) * .25);
        col = mix(col, vec3(.55, .47, .34) * mix(.85, 1.1, mid), beach);
        col = mix(col, vec3(.20, .22, .17), smoothstep(-.1, 2.2, vShore));
        if (snow > 0.) {
          // Deep on the grass, trodden on the paths, ploughed off the road, and
          // blown clear of the walls.
          float used = max(max(p, k) * .85, max(lane, smoothstep(.3, .6, F.r)) * 1.05);
          float ragged = noise2(g * 1.9) * .6 + noise2(g * 6.3) * .4;
          float lies = smoothstep(0., .28, snow * 1.28 - broad * .3 - ragged * .55 - used * (.55 + .5 * ragged) + .08 * (1. - B.b) - .25 * worn);
          lies *= 1. - smoothstep(-.35, .15, vShore + (mid - .5) * .5);
          vec3 fallen = vec3(.86, .89, .93) * mix(.97, 1.03, mid) * mix(1., .93, used);
          col = mix(col, fallen, lies);
          n = mix(n, vec3(.5 + (noise2(g * .8) - .5) * .05, .5 + (noise2(g.yx * .8 + 9.) - .5) * .05, 1.), lies * .85);
        }
        col *= 1. - .55 * texture(cover, vec3((g - coverFrame.xy) * coverFrame.z, 2.)).r * painted * (1. - snow * .45);
        bumped = n * 2. - 1.;
        diffuseColor.rgb = col;`)
      .replace('#include <normal_fragment_maps>', `
        vec3 up = normalize(vNormal);
        vec3 ex = normalize((viewMatrix * vec4(1., 0., 0., 0.)).xyz), ez = normalize((viewMatrix * vec4(0., 0., -1., 0.)).xyz);
        normal = normalize(up * bumped.z + (ex * bumped.x + ez * bumped.y) * .9);`);
  };
  return material;
}

/// Ripples as slopes, drawn once and slid over each other.
export const rippleTexture = (() => {
  let made = null;
  return () => {
    if (made) return made;
    const n = 256, data = new Uint8Array(n * n * 4), roll = dice('ripple');
    const waves = Array.from({ length: 34 }, () => ({ x: Math.round(between(roll, -9, 9)), y: Math.round(between(roll, -9, 9)), p: roll() * 6.28, a: between(roll, 0.3, 1) }))
      .filter((w) => w.x || w.y);
    for (let y = 0; y < n; y += 1) for (let x = 0; x < n; x += 1) {
      let sx = 0, sy = 0;
      for (const w of waves) {
        const f = Math.cos((w.x * x + w.y * y) / n * 6.28318 + w.p) * w.a / Math.hypot(w.x, w.y);
        sx += f * w.x; sy += f * w.y;
      }
      const i = (y * n + x) * 4;
      data[i] = clamp(128 + sx * 11, 0, 255); data[i + 1] = clamp(128 + sy * 11, 0, 255); data[i + 2] = 255; data[i + 3] = 255;
    }
    made = new THREE.DataTexture(data, n, n);
    made.wrapS = made.wrapT = THREE.RepeatWrapping;
    made.magFilter = THREE.LinearFilter; made.minFilter = THREE.LinearMipmapLinearFilter;
    made.generateMipmaps = true; made.anisotropy = 8; made.needsUpdate = true;
    return made;
  };
})();

export function waterMaterial(uniforms, [shallow, deep], flow, { still = false } = {}) {
  const material = new THREE.MeshStandardMaterial({
    color: 0xffffff, roughness: 0.08, metalness: 0, transparent: true, envMapIntensity: 1.25,
  });
  material.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, {
      ripple: { value: rippleTexture() }, clock: uniforms.clock, ice: still || !Math.hypot(...flow) ? ice : riverIce, snow, flow: { value: new THREE.Vector2(...flow) },
      shallow: { value: new THREE.Color(shallow) }, deep: { value: new THREE.Color(deep) },
    });
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>\n${still ? '' : 'attribute float shore;'} varying float vShore; varying vec3 vPlace;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>\n vShore = ${still ? '2.0' : 'shore'}; vPlace = (modelMatrix * vec4(position, 1.)).xyz;`);
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>
        varying float vShore; varying vec3 vPlace; uniform sampler2D ripple; uniform float clock, ice, snow; uniform vec2 flow; float frozen = 0.; uniform vec3 shallow, deep; ${NOISE}`)
      .replace('#include <map_fragment>', `
        float d = smoothstep(0., ${still ? '1.' : '5.'}, vShore);
        diffuseColor.rgb = mix(shallow, deep, d);
        diffuseColor.a = mix(.42, .93, smoothstep(-.4, 2.6, vShore));
        ${still ? '' : `
        float lap = vShore + (noise2(vPlace.xz * 1.3 + clock * .25) - .5) * .7 + sin(clock * .8) * .06;
        float foam = smoothstep(.02, .16, lap) * smoothstep(.55, .2, lap);
        diffuseColor.rgb = mix(diffuseColor.rgb, vec3(.93, .97, .96), foam * .55);
        diffuseColor.a = max(diffuseColor.a, foam * .6);`}
        // It freezes from the bank out, and the snow drifts over it.
        frozen = smoothstep(0., .25, ice * 1.3 - ${still ? '.0' : 'smoothstep(1., 9., vShore) * .55'} - fbm(vPlace.xz * .35) * .4);
        float swept = smoothstep(.42, .62, fbm(vPlace.xz * vec2(.22, .5) + 8.)) * snow;
        float veins = smoothstep(.03, 0., abs(noise2(vPlace.xz * .55) - .5)) * .5;
        diffuseColor.rgb = mix(diffuseColor.rgb, mix(vec3(.50, .66, .72) + veins * .2, vec3(.78, .84, .90), swept), frozen);
        diffuseColor.a = mix(diffuseColor.a, .97, frozen);`)
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\n roughnessFactor = mix(roughnessFactor, .45, frozen);')
      .replace('#include <normal_fragment_maps>', `
        vec2 w = vPlace.xz;
        vec2 slope = (texture2D(ripple, w * ${still ? '.21' : '.085'} - flow * clock * .085).xy + texture2D(ripple, w.yx * ${still ? '.33' : '.17'} + vec2(clock * .012, clock * -.009) - flow.yx * clock * .1).xy - 1.) * ${still ? '.16' : '.24'};
        slope *= 1. - frozen * .96;
        normal = normalize((viewMatrix * vec4(slope.x, 1., slope.y, 0.)).xyz);`);
  };
  material.customProgramCacheKey = () => (still ? 'pool' : 'water');
  return material;
}
