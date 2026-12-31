// What closes the plot off, and the ways in through it.
//
// A fence is laid out once — runs between openings, posts at even bays, leaves
// at the openings — and then drawn in whatever it is made of. Solid ones are
// built bay by bay with the ground, so that they step nowhere and float
// nowhere on a slope.

import * as THREE from 'three';
import { Build, dice, plain, surface } from './kit.js';
import { mat } from './parts.js';
import { dots, hedge, plants } from './plants.js';

const v = (x, y, z) => new THREE.Vector3(x, y, z);
const clamp = (t, a = 0, b = 1) => Math.min(b, Math.max(a, t));

let netting = null;
/// Woven wire, as a picture of it: the real thing is thinner than a pixel.
function wire() {
  if (netting) return netting;
  const s = 64, canvas = document.createElement('canvas');
  canvas.width = canvas.height = s;
  const ctx = canvas.getContext('2d');
  ctx.strokeStyle = 'rgba(214,222,222,.95)'; ctx.lineWidth = 5;
  for (const [a, b, c, d] of [[0, 0, s, s], [0, s, s, 0]]) { ctx.beginPath(); ctx.moveTo(a, b); ctx.lineTo(c, d); ctx.stroke(); }
  const map = new THREE.CanvasTexture(canvas);
  map.wrapS = map.wrapT = THREE.RepeatWrapping;
  map.repeat.setScalar(1 / 0.13);
  map.colorSpace = THREE.SRGBColorSpace; map.anisotropy = 8;
  netting = new THREE.MeshStandardMaterial({ map, transparent: true, depthWrite: false, side: THREE.DoubleSide, roughness: 0.5, metalness: 0.3 });
  return netting;
}

const wood = () => surface('timber', 0xa98a63, { turn: true }), pale = () => plain(0xf0ece2, { rough: 0.6 });
const stain = () => surface('timber', 0x8d6a47, { turn: true }), sheet = () => surface('metal', 0x86a092, { rough: 0.5, metal: 0.25, bump: 1.2 });
const iron = () => plain(0x4b5655, { rough: 0.5, metal: 0.5 });

/// Height, posts and how far apart, and what the leaves of a gate are filled
/// with.
const LOOKS = {
  rails: { tall: 1.25, post: 0.13, bay: 2.3, timber: wood, fill: 'brace', rails: [0.35, 0.72, 1.09], rail: [0.035, 0.12] },
  paddock: { tall: 1.15, post: 0.13, bay: 2.3, timber: wood, fill: 'brace', rails: [0.4, 0.72, 1.02], rail: [0.035, 0.12] },
  garden: { tall: 0.95, post: 0.09, bay: 1.9, timber: wood, leaf: pale, fill: 'brace', rails: [0.28, 0.72], rail: [0.05, 0.05], railOf: pale, pickets: { every: 0.17, wide: 0.085, of: pale, point: false } },
  picket: { tall: 1.1, post: 0.11, bay: 2, timber: pale, fill: 'pickets', rails: [0.3, 0.82], rail: [0.05, 0.07], pickets: { every: 0.16, wide: 0.09, of: pale, point: true } },
  boards: { tall: 1.8, post: 0.13, bay: 2.4, timber: stain, fill: 'boards', rails: [0.35, 1.45], rail: [0.045, 0.09], pickets: { every: 0.152, wide: 0.14, of: stain, point: false }, cap: 0.16 },
  metal: { tall: 1.8, post: 0.08, bay: 2.5, timber: iron, fill: 'sheet', rails: [0.4, 1.4], rail: [0.035, 0.05], panel: sheet, cap: 0.07 },
  mesh: { tall: 1.5, post: 0.07, bay: 2.5, timber: iron, fill: 'mesh', rails: [0.08, 1.46], rail: [0.03, 0.03], net: true },
  hedge: { tall: 1.5, post: 0, bay: 0.92, timber: pale, fill: 'pickets' },
  stone: { tall: 0.9, post: 0, bay: 2.6, timber: wood, fill: 'brace', wall: 0.38 },
};
const WAY = 2.1, WICKET = 0.75;

/// Where a fence has to open: anywhere a path or the drive goes through it.
function openings(plan, a, b) {
  const found = [];
  const dx = b.x - a.x, dy = b.y - a.y, length = Math.hypot(dx, dy);
  for (const path of plan.paths) {
    const width = path.width + (path.service ? 0.9 : 0.35);
    for (let i = 0; i + 1 < path.points.length; i += 1) {
      const p = path.points[i], q = path.points[i + 1];
      const ex = q.x - p.x, ey = q.y - p.y, det = dx * ey - dy * ex;
      if (Math.abs(det) < 1e-9) continue;
      const t = ((p.x - a.x) * ey - (p.y - a.y) * ex) / det, s = ((p.x - a.x) * dy - (p.y - a.y) * dx) / det;
      if (s > -0.02 && s < 1.02 && t >= 0 && t <= 1) found.push([t * length - width / 2, t * length + width / 2]);
    }
  }
  return found;
}

/// How far it is straight on from a gate.
function pathFrom(plan, gate) {
  const path = gate && plan.paths.find((p) => Math.hypot(p.points[0].x - gate.x, p.points[0].y - gate.y) < 0.05);
  return path ? Math.hypot(path.points[1].x - path.points[0].x, path.points[1].y - path.points[0].y) : 9;
}

/// Every fence of the plan. Those round something inside the plot come one by
/// one, each knowing where it is: they go when the ground under them does.
export function fences(land) {
  const { fences: all } = land.plan, group = new THREE.Group();
  group.add(raise(land, all.filter((f) => f.type === 'perimeter')));
  for (const fence of all.filter((f) => f.type !== 'perimeter')) {
    const part = raise(land, [fence]), n = fence.points.length;
    part.userData.along = fence.points.flatMap((p, i) => {
      const q = fence.points[(i + 1) % n], steps = Math.max(1, Math.ceil(Math.hypot(q.x - p.x, q.y - p.y)));
      return Array.from({ length: steps }, (_, k) => ({ x: p.x + (q.x - p.x) * k / steps, y: p.y + (q.y - p.y) * k / steps }));
    });
    group.add(part);
  }
  return group;
}

function raise(land, list) {
  const { plan } = land, b = new Build(), bushes = [], climbers = [], roll = dice(list[0]?.id ?? 'fence');
  const inside = (x, y) => {
    let hit = false;
    const points = plan.boundary;
    for (let i = 0, j = points.length - 1; i < points.length; j = i, i += 1) {
      const p = points[i], q = points[j];
      if ((p.y > y) !== (q.y > y) && x < (q.x - p.x) * (y - p.y) / (q.y - p.y) + p.x) hit = !hit;
    }
    return hit;
  };
  const isStanding = (fence) => fence.style !== 'none';

  for (const fence of list.filter(isStanding)) {
    const isEdge = fence.type === 'perimeter';
    const look = isEdge ? LOOKS[fence.style] ?? LOOKS.rails : fence.type === 'paddock' ? LOOKS.paddock : LOOKS.garden;
    const points = fence.closed ? [...fence.points, fence.points[0]] : fence.points;
    const { tall } = look;

    for (let i = 0; i + 1 < points.length; i += 1) {
      const p = points[i], q = points[i + 1], length = Math.hypot(q.x - p.x, q.y - p.y);
      if (length < 0.05) continue;
      const along = { x: (q.x - p.x) / length, z: (q.y - p.y) / length }, turn = Math.atan2(-along.z, along.x);
      const at = (s) => ({ x: p.x + along.x * s, z: p.y + along.z * s });
      const ground = (s) => { const { x, z } = at(s); return land.height(x, z); };
      // To the side the plot is on.
      const inward = inside((p.x + q.x) / 2 - along.z, (p.y + q.y) / 2 + along.x) ? 1 : -1;

      const here = (gate) => {
        if (!isEdge || !gate) return null;
        const s = (gate.x - p.x) * along.x + (gate.y - p.y) * along.z, aside = Math.abs((gate.x - p.x) * along.z - (gate.y - p.y) * along.x);
        return aside < 0.05 && s > -0.05 && s < length + 0.05 ? s : null;
      };
      const drive = here(plan.gate), wicket = here(plan.wicket);
      let gaps = openings(plan, p, q);
      if (drive !== null) gaps.push([drive - WAY, drive + WAY]);
      if (wicket !== null) gaps = [...gaps.filter(([s, e]) => e < wicket - 1 || s > wicket + 1), [wicket - WICKET, wicket + WICKET]];
      gaps = gaps.map(([s, e]) => [clamp(s, 0, length), clamp(e, 0, length)]).filter(([s, e]) => e - s > 0.2).sort((m, n) => m[0] - n[0]);
      const joined = [];
      for (const gap of gaps) {
        const last = joined[joined.length - 1];
        if (last && gap[0] < last[1] + 0.5) last[1] = Math.max(last[1], gap[1]); else joined.push([...gap]);
      }

      // A solid strip between two places, following the ground.
      const slab = (of, s, e, low, high, thick, aside = 0) => {
        const l = at(s), r = at(e), hl = ground(s), hr = ground(e), nx = -along.z, nz = along.x;
        const corner = (m, h, y, k) => v(m.x + nx * (aside + k * thick / 2), h + y, m.z + nz * (aside + k * thick / 2));
        const [a0, a1, b1, b0] = [corner(l, hl, low, 1), corner(r, hr, low, 1), corner(r, hr, high, 1), corner(l, hl, high, 1)];
        const [c0, c1, d1, d0] = [corner(l, hl, low, -1), corner(r, hr, low, -1), corner(r, hr, high, -1), corner(l, hl, high, -1)];
        b.face(of, [a0, a1, b1, b0]); b.face(of, [c1, c0, d0, d1]);
        b.face(of, [b0, b1, d1, d0]); b.face(of, [c0, c1, a1, a0]);
        b.face(of, [a1, c1, d1, b1]); b.face(of, [c0, a0, b0, d0]);
      };
      const post = (s, high, wide = look.post) => {
        const { x, z } = at(s);
        b.at(x, ground(s) - 0.25, z, turn, () => b.box(look.timber(), wide, high + 0.25, wide));
      };
      const pillar = (s, high, wide = 0.56) => {
        const { x, z } = at(s);
        b.at(x, ground(s) - 0.25, z, turn, () => {
          b.box(mat.stone(), wide, high + 0.25, wide);
          b.box(mat.concrete(0xd8d2c4), wide + 0.12, 0.09, wide + 0.12, 0, high + 0.25, 0);
        });
      };

      const runs = [];
      let from = 0;
      for (const [s, e] of joined) { runs.push([from, s]); from = e; }
      runs.push([from, length]);
      for (const [s, e] of runs) {
        if (e - s < 0.15) continue;
        const bays = Math.max(1, Math.round((e - s) / look.bay)), place = (n) => s + (e - s) * n / bays;
        if (look === LOOKS.hedge) {
          const h0 = s > 0.01 ? 0.12 : -0.2, h1 = e < length - 0.01 ? 0.12 : -0.2;
          for (let n = 0; n < bays; n += 1) {
            const mid = (place(n) + place(n + 1)) / 2, { x, z } = at(mid);
            bushes.push({ x, y: ground(mid) - 0.04, z, ry: turn + (roll() < 0.5 ? Math.PI : 0), s: 1, sy: tall / 1.5 * (0.98 + roll() * 0.05) });
            const l = Math.max(s + h0, place(n)), r = Math.min(e - h1, place(n + 1));
            if (r > l) slab(plain(0x3d5727, { rough: 1 }), l, r, -0.2, tall - 0.17, 0.5);
          }
          continue;
        }
        if (look.wall) {
          // Ends run into pillars: at the corners, and either side of a way in.
          const first = s > 0.01 ? s + 0.3 : s, final = e < length - 0.01 ? e - 0.3 : e, l = first + 0.2, r = final - 0.2;
          // Those at a way in stand beside it, not in it.
          pillar(first, 1.12);
          if (e < length - 0.01 || (!fence.closed && i + 2 === points.length)) pillar(final, 1.12);
          for (let n = 0; n < bays && r > l; n += 1) {
            const m0 = l + (r - l) * n / bays, m1 = l + (r - l) * (n + 1) / bays;
            slab(mat.stone(), m0, m1, -0.3, tall, look.wall);
            slab(mat.concrete(0xd8d2c4), m0, m1, tall, tall + 0.08, look.wall + 0.1);
          }
          continue;
        }
        for (let n = 0; n <= bays; n += 1) post(place(n), look.cap ? tall - 0.03 : tall + 0.1);
        for (let n = 0; n < bays; n += 1) {
          const l = at(place(n)), r = at(place(n + 1)), hl = ground(place(n)), hr = ground(place(n + 1));
          for (const h of look.rails) b.bar((look.railOf ?? look.timber)(), [l.x, hl + h, l.z], [r.x, hr + h, r.z], ...look.rail);
          if (look.panel) slab(look.panel(), place(n), place(n + 1), 0.05, tall - 0.04, 0.02, -inward * 0.07);
          if (look.net) b.face(wire(), [v(l.x, hl + 0.08, l.z), v(r.x, hr + 0.08, r.z), v(r.x, hr + 1.46, r.z), v(l.x, hl + 1.46, l.z)]);
          if (look.cap) slab(look.timber(), place(n), place(n + 1), tall - 0.03, tall + 0.02, look.cap);
        }
        if (look.pickets) {
          const { every, wide, of, point } = look.pickets, count = Math.max(1, Math.round((e - s - wide) / every));
          const aside = look.cap ? -inward * 0.045 : inward * -0.055;
          for (let n = 0; n <= count; n += 1) {
            const s0 = s + wide / 2 + (e - s - wide) * n / count, { x, z } = at(s0), high = tall - (look.cap ? 0.09 : 0.06);
            b.at(x - along.z * aside, ground(s0) + 0.06, z + along.x * aside, turn, () => {
              if (!point) b.box(of(), wide, high, 0.022);
              else b.extrude(of(), [[-wide / 2, 0], [wide / 2, 0], [wide / 2, high - 0.08], [0, high], [-wide / 2, high - 0.08]], -0.011, 0.011);
            });
          }
        }
      }

      // The ways in: leaves standing open, between posts of their own.
      const bearing = look === LOOKS.stone || look === LOOKS.hedge;
      for (const [s, e] of joined) {
        const own = wicket !== null && wicket > s && wicket < e, main = drive !== null && drive > s && drive < e;
        const wide = e - s, twin = wide > 2.4, leaf = twin ? wide / 2 : wide, h = main && tall > 1.6 ? tall : Math.min(tall, own ? 1.15 : tall) - 0.2;
        // Right back against the fence where there is no room to swing.
        const room = !isEdge ? 9 : pathFrom(plan, main ? plan.gate : own ? plan.wicket : null), swung = room > leaf + 0.4 ? 1.25 : Math.PI - 0.1;
        const inset = 0.05;
        const hang = (hinge, dir) => {
          const { x, z } = at(hinge + dir * inset), swing = (isEdge ? inward : 1) * dir * -swung, w = leaf - inset - 0.06;
          const of = (look.leaf ?? look.timber)();
          b.at(x, ground(hinge) + 0.12, z, turn + (dir < 0 ? Math.PI : 0) + swing, () => {
            for (const y of [0.05, h / 2, h - 0.08]) b.box(of, w, 0.09, 0.04, w / 2 + 0.05, y, 0);
            for (const u of [0.08, w]) b.box(of, 0.09, h, 0.045, u, 0, 0);
            if (look.fill === 'brace') b.bar(of, [0.1, 0.08, 0], [w - 0.02, h - 0.06, 0], 0.07, 0.035);
            else if (look.fill === 'mesh') b.face(wire(), [v(0.1, 0.06, 0.024), v(w - 0.04, 0.06, 0.024), v(w - 0.04, h - 0.04, 0.024), v(0.1, h - 0.04, 0.024)]);
            else if (look.fill === 'sheet') b.box(sheet(), w - 0.02, h - 0.05, 0.016, w / 2 + 0.05, 0.02, -0.034);
            else {
              const solid = look.fill === 'boards', every = solid ? 0.15 : 0.16, count = Math.max(1, Math.round((w - 0.1) / every));
              for (let n = 0; n <= count; n += 1) b.box(of, solid ? 0.137 : 0.085, h + (solid ? 0 : 0.06), 0.02, 0.09 + (w - 0.08) * n / count, 0.015, -0.036);
            }
          });
        };
        // A wall has its pillars to hang them from, a hedge nothing.
        if (look === LOOKS.hedge && !own) for (const u of [s, e]) post(u, 1.75, 0.2);
        if (!bearing && !own) for (const u of [s, e]) post(u, tall + (main ? 0.42 : 0.28), look.post + (main ? 0.09 : 0.03));
        if (own) arch(b, { at, ground, turn, s, e, look, inward, climbers });
        hang(s, 1);
        if (twin) hang(e, -1);
      }
    }
  }
  const group = b.finish();
  if (bushes.length) group.add(hedge(bushes));
  if (climbers.length) {
    const roses = [];
    for (const c of climbers) for (let n = 0; n < 9; n += 1) {
      const a = roll() * 6.3, up = roll() * 1.7 - 0.7, r = c.height * 0.46, flat = Math.cos(up) * r;
      roses.push({ x: c.x + Math.cos(a) * flat, y: c.y + c.height * 0.5 + Math.sin(up) * r, z: c.z + Math.sin(a) * flat, s: 0.035 + roll() * 0.025, color: roll() < 0.6 ? 0xd9607a : 0xf0b6c0 });
    }
    group.add(plants('climber', climbers), dots(roses, 'flower'));
  }
  return group;
}

/// Over the gate that leads to the front door, so that it is seen from the
/// road which of the two it is: a pergola with something growing up it, or a
/// little roof where the fence is a tall one.
function arch(b, { at, ground, turn, s, e, look, climbers }) {
  const mid = (s + e) / 2, { x, z } = at(mid), half = (e - s) / 2 + (look === LOOKS.stone ? 0.3 : 0.03), y = ground(mid);
  const roofed = look.tall > 1.6, of = look === LOOKS.metal || look === LOOKS.mesh ? iron() : look.timber(), deep = roofed ? 0.42 : 0.4, top = 2.25;
  b.at(x, y, z, turn, () => {
    if (look === LOOKS.stone) for (const side of [-1, 1]) b.box(of, 0.13, 1.1, 0.13, side * half, 1.21, 0);
    else for (const side of [-1, 1]) for (const k of [-1, 1]) b.box(of, 0.11, top + 0.25 + 0.06, 0.11, side * half, -0.25, k * deep);
    const reach = half + 0.28;
    if (roofed) {
      for (const k of [-1, 1]) b.box(of, reach * 2, 0.12, 0.08, 0, top - 0.06, k * deep);
      const roof = look === LOOKS.metal ? sheet() : mat.shingle(0x9a6a50), eave = deep + 0.3, rise = 0.42;
      for (const k of [-1, 1]) {
        // Up from the eaves to the ridge; the two meet on it and nowhere else.
        const n = [0, eave, k * rise], l = Math.hypot(eave, rise), t = 0.05;
        const low = [top + 0.02, k * eave], high = [top + 0.02 + rise, 0], up = [n[1] / l * t, n[2] / l * t];
        const X = reach + 0.1, c = (sx, [yy, zz], lift) => v(sx * X, yy + (lift ? up[0] : 0), zz + (lift ? up[1] : 0));
        const sheetOf = (lift, flip) => {
          const ring = [c(-k, low, lift), c(k, low, lift), c(k, high, lift), c(-k, high, lift)];
          b.face(roof, flip ? ring.reverse() : ring);
        };
        sheetOf(true, false); sheetOf(false, true);
        b.face(of, [c(-k, low, false), c(k, low, false), c(k, low, true), c(-k, low, true)]);
        for (const side of [-1, 1]) {
          const ring = [c(side, low, false), c(side, high, false), c(side, high, true), c(side, low, true)];
          b.face(of, side * k > 0 ? ring : ring.reverse());
        }
      }
      return;
    }
    const over = look === LOOKS.stone ? 0.3 : deep;
    // One post a side carries a cross-piece, and that carries the beams.
    if (look === LOOKS.stone) for (const side of [-1, 1]) b.box(of, 0.1, 0.1, over * 2 + 0.24, side * half, top - 0.04, 0);
    for (const k of [-1, 1]) b.box(of, reach * 2, 0.11, 0.07, 0, top + 0.06, k * over);
    for (let n = 0; n < 7; n += 1) {
      const u = -reach + 0.08 + (reach * 2 - 0.16) * n / 6;
      b.box(of, 0.05, 0.09, over * 2 + 0.55, u, top + 0.17, 0);
    }
  });
  if (roofed || look === LOOKS.mesh) return;
  // Up one side and along the top.
  const put = (u, up, height, color) => { const p = at(mid + u); climbers.push({ x: p.x, y: y + up, z: p.z, height, color }); };
  const from = look === LOOKS.stone ? 1.2 : 0;
  for (const [u, up, size] of [[half + 0.12, from, 1.05], [half + 0.1, 1.05, 0.95], [half - 0.1, 1.85, 0.85], [half * 0.25, 2.15, 0.62], [-half * 0.55, 2.2, 0.5]]) if (up >= from) put(u, up, size);
}
