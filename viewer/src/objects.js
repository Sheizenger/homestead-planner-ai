// One builder per kind of thing in the catalogue.
//
// Each is given its footprint and draws inside it, standing on y = 0. A
// building is always drawn facing +z — which side of the plot that turns out
// to be was decided in HomesteadCore, from where its path arrives.

import * as THREE from 'three';
import { Build, between, clearGlass, dice, indoors, livedIn, pick, plain, summerOnly, surface } from './kit.js';
import { dots, plants, tufts, wheatClumps } from './plants.js';
import { hayRows, waterMaterial } from './land.js';
import {
  bales, barnDoors, barrel, car, chimney, doorAt, flue, gabled, cow, goat, hen, leanTo, logs, lounger, mat, parasol, pig, pitched,
  plinth, pot, rabbit, rowboat, steps, table, tractor, walls, windowAt,
} from './parts.js';

const v = (x, y, z) => new THREE.Vector3(x, y, z);
const clamp = (t, a, b) => Math.min(b, Math.max(a, t));

// MARK: - Homes

const HOUSES = [
  { wall: 0xf1ebdd, roof: 0x4d5358, door: 0x7a4a2c, shutter: 0x6f8574 },
  { wall: 0xe9dcc0, roof: 0x8a4b38, door: 0x4f6b57, shutter: 0x4f6b57 },
  { wall: 0xdfe4e2, roof: 0x434a52, door: 0x9a4a3a, shutter: 0x4d6272 },
];

function house(b, c) {
  const look = HOUSES[Math.floor(c.roll() * HOUSES.length)];
  const siding = mat.siding(look.wall), roof = mat.shingle(look.roof), trim = mat.trim();
  const porch = clamp(c.d * 0.17, 1.2, 2);
  const w = c.w - 0.7, d = c.d - 0.7 - porch, first = clamp(2.75 + d * 0.09, 3, 3.8), rise = (d / 2) * 0.84;
  // A second storey is the first again, a little lower, under the same roof.
  const upper = c.object.floors > 1 ? 2.75 : 0, wall = first + upper;
  b.at(0, 0, -porch / 2, 0, () => {
    const base = plinth(b, c, w + 0.16, d + 0.16, 0.42);
    gabled(b, { w, d, wall, rise, along: 'x', base, walls: siding, roof, trim, over: 0.5, gableOver: 0.45 });
    b.at(0, base, 0, 0, () => {
      const shutters = mat.boards(look.shutter);
      // The front: a door under the porch, windows either side.
      walls(b, w, d, [0], (width) => {
        doorAt(b, 0, 1.02, 2.12, { door: mat.boards(look.door), glazed: true });
        const bays = Math.max(1, Math.floor((width / 2 - 1.3) / 2.3));
        for (let i = 0; i < bays; i += 1) for (const s of [-1, 1]) {
          windowAt(b, s * (1.35 + (width / 2 - 1.7) * (i + 0.6) / bays), 0.85, 1.05, 1.4, { shutters });
          if (upper) windowAt(b, s * (1.35 + (width / 2 - 1.7) * (i + 0.6) / bays), first + 0.75, 1.05, 1.3, { shutters });
        }
        if (upper) windowAt(b, 0, first + 0.75, 1.05, 1.3, { shutters });
      });
      walls(b, w, d, [2], (width) => {
        const n = Math.max(2, Math.round(width / 3));
        for (let i = 0; i < n; i += 1) for (const y of upper ? [0, first - 0.1] : [0]) windowAt(b, (i - (n - 1) / 2) * (width - 1.6) / n, y + 0.85, 1.1, 1.3);
      });
      walls(b, w, d, [1, 3], (width) => {
        for (const s of [-1, 1]) for (const y of upper ? [0, first - 0.1] : [0]) windowAt(b, s * width * 0.24, y + 0.85, 1, 1.35, { shutters });
        if (rise > 2) windowAt(b, 0, wall + 0.35, 0.95, 1.15);
      });
      // Dormers, one over each front bay.
      const pitch = rise / (d / 2);
      const n = upper || c.panels === 1 ? 0 : w > 9 ? 2 : 1;
      for (let i = 0; i < n; i += 1) {
        const x = n === 1 ? 0 : (i ? 1 : -1) * w * 0.27, out = d / 2 - 0.55, y = wall + 0.55 * pitch - 0.1;
        const deep = Math.min(1.45 / pitch + 0.55, d / 2 - 0.4);
        b.at(x, y, out - deep / 2, 0, () => {
          gabled(b, { w: 1.65, d: deep, wall: 1.35, rise: 0.62, along: 'z', walls: siding, roof, trim, over: 0.22, gableOver: 0.22, corners: false });
          b.at(0, 0, deep / 2, 0, () => windowAt(b, 0, 0.28, 0.85, 0.92, { sill: false }));
        });
      }
      chimney(b, w * 0.3, (c.panels === -1 ? 1 : -1) * d * 0.18, wall, wall + rise + 0.75);
    });
    // The porch.
    const pw = Math.min(w * 0.62, 6.4), z = d / 2 + porch / 2 + 0.05, deck = mat.deck(0xb08a5e);
    b.box(mat.stone(), pw - 0.2, base - 0.08 - c.low + 0.2, porch - 0.1, 0, c.low - 0.2, z);
    b.box(deck, pw, 0.09, porch + 0.1, 0, base - 0.08, z);   // Boards lie on the plinth's lip, not level with it.
    const posts = Math.max(2, Math.round(pw / 2.2) + 1), high = 2.45;
    for (let i = 0; i < posts; i += 1) {
      const x = -pw / 2 + 0.12 + (pw - 0.24) * i / (posts - 1);
      b.box(trim, 0.15, high, 0.15, x, base, z + porch / 2 - 0.08);
      if (i + 1 < posts) {
        const next = -pw / 2 + 0.12 + (pw - 0.24) * (i + 1) / (posts - 1);
        if (Math.abs((x + next) / 2) > 0.7) {
          b.bar(trim, [x, base + 0.85, z + porch / 2 - 0.08], [next, base + 0.85, z + porch / 2 - 0.08], 0.07);
          for (let k = 1; k < 9; k += 1) b.box(trim, 0.035, 0.85, 0.035, x + (next - x) * k / 9, base, z + porch / 2 - 0.08);
        }
      }
    }
    b.box(trim, pw + 0.1, 0.16, 0.14, 0, base + high, z + porch / 2 - 0.08);
    b.at(0, 0, z, 0, () => leanTo(b, { w: pw, d: porch, front: high + 0.18, back: high + 0.62, base, roof: mat.sheet(look.roof), trim, over: 0.28, open: true }));
    steps(b, 0, d / 2 + porch + 0.1, base, 1.6, c);
    for (const s of [-1, 1]) b.at(s * (pw / 2 - 0.5), base, z + porch * 0.1, 0, () => pot(b, 0, 0, 0.2));
  });
  c.solarRoof = { width: w * 0.9, half: d / 2, rise, eaves: 0.42 + wall, x: 0, z: -porch / 2 };
  const beds = [];
  for (const s of [-1, 1]) for (let i = 0; i < 5; i += 1) beds.push({ x: s * (c.w / 2 - 0.6 - i * 0.45), z: c.d / 2 - porch - 0.05, y: 0, height: between(c.roll, 0.5, 0.85) });
  c.add(plants('bush', beds.filter((p) => Math.abs(p.x) > Math.min(w * 0.31, 3.2) + 0.3), { as: 'ever' }));
}

/// Two wings meeting at a corner, courtyard to the south-east — the outline
/// `LShape` publishes, so what is drawn is what is measured and clicked.
function houseL(b, c) {
  const look = HOUSES[Math.floor(c.roll() * HOUSES.length)];
  const siding = mat.siding(look.wall), roof = mat.shingle(look.roof), trim = mat.trim();
  const wing = Math.min(c.w, c.d) * 0.45, first = 3.1, upper = c.object.floors > 1 ? 2.75 : 0, wall = first + upper, rise = (wing / 2) * 0.86, base = 0.42, o = 0.2;
  // The same row of windows on each storey.
  const storeys = upper ? [0, first - 0.1] : [0], rows = (x, y, w, h, more) => { for (const up of storeys) windowAt(b, x, y + up, w, h, more); };
  const nz = -c.d / 2 + wing / 2, wx = -c.w / 2 + wing / 2;
  const bar = (w, d, x, z) => b.box(mat.stone(), w, base - c.low + 0.25, d, x, c.low - 0.25, z);
  bar(c.w - o, wing - o + 0.12, 0, nz);
  bar(wing - o + 0.12, c.d - wing, wx, wing / 2 - 0.05);
  const shutters = mat.boards(look.shutter);
  b.at(0, 0, nz, 0, () => gabled(b, { w: c.w - o * 2, d: wing - o, wall, rise, along: 'x', base, walls: siding, roof, trim, over: 0.45 }));
  // The second wing runs in under the first one's ridge, which is what gives
  // the roof its valley.
  const long = c.d - wing / 2 - o;
  b.at(wx, 0, -c.d / 2 + wing / 2 + long / 2, 0, () => gabled(b, { w: wing - o, d: long, wall, rise, along: 'z', base, walls: siding, roof, trim, over: 0.45 }));
  const face = (x, z, turn, draw) => b.at(x, base, z, turn, draw);
  const court = c.w - wing;
  // Inside the courtyard: the front door, and a wall of glass onto the terrace.
  face(-c.w / 2 + wing + court / 2, -c.d / 2 + wing - o / 2, 0, () => {
    doorAt(b, -court * 0.28, 1.02, 2.12, { door: mat.boards(look.door), glazed: true });
    // As many glass doors as the wall right of the entrance really has room for.
    const free = court * 0.78 - 1.15, n = Math.max(1, Math.floor(free / 2)), left = court * -0.28 + 0.75;
    for (let i = 0; i < n; i += 1) {
      windowAt(b, left + free * (i + 0.5) / n, 0.15, Math.min(1.6, free / n - 0.4), 2.1, { sill: false });
      if (upper) windowAt(b, left + free * (i + 0.5) / n, first + 0.75, Math.min(1.1, free / n - 0.4), 1.3);
    }
    if (upper) windowAt(b, -court * 0.28, first + 0.75, 1, 1.3);
  });
  face(-c.w / 2 + wing - o / 2, (wing) / 2, Math.PI / 2, () => {
    for (let i = 0; i < Math.max(1, Math.floor((c.d - wing) / 2.8)); i += 1) rows((i - (Math.floor((c.d - wing) / 2.8) - 1) / 2) * 2.4, 0.75, 1.1, 1.4);
  });
  face(wx, c.d / 2 - o, 0, () => { rows(0, 0.8, 1.5, 1.45, { shutters }); windowAt(b, 0, wall + 0.2, 0.85, 0.95); });
  face(0, -c.d / 2 + o / 2, Math.PI, () => { for (let x = -c.w / 2 + 1.8; x < c.w / 2 - 1; x += 2.7) rows(x, 0.85, 1.05, 1.3); });
  face(-c.w / 2 + o / 2, 0, -Math.PI / 2, () => { for (let x = -c.d / 2 + 1.8; x < c.d / 2 - 1; x += 2.7) rows(x, 0.85, 1.05, 1.3); });
  face(c.w / 2 - o, nz, Math.PI / 2, () => { rows(0, 0.8, 1.3, 1.4, { shutters }); windowAt(b, 0, wall + 0.2, 0.85, 0.95); });
  // The terrace in the corner.
  const tw = court - 0.6, td = c.d - wing - 0.6, tx = -c.w / 2 + wing + tw / 2, tz = -c.d / 2 + wing + td / 2;
  b.box(mat.deck(0xb08a5e), tw, 0.24 - c.low, td, tx, c.low, tz);
  if (tw > 3 && td > 2.4) b.at(0, 0.24, 0, 0, () => { table(b, tx + tw * 0.12, tz + td * 0.12, 0.2); });
  chimney(b, c.w * 0.18, nz + (c.panels === -1 ? 1 : -1) * wing * 0.16, base + wall, base + wall + rise + 0.8);
  // Only the length of the slope the other wing leaves clear.
  c.solarRoof = c.panels === 1
    ? { width: court - rise * 0.9, half: (wing - o) / 2, rise, eaves: base + wall, x: (wing + rise * 0.6) / 2, z: nz }
    : { width: c.w * 0.86, half: (wing - o) / 2, rise, eaves: base + wall, x: 0, z: nz };
  c.add(plants('bush', [0, 1, 2].map((i) => ({ x: c.w / 2 - 0.6, z: -c.d / 2 + wing + 0.6 + i * 0.9, height: 0.75 })), { as: 'ever' }));
}

function banya(b, c) {
  const log = surface('timber', 0xc49a63), roof = mat.shingle(0x5d4a3c);
  const porch = Math.min(1.3, c.d * 0.28), w = c.w - 0.5, d = c.d - 0.5 - porch, wall = 2.35, rise = w * 0.32, base = plinth(b, c, w, c.d - 0.4, 0.24);
  b.at(0, base, 0, 0, () => {
    // Round logs, crossing at the corners.
    const r = 0.13;
    for (let y = r; y < wall; y += r * 1.86) {
      for (const s of [-1, 1]) {
        b.tilt(0, y, -porch / 2 + s * (d / 2 - r), 0, 0, Math.PI / 2, () => b.tube(log, r, r, w + 0.3, 0, -(w + 0.3) / 2, 0, 9));
        b.tilt(s * (w / 2 - r), y + r * 0.93, -porch / 2, Math.PI / 2, 0, 0, () => b.tube(log, r, r, d + 0.3, 0, -(d + 0.3) / 2, 0, 9));
      }
    }
    b.box(log, w - 0.3, wall, d - 0.3, 0, 0, -porch / 2);
    for (const s of [1, -1]) {
      const z = -porch / 2 + s * (d / 2 - 0.1), p = [v(-w / 2, wall, z), v(w / 2, wall, z), v(0, wall + rise, z)];
      b.face(mat.boards(0xb58a58), s > 0 ? p : [p[1], p[0], p[2]]);
    }
    pitched(b, { half: w / 2, z0: -porch / 2 - d / 2, z1: d / 2 + porch / 2, eaves: wall, rise, roof, edge: mat.timber(0x8a6847), over: 0.35, gable: 0.2 });
    b.at(0, 0, d / 2 - porch / 2, 0, () => { doorAt(b, -w * 0.18, 0.85, 1.9, { trim: mat.timber(0x8a6847), door: mat.boards(0x7a5432) }); windowAt(b, w * 0.24, 1, 0.6, 0.6, { trim: mat.timber(0x8a6847), bars: false, sill: false }); });
    for (const s of [-1, 1]) b.box(mat.post(0xa57b4c), 0.15, wall, 0.15, s * (w / 2 - 0.12), 0, d / 2 + porch / 2 - 0.1);
    b.box(mat.deck(), w * 0.42, 0.06, 0.34, w * 0.22, 0.4, d / 2 - porch * 0.2);
    flue(b, w * 0.22, -d * 0.3, wall, wall + rise + 0.75);
  });
  steps(b, -w * 0.18, c.d / 2 - 0.25, base, 1, c, mat.deck());
  barrel(b, w / 2 - 0.1, c.d / 2 - 0.15, 0.24, 0.7);
  c.smoke = { x: w * 0.22, y: base + wall + rise + 1.1, z: -d * 0.3, amount: 0.8 };
}

// MARK: - Working buildings

function garage(b, c) {
  const w = c.w - 0.5, d = c.d - 0.6, wall = 2.75, rise = w * 0.24, base = plinth(b, c, w + 0.1, d + 0.1, 0.12, mat.concrete());
  gabled(b, { w, d, wall, rise, along: 'z', base, walls: mat.siding(0xd5d8d4), roof: mat.shingle(0x4d5358), over: 0.35 });
  b.at(0, base, d / 2, 0, () => {
    // The roller door is most of the front: that is what says garage.
    const double = w > 4.6, dw = double ? Math.min(w - 1, 4.8) : Math.min(w - 0.7, 2.7), dh = 2.25;
    const panel = plain(0xf0eee8, { rough: 0.5 }), groove = plain(0xb9b8b2, { rough: 0.7 });
    b.box(groove, dw, dh, 0.05, 0, 0, 0);
    const cols = double ? 6 : 4;
    for (let r = 0; r < 5; r += 1) for (let i = 0; i < cols; i += 1) {
      const pw = dw / cols, x = -dw / 2 + pw * (i + 0.5);
      if (r === 3) b.box(plain(0x35505f, { rough: 0.1, metal: 0.3 }), pw - 0.12, dh / 5 - 0.12, 0.05, x, r * dh / 5 + 0.06, 0.02);
      else b.box(panel, pw - 0.05, dh / 5 - 0.04, 0.05, x, r * dh / 5 + 0.02, 0.02);
    }
    b.box(mat.trim(), dw + 0.36, 0.18, 0.12, 0, dh, 0.03);
    for (const s of [-1, 1]) b.box(mat.trim(), 0.18, dh, 0.12, s * (dw + 0.18) / 2, 0, 0.03);
    b.box(plain(0xffe9bf, { emissive: 0xffd48a, emissiveIntensity: 0.5 }), 0.14, 0.2, 0.12, 0, dh + 0.24, 0.05);
  });
  b.at(0, base, 0, 0, () => {
    walls(b, w, d, [1], (width) => { doorAt(b, width * 0.25, 0.9, 2.05, { door: plain(0x5d6b70, { rough: 0.6 }) }); windowAt(b, -width * 0.18, 1, 1.1, 0.9); });
    walls(b, w, d, [3], () => windowAt(b, 0, 1, 1.2, 0.9));
  });
  b.box(mat.concrete(), Math.min(w, 5.4), 0.06, 0.8, 0, 0, d / 2 + 0.35);
}

function barn(b, c) {
  const red = 0xa23d2e, boards = mat.boards(red), trim = mat.trim(), roof = mat.sheet(0x7d868a);
  const w = c.w - 0.7, d = c.d - 0.7, base = plinth(b, c, w + 0.14, d + 0.14, 0.3), h = w / 2, wall = 3.1;
  // A gambrel: steep below, shallow above, a loft's worth of room inside.
  const kx = h * 0.62, ky = wall + Math.min(2.5, h * 0.55), top = ky + kx * 0.42;
  b.at(0, base, 0, 0, () => {
    b.extrude(boards, [[-h, 0], [h, 0], [h, wall], [-h, wall]], -d / 2, d / 2);
    for (const s of [-1, 1]) {
      const z = s * d / 2, p = [v(-h, wall, z), v(h, wall, z), v(kx, ky, z), v(0, top, z), v(-kx, ky, z)];
      // From the level edge, whichever way round: the boards stand upright.
      b.face(boards, s > 0 ? p : [p[1], p[0], p[4], p[3], p[2]]);
    }
    const o = 0.42, t = 0.12, z0 = -d / 2 - o, z1 = d / 2 + o;
    const slope = (ax, ay, bx, by) => {
      for (const s of [-1, 1]) {
        const A = (z, u) => v(s * ax, ay + u, z), B = (z, u) => v(s * bx, by + u, z), wind = (p) => (s > 0 ? p : p.reverse());
        b.face(roof, s > 0 ? [A(z1, t), A(z0, t), B(z0, t), B(z1, t)] : [A(z0, t), A(z1, t), B(z1, t), B(z0, t)]);
        b.face(trim, wind([A(z1, 0), B(z1, 0), B(z0, 0), A(z0, 0)]));
        b.face(trim, wind([A(z1, -0.1), A(z1, t), B(z1, t), B(z1, -0.1)]));
        b.face(trim, wind([A(z0, t), A(z0, -0.1), B(z0, -0.1), B(z0, t)]));
      }
    };
    const m = (ky - wall) / (h - kx);
    slope(h + 0.3, wall - 0.3 * m, kx, ky);
    slope(kx, ky, 0, top);
    b.box(mat.steel(), 0.3, 0.08, z1 - z0, 0, top + 0.09, 0);
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(trim, 0.2, wall - 0.02, 0.2, sx * (h - 0.05), 0, sz * (d / 2 - 0.05));
    b.at(0, 0, d / 2, 0, () => {
      barnDoors(b, 0, Math.min(w * 0.42, 4.2), 3, red);
      b.box(trim, 1.5, 1.6, 0.05, 0, 3.55, 0.03); b.box(mat.boards(red), 1.24, 1.34, 0.06, 0, 3.68, 0.05);
      b.bar(trim, [-0.6, 3.72, 0.1], [0.6, 4.98, 0.1], 0.1, 0.03); b.bar(trim, [0.6, 3.72, 0.1], [-0.6, 4.98, 0.1], 0.1, 0.03);
      b.bar(mat.post(), [0, top - 0.35, -0.2], [0, top - 0.35, 1.1], 0.16);
      if (w > 7) for (const s of [-1, 1]) windowAt(b, s * w * 0.36, 1.2, 0.9, 0.9);
    });
    walls(b, w, d, [1, 3], (width) => { const n = Math.max(2, Math.round(width / 2.6)); for (let i = 0; i < n; i += 1) windowAt(b, (i - (n - 1) / 2) * width / n, 1.25, 0.85, 0.85); });
    walls(b, w, d, [2], () => { doorAt(b, 0, 1.1, 2.1, { door: mat.boards(0xf0ece2) }); windowAt(b, 0, 3.7, 1, 1); });
    // A louvred cupola with a vane.
    b.at(0, top - 0.25, 0, 0, () => {
      b.box(trim, 1, 1.05, 1, 0, 0, 0);
      walls(b, 1, 1, [0, 1, 2, 3], () => { for (let i = 0; i < 4; i += 1) b.box(mat.dark(), 0.66, 0.06, 0.04, 0, 0.42 + i * 0.14, 0.01); });
      b.add(mat.sheet(0x7d868a), new THREE.ConeGeometry(0.95, 0.65, 4).rotateY(Math.PI / 4), 0, 1.36, 0);
      weathercock(b, 1.62);
    });
  });
  b.box(mat.concrete(), Math.min(w * 0.5, 4.6), 0.3, 0.9, 0, -0.18, d / 2 + 0.3);
}

/// A cockerel on an arrow, turned to the wind.
function weathercock(b, y) {
  const iron = mat.dark(), flat = (points) => b.extrude(iron, points, -0.014, 0.014);
  b.tube(iron, 0.018, 0.022, 0.62, 0, y, 0, 8);
  b.ball(iron, 0.05, 0, y + 0.2, 0, [1, 1, 1], 8);
  b.at(0, y + 0.42, 0, 0.7, () => {
    b.box(iron, 1.1, 0.032, 0.026, 0, 0, 0);
    flat([[0.52, -0.07], [0.74, 0.016], [0.52, 0.1]]);
    flat([[-0.68, -0.1], [-0.5, 0], [-0.5, 0.032], [-0.68, 0.13]]);
    b.box(iron, 0.03, 0.14, 0.02, 0, 0.03, 0);
    flat([[-0.12, 0.2], [0.06, 0.16], [0.19, 0.26], [0.16, 0.36], [-0.06, 0.34], [-0.17, 0.3]]);          // body
    flat([[0.08, 0.32], [0.18, 0.28], [0.22, 0.47], [0.15, 0.52]]);                                          // neck
    flat([[0.14, 0.46], [0.24, 0.45], [0.32, 0.485], [0.24, 0.53], [0.15, 0.54]]);                            // head
    flat([[0.13, 0.54], [0.24, 0.53], [0.25, 0.6]]);                                                         // comb
    flat([[-0.1, 0.24], [-0.05, 0.34], [-0.2, 0.52], [-0.36, 0.5], [-0.4, 0.36], [-0.3, 0.24]]);              // tail
  });
}

function shed(b, c) {
  const w = c.w - 0.4, d = c.d - 0.4, base = plinth(b, c, w, d, 0.16, mat.concrete());
  const tint = pick(c.roll, [0x7f957f, 0x8a9aa6, 0xb7a487]);
  gabled(b, { w, d, wall: 2.15, rise: d * 0.36, along: 'x', base, walls: mat.boards(tint), roof: mat.shingle(0x54504b), over: 0.25, gableOver: 0.25 });
  b.at(0, base, d / 2, 0, () => { doorAt(b, -w * 0.2, 1.05, 1.9, { door: mat.boards(0xefe9dc) }); windowAt(b, w * 0.26, 0.95, 0.7, 0.7); b.box(mat.deck(), 0.9, 0.18, 0.2, w * 0.26, 0.68, 0.14); });
  c.add(dots(Array.from({ length: 14 }, () => ({ x: w * 0.26 + between(c.roll, -0.4, 0.4), y: base + between(c.roll, 0.88, 0.98), z: d / 2 + between(c.roll, 0.1, 0.22), s: 0.045, color: pick(c.roll, [0xd9493f, 0xf0c94c, 0xefe6f2]) })), 'flower'));
}

function workshop(b, c) {
  const w = c.w - 0.5, d = c.d - 1.2, wall = 2.9, base = plinth(b, c, w + 0.1, d + 0.1, 0.18, mat.concrete());
  b.at(0, 0, -0.35, 0, () => {
    leanTo(b, { w, d, front: wall + 0.75, back: wall - 0.25, base, walls: mat.boards(0x5f7682), roof: mat.sheet(0x6e777b), over: 0.4 });
    b.at(0, base, d / 2, 0, () => {
      barnDoors(b, -w * 0.17, Math.min(2.5, w * 0.46), 2.3, 0xc08d55, mat.timber(0x8f6a42));
      windowAt(b, w * 0.3, 1, Math.min(1.5, w * 0.26), 1.15);
      for (const s of [-0.3, 0, 0.3]) windowAt(b, s * w, 2.65, w * 0.25, 0.5, { bars: false, sill: false });
    });
    b.at(0, base, 0, 0, () => walls(b, w, d, [1, 3], () => windowAt(b, 0, 1.1, 1.3, 1)));
    flue(b, -w * 0.32, -d * 0.2, wall, wall + 1.3);
  });
  // A sawhorse and planks out front.
  b.at(w * 0.3, 0, c.d / 2 - 0.4, 0.15, () => {
    for (const x of [-0.6, 0.6]) { b.bar(mat.post(), [x, 0.75, 0], [x, 0, 0.3], 0.07); b.bar(mat.post(), [x, 0.75, 0], [x, 0, -0.3], 0.07); b.box(mat.post(), 0.08, 0.08, 0.7, x, 0.72, 0); }
    for (let i = 0; i < 3; i += 1) b.box(mat.deck(0xd9b27a), 1.9, 0.04, 0.16, 0, 0.8 + i * 0.045, -0.15 + i * 0.13);
  });
}

function woodshed(b, c) {
  const w = c.w - 0.4, d = c.d - 0.6, post = mat.post(0x8f6c48);
  b.box(mat.deck(0x8a6a48), w, 0.1, d, 0, 0.12, 0);
  for (const x of [-1, 0, 1]) for (const s of [-1, 1]) b.box(post, 0.13, s > 0 ? 2.3 : 1.95, 0.13, x * (w / 2 - 0.08), 0, s * (d / 2 - 0.08));
  b.box(mat.boards(0x9a7650), w, 1.85, 0.05, 0, 0.12, -d / 2 + 0.05);
  walls(b, w, d, [1, 3], (width) => { for (let y = 0.3; y < 1.9; y += 0.26) b.box(mat.timber(0x9a7650), width - 0.1, 0.17, 0.04, 0, y, -0.05); });
  leanTo(b, { w, d, front: 2.3, back: 1.95, roof: mat.sheet(0x7a6a58), trim: mat.timber(0x7a5c3e), over: 0.35, open: true });
  for (const s of [-1, 1]) logs(b, s * w / 4, 0.22, d / 2 - 0.45, w / 2 - 0.25, 1.45 + s * 0.15);
  b.at(w * 0.32, 0, c.d / 2 - 0.05, 0.4, () => { b.tube(mat.post(0x7a5c42), 0.22, 0.26, 0.42, 0, 0, 0, 10); b.bar(mat.post(0xc9a06a), [0.04, 0.44, 0], [0.42, 0.86, 0.1], 0.045); b.box(mat.steel(), 0.06, 0.14, 0.24, 0, 0.4, 0); });
}

function cellar(b, c) {
  // A grassed mound with a stone face set into it.
  const w = c.w - 0.2, d = c.d - 0.2;
  const mound = new THREE.SphereGeometry(1, 32, 12, 0, Math.PI * 2, 0, Math.PI / 2);
  mound.scale(w * 0.52, 1.75, d * 0.5);
  b.add(surface('grass', 0xd6e2a4, { rough: 1 }), mound, 0, -0.05, -d * 0.06, null, 5);
  b.at(0, 0, d / 2 - 0.55, 0, () => {
    const fw = Math.min(w * 0.72, 3);
    b.box(mat.stone(), fw, 1.9, 0.5, 0, -0.1, 0);
    b.box(mat.stone(), fw * 0.62, 0.4, 0.5, 0, 1.8, 0);
    b.box(mat.concrete(), fw * 0.66, 0.09, 0.62, 0, 2.2, 0);
    b.at(0, 0, 0.25, 0, () => doorAt(b, 0, 0.98, 1.7, { door: mat.boards(0x6b4a2e), trim: mat.timber(0x4f3a28) }));
    for (const s of [-1, 1]) b.box(mat.stone(), 0.3, 0.75, 0.7, s * (fw / 2 - 0.15), 0, 0.5);
  });
  b.tube(mat.steel(), 0.07, 0.07, 0.65, w * 0.15, 1.5, -d * 0.2, 10);
  c.add(tufts(Array.from({ length: 26 }, () => { const a = c.roll() * 6.28, r = Math.sqrt(c.roll()) * 0.8, x = Math.cos(a) * r, z = Math.sin(a) * r; return { x: x * w * 0.5, y: 1.72 * Math.sqrt(Math.max(0, 1 - r * r)) - 0.1, z: z * d * 0.48 - d * 0.06, ry: a, s: between(c.roll, 0.4, 0.75), color: 0x86a84e }; }).filter((p) => p.z < d * 0.28), { cast: false }));
}

function smokehouse(b, c) {
  const w = c.w - 0.5, d = c.d - 0.5, base = plinth(b, c, w + 0.1, d + 0.1, 0.2);
  gabled(b, { w, d, wall: 2.1, rise: w * 0.55, along: 'z', base, walls: mat.brick(), gable: mat.boards(0x5b4634), roof: mat.shingle(0x4a3f38), trim: mat.timber(0x5b4634), over: 0.22, gableOver: 0.2, corners: false });
  b.at(0, base, d / 2, 0, () => doorAt(b, 0, Math.min(0.8, w * 0.58), 1.7, { door: mat.boards(0x4f3a28), trim: mat.timber(0x5b4634) }));
  flue(b, 0, -d * 0.15, base + 2.1, base + 2.1 + w * 0.55 + 0.5);
  c.smoke = { x: 0, y: base + 2.9 + w * 0.55, z: -d * 0.15, amount: 1 };
}

// MARK: - Glass

function greenhouse(b, c) {
  const w = c.w, d = c.d, long = w >= d;
  // Ridge along the longer side; the door goes in a gable end, always.
  const L = (long ? w : d) - 0.3, W = (long ? d : w) - 0.3, wall = 1.95, rise = W * 0.3, h = W / 2;
  const frame = plain(0xf2f4f2, { rough: 0.35, metal: 0.2 }), pane = clearGlass();
  const end = long ? (c.arrival.x < 0 ? Math.PI * 1.5 : Math.PI / 2) : (c.arrival.z < 0 ? Math.PI : 0);
  b.at(0, 0, 0, end, () => {
    const t = 0.055;
    b.box(mat.brick(), W, 0.42 - c.low, 0.14, 0, c.low, L / 2 - 0.07); b.box(mat.brick(), W, 0.42 - c.low, 0.14, 0, c.low, -L / 2 + 0.07);
    for (const s of [-1, 1]) b.box(mat.brick(), 0.14, 0.42 - c.low, L, s * (h - 0.07), c.low, 0);
    b.box(surface('gravel', 0xd9cfbd), W - 0.2, 0.05, L - 0.2, 0, 0.02, 0);
    const bays = Math.max(3, Math.round(L / 0.95));
    for (let i = 0; i <= bays; i += 1) {
      const z = -L / 2 + L * i / bays;
      for (const s of [-1, 1]) { b.box(frame, t, wall - 0.4, t, s * h, 0.42, z); b.bar(frame, [s * h, wall, z], [0, wall + rise, z], t); }
    }
    for (const s of [-1, 1]) {
      for (const y of [0.42, 1.25, wall]) b.box(frame, t, t, L, s * h, y, 0);
      b.bar(frame, [s * h / 2, wall + rise / 2, -L / 2], [s * h / 2, wall + rise / 2, L / 2], t * 0.8);
      const x = s * h, wind = (p) => (s > 0 ? p : p.reverse());
      b.face(pane, wind([v(x, 0.42, L / 2), v(x, 0.42, -L / 2), v(x, wall, -L / 2), v(x, wall, L / 2)]));
      b.face(pane, wind([v(x, wall, L / 2), v(x, wall, -L / 2), v(0, wall + rise, -L / 2), v(0, wall + rise, L / 2)]));
      const z = s * L / 2, g = [v(-h, 0.42, z), v(h, 0.42, z), v(h, wall, z), v(0, wall + rise, z), v(-h, wall, z)];
      b.face(pane, s > 0 ? g : g.reverse());
      for (const px of [-0.55, 0.55]) b.box(frame, t, wall + rise * (1 - 0.55 / h) - 0.4, t, px, 0.42, z);
      b.box(frame, W, t, t, 0, wall, z);
    }
    b.box(frame, 0.08, 0.08, L + 0.1, 0, wall + rise, 0);
    // Door, a step proud of the gable.
    for (const x of [-0.45, 0.45]) b.box(frame, 0.07, 2, 0.07, x, 0, L / 2 + 0.04);
    for (const y of [0.05, 0.95, 1.95]) b.box(frame, 0.95, 0.07, 0.07, 0, y, L / 2 + 0.04);
    // An open vent or two.
    for (const z of [-L / 4, L / 4]) b.tilt(0.04, wall + rise, z, 0, 0, -0.15, () => { b.box(frame, W * 0.24, 0.04, 0.9, W * 0.12, 0, 0); });
    // Benches either side of the aisle, and what is growing on them.
    const bw = Math.min(1.1, h - 0.55);
    if (bw > 0.35) for (const s of [-1, 1]) {
      const x = s * (h - 0.2 - bw / 2);
      b.box(mat.deck(0x9c7650), bw, 0.34, L - 0.7, x, 0.05, 0); b.box(surface('soil', 0xb9a08a), bw - 0.12, 0.04, L - 0.84, x, 0.37, 0);
    }
    const turnTo = (x, z) => (Math.abs(Math.sin(end)) > 0.5 ? { x: z * Math.sin(end), z: -x * Math.sin(end) } : { x: x * Math.cos(end), z: z * Math.cos(end) });
    const vines = [], fruit = [];
    if (bw > 0.35) for (const s of [-1, 1]) for (let z = -L / 2 + 0.7; z < L / 2 - 0.6; z += 0.55) {
      const x = s * (h - 0.2 - bw / 2) + between(c.roll, -0.08, 0.08), p = turnTo(x, z), tall = s > 0 ? between(c.roll, 1.15, 1.5) : between(c.roll, 0.5, 0.75);
      vines.push({ ...p, y: 0.38, height: tall, color: s > 0 ? 0x5f9a42 : 0x8fbe54 });
      if (s > 0) for (let k = 0; k < 4; k += 1) { const q = turnTo(x + between(c.roll, -0.4, 0.4), z + between(c.roll, -0.25, 0.25)); fruit.push({ ...q, y: 0.5 + between(c.roll, 0.1, tall * 0.7), s: 0.055, color: 0xd8432f }); }
    }
    c.add(plants('leafy', vines, { cast: false, as: 'indoor' }), dots(fruit, 'indoor'));
  });
}

function hydroponics(b, c) {
  const w = c.w - 0.2, d = c.d - 0.2;
  b.box(mat.concrete(), w, 0.12 - c.low, d, 0, c.low, 0);
  const across = Math.max(1, Math.round(w / 0.95)), deep = Math.max(1, Math.round(d / 0.95)), greens = [];
  for (let i = 0; i < across; i += 1) for (let k = 0; k < deep; k += 1) {
    const x = (i - (across - 1) / 2) * w / across, z = (k - (deep - 1) / 2) * d / deep;
    b.tube(plain(0x55626a, { rough: 0.6 }), 0.24, 0.28, 0.32, x, 0.12, z, 16);
    b.tube(plain(0xf4f5f2, { rough: 0.35 }), 0.11, 0.11, 1.55, x, 0.44, z, 14);
    for (let n = 0; n < 24; n += 1) { const a = n * 2.4, y = 0.55 + n * 0.058; greens.push({ x: x + Math.cos(a) * 0.17, z: z + Math.sin(a) * 0.17, y, height: 0.24, color: pick(c.roll, [0x8fc24f, 0x79b045, 0xa04f5e, 0x9ccc5c]) }); }
  }
  for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(mat.steel(), 0.06, 2.4, 0.06, sx * (w / 2 - 0.05), 0.1, sz * (d / 2 - 0.05));
  for (const s of [-1, 1]) { b.box(mat.steel(), w, 0.06, 0.06, 0, 2.45, s * (d / 2 - 0.05)); b.box(mat.steel(), 0.06, 0.06, d, s * (w / 2 - 0.05), 2.45, 0); }
  b.box(clearGlass(), w, 0.03, d, 0, 2.52, 0);
  c.add(plants('leafy', greens, { cast: false, as: 'indoor' }));
}

// MARK: - Out of doors

function gazebo(b, c) {
  const r = Math.min(c.w, c.d) / 2 - 0.15, wood = mat.post(0xb98f60), sides = 8, wall = 2.35;
  const ring = (i, k = r) => { const a = (i + 0.5) / sides * Math.PI * 2; return [Math.sin(a) * k, Math.cos(a) * k]; };
  b.add(mat.deck(0xb58d62), new THREE.CylinderGeometry(r, r, 0.3 - c.low, sides).rotateY(Math.PI / sides), 0, (0.3 + c.low) / 2, 0, null, 6);
  for (let i = 0; i < sides; i += 1) {
    const [x, z] = ring(i, r - 0.12), [nx, nz] = ring(i + 1, r - 0.12);
    b.box(wood, 0.13, wall, 0.13, x, 0.3, z);
    b.bar(wood, [x, 0.3 + wall, z], [nx, 0.3 + wall, nz], 0.14);
    b.bar(wood, [x, 0.3 + wall, z], [0, 0.3 + wall + r * 0.6, 0], 0.09);
    if (i !== sides - 1) {  // The side with the steps stays open.
      b.bar(wood, [x, 1.15, z], [nx, 1.15, nz], 0.08); b.bar(wood, [x, 0.45, z], [nx, 0.45, nz], 0.06);
      for (let k = 1; k < 7; k += 1) b.box(wood, 0.04, 0.7, 0.04, x + (nx - x) * k / 7, 0.45, z + (nz - z) * k / 7);
    }
  }
  b.add(mat.shingle(0x6b5a49), new THREE.ConeGeometry(r + 0.4, r * 0.62, sides).rotateY(Math.PI / sides), 0, 0.3 + wall + r * 0.31 + 0.1, 0, null, 8);
  b.ball(mat.trim(), 0.1, 0, 0.3 + wall + r * 0.62 + 0.15, 0);
  b.box(mat.deck(), 1.1, 0.15, 0.35, 0, 0, r + 0.02);
  b.at(0, 0.3, 0, 0, () => {
    b.tube(mat.deck(0xc79a66), 0.55, 0.55, 0.05, 0, 0.68, 0, 20); b.tube(wood, 0.07, 0.1, 0.68, 0, 0, 0, 10);
    for (let i = 0; i < 6; i += 1) { const a = i / 6 * Math.PI * 2 + 0.5; b.tube(mat.deck(0xa87b50), 0.18, 0.16, 0.45, Math.sin(a) * 0.95, 0, Math.cos(a) * 0.95, 10); }
  });
}

function patio(b, c) {
  const w = c.w, d = c.d;
  b.box(surface('patio', 0xe2d8c4, { rough: 0.9 }), w - 0.1, 0.12 - c.low, d - 0.1, 0, c.low, 0);
  b.at(0, 0.12, 0, 0, () => {
    const roomy = w > 4.4 && d > 3.6;
    table(b, roomy ? -w * 0.17 : 0, 0, 0, 4);
    parasol(b, roomy ? -w * 0.17 : 0, 0, 1.45, 0xe7d9bd);
    if (roomy) { lounger(b, w / 2 - 0.9, -d * 0.12, Math.PI, 0xdfe5dc); lounger(b, w / 2 - 1.8, -d * 0.12, Math.PI, 0xdfe5dc); }
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) pot(b, sx * (w / 2 - 0.4), sz * (d / 2 - 0.4), 0.27);
    // A low grill in the corner.
    b.at(w / 2 - 0.9, 0, d / 2 - 0.75, 0, () => { b.tube(mat.dark(), 0.27, 0.16, 0.24, 0, 0.62, 0, 14); b.ball(mat.dark(), 0.27, 0, 0.86, 0, [1, 0.55, 1], 12); for (const a of [0, 2.1, 4.2]) b.bar(mat.dark(), [Math.cos(a) * 0.12, 0.62, Math.sin(a) * 0.12], [Math.cos(a) * 0.28, 0, Math.sin(a) * 0.28], 0.03); });
  });
  c.add(plants('leafy', [-1, 1].flatMap((sx) => [-1, 1].map((sz) => ({ x: sx * (w / 2 - 0.4), z: sz * (d / 2 - 0.4), y: 0.52, height: 0.75, color: 0x6f9a48 })))));
}

function pool(b, c) {
  // The ground shader leaves a hole here; this is the basin that fills it.
  const w = c.w, d = c.d, rim = 0.5, iw = w - rim * 2, id = d - rim * 2, deep = 1.5;
  const stone = surface('patio', 0xeee6d6, { rough: 0.85 }), tile = surface('tile', 0xb7e4ea, { rough: 0.35 });
  for (const s of [-1, 1]) { b.box(stone, w, 0.32, rim, 0, -0.2, s * (d - rim) / 2); b.box(stone, rim, 0.32, id, s * (w - rim) / 2, -0.2, 0); }
  // Tiled up to where the stone of the rim takes over.
  walls(b, iw, id, [0, 1, 2, 3], (width) => b.face(tile, [v(width / 2, -deep, 0), v(-width / 2, -deep, 0), v(-width / 2, -0.2, 0), v(width / 2, -0.2, 0)]));
  b.face(tile, [v(-iw / 2, -deep, id / 2), v(iw / 2, -deep, id / 2), v(iw / 2, -deep, -id / 2), v(-iw / 2, -deep, -id / 2)]);
  for (let i = 0; i < 3; i += 1) b.box(tile, 0.35, deep - 0.35 - i * 0.38, Math.min(1.6, id), -iw / 2 + 0.18 + i * 0.35, -deep, 0);
  const water = new THREE.Mesh(new THREE.PlaneGeometry(iw, id).rotateX(-Math.PI / 2), waterMaterial(c.uniforms, [0x7fdce4, 0x2fa6c4], [0.02, 0.015], { still: true }));
  water.position.y = -0.1; water.receiveShadow = true;
  c.add(water);
  for (const z of [-0.24, 0.24]) { b.bar(mat.steel(), [iw / 2 + 0.25, 0.1, z], [iw / 2 + 0.2, 0.85, z], 0.045); b.bar(mat.steel(), [iw / 2 + 0.2, 0.85, z], [iw / 2 - 0.14, 0.8, z], 0.045); b.bar(mat.steel(), [iw / 2 - 0.14, 0.8, z], [iw / 2 - 0.14, -0.9, z], 0.045); }
  for (const y of [-0.3, -0.6]) b.box(mat.steel(), 0.08, 0.03, 0.48, iw / 2 - 0.14, y, 0);
  b.add(summerOnly(() => plain(0xf3d14e, { rough: 0.6 })), new THREE.TorusGeometry(0.38, 0.12, 8, 20).rotateX(Math.PI / 2), -iw * 0.1, -0.05, id * 0.18);
}

function dock(b, c) {
  const w = c.w, d = c.d, wood = mat.deck(0xb39168), post = mat.post(0x7f6448);
  // Level, at the height of the bank it leaves from.
  const deck = 0.32;
  const along = d >= w, L = along ? d : w, W = along ? w : d;
  b.at(0, 0, 0, along ? 0 : Math.PI / 2, () => {
    const boards = Math.round(L / 0.2);
    for (let i = 0; i < boards; i += 1) b.box(wood, W, 0.06, L / boards - 0.025, 0, deck - 0.06, -L / 2 + (i + 0.5) * L / boards);
    for (const s of [-1, 1]) {
      b.box(post, 0.1, 0.16, L, s * (W / 2 - 0.12), deck - 0.22, 0);
      for (let i = 0; i <= Math.round(L / 2); i += 1) b.tube(post, 0.09, 0.1, 3.3, s * (W / 2 - 0.05), -2.5, -L / 2 + 0.15 + (L - 0.3) * i / Math.round(L / 2), 9);
    }
  });
}

function boatBeside(c, b) {
  // Moored off whichever long side is over the water.
  const along = c.d >= c.w, off = (along ? c.w : c.d) / 2 + 1.05;
  for (const s of [1, -1]) {
    const x = along ? off * s : 0, z = along ? 0 : off * s;
    for (const slide of [-0.22, 0.22, 0]) {
      const px = along ? x : c.w * slide, pz = along ? c.d * slide : z;
      if (c.wet(px, pz) > 1.1) {
        b.at(px, c.waterLevel - 0.12, pz, along ? 0.06 : Math.PI / 2, () => rowboat(b));
        return;
      }
    }
  }
}

// MARK: - Water and services

function well(b, c) {
  const r = Math.min(c.w, c.d) / 2 - 0.2, wood = mat.post(0x8a6847);
  b.add(mat.stone(), new THREE.CylinderGeometry(r, r + 0.05, 0.85 - c.low, 22, 1, true), 0, (0.85 + c.low) / 2, 0, null, 4);
  b.add(mat.stone(), new THREE.CylinderGeometry(r - 0.2, r - 0.2, 0.7, 22, 1, true).scale(-1, 1, 1), 0, 0.5, 0, null, 4);
  b.add(mat.concrete(), new THREE.RingGeometry(r - 0.22, r + 0.04, 22).rotateX(-Math.PI / 2), 0, 0.86, 0);
  b.tube(plain(0x16323a, { rough: 0.1, metal: 0.3 }), r - 0.2, r - 0.2, 0.02, 0, 0.3, 0, 20);
  for (const s of [-1, 1]) b.box(wood, 0.12, 2.1, 0.12, s * (r - 0.06), 0, 0);
  b.tilt(0, 1.55, 0, 0, 0, Math.PI / 2, () => b.tube(wood, 0.08, 0.08, r * 2, 0, -r, 0, 10));
  b.bar(mat.dark(), [r, 1.55, 0], [r + 0.2, 1.55, 0], 0.03); b.bar(mat.dark(), [r + 0.2, 1.55, 0], [r + 0.2, 1.3, 0], 0.03);
  b.box(mat.dark(), 0.02, 0.6, 0.02, 0, 0.95, 0); b.tube(mat.steel(), 0.12, 0.09, 0.2, 0, 0.88, 0, 10);
  b.at(0, 0, 0, Math.PI / 2, () => pitched(b, { half: r * 0.85, z0: -r, z1: r, eaves: 2.05, rise: 0.55, roof: mat.shingle(0x7a5040), edge: mat.timber(0x6b4d33), over: 0.18, gable: 0.18, thick: 0.08 }));
}

function pump(b, c) {
  const w = c.w - 0.3, d = c.d - 0.3, body = plain(0x2f6f9f, { rough: 0.35, metal: 0.3 }), pipe = plain(0x3b82b5, { rough: 0.4, metal: 0.2 });
  b.box(mat.concrete(), w, 0.14 - c.low, d, 0, c.low, 0);
  b.at(0, 0.14, 0, 0, () => {
    b.tube(body, 0.32, 0.32, 0.85, -w * 0.2, 0.12, -d * 0.1, 20); b.ball(body, 0.32, -w * 0.2, 0.97, -d * 0.1, [1, 0.5, 1]);
    b.tilt(w * 0.2, 0.34, d * 0.1, 0, 0, Math.PI / 2, () => { b.tube(mat.dark(), 0.18, 0.18, 0.5, 0, -0.25, 0, 16); b.tube(mat.steel(), 0.22, 0.22, 0.09, 0, 0.25, 0, 16); });
    b.box(mat.dark(), 0.5, 0.16, 0.3, w * 0.2, 0, d * 0.1);
    b.bar(pipe, [-w * 0.05, 0.34, d * 0.1], [-w * 0.2, 0.34, -d * 0.1], 0.08); b.bar(pipe, [w * 0.2, 0.5, d * 0.1], [w * 0.2, 0.95, d * 0.1], 0.08); b.bar(pipe, [w * 0.2, 0.95, d * 0.1], [w * 0.46, 0.95, d * 0.1], 0.08); b.bar(pipe, [w * 0.46, 0.98, d * 0.1], [w * 0.46, 0, d * 0.1], 0.08);
    b.tube(plain(0xf5f3ec), 0.07, 0.07, 0.03, -w * 0.2, 1.12, -d * 0.1, 12);
  });
  for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(mat.post(), 0.08, 1.75, 0.08, sx * (w / 2 - 0.05), 0, sz * (d / 2 - 0.05));
  leanTo(b, { w, d, front: 1.85, back: 1.65, roof: mat.sheet(0x57707e), over: 0.15, open: true });
}

function tank(b, c) {
  const r = Math.min(c.w, c.d) / 2 - 0.15, h = clamp(r * 1.75, 1.8, 3.4), steel = surface('metal', 0xc3cdd0, { rough: 0.35, metal: 0.6, bump: 1.4, turn: true });
  b.tube(mat.concrete(), r + 0.1, r + 0.1, 0.16 - c.low, 0, c.low, 0, 32);
  b.tube(steel, r, r, h, 0, 0.16, 0, 36, true);
  for (let i = 0; i <= 4; i += 1) b.tube(mat.steel(), r + 0.02, r + 0.02, 0.06, 0, 0.16 + (h - 0.06) * i / 4, 0, 36, true);
  b.add(mat.sheet(0xb5bfc2), new THREE.ConeGeometry(r + 0.08, r * 0.36, 32), 0, 0.16 + h + r * 0.18, 0, null, 6);
  b.tube(mat.dark(), 0.2, 0.2, 0.08, 0, 0.16 + h + r * 0.3, 0, 14);
  b.at(0, 0, r + 0.06, 0, () => { for (const s of [-1, 1]) b.box(mat.steel(), 0.04, h + 0.3, 0.04, s * 0.2, 0.1, 0.06); for (let y = 0.35; y < h; y += 0.3) b.box(mat.steel(), 0.4, 0.03, 0.03, 0, y, 0.06); });
  b.bar(plain(0x3b82b5, { rough: 0.4 }), [r, 0.4, 0], [r + 0.22, 0.4, 0], 0.08);
}

function cistern(b, c) {
  const r = Math.min(c.w, c.d) / 2 - 0.15, h = r * 1.7, green = plain(0x4f7355, { rough: 0.55 });
  b.tube(mat.concrete(), r + 0.1, r + 0.1, 0.12 - c.low, 0, c.low, 0, 28);
  b.tube(green, r, r, h, 0, 0.12, 0, 30);
  for (let i = 1; i < 6; i += 1) b.add(green, new THREE.TorusGeometry(r, 0.045, 6, 30).rotateX(Math.PI / 2), 0, 0.12 + h * i / 6, 0);
  b.ball(green, r, 0, 0.12 + h, 0, [1, 0.28, 1], 28);
  b.tube(mat.dark(), 0.24, 0.24, 0.1, 0, 0.12 + h + r * 0.24, 0, 16);
  b.bar(mat.trim(), [-r * 0.5, h + 0.35, 0], [-r - 0.1, h + 0.8, 0], 0.09); b.box(mat.steel(), 0.08, 0.08, 0.2, 0, 0.35, r + 0.08);
}

function septic(b, c) {
  const w = c.w, d = c.d;
  // A buried tank: two hatches, a vent, and grass a little too green.
  b.box(surface('gravel', 0xcfc5b2), w * 0.62, 0.07, d * 0.5, 0, 0, 0);
  for (const s of [-1, 1]) { b.tube(mat.concrete(), 0.46, 0.5, 0.16, s * w * 0.17, 0, 0, 24); b.tube(plain(0x41604a, { rough: 0.6 }), 0.36, 0.38, 0.1, s * w * 0.17, 0.16, 0, 24); for (const a of [0, Math.PI / 2]) b.at(s * w * 0.17, 0.25, 0, a, () => b.box(plain(0x35503d), 0.6, 0.03, 0.06, 0, 0, 0)); }
  b.tube(mat.trim(), 0.055, 0.055, 1.05, w * 0.36, 0, -d * 0.3, 12); b.tube(mat.trim(), 0.02, 0.11, 0.09, w * 0.36, 1.08, -d * 0.3, 12);
  c.add(tufts(Array.from({ length: 70 }, () => ({ x: between(c.roll, -w / 2, w / 2), z: between(c.roll, -d / 2, d / 2) })).filter((p) => Math.abs(p.x) > w * 0.33 || Math.abs(p.z) > d * 0.28).map((p) => ({ ...p, y: c.ground(p.x, p.z), ry: c.roll() * 6, s: between(c.roll, 0.6, 1.05), color: 0x6fa03f })), { cast: false }));
}

function compost(b, c) {
  const w = c.w - 0.4, d = c.d - 0.6, bays = w > 2.6 ? 3 : 2, slat = mat.timber(0x9b7a55), post = mat.post(0x7d6044);
  for (let i = 0; i <= bays; i += 1) {
    const x = -w / 2 + w * i / bays;
    for (const s of [-1, 1]) b.box(post, 0.09, 1.15, 0.09, x, 0, s * d / 2);
    for (let y = 0.12; y < 1.05; y += 0.22) b.box(slat, 0.03, 0.14, d, x, y, 0);
  }
  for (let y = 0.12; y < 1.05; y += 0.22) b.box(slat, w, 0.14, 0.03, 0, y, -d / 2);
  for (let i = 0; i < bays; i += 1) {
    const x = -w / 2 + w * (i + 0.5) / bays, h = [0.85, 0.55, 0.3][i % 3];
    b.ball(surface('soil', [0x9c8468, 0xc0a678, 0x7d6a55][i % 3]), 1, x, 0, -0.05, [w / bays * 0.47, h, d * 0.46], 14);
    for (let y = 0.12; y < h * 0.75; y += 0.22) b.box(slat, w / bays - 0.1, 0.14, 0.03, x, y, d / 2);
  }
  b.at(w * 0.3, 0, d / 2 + 0.12, 0, () => { b.bar(mat.post(0xc9a06a), [0, 0, 0.12], [0, 1.25, -0.02], 0.035); });
}

// MARK: - Power

let cellTexture;
function cells() {
  if (!cellTexture) {
    const canvas = document.createElement('canvas'); canvas.width = 192; canvas.height = 320;
    const x = canvas.getContext('2d'); x.fillStyle = '#cfd6da'; x.fillRect(0, 0, 192, 320);
    for (let r = 0; r < 10; r += 1) for (let i = 0; i < 6; i += 1) { const g = x.createLinearGradient(i * 32, r * 32, i * 32 + 32, r * 32 + 32); g.addColorStop(0, '#16315c'); g.addColorStop(1, '#0d1f3f'); x.fillStyle = g; x.fillRect(i * 32 + 1, r * 32 + 1, 30, 30); x.fillStyle = '#40587e'; x.fillRect(i * 32 + 10, r * 32 + 1, 1, 30); x.fillRect(i * 32 + 21, r * 32 + 1, 1, 30); }
    cellTexture = new THREE.CanvasTexture(canvas); cellTexture.colorSpace = THREE.SRGBColorSpace; cellTexture.anisotropy = 8;
  }
  return cellTexture;
}
let cellMaterial;
const cell = () => (cellMaterial ??= new THREE.MeshPhysicalMaterial({ map: cells(), roughness: 0.38, metalness: 0, specularIntensity: 0.28, envMapIntensity: 1.6 }));

/// One module lying in x/z with its face up, lower edge at z = 0.
function panel(b, x, z, w = 1.05, h = 1.72) {
  b.box(mat.steel(), w, 0.045, h, x, 0, z - h / 2);
  b.add(cell(), new THREE.PlaneGeometry(w - 0.06, h - 0.06).rotateX(-Math.PI / 2), x, 0.05, z - h / 2);
}

function solar(b, c) {
  // Rows facing true south, spaced so one does not shade the next.
  b.at(0, 0, 0, c.south.turn, () => {
    const W = c.south.w - 0.3, D = c.south.d - 0.3, tilt = 0.52, slope = 1.72 * 2 + 0.04 > D ? 1.72 : 1.72;
    const run = slope * Math.cos(tilt), pitch = run + 0.75;
    const rows = Math.max(1, Math.floor((D - run) / pitch) + 1), n = Math.max(1, Math.floor(W / 1.08));
    const used = run + (rows - 1) * pitch;
    for (let r = 0; r < rows; r += 1) {
      const z = used / 2 - r * pitch;
      b.tilt(0, 0.45, z, tilt, 0, 0, () => { for (let i = 0; i < n; i += 1) panel(b, (i - (n - 1) / 2) * 1.08, 0); });
      for (let i = 0; i <= Math.ceil(n / 3); i += 1) {
        const x = -n * 0.54 + 0.2 + (n * 1.08 - 0.4) * i / Math.ceil(n / 3);
        b.box(mat.steel(), 0.07, 0.75, 0.07, x, -0.3, z - 0.1); b.box(mat.steel(), 0.07, 0.45 + run * Math.tan(tilt) + 0.2, 0.07, x, -0.3, z - run + 0.12);
      }
    }
  });
}

/// The same panels on somebody's roof.
export function solarOnRoof(b, roof, area, side) {
  const slope = Math.hypot(roof.half, roof.rise), angle = Math.atan2(roof.rise, roof.half);
  const rows = Math.max(1, Math.min(2, Math.floor((slope - 0.5) / 1.76))), n = Math.max(1, Math.min(Math.floor(roof.width / 1.08), Math.ceil(area / (1.8 * rows))));
  const h = Math.min(1.72, (slope - 0.45) / rows - 0.04);
  b.at(roof.x, roof.eaves, roof.z, side < 0 ? Math.PI : 0, () => b.tilt(0, 0, roof.half, angle, 0, 0, () => {
    b.at(0, 0.2, 0, 0, () => { for (let r = 0; r < rows; r += 1) for (let i = 0; i < n; i += 1) panel(b, (i - (n - 1) / 2) * 1.08, -0.25 - r * (h + 0.04), 1.05, h); });
  }));
}

function kiosk(b, c, { colour, sign, cabinet }) {
  const w = c.w - 0.4, d = c.d - 0.4, wall = cabinet ? 1.75 : 2.35;
  b.box(mat.concrete(), w + 0.2, 0.18 - c.low, d + 0.2, 0, c.low, 0);
  const skin = cabinet ? plain(colour, { rough: 0.45, metal: 0.15 }) : mat.boards(colour);
  leanTo(b, { w, d, front: wall, back: wall - 0.25, base: 0.18, walls: skin, roof: mat.sheet(0x59646a), over: 0.18, trim: mat.dark() });
  b.at(0, 0.18, d / 2, 0, () => {
    const dw = Math.min(0.95, w * 0.5);
    b.box(plain(0xdfe3e0, { rough: 0.4, metal: 0.2 }), dw, wall - 0.45, 0.05, cabinet ? 0 : -w * 0.16, 0.05, 0.02);
    for (let i = 0; i < 5; i += 1) b.box(mat.dark(), dw * 0.6, 0.03, 0.03, cabinet ? 0 : -w * 0.16, 0.2 + i * 0.07, 0.06);
    // The bolt in a triangle: which box not to open.
    const s = 0.2, y = wall * 0.58, x = cabinet ? 0 : -w * 0.16;
    b.face(plain(sign, { rough: 0.5 }), [v(x - s, y, 0.06), v(x + s, y, 0.06), v(x, y + s * 1.7, 0.06)]);
    b.face(plain(0x1d1d1b), [v(x - 0.02, y + 0.05, 0.065), v(x + 0.07, y + 0.17, 0.065), v(x + 0.01, y + 0.16, 0.065), v(x + 0.03, y + 0.27, 0.065), v(x - 0.06, y + 0.13, 0.065), v(x, y + 0.14, 0.065)]);
  });
  b.at(0, 0.18, 0, 0, () => walls(b, w, d, [1, 3], (width) => { for (let i = 0; i < 6; i += 1) b.box(mat.dark(), width * 0.55, 0.05, 0.03, 0, wall * 0.42 + i * 0.1, 0.01); }));
}
const battery = (b, c) => { kiosk(b, c, { colour: 0x74808a, sign: 0xf2c230 }); b.at(c.w * 0.27, 0.18, c.d / 2 - 0.2, 0, () => { b.box(plain(0xf4f5f3, { rough: 0.3 }), Math.min(0.6, c.w * 0.24), 1.15, 0.22, 0, 0.25, 0.1); b.box(plain(0x57c56f, { emissive: 0x57c56f, emissiveIntensity: 0.9 }), 0.2, 0.025, 0.02, 0, 1.15, 0.22); }); };
const inverter = (b, c) => kiosk(b, c, { colour: 0xe6e8e4, sign: 0xf2c230, cabinet: true });

function generator(b, c) {
  const w = c.w - 0.35, d = c.d - 0.3, long = w >= d, L = Math.max(w, d), W = Math.min(w, d);
  b.box(mat.concrete(), w + 0.2, 0.14 - c.low, d + 0.2, 0, c.low, 0);
  b.at(0, 0.14, 0, long ? 0 : Math.PI / 2, () => {
    const body = plain(0xd9a32c, { rough: 0.4, metal: 0.2 });
    b.box(mat.dark(), L, 0.16, W, 0, 0, 0); b.box(body, L - 0.06, 0.95, W - 0.06, 0, 0.16, 0); b.box(plain(0x34393c), L - 0.02, 0.08, W - 0.02, 0, 1.11, 0);
    walls(b, L - 0.06, W - 0.06, [0, 2], (width) => { for (let i = 0; i < 6; i += 1) b.box(mat.dark(), width * 0.34, 0.035, 0.03, -width * 0.24, 0.35 + i * 0.1, 0); b.box(plain(0x2a2e30), width * 0.26, 0.36, 0.03, width * 0.25, 0.55, 0); b.box(plain(0x57c56f, { emissive: 0x57c56f, emissiveIntensity: 0.7 }), 0.05, 0.05, 0.03, width * 0.18, 0.78, 0.02); });
    b.tube(mat.steel(), 0.05, 0.05, 0.55, L * 0.32, 1.18, -W * 0.2, 10); b.tilt(L * 0.32, 1.72, -W * 0.2, 0, 0, -0.8, () => b.tube(mat.steel(), 0.05, 0.05, 0.2, 0, 0, 0, 10));
  });
}

function hydro(b, c) {
  // A mill in miniature: a hut on the bank and a wheel in the stream.
  const w = c.w - 0.25, d = c.d - 0.25, hut = w * 0.55;
  b.at(-w / 2 + hut / 2, 0, 0, 0, () => {
    b.box(mat.stone(), hut, 0.5 - Math.min(c.low, -1.2), d, 0, Math.min(c.low, -1.2), 0);
    gabled(b, { w: hut, d, wall: 1.5, rise: hut * 0.5, along: 'z', base: 0.5, walls: mat.boards(0x9a7650), roof: mat.shingle(0x5a5048), over: 0.14, gableOver: 0.14, trim: mat.timber(0x6b4d33) });
    b.at(0, 0.5, d / 2, 0, () => doorAt(b, 0, Math.min(0.6, hut * 0.6), 1.35, { trim: mat.timber(0x6b4d33) }));
  });
  const wheel = new Build(), r = Math.min(0.95, d * 0.52), t = w * 0.2, wood = mat.timber(0x7d5f42);
  for (const s of [-1, 1]) for (const k of [r, r * 0.72]) wheel.add(wood, new THREE.TorusGeometry(k, 0.04, 5, 22).rotateY(Math.PI / 2), s * t / 2, 0, 0);
  for (let i = 0; i < 12; i += 1) { const a = i / 12 * Math.PI * 2; wheel.tilt(0, 0, 0, a, 0, 0, () => { wheel.box(wood, t, 0.03, r * 0.3, 0, 0, r * 0.86); if (i % 2) for (const s of [-1, 1]) wheel.box(wood, 0.05, 0.05, r, s * t / 2, 0, r / 2); }); }
  wheel.tilt(0, 0, 0, 0, 0, Math.PI / 2, () => wheel.tube(mat.dark(), 0.06, 0.06, w * 0.45, 0, -w * 0.225, 0, 10));
  const turning = wheel.finish();
  turning.position.set(w / 2 - t / 2 - 0.05, 0.42, 0);
  turning.userData.spin = 0.9;
  c.add(turning);
}

// MARK: - Animals

function goatShelter(b, c) {
  const w = c.w - 0.4, d = c.d - 0.6, base = 0.05, boards = mat.boards(0xb08a5a);
  b.box(mat.concrete(0xb9ad99), w, base - c.low, d, 0, c.low, 0);
  const front = 2.45, back = 1.95, t = 0.09;
  b.at(0, base, 0, 0, () => {
    b.box(boards, w, back, t, 0, 0, -d / 2 + t / 2);
    for (const s of [-1, 1]) b.at(s * (w / 2 - t / 2), 0, 0, Math.PI / 2, () => b.extrude(boards, [[-d / 2, 0], [d / 2, 0], [d / 2, back], [-d / 2, front]], -t / 2, t / 2));
    // Closed on one half, open on the other.
    b.at(0, 0, d / 2 - t / 2, 0, () => { b.box(boards, w * 0.45, front - 0.05, t, -w * 0.275, 0, 0); b.at(0, 0, t / 2, 0, () => windowAt(b, -w * 0.28, 1.1, 0.7, 0.6)); b.box(mat.post(), 0.12, front, 0.12, w / 2 - 0.08, 0, 0); b.box(mat.timber(), w * 0.52, 0.2, 0.05, w * 0.22, 0.55, 0); });
    b.box(surface('timber', 0xe3c069, { rough: 1 }), w * 0.9, 0.12, d * 0.8, 0, 0, 0);
  });
  leanTo(b, { w, d, front, back, base, roof: mat.sheet(0x8d7a63), over: 0.4, open: true, trim: mat.timber(0x7a5c3e) });
  bales(b, -w * 0.2, -d * 0.12, 0, 2);
}

function paddock(b, c) {
  const count = Math.min(14, c.object.animals ?? 4), coats = [0xefe9dc, 0xc9a57c, 0x8a6a4e, 0xf4f0e6, 0x5e4a3b];
  for (let i = 0; i < count; i += 1) { const x = between(c.roll, -c.w / 2 + 1.6, c.w / 2 - 1.6), z = between(c.roll, -c.d / 2 + 1.6, c.d / 2 - 1.6); goat(b, x, c.ground(x, z), z, c.roll() * 6.28, pick(c.roll, coats)); }
  const x = c.w / 2 - 1.7, z = -c.d / 2 + 1.3, y = c.ground(x, z);
  b.at(x, y, z, 0, () => {   // Hay rack and trough.
    const wood = mat.post(0x8f6c48);
    for (const s of [-1, 1]) { b.bar(wood, [s * 0.8, 0, -0.3], [s * 0.8, 1.1, 0.3], 0.07); b.bar(wood, [s * 0.8, 0, 0.3], [s * 0.8, 1.1, -0.3], 0.07); }
    for (const s of [-1, 1]) for (let i = 0; i < 9; i += 1) b.bar(wood, [-0.8 + i * 0.2, 0.55, 0], [-0.8 + i * 0.2, 1.1, s * 0.3], 0.03);
    b.ball(surface('timber', 0xd9bd68, { rough: 1 }), 1, 0, 0.92, 0, [0.76, 0.24, 0.22], 12);
  });
  b.at(-c.w / 2 + 1.6, c.ground(-c.w / 2 + 1.6, c.d / 2 - 1.3), c.d / 2 - 1.3, 0, () => {   // A tub with sides, so the water sits below the rim.
    b.box(mat.steel(), 1.5, 0.05, 0.55);
    for (const s of [-1, 1]) { b.box(mat.steel(), 1.5, 0.42, 0.05, 0, 0, s * 0.25); b.box(mat.steel(), 0.05, 0.42, 0.45, s * 0.725); }
    b.box(plain(0x4f94a6, { rough: 0.08 }), 1.4, 0.31, 0.45, 0, 0.05);
  });
  // Something to climb: goats insist.
  b.at(0, c.ground(0, 0), 0, 0.5, () => { b.box(mat.deck(0xa9855b), 1.5, 0.12, 1.5, 0, 0.75, 0); for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(mat.post(), 0.12, 0.75, 0.12, sx * 0.62, 0, sz * 0.62); b.bar(mat.deck(0xa9855b), [0, 0.78, 0.7], [0, 0, 2.1], 0.7, 0.06); });
  if (count > 2) goat(b, 0.2, c.ground(0, 0) + 0.87, -0.1, 1, 0xf4f0e6);
  c.add(tufts(Array.from({ length: Math.min(500, c.w * c.d * 1.3 | 0) }, () => { const px = between(c.roll, -c.w / 2, c.w / 2), pz = between(c.roll, -c.d / 2, c.d / 2); return { x: px, z: pz, y: c.ground(px, pz), ry: c.roll() * 6, s: between(c.roll, 0.35, 0.8), color: pick(c.roll, [0x9aa85a, 0x8a9f50, 0xaeb066]) }; }), { cast: false }));
}

function coop(b, c) {
  const w = c.w - 0.3, d = c.d - 0.3, hw = clamp(w * 0.42, 1.4, 2.6), hd = clamp(d * 0.62, 1.3, 2.6), x = -w / 2 + hw / 2 + 0.1, z = -d / 2 + hd / 2 + 0.1, post = mat.post(0x9a7650);
  b.at(x, 0, z, 0, () => {
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(post, 0.12, 0.6 - c.low, 0.12, sx * (hw / 2 - 0.1), c.low, sz * (hd / 2 - 0.1));
    gabled(b, { w: hw, d: hd, wall: 1.35, rise: hw * 0.32, along: 'z', base: 0.6, walls: mat.boards(0xc9863f), roof: mat.shingle(0x6b4a3a), over: 0.22, gableOver: 0.22 });
    b.at(0, 0.6, hd / 2, 0, () => { b.box(mat.dark(), 0.36, 0.48, 0.03, hw * 0.2, 0.02, 0.01); b.box(mat.trim(), 0.5, 0.06, 0.05, hw * 0.2, 0.5, 0.03); windowAt(b, -hw * 0.2, 0.62, 0.45, 0.4, { sill: false }); });
    b.bar(mat.deck(0x9a7650), [hw * 0.2, 0.6, hd / 2], [hw * 0.2, 0.02, hd / 2 + 1.05], 0.34, 0.04);
    b.at(-hw / 2, 0.75, 0, -Math.PI / 2, () => { b.box(mat.boards(0xb5762f), hd * 0.7, 0.42, 0.42, 0, 0, 0.2); b.tilt(0, 0.44, 0, 0.18, 0, 0, () => b.box(mat.shingle(0x6b4a3a), hd * 0.78, 0.05, 0.56, 0, 0, 0.24)); });
  });
  // The run: posts, a top rail, and wire too fine to draw as anything but a haze.
  const wire = plain(0x9aa39a, { transparent: true, opacity: 0.16, depthWrite: false, side: THREE.DoubleSide });
  walls(b, w, d, [0, 1, 2, 3], (width) => { const n = Math.max(2, Math.round(width / 1.5)); for (let i = 0; i <= n; i += 1) b.box(post, 0.08, 1.5, 0.08, -width / 2 + width * i / n, 0, 0); for (const y of [0.06, 0.8, 1.44]) b.box(post, width, 0.06, 0.05, 0, y, 0); b.face(wire, [v(-width / 2, 0.1, 0), v(width / 2, 0.1, 0), v(width / 2, 1.45, 0), v(-width / 2, 1.45, 0)]); });
  const count = Math.min(16, c.object.animals ?? 6);
  for (let i = 0; i < count; i += 1) {
    let px, pz, tries = 0;
    do { px = between(c.roll, -w / 2 + 0.4, w / 2 - 0.4); pz = between(c.roll, -d / 2 + 0.4, d / 2 - 0.4); tries += 1; } while (tries < 20 && Math.abs(px - x) < hw / 2 + 0.3 && Math.abs(pz - z) < hd / 2 + 0.3);
    hen(b, px, c.ground(px, pz), pz, c.roll() * 6.28, pick(c.roll, [0xf4efe4, 0xa8542c, 0xc98a4a, 0x3c3632, 0xe9dcc4]));
  }
}

/// Hay for whoever comes for it, over a trough's length of ground.
function hayRack(b, s = 1) {
  const wood = mat.post(0x8f6c48);
  for (const x of [-1, 1]) for (const z of [-1, 1]) b.bar(wood, [x * 0.8 * s, 0, -0.3 * z * s], [x * 0.8 * s, 1.1 * s, 0.3 * z * s], 0.07);
  for (const z of [-1, 1]) for (let i = 0; i < 9; i += 1) b.bar(wood, [(-0.8 + i * 0.2) * s, 0.55 * s, 0], [(-0.8 + i * 0.2) * s, 1.1 * s, z * 0.3 * s], 0.03);
  b.ball(surface('timber', 0xd9bd68, { rough: 1 }), s, 0, 0.92 * s, 0, [0.76, 0.24, 0.22], 12);
}

function trough(b, w = 1.5, h = 0.42, d = 0.55) {
  b.box(mat.steel(), w, 0.05, d);
  for (const s of [-1, 1]) { b.box(mat.steel(), w, h, 0.05, 0, 0, s * (d / 2 - 0.025)); b.box(mat.steel(), 0.05, h, d - 0.1, s * (w / 2 - 0.025)); }
  b.box(plain(0x4f94a6, { rough: 0.08 }), w - 0.1, h - 0.11, d - 0.1, 0, 0.05);
}

/// Spots at least `gap` apart, and clear of `taken` boxes [x, z, half, half].
function scattered(c, count, edge, gap, taken = []) {
  const found = [];
  for (let tries = 0; found.length < count && tries < count * 40; tries += 1) {
    const x = between(c.roll, -c.w / 2 + edge, c.w / 2 - edge), z = between(c.roll, -c.d / 2 + edge, c.d / 2 - edge);
    if (taken.some(([tx, tz, hw, hd]) => Math.abs(x - tx) < hw + edge * 0.7 && Math.abs(z - tz) < hd + edge * 0.7)) continue;
    if (found.every((p) => Math.hypot(p.x - x, p.z - z) > gap)) found.push({ x, z });
  }
  return found;
}

const COWS = [[0xf3efe6, 0x2c2826], [0x9a5a34, 0xf0e6d4], [0x8a5a3a, 0x8a5a3a], [0xf3efe6, 0x8f4f2c]];

function pasture(b, c) {
  const rack = [c.w / 2 - 2.4, -c.d / 2 + 1.8], tub = [-c.w / 2 + 2, c.d / 2 - 1.5];
  const herd = scattered(c, Math.min(10, c.object.animals ?? 1), 2, 2.8, [[...rack, 1.3, 0.8], [...tub, 1.1, 0.6]]), look = Math.floor(c.roll() * COWS.length);
  herd.forEach((p, i) => { const [coat, patch] = COWS[(look + i) % COWS.length]; cow(b, p.x, c.ground(p.x, p.z), p.z, c.roll() * 6.28, coat, patch, i % 2 === 0); });
  b.at(rack[0], c.ground(...rack), rack[1], 0, () => hayRack(b, 1.35));
  b.at(tub[0], c.ground(...tub), tub[1], 0, () => trough(b, 2, 0.55, 0.7));
  c.add(tufts(Array.from({ length: Math.min(900, c.w * c.d * 1.6 | 0) }, () => { const x = between(c.roll, -c.w / 2, c.w / 2), z = between(c.roll, -c.d / 2, c.d / 2); return { x, z, y: c.ground(x, z), ry: c.roll() * 6, s: between(c.roll, 0.4, 1), color: pick(c.roll, [0x8fae55, 0x7f9f4a, 0xa3b45e]) }; }), { cast: false }));
}

function byre(b, c) {
  // Closed on three sides, a wide door in front, hay in the loft.
  const w = c.w - 0.9, d = c.d - 0.9, base = 0.12, wall = 2.5, rise = d * 0.36, red = mat.boards(0x8a5f41), trim = mat.timber(0xe4d9c2);
  b.box(mat.concrete(0xb9ad99), w + 0.2, base - c.low, d + 0.2, 0, c.low, 0);
  gabled(b, { w, d, wall, rise, along: 'x', base, walls: red, roof: mat.shingle(0x5c5a55), trim, over: 0.45, gableOver: 0.35 });
  b.at(0, base, d / 2, 0, () => {
    const dw = Math.min(1.8, w * 0.4);
    b.box(mat.dark(), dw, 2.05, 0.03, -w * 0.18, 0, 0.01); b.box(trim, dw + 0.24, 0.12, 0.06, -w * 0.18, 2.05, 0.03);
    for (const s of [-1, 1]) b.box(trim, 0.12, 2.05, 0.06, -w * 0.18 + s * (dw / 2 + 0.06), 0, 0.03);
    // A half door, shut, so that the top stands open.
    b.box(red, dw, 1.05, 0.05, -w * 0.18, 0.02, 0.05); b.bar(trim, [-w * 0.18 - dw / 2 + 0.05, 0.08, 0.09], [-w * 0.18 + dw / 2 - 0.05, 1.0, 0.09], 0.09, 0.03);
    windowAt(b, w * 0.27, 1.15, 0.75, 0.6);
  });
  for (const s of [-1, 1]) b.at(s * w / 2, base, 0, s * Math.PI / 2, () => { windowAt(b, 0, 1.15, 0.7, 0.55); b.box(mat.dark(), 0.5, 0.5, 0.02, 0, wall + rise * 0.22, 0.01); });
}

function pigsty(b, c) {
  const w = c.w - 0.3, d = c.d - 0.3, hw = clamp(w * 0.45, 1.8, 3.6), hd = clamp(d * 0.5, 1.4, 2.8), x = -w / 2 + hw / 2 + 0.12, z = -d / 2 + hd / 2 + 0.12, wood = mat.deck(0x9a7650);
  // Earth turned over by snouts.
  const mud = surface('soil', 0xb79d84, { rough: 1 });
  b.at(x, 0, z, 0, () => {
    b.box(mat.stone(), hw + 0.08, 0.5 - c.low, hd + 0.08, 0, c.low, 0);
    leanTo(b, { w: hw, d: hd, front: 1.75, back: 1.35, base: 0.3, walls: mat.boards(0xa5835c), roof: mat.sheet(0x7d6a58), over: 0.28, trim: mat.timber(0x6b4d33) });
    b.at(0, 0, hd / 2 + 0.05, 0, () => { b.box(mat.dark(), 0.75, 0.95, 0.03, hw * 0.12, 0.1, 0.01); b.box(mat.timber(0x6b4d33), 0.95, 0.09, 0.06, hw * 0.12, 1.05, 0.03); for (const s of [-1, 1]) b.box(mat.timber(0x6b4d33), 0.1, 0.95, 0.06, hw * 0.12 + s * 0.42, 0.1, 0.03); });
  });
  // Low, stout boards: a pig goes through anything else.
  walls(b, w, d, [0, 1, 2, 3], (width) => { const n = Math.max(2, Math.round(width / 1.4)); for (let i = 0; i <= n; i += 1) b.box(mat.post(0x7d5f42), 0.12, 1.12, 0.12, -width / 2 + width * i / n, 0, 0); for (const y of [0.1, 0.42, 0.74]) b.box(wood, width, 0.24, 0.045, 0, y, 0); });
  const tub = [w / 2 - 0.95, d / 2 - 0.55], wallow = [w * 0.2, -d * 0.18, Math.min(1.1, w * 0.16)];
  b.at(tub[0], c.ground(...tub), tub[1], 0, () => trough(b, 1.3, 0.3, 0.42));
  b.at(wallow[0], c.ground(wallow[0], wallow[1]) + 0.012, wallow[1], 0.3, () => { b.ball(mud, wallow[2], 0, 0, 0, [1.25, 0.035, 0.9], 16); b.ball(plain(0x5d4a39, { rough: 0.15 }), wallow[2] * 0.72, 0, 0.012, 0, [1.25, 0.04, 0.85], 16); });
  for (const p of scattered(c, Math.min(10, c.object.animals ?? 2), 1.05, 1.15, [[x, z, hw / 2, hd / 2], [...tub, 0.65, 0.2]])) pig(b, p.x, c.ground(p.x, p.z), p.z, c.roll() * 6.28, pick(c.roll, [0xeab5a6, 0xe3a797, 0xeec3b4, 0x6e5a50]));
}

function hutches(b, c) {
  // Two tiers under one roof, wire in front, the nest box behind boards.
  const w = c.w - 0.4, d = Math.min(c.d - 0.5, 1), n = Math.max(2, Math.round(w / 0.95)), cell = w / n, post = mat.post(0x8f6c48), boards = mat.boards(0xb98f5c);
  const wire = plain(0xaab1a8, { transparent: true, opacity: 0.22, depthWrite: false, side: THREE.DoubleSide });
  let left = Math.min(n * 2, Math.max(2, (c.object.animals ?? 3) * 2));
  b.at(0, 0, -(c.d - d) / 2 + 0.3, 0, () => {
    for (let i = 0; i <= n; i += 1) for (const s of [-1, 1]) b.box(post, 0.08, 1.92 - c.low - (s > 0 ? 0.06 : 0), 0.08, -w / 2 + cell * i, c.low, s * (d / 2 - 0.04));
    for (const [tier, y] of [0.55, 1.25].entries()) {
      b.box(boards, w, 0.05, d, 0, y, 0); b.box(boards, w, 0.72, 0.04, 0, y, -d / 2 + 0.03);
      for (let i = 0; i <= n; i += 1) b.box(boards, 0.04, 0.6, d - 0.1, -w / 2 + cell * i, y, 0);
      for (let i = 0; i < n; i += 1) {
        const x = -w / 2 + cell * (i + 0.5);
        b.box(boards, cell * 0.36, 0.6, 0.035, x + cell * 0.3, y + 0.03, d / 2 - 0.02);
        b.face(wire, [v(x - cell * 0.47, y + 0.05, d / 2), v(x + cell * 0.12, y + 0.05, d / 2), v(x + cell * 0.12, y + 0.6, d / 2), v(x - cell * 0.47, y + 0.6, d / 2)]);
        if ((i + tier) % 2 === 0 || left > n) { if (left > 0) rabbit(b, x - cell * 0.16, y + 0.05, d * 0.1, between(c.roll, -0.8, 0.8), pick(c.roll, [0xf3efe6, 0x8d8780, 0xb08a62, 0x4b443f])); left -= 1; }
      }
    }
    b.tilt(0, 1.95, 0, 0.12, 0, 0, () => b.box(mat.sheet(0x6f7b6a), w + 0.5, 0.06, d + 0.6, 0, 0, 0.08));
  });
  b.at(w / 2 - 0.3, 0, c.d / 2 - 0.35, 0.3, () => barrel(b, 0, 0));
}

function apiary(b, c) {
  const long = c.w >= c.d, L = long ? c.w : c.d, W = long ? c.d : c.w, n = Math.max(2, Math.floor((L - 0.5) / 1.15)), rows = W > 2.8 ? 2 : 1;
  for (let r = 0; r < rows; r += 1) for (let i = 0; i < n - (r % 2); i += 1) {
    const u = (i - (n - 1 - (r % 2)) / 2) * 1.15, q = rows === 1 ? 0 : (r - 0.5) * W * 0.46, x = long ? u : q, z = long ? q : u, y = c.ground(x, z), paint = plain(pick(c.roll, [0xf4efe2, 0xe7c65a, 0x8fb7c4, 0xa9c39a]), { rough: 0.6 });
    b.at(x, y, z, between(c.roll, -0.08, 0.08), () => {
      for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(mat.post(), 0.06, 0.3, 0.06, sx * 0.2, 0, sz * 0.2);
      b.box(mat.deck(), 0.52, 0.05, 0.62, 0, 0.3, 0.05); b.box(paint, 0.46, 0.3, 0.46, 0, 0.35, 0); b.box(paint, 0.46, 0.2, 0.46, 0, 0.66, 0); b.box(plain(0xcfd4d2, { rough: 0.35, metal: 0.6 }), 0.54, 0.07, 0.54, 0, 0.87, 0); b.box(mat.dark(), 0.26, 0.03, 0.02, 0, 0.36, 0.235);
    });
  }
  const spots = Array.from({ length: 90 }, () => { const x = between(c.roll, -c.w / 2, c.w / 2), z = between(c.roll, -c.d / 2, c.d / 2); return { x, z, y: c.ground(x, z) }; });
  c.add(tufts(spots.map((p) => ({ ...p, ry: c.roll() * 6, s: between(c.roll, 0.6, 1.1), color: 0x8bab50 })), { cast: false }));
  c.add(dots(spots.flatMap((p) => [0, 1].map(() => ({ x: p.x + between(c.roll, -0.3, 0.3), z: p.z + between(c.roll, -0.3, 0.3), y: p.y + between(c.roll, 0.15, 0.34), s: between(c.roll, 0.035, 0.06), color: pick(c.roll, [0x9d86cf, 0xf3ead2, 0xf0c13f, 0xd4738c]) }))), 'flower'));
}

// MARK: - Growing

/// Rows along the longer side: [centre across, length] for each.
function rows(c, spacing, inset = 0.4) {
  const long = c.w >= c.d, L = (long ? c.w : c.d) - inset * 2, W = (long ? c.d : c.w) - inset * 2, n = Math.max(1, Math.round(W / spacing));
  return { L, n, step: W / n, at: (i, u) => { const q = -W / 2 + W * (i + 0.5) / n; return long ? { x: u, z: q } : { x: q, z: u }; }, turn: long ? 0 : Math.PI / 2 };
}

function ridges(b, c, r, height, width) {
  const earth = surface('soil', 0xcdb7a0, { rough: 1 });
  for (let i = 0; i < r.n; i += 1) {
    const a = r.at(i, -r.L / 2), e = r.at(i, r.L / 2);
    const steps = Math.max(1, Math.ceil(r.L / 6));
    for (let k = 0; k < steps; k += 1) {
      const p = { x: a.x + (e.x - a.x) * k / steps, z: a.z + (e.z - a.z) * k / steps }, q = { x: a.x + (e.x - a.x) * (k + 1) / steps, z: a.z + (e.z - a.z) * (k + 1) / steps };
      const nx = r.turn ? width / 2 : 0, nz = r.turn ? 0 : width / 2, yp = c.ground(p.x, p.z) - 0.03, yq = c.ground(q.x, q.z) - 0.03;
      const P = v(p.x, yp + height, p.z), Q = v(q.x, yq + height, q.z), t = 0.3;
      const L0 = v(p.x + nx, yp, p.z + nz), L1 = v(q.x + nx, yq, q.z + nz), R0 = v(p.x - nx, yp, p.z - nz), R1 = v(q.x - nx, yq, q.z - nz);
      const T = (m, s) => v(m.x + s * nx * t, m.y, m.z + s * nz * t);
      const quad = (...pts) => b.face(earth, r.turn ? pts.reverse() : pts);
      quad(L0, L1, T(Q, 1), T(P, 1)); quad(T(P, 1), T(Q, 1), T(Q, -1), T(P, -1)); quad(R1, R0, T(P, -1), T(Q, -1));
    }
  }
}

function vegetables(b, c) {
  const r = rows(c, 0.95), leafy = [], bush = [], spots = [];
  ridges(b, c, r, 0.14, 0.7);
  // A real plot is not one crop: each row is its own thing.
  const crops = ['cabbage', 'tomato', 'lettuce', 'beet', 'carrot', 'pepper'];
  for (let i = 0; i < r.n; i += 1) {
    const crop = crops[(i + Math.floor(c.roll() * 2)) % crops.length], step = { cabbage: 0.6, tomato: 0.7, lettuce: 0.38, beet: 0.34, carrot: 0.26, pepper: 0.5 }[crop];
    for (let u = -r.L / 2 + 0.25; u < r.L / 2 - 0.1; u += step) {
      if (c.roll() < 0.05) continue;
      const p = r.at(i, u + between(c.roll, -0.05, 0.05)), y = c.ground(p.x, p.z) + 0.1;
      if (crop === 'cabbage') leafy.push({ ...p, y, height: between(c.roll, 0.42, 0.55), color: pick(c.roll, [0x9fc49a, 0x8fb98a, 0x9a6f93]) });
      if (crop === 'lettuce') leafy.push({ ...p, y, height: between(c.roll, 0.24, 0.32), color: pick(c.roll, [0xa9d35c, 0xb8db6b]) });
      if (crop === 'beet') leafy.push({ ...p, y, height: between(c.roll, 0.26, 0.34), color: pick(c.roll, [0x7d8f45, 0x8d5560]) });
      if (crop === 'carrot') leafy.push({ ...p, y, height: between(c.roll, 0.22, 0.3), color: 0x7fb648 });
      if (crop === 'pepper') { bush.push({ ...p, y, height: 0.55, color: 0x5f9540 }); spots.push({ x: p.x + between(c.roll, -0.2, 0.2), y: y + between(c.roll, 0.25, 0.45), z: p.z + between(c.roll, -0.2, 0.2), s: 0.05, color: pick(c.roll, [0xe0a22f, 0xcf3a2c]) }); }
      if (crop === 'tomato') {
        b.box(mat.post(0xc9a878), 0.035, 1.35, 0.035, p.x, y - 0.1, p.z);
        bush.push({ ...p, y, height: between(c.roll, 1, 1.2), color: 0x5c8f3c });
        for (let k = 0; k < 4; k += 1) spots.push({ x: p.x + between(c.roll, -0.32, 0.32), y: y + between(c.roll, 0.25, 0.95), z: p.z + between(c.roll, -0.32, 0.32), s: 0.055, color: pick(c.roll, [0xd8432f, 0xe06a35]) });
      }
    }
  }
  c.add(plants('leafy', leafy), plants('bush', bush, { as: 'produce' }), dots(spots, 'produce'));
}

function potatoes(b, c) {
  const r = rows(c, 0.85), all = [], flowers = [];
  ridges(b, c, r, 0.24, 0.74);
  for (let i = 0; i < r.n; i += 1) for (let u = -r.L / 2 + 0.2; u < r.L / 2; u += 0.42) {
    const p = r.at(i, u + between(c.roll, -0.06, 0.06)), y = c.ground(p.x, p.z) + 0.18, h = between(c.roll, 0.38, 0.55);
    all.push({ ...p, y, height: h, color: pick(c.roll, [0x5d8a3e, 0x6b9a46, 0x54803a]) });
    if (c.roll() < 0.35) for (let k = 0; k < 2; k += 1) flowers.push({ x: p.x + between(c.roll, -0.12, 0.12), y: y + h * 0.92, z: p.z + between(c.roll, -0.12, 0.12), s: 0.03, color: pick(c.roll, [0xf6f2f6, 0xcdb4dc]) });
  }
  c.add(plants('leafy', all, { as: 'potato' }), dots(flowers, 'potatoFlower'));
}

function grain(b, c) {
  const places = [], step = clamp(Math.sqrt(c.w * c.d / 3600), 0.36, 0.9);
  for (let x = -c.w / 2 + 0.3; x < c.w / 2 - 0.2; x += step) for (let z = -c.d / 2 + 0.3; z < c.d / 2 - 0.2; z += step) {
    // Tractor lines, the way a drilled field has them.
    const lane = Math.abs((((c.w >= c.d ? z : x) + 100) % 6) - 3); if (lane < 0.2 || Math.abs(lane - 1.1) < 0) continue;
    const px = x + between(c.roll, -0.14, 0.14), pz = z + between(c.roll, -0.14, 0.14);
    places.push({ x: px, z: pz, y: c.ground(px, pz) - 0.03, ry: c.roll() * 3.1, s: between(c.roll, 0.85, 1.1) * Math.max(1, step / 0.5), sy: between(c.roll, 0.85, 1.05), color: pick(c.roll, [0xf0cf72, 0xe6bf5c, 0xf5da88, 0xd9b456]) });
  }
  c.add(wheatClumps(places));
}

/// Half of it still standing, half down and raked into rows, with the first
/// bales rolled up: that is what tells it from a lawn.
function meadow(b, c) {
  const long = c.w >= c.d, L = long ? c.w : c.d, W = long ? c.d : c.w, at = (u, v) => (long ? [u, v] : [v, u]);
  const { cut, rows } = hayRows(W), standing = [], down = [], flowers = [];
  const count = Math.min(5200, L * W * 3.2 | 0);
  for (let i = 0; i < count; i += 1) {
    const u = between(c.roll, -L / 2 + 0.2, L / 2 - 0.2), v = between(c.roll, cut, W / 2 - 0.2), [x, z] = at(u, v), y = c.ground(x, z) - 0.03;
    standing.push({ x, y, z, ry: c.roll() * 6.28, s: between(c.roll, 1.7, 2.5), sy: between(c.roll, 1.9, 2.8), color: pick(c.roll, [0xb9b566, 0xa3b45c, 0x8fa952, 0xcabf78]) });
    if (c.roll() < 0.13) flowers.push({ x, y: y + between(c.roll, 0.42, 0.66), z, s: between(c.roll, 0.04, 0.065), color: pick(c.roll, [0xf6f1e2, 0xb9a2dc, 0xf2cf4a, 0xd9727f]) });
  }
  const straw = surface('timber', 0xe3c069, { rough: 1 });
  for (const [r, v] of rows.entries()) {
    for (let u = -L / 2 + 0.7; u < L / 2 - 0.5; u += 0.34) {
      const [x, z] = at(u, v + between(c.roll, -0.16, 0.16));
      if (r > 0 || u > 0) down.push({ x, y: c.ground(x, z) - 0.02, z, ry: c.roll() * 6.28, s: between(c.roll, 1.3, 1.8), sy: between(c.roll, 0.8, 1.1), color: pick(c.roll, [0xd8c581, 0xcbb76f, 0xc2b36c]) });
    }
  }
  if (rows.length) for (let u = -L / 2 + 2; u < -0.8; u += Math.max(4.2, L / 7)) { const [x, z] = at(u, -W / 2 + 1.2); b.at(x, c.ground(x, z), z, long ? 0.15 : 1.7, () => roundBale(b, straw)); }
  c.add(tufts(standing, { cast: false }), tufts(down, { cast: false }), dots(flowers, 'flower'));
}

/// Rolled up, lying on its side: the coil shows at both ends.
function roundBale(b, straw) {
  const r = 0.62, l = 1.2;
  b.tilt(0, r - 0.03, 0, Math.PI / 2, 0, 0, () => {
    b.tube(straw, r, r, l, 0, -l / 2, 0, 22);
    for (const [q, tint] of [[0.44, 0xb99a55], [0.26, 0xd9bf74], [0.1, 0xb08f4c]]) b.tube(plain(tint, { rough: 1 }), q, q, l + 0.012 * (1 + (0.5 - q) * 4), 0, -l / 2 - 0.006 * (1 + (0.5 - q) * 4), 0, 18);
  });
}

/// Birch, oak and spruce at the spacing a tended wood has, and what was thinned
/// out of it stacked by the edge.
function wood(b, c) {
  const pitch = clamp(Math.sqrt(c.w * c.d / 260), 3.7, 6), nx = Math.max(1, Math.floor((c.w - 2.6) / pitch)), nz = Math.max(1, Math.floor((c.d - 2.6) / pitch));
  const kinds = { broadleaf: [], birch: [], conifer: [], bush: [] };
  for (let i = 0; i <= nx; i += 1) for (let k = 0; k <= nz; k += 1) {
    const x = -c.w / 2 + 1.3 + (c.w - 2.6) * i / nx + between(c.roll, -0.8, 0.8) * (i % nx ? 1 : 0.2), z = -c.d / 2 + 1.3 + (c.d - 2.6) * k / nz + between(c.roll, -0.8, 0.8) * (k % nz ? 1 : 0.2);
    if (i === nx && k === nz) continue;
    const roll = c.roll(), kind = roll < 0.45 ? 'broadleaf' : roll < 0.75 ? 'birch' : 'conifer';
    kinds[kind].push({ x, z, y: c.ground(x, z) - 0.05, height: between(c.roll, 5.6, 8.4) * (kind === 'conifer' ? 1.1 : 1) });
    if (c.roll() < 0.35) { const px = clamp(x + between(c.roll, -1.6, 1.6), -c.w / 2 + 0.7, c.w / 2 - 0.7), pz = clamp(z + between(c.roll, -1.6, 1.6), -c.d / 2 + 0.7, c.d / 2 - 0.7); kinds.bush.push({ x: px, z: pz, y: c.ground(px, pz), height: between(c.roll, 0.6, 1.2) }); }
  }
  for (const [kind, places] of Object.entries(kinds)) c.add(plants(kind, places));
  const x = c.w / 2 - 1.6, z = c.d / 2 - 0.9;
  b.at(0, c.ground(x, z), 0, 0, () => logs(b, x, 0.05, z, 2.2, 0.9, 0.9));
}

function orchard(b, c) {
  const pitch = 4.3, nx = Math.max(1, Math.round((c.w - 1) / pitch)), nz = Math.max(1, Math.round((c.d - 1) / pitch)), trees = [], fruit = [];
  for (let i = 0; i < nx; i += 1) for (let k = 0; k < nz; k += 1) {
    const x = (i - (nx - 1) / 2) * c.w / nx + between(c.roll, -0.2, 0.2), z = (k - (nz - 1) / 2) * c.d / nz + between(c.roll, -0.2, 0.2), y = c.ground(x, z), h = between(c.roll, 3.3, 4.1);
    trees.push({ x, y, z, height: h });
    const colour = [0xd23c2d, 0xe3b23b, 0xc93f3a][i % 3];
    for (let n = 0; n < 34; n += 1) { const a = c.roll() * 6.28, t = between(c.roll, -0.75, 0.6), ring = Math.sqrt(1 - t * t) * 0.34 * h; fruit.push({ x: x + Math.cos(a) * ring, y: y + h * (0.6 + t * 0.3), z: z + Math.sin(a) * ring, s: 0.075, color: colour }); if (n < 3) fruit.push({ x: x + Math.cos(a) * between(c.roll, 0.3, 1.5), y: y + 0.05, z: z + Math.sin(a) * between(c.roll, 0.3, 1.5), s: 0.07, color: colour }); }
    b.tube(surface('soil', 0xb9a08a), 0.62, 0.68, 0.06, x, y - 0.02, z, 18);
  }
  c.add(plants('fruit', trees), dots(fruit, 'apple'));
  c.add(tufts(Array.from({ length: Math.min(700, c.w * c.d * 1.6 | 0) }, () => { const x = between(c.roll, -c.w / 2, c.w / 2), z = between(c.roll, -c.d / 2, c.d / 2); return { x, z, y: c.ground(x, z), ry: c.roll() * 6, s: between(c.roll, 0.5, 1.05), color: pick(c.roll, [0x7f9f48, 0x8cae52]) }; }), { cast: false }));
}

function berries(b, c) {
  const r = rows(c, 1.6), bushes = [], fruit = [];
  for (let i = 0; i < r.n; i += 1) {
    const kind = [0xb3203a, 0x3d4a86, 0x2c2233][i % 3];
    for (let u = -r.L / 2 + 0.45; u < r.L / 2 - 0.2; u += 0.92) {
      const p = r.at(i, u + between(c.roll, -0.08, 0.08)), y = c.ground(p.x, p.z), h = between(c.roll, 1, 1.25);
      bushes.push({ ...p, y, height: h, color: pick(c.roll, [0x6a9643, 0x5f8a3f, 0x78a34c]) });
      for (let n = 0; n < 16; n += 1) { const a = c.roll() * 6.28, t = between(c.roll, -0.3, 0.85), ring = Math.sqrt(1 - t * t) * h * 0.52; fruit.push({ x: p.x + Math.cos(a) * ring, y: y + h * (0.5 + t * 0.5), z: p.z + Math.sin(a) * ring, s: 0.05, color: kind }); }
    }
  }
  c.add(plants('bush', bushes), dots(fruit, 'berry'));
}

function vineyard(b, c) {
  const r = rows(c, 2.1), vines = [], grapes = [], post = mat.post(0x8a6a4a), wire = mat.steel();
  for (let i = 0; i < r.n; i += 1) {
    const bays = Math.max(1, Math.round((r.L - 0.4) / 3));
    let last = null;
    for (let k = 0; k <= bays; k += 1) {
      const p = r.at(i, -r.L / 2 + 0.2 + (r.L - 0.4) * k / bays), y = c.ground(p.x, p.z);
      b.box(post, 0.09, 1.9, 0.09, p.x, y - 0.15, p.z);
      if (last) for (const h of [0.75, 1.2, 1.62]) b.bar(wire, [last.x, last.y + h, last.z], [p.x, y + h, p.z], 0.018);
      last = { ...p, y };
    }
    for (let u = -r.L / 2 + 0.6; u < r.L / 2 - 0.4; u += 0.62) {
      const p = r.at(i, u), y = c.ground(p.x, p.z);
      vines.push({ ...p, y: y + 0.6, height: between(c.roll, 0.95, 1.2), color: pick(c.roll, [0x7fa040, 0x8fae48, 0x6d9139]) });
      if (c.roll() < 0.6) for (let n = 0; n < 6; n += 1) { const s = c.roll() < 0.5 ? -1 : 1; grapes.push({ x: p.x + (r.turn ? s * 0.34 : 0) + between(c.roll, -0.08, 0.08), y: y + 0.78 + between(c.roll, -0.1, 0.1), z: p.z + (r.turn ? 0 : s * 0.34) + between(c.roll, -0.08, 0.08), s: 0.05, color: 0x55305f }); }
      if (Math.round(u / 0.62) % 2 === 0) b.bar(mat.post(0x6b4f38), [p.x, y, p.z], [p.x + 0.04, y + 0.85, p.z], 0.06);
    }
  }
  c.add(plants('leafy', vines, { as: 'vine' }), dots(grapes, 'grape'));
}

function raisedBeds(b, c) {
  const bw = 1.2, gap = 0.75, long = c.w >= c.d, L = (long ? c.w : c.d) - 0.4, W = (long ? c.d : c.w) - 0.4, n = Math.max(1, Math.floor((W + gap) / (bw + gap))), parts = L > 5.5 ? 2 : 1, leafy = [], bush = [], spots = [];
  const len = (L - (parts - 1) * gap) / parts;
  for (let i = 0; i < n; i += 1) for (let k = 0; k < parts; k += 1) {
    const q = (i - (n - 1) / 2) * (W - bw) / Math.max(1, n - 1 || 1) * (n > 1 ? 1 : 0), u = (k - (parts - 1) / 2) * (len + gap), x = long ? u : q, z = long ? q : u, y = c.ground(x, z), w = long ? len : bw, d = long ? bw : len;
    const wood = mat.timber(0xb08a5e);
    for (const s of [-1, 1]) { b.box(wood, w, 0.55, 0.06, x, y - 0.12, z + s * d / 2); b.box(wood, 0.06, 0.55, d, x + s * w / 2, y - 0.12, z); }
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(mat.post(0x8f6c48), 0.1, 0.62, 0.1, x + sx * w / 2, y - 0.12, z + sz * d / 2);
    b.box(surface('soil', 0xb49c84), w - 0.06, 0.05, d - 0.06, x, y + 0.32, z);
    const crop = (i * parts + k) % 5;
    const nx = Math.max(1, Math.floor((w - 0.2) / [0.34, 0.42, 0.55, 0.3, 0.36][crop])), nz = Math.max(1, Math.floor((d - 0.2) / [0.34, 0.42, 0.5, 0.3, 0.36][crop]));
    for (let a = 0; a < nx; a += 1) for (let e = 0; e < nz; e += 1) {
      const px = x + (a - (nx - 1) / 2) * (w - 0.2) / nx, pz = z + (e - (nz - 1) / 2) * (d - 0.2) / nz, py = y + 0.35;
      if (crop === 2) { bush.push({ x: px, y: py, z: pz, height: 0.8, color: 0x5c8f3c }); for (let m = 0; m < 3; m += 1) spots.push({ x: px + between(c.roll, -0.25, 0.25), y: py + between(c.roll, 0.2, 0.7), z: pz + between(c.roll, -0.25, 0.25), s: 0.05, color: 0xd8432f }); }
      else leafy.push({ x: px, y: py, z: pz, height: [0.3, 0.4, 0, 0.24, 0.32][crop], color: [0xa9d35c, 0x8fb98a, 0, 0x7fb648, 0x9a5a68][crop] });
      if (crop === 3 && c.roll() < 0.6) spots.push({ x: px, y: py + 0.26, z: pz, s: 0.045, color: pick(c.roll, [0xf0913a, 0xf3c33f]) });
    }
  }
  c.add(plants('leafy', leafy), plants('bush', bush, { as: 'produce' }), dots(spots, 'produce'));
}

/// Troughs one above another on leaning frames, with a drip line in every one
/// and a timer that opens the tap.
function verticalBeds(b, c) {
  const long = c.w >= c.d;
  b.at(0, 0, 0, long ? 0 : Math.PI / 2, () => {
    const L = (long ? c.w : c.d) - 0.5, W = (long ? c.d : c.w) - 0.2, deep = 1.15, lane = 0.55, n = Math.max(1, Math.floor((W + lane) / (deep + lane)));
    const wood = mat.post(0xa9835a), trough = mat.timber(0xc09a6a), pipe = plain(0x23292c, { rough: 0.6 }), hose = plain(0x3f8f4e, { rough: 0.5 }), soil = surface('soil', 0xb49c84);
    const tiers = [[0.28, 0.44], [0.74, 0.33], [1.2, 0.22], [1.66, 0]], greens = [], fruit = [], spot = (x, y, z) => (long ? { x, y, z } : { x: z, y, z: -x });
    for (let i = 0; i < n; i += 1) {
      const z0 = n > 1 ? (i - (n - 1) / 2) * (W - deep) / (n - 1) : 0, frames = Math.max(2, Math.ceil(L / 1.9) + 1);
      for (let k = 0; k < frames; k += 1) {
        const x = (k / (frames - 1) - 0.5) * (L - 0.1);
        for (const s of [-1, 1]) b.bar(wood, [x, c.low, z0 + s * 0.56], [x, 1.68, z0 + s * 0.05], 0.07);
        for (const [y, out] of tiers.slice(0, 3)) b.bar(wood, [x, y, z0 - out - 0.12], [x, y, z0 + out + 0.12], 0.05);
      }
      tiers.forEach(([y, out], t) => {
        for (const s of out ? [-1, 1] : [1]) {
          const z = z0 + s * out, wide = 0.22, kind = (t + i + (s > 0 ? 1 : 0)) % 4;
          for (const e of [-1, 1]) { b.box(trough, L, 0.19, 0.022, 0, y + 0.025, z + e * wide / 2); b.box(trough, 0.022, 0.19, wide, e * (L / 2 - 0.011), y + 0.025, z); }
          b.box(trough, L - 0.04, 0.02, wide, 0, y + 0.025, z);
          b.box(soil, L - 0.05, 0.02, wide - 0.03, 0, y + 0.17, z);
          b.bar(pipe, [-L / 2, y + 0.205, z + s * 0.07], [L / 2, y + 0.205, z + s * 0.07], 0.018);
          b.bar(pipe, [-L / 2, y + 0.205, z + s * 0.07], [-L / 2 - 0.06, y + 0.205, z0], 0.018);
          const every = [0.24, 0.3, 0.27, 0.22][kind], count = Math.floor((L - 0.2) / every);
          for (let m = 0; m < count; m += 1) {
            const x = (m - (count - 1) / 2) * every;
            greens.push({ ...spot(x, y + 0.17, z), height: [0.26, 0.3, 0.22, 0.27][kind], color: [0x7fae45, 0x9ccc5c, 0xa04f5e, 0x6b9f49][kind] });
            // Strawberries hang over the edge.
            if (kind === 0 || kind === 3) for (let q = 0; q < 2; q += 1) fruit.push({ ...spot(x + between(c.roll, -0.08, 0.08), y + between(c.roll, 0.05, 0.22), z + s * between(c.roll, 0.13, 0.17)), s: 0.034, color: kind ? 0xe8b23a : 0xd8342f });
          }
        }
      });
      b.bar(pipe, [-L / 2 - 0.06, 0.1, z0], [-L / 2 - 0.06, 1.87, z0], 0.026);
      if (i) b.bar(pipe, [-L / 2 - 0.06, 0.1, z0], [-L / 2 - 0.06, 0.1, z0 - (W - deep) / (n - 1)], 0.026);
    }
    // The tap, its timer, and the cell that keeps the timer going.
    const z = n > 1 ? -(W - deep) / 2 : 0;
    b.box(wood, 0.06, 1.25 - c.low, 0.06, -L / 2 - 0.14, c.low, z + 0.3);
    b.box(plain(0xf1f2ee, { rough: 0.4 }), 0.1, 0.24, 0.18, -L / 2 - 0.2, 0.86, z + 0.3);
    b.box(plain(0x58b7d8, { rough: 0.3 }), 0.012, 0.07, 0.11, -L / 2 - 0.255, 0.98, z + 0.3);
    b.tilt(-L / 2 - 0.16, 1.26, z + 0.3, 0.5, 0, 0, () => b.box(plain(0x22324a, { rough: 0.25, metal: 0.3 }), 0.24, 0.015, 0.2, 0, 0, 0));
    b.bar(hose, [-L / 2 - 0.18, 0.86, z + 0.3], [-L / 2 - 0.06, 0.12, z], 0.024);
    c.add(plants('leafy', greens, { cast: false }), dots(fruit, 'produce'));
  });
}

/// Something the catalogue has that this file has not caught up with.
function crate(b, c) { b.box(mat.timber(), c.w * 0.8, 1.2, c.d * 0.8, 0, 0, 0); }

const ANY_WAY = true;
/// [builder, whether it ignores which way the front is].
export const BUILDERS = {
  house: [house], 'house-l': [houseL, ANY_WAY], garage: [garage], barn: [barn], shed: [shed], workshop: [workshop], woodshed: [woodshed],
  cellar: [cellar], banya: [banya], smokehouse: [smokehouse], greenhouse: [greenhouse, ANY_WAY], 'hydroponic-tower': [hydroponics, ANY_WAY],
  gazebo: [gazebo], patio: [patio], pool: [pool, ANY_WAY], dock: [dock, ANY_WAY], well: [well, ANY_WAY], pump: [pump], 'water-tank': [tank],
  'rainwater-cistern': [cistern], septic: [septic, ANY_WAY], compost: [compost], 'solar-array': [solar, ANY_WAY], 'battery-room': [battery],
  'inverter-room': [inverter], generator: [generator, ANY_WAY], 'micro-hydro': [hydro, ANY_WAY], 'goat-shelter': [goatShelter],
  'goat-paddock': [paddock, ANY_WAY], 'poultry-coop': [coop, ANY_WAY], 'rabbit-hutches': [hutches], pigsty: [pigsty, ANY_WAY], 'cow-byre': [byre], 'cow-pasture': [pasture, ANY_WAY], apiary: [apiary, ANY_WAY], 'vegetable-area': [vegetables, ANY_WAY],
  'potato-area': [potatoes, ANY_WAY], 'grain-field': [grain, ANY_WAY], 'orchard-trees': [orchard, ANY_WAY], 'berry-rows': [berries, ANY_WAY],
  vineyard: [vineyard, ANY_WAY], 'hay-meadow': [meadow, ANY_WAY], woodlot: [wood, ANY_WAY], 'raised-beds': [raisedBeds, ANY_WAY], 'vertical-beds': [verticalBeds, ANY_WAY],
};

const LIVED_IN = new Set(['house', 'house-l', 'banya', 'workshop']), UNDER_GLASS = new Set(['greenhouse', 'hydroponic-tower']);
const SIDES = { s: 0, e: 1, n: 2, w: 3 };

/// Builds one object, standing where the plan has it.
export function buildObject(o, land, uniforms, panels = 0) {
  const [draw, anyWay] = BUILDERS[o.type] ?? [crate, true];
  const side = SIDES[o.front] ?? 0;
  const turn = -o.rot * Math.PI / 180, facing = anyWay ? 0 : side * Math.PI / 2;
  const swapped = !anyWay && side % 2 === 1;
  const total = turn + facing, cos = Math.cos(total), sin = Math.sin(total);
  // The object's own frame to the plan.
  const place = (x, z) => [o.x + x * cos + z * sin, o.y - x * sin + z * cos];
  const w = swapped ? o.d : o.w, d = swapped ? o.w : o.d;
  const corners = [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([x, z]) => land.grade(...place(x * w / 2, z * d / 2)));
  const field = !o.locked && ['hay-meadow', 'woodlot', 'vegetable-area', 'potato-area', 'grain-field', 'orchard-trees', 'berry-rows', 'vineyard', 'goat-paddock', 'cow-pasture', 'pigsty', 'apiary', 'raised-beds', 'poultry-coop', 'septic'].includes(o.type);
  const centre = land.grade(o.x, o.y);
  const afloat = land.water && (o.type === 'dock' || o.type === 'micro-hydro');
  // Built to the water, not to the bank above it.
  const base = afloat ? land.level + 0.34 : field ? centre : Math.max(centre, Math.max(...corners) - 0.12);

  const group = new THREE.Group();
  group.position.set(o.x, base, o.y);
  group.rotation.y = total;
  const b = new Build();
  const quarter = ((Math.round((total) / (Math.PI / 2)) % 4) + 4) % 4;
  const context = {
    object: o, w, d, low: afloat ? -1.6 : Math.min(0, Math.min(...corners) - base), roll: dice(o.id), uniforms,
    ground: (x, z) => land.grade(...place(x, z)) - base,
    wet: (x, z) => land.depth(...place(x, z)),
    waterLevel: (land.level ?? 0) - base,
    // Which way the front was, for a builder that chose its own.
    arrival: { x: o.front === 'e' ? 1 : -1, z: o.front === 'n' ? -1 : 1 },
    south: { turn: -quarter * Math.PI / 2, w: quarter % 2 ? d : w, d: quarter % 2 ? w : d },
    /// Which slope carries panels: 1 the front, -1 the back, 0 neither.
    panels,
    add: (...things) => { if (things.length) group.add(...things); },
  };
  const mood = LIVED_IN.has(o.type) ? livedIn : UNDER_GLASS.has(o.type) ? indoors : (work) => work();
  mood(() => draw(b, context));
  if (o.type === 'dock') boatBeside(context, b);
  context.add(...b.finish().children);
  group.userData = { id: o.id, object: o, smoke: context.smoke, solarRoof: context.solarRoof, facing: total };
  return group;
}

export { bales, car, tractor };
