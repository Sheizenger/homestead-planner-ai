// The vocabulary of the buildings: roofs, windows, doors, and the furniture
// that stands around them.

import * as THREE from 'three';
import { clearGlass, glass, indoors, pane, plain, summerOnly, surface, white } from './kit.js';

const v = (x, y, z) => new THREE.Vector3(x, y, z);

export const mat = {
  trim: () => white(),
  dark: () => plain(0x2f3336, { rough: 0.5, metal: 0.4 }),
  steel: () => plain(0xaeb6ba, { rough: 0.35, metal: 0.75 }),
  timber: (c = 0xa98a63) => surface('timber', c),
  post: (c = 0xa98a63) => surface('timber', c, { turn: true }),
  siding: (c) => surface('siding', c, { rough: 0.75 }),
  boards: (c) => surface('siding', c, { rough: 0.78, turn: true }),
  plaster: (c) => surface('plaster', c, { rough: 0.9 }),
  shingle: (c) => surface('roof', c, { rough: 0.8, bump: 1.4 }),
  sheet: (c) => surface('metal', c, { rough: 0.42, metal: 0.45, bump: 1.2 }),
  deck: (c = 0xb58d62) => surface('planks', c, { rough: 0.75 }),
  stone: () => surface('stone', 0xffffff, { rough: 0.95 }),
  brick: () => surface('brick', 0xf2e2d8, { rough: 0.95 }),
  concrete: (c = 0xcfcbc2) => surface('concrete', c, { rough: 0.95 }),
};

/// Runs `draw(width)` on each wall of a box as if it were the front one:
/// centred on x, standing on y = 0, facing +z. Sides go front, right, back, left.
export function walls(b, w, d, sides, draw) {
  for (const side of sides) {
    const flat = side % 2 === 0;
    b.at(0, 0, 0, side * Math.PI / 2, () => b.at(0, 0, (flat ? d : w) / 2, 0, () => draw(flat ? w : d, side)));
  }
}

/// Two pitches over a box. The ridge runs along z; `half` is from the ridge to
/// the wall face.
export function pitched(b, { half, z0, z1, eaves, rise, over = 0.4, gable = 0.35, thick = 0.13, roof, edge, under }) {
  const k = rise / half, lift = thick * Math.hypot(1, k);
  const x = half + over, low = eaves - over * k, top = eaves + rise;
  const a = z0 - gable, c = z1 + gable;
  for (const s of [-1, 1]) {
    const ridge = (z, up = lift) => v(0, top + up, z), eave = (z, up = lift) => v(s * x, low + up, z);
    const wind = (...p) => (s > 0 ? p : p.reverse());
    // Texture runs along the eaves, courses climb to the ridge.
    b.face(roof, s > 0 ? [eave(c), eave(a), ridge(a), ridge(c)] : [eave(a), eave(c), ridge(c), ridge(a)]);
    b.face(under ?? edge, wind(eave(c, 0), ridge(c, 0), ridge(a, 0), eave(a, 0)));
    b.face(edge, wind(eave(c, 0), eave(a, 0), eave(a), eave(c)));
    b.face(edge, wind(eave(c, 0), eave(c), ridge(c), ridge(c, 0)));
    b.face(edge, wind(eave(a), eave(a, 0), ridge(a, 0), ridge(a)));
  }
  b.box(edge, 0.24, 0.07, c - a, 0, top + lift - 0.035, (a + c) / 2);
}

/// Walls up to a gable at both ends, and the roof over them. Ridge along x or z.
export function gabled(b, { w, d, wall, rise, along = 'x', base = 0, walls: wallMaterial, roof, trim = mat.trim(), gable, over, gableOver, corners = true }) {
  const turned = along === 'x';
  const across = turned ? d : w, length = turned ? w : d;
  b.at(0, base, 0, turned ? Math.PI / 2 : 0, () => {
    const h = across / 2;
    b.extrude(wallMaterial, [[-h, 0], [h, 0], [h, wall], [-h, wall]], -length / 2, length / 2);
    for (const s of [-1, 1]) {
      const z = s * length / 2;
      const points = [v(-h, wall, z), v(h, wall, z), v(0, wall + rise, z)];
      b.face(gable ?? wallMaterial, s > 0 ? points : [points[1], points[0], points[2]]);   // From the level edge: boards run true.
    }
    if (corners) for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(trim, 0.13, wall, 0.13, sx * (h - 0.04), 0, sz * (length / 2 - 0.04));
    pitched(b, { half: h, z0: -length / 2, z1: length / 2, eaves: wall, rise, roof, edge: trim, over, gable: gableOver });
  });
}

/// One slope, high at the back or front.
export function leanTo(b, { w, d, front, back, base = 0, walls: wallMaterial, roof, trim = mat.trim(), over = 0.35, open = false }) {
  b.at(0, base, 0, 0, () => {
    b.at(0, 0, 0, Math.PI / 2, () => {
      // Seen from +x: z is now to the left.
      if (!open) b.extrude(wallMaterial, [[-d / 2, 0], [d / 2, 0], [d / 2, back], [-d / 2, front]], -w / 2, w / 2);
    });
    const k = (back - front) / d, zf = d / 2 + over, zb = -d / 2 - over, x = w / 2 + over * 0.7, t = 0.11;
    const f = front - over * k + 0.02, r = back + over * k + 0.02;
    b.face(roof, [v(-x, f + t, zf), v(x, f + t, zf), v(x, r + t, zb), v(-x, r + t, zb)]);
    b.face(trim, [v(-x, r, zb), v(x, r, zb), v(x, f, zf), v(-x, f, zf)]);
    b.face(trim, [v(-x, f, zf), v(x, f, zf), v(x, f + t, zf), v(-x, f + t, zf)]);
    b.face(trim, [v(x, r, zb), v(-x, r, zb), v(-x, r + t, zb), v(x, r + t, zb)]);
    b.face(trim, [v(x, f, zf), v(x, r, zb), v(x, r + t, zb), v(x, f + t, zf)]);
    b.face(trim, [v(-x, r, zb), v(-x, f, zf), v(-x, f + t, zf), v(-x, r + t, zb)]);
  });
}

/// A window on the wall z = 0, its sill at `y`.
export function windowAt(b, x, y, w = 1.1, h = 1.25, { trim = mat.trim(), bars = true, sill = true, shutters = null } = {}) {
  const f = 0.09;
  b.box(pane(), w, h, 0.03, x, y, 0.02);
  b.box(trim, w + f * 2, f, 0.09, x, y + h, 0.03);
  b.box(trim, w + f * 2, f, 0.09, x, y - f, 0.03);
  for (const s of [-1, 1]) b.box(trim, f, h, 0.09, x + s * (w + f) / 2, y, 0.03);
  if (bars) {
    b.box(trim, 0.045, h, 0.06, x, y, 0.03);
    b.box(trim, w, 0.045, 0.06, x, y + h * 0.58, 0.03);
  }
  if (sill) b.box(trim, w + 0.34, 0.06, 0.2, x, y - f - 0.05, 0.08);
  if (shutters) for (const s of [-1, 1]) b.box(shutters, w * 0.42, h + 0.1, 0.05, x + s * (w / 2 + f + w * 0.23), y - 0.05, 0.03);
}

export function doorAt(b, x, w = 0.95, h = 2.1, { door = mat.boards(0x6e4a30), trim = mat.trim(), glazed = false, y = 0 } = {}) {
  b.box(door, w, h, 0.07, x, y, 0.02);
  b.box(trim, w + 0.24, 0.12, 0.12, x, y + h, 0.03);
  for (const s of [-1, 1]) b.box(trim, 0.12, h, 0.12, x + s * (w + 0.12) / 2, y, 0.03);
  if (glazed) b.box(pane(), w * 0.62, h * 0.42, 0.03, x, y + h * 0.48, 0.05);
  b.ball(mat.steel(), 0.04, x + w * 0.36, y + h * 0.47, 0.08, [1, 1, 1], 6);
}

/// A barn's braced leaf, hung in pairs.
export function barnDoors(b, x, w, h, colour, trim = mat.trim(), y = 0) {
  for (const s of [-1, 1]) {
    const cx = x + s * w / 4, lw = w / 2 - 0.05;
    b.box(mat.boards(colour), lw - 0.02, h - 0.02, 0.07, cx, y + 0.01, 0.05);   // Framed by the trim, not flush with it.
    for (const yy of [0, h / 2 - 0.07, h - 0.14]) b.box(trim, lw, 0.14, 0.05, cx, y + yy, 0.1);
    for (const e of [-1, 1]) b.box(trim, 0.14, h, 0.05, cx + e * (lw - 0.14) / 2, y, 0.1);
    b.bar(trim, [cx - lw / 2 + 0.1, y + 0.12, 0.11], [cx + lw / 2 - 0.1, y + h / 2 - 0.05, 0.11], 0.12, 0.04);
    b.bar(trim, [cx + lw / 2 - 0.1, y + 0.12, 0.11], [cx - lw / 2 + 0.1, y + h / 2 - 0.05, 0.11], 0.12, 0.04);
  }
  b.box(mat.dark(), w * 1.06, 0.07, 0.08, x, y + h + 0.05, 0.08);
}

export function chimney(b, x, z, from, to, size = 0.62) {
  b.box(mat.brick(), size, to - from, size, x, from, z);
  b.box(mat.concrete(), size + 0.16, 0.1, size + 0.16, x, to, z);
  b.tube(plain(0xa65b3f, { rough: 0.8 }), 0.1, 0.13, 0.32, x, to + 0.1, z, 10);
}

export function flue(b, x, z, from, to) {
  b.tube(mat.steel(), 0.09, 0.09, to - from, x, from, z, 10);
  b.tube(mat.steel(), 0.02, 0.17, 0.12, x, to + 0.05, z, 10);
}

/// A foundation reaching down past the lowest ground under it.
export function plinth(b, ctx, w, d, height = 0.32, material = mat.stone()) {
  b.box(material, w, height - ctx.low + 0.25, d, 0, ctx.low - 0.25, 0);
  return height;
}

export function steps(b, x, z, top, w, ctx, material = mat.concrete()) {
  const count = Math.max(1, Math.round(top / 0.17));
  for (let i = 0; i < count; i += 1) b.box(material, w, top * (count - i) / count + 0.3, 0.3, x, -0.3, z + 0.15 + i * 0.3);
}

// MARK: - Furniture

export function table(b, x, z, turn = 0, seats = 4) {
  const wood = mat.deck(0xc79a66);
  b.at(x, 0, z, turn, () => {
    b.box(wood, 1.7, 0.06, 0.95, 0, 0.7, 0);
    for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(wood, 0.07, 0.7, 0.07, sx * 0.76, 0, sz * 0.4);
    for (let i = 0; i < seats; i += 1) {
      const sx = i % 2 ? 0.42 : -0.42, side = i < 2 ? 1 : -1;
      b.at(sx, 0, side * 0.78, side > 0 ? 0 : Math.PI, () => chair(b));
    }
  });
}

export function chair(b) {
  const wood = mat.deck(0xa87b50);
  b.box(wood, 0.46, 0.05, 0.46, 0, 0.43, 0);
  b.box(wood, 0.46, 0.45, 0.04, 0, 0.48, 0.22);
  for (const sx of [-1, 1]) for (const sz of [-1, 1]) b.box(wood, 0.05, 0.43, 0.05, sx * 0.2, 0, sz * 0.2);
}

export function lounger(b, x, z, turn, cloth = 0xf2ede1) {
  b.at(x, 0, z, turn, () => {
    const wood = mat.deck(0xb58d62), pad = summerOnly(() => plain(cloth, { rough: 0.95 }));
    b.box(wood, 0.68, 0.06, 1.9, 0, 0.26, 0);
    for (const sx of [-1, 1]) for (const sz of [-0.8, 0.7]) b.box(wood, 0.07, 0.27, 0.07, sx * 0.28, 0, sz);
    b.box(pad, 0.6, 0.08, 1.2, 0, 0.32, 0.32);
    b.tilt(0, 0.34, -0.26, 0.75, 0, 0, () => b.box(pad, 0.6, 0.08, 0.72, 0, 0, -0.36));
  });
}

export function parasol(b, x, z, r = 1.5, colour = 0xe9dfc8, h = 2.35) {
  b.tube(mat.post(0xb58d62), 0.035, 0.04, h + 0.2, x, 0, z, 8);
  b.tube(mat.concrete(), 0.26, 0.3, 0.1, x, 0, z, 14);
  b.add(summerOnly(() => plain(colour, { rough: 0.95, side: THREE.DoubleSide })), new THREE.ConeGeometry(r, 0.55, 8, 1, true), x, h, z);
}

export function pot(b, x, z, r = 0.24, colour = 0xb8674a) {
  b.tube(plain(colour, { rough: 0.85 }), r, r * 0.72, r * 1.7, x, 0, z, 14);
  b.tube(mat.dark(), r * 0.88, r * 0.88, 0.02, x, r * 1.66, z, 14);
}

export function bales(b, x, z, turn = 0, count = 3) {
  const straw = surface('timber', 0xe3c069, { rough: 1 });
  b.at(x, 0, z, turn, () => {
    const spots = [[-0.62, 0], [0.62, 0], [0, 0.5], [0, 0, 0.95]];
    for (let i = 0; i < count; i += 1) {
      const [px, y] = i < 2 ? [spots[i][0], 0] : [0, 0.5];
      b.box(straw, 1.15, 0.5, 0.6, px, y, i % 2 ? 0.03 : 0);
      for (const s of [-0.28, 0.28]) b.box(plain(0x8f6f35), 0.03, 0.51, 0.61, px + s, y, i % 2 ? 0.03 : 0);
    }
  });
}

export function logs(b, x, y, z, w, h, length = 0.45) {
  const face = plain(0xd2a878, { rough: 0.95 }), bark = mat.post(0x76583f);
  const r = 0.085, rows = Math.max(1, Math.floor(h / (r * 1.76)));
  for (let row = 0; row < rows; row += 1) {
    const n = Math.floor(w / (r * 2)) - (row % 2);
    for (let i = 0; i < n; i += 1) {
      const px = x - (n - 1) * r + i * r * 2, py = y + r + row * r * 1.74;
      b.tilt(px, py, z, Math.PI / 2, 0, 0, () => {
        b.tube(bark, r * 0.96, r * 0.96, length, 0, -length / 2, 0, 7, true);
        b.tube(face, r * 0.9, r * 0.9, length + 0.004, 0, -length / 2 - 0.002, 0, 7);
      });
    }
  }
}

export function barrel(b, x, z, r = 0.32, h = 0.9, colour = 0x9a7048) {
  b.tube(mat.post(colour), r * 0.9, r * 0.86, h, x, 0, z, 14);
  for (const y of [0.14, 0.5, 0.8]) b.tube(mat.dark(), r * 0.94, r * 0.94, 0.05, x, h * y, z, 14, true);
}

// MARK: - Machines

function wheel(b, x, y, z, r, w, hub = 0xd8d8d4) {
  b.tilt(x, y, z, 0, 0, Math.PI / 2, () => {
    b.tube(plain(0x1f2122, { rough: 0.95 }), r, r, w, 0, -w / 2, 0, 20);
    b.tube(plain(hub, { rough: 0.4, metal: 0.5 }), r * 0.58, r * 0.58, w + 0.02, 0, -w / 2 - 0.01, 0, 14);
  });
}

/// Facing +z, standing on y = 0.
export function car(b, colour = 0x8f3b34) {
  const paint = plain(colour, { rough: 0.25, metal: 0.45, envMapIntensity: 1.3 }), dark = plain(0x15181a, { rough: 0.4 });
  b.at(0, 0, 0, -Math.PI / 2, () => {
    // Side view: nose to +x.
    b.extrude(paint, [[-2.1, 0.34], [2.05, 0.34], [2.15, 0.52], [2.08, 0.76], [1.1, 0.93], [-1.85, 0.98], [-2.16, 0.86]], -0.86, 0.86);
    b.extrude(glass(), [[-1.8, 0.95], [1.05, 0.92], [0.28, 1.42], [-1.28, 1.44]], -0.71, 0.71);
    b.extrude(paint, [[-1.36, 1.41], [0.36, 1.39], [0.2, 1.47], [-1.2, 1.49]], -0.69, 0.69);
    for (const s of [-1, 1]) {
      b.bar(paint, [1.02, 0.92, s * 0.72], [0.27, 1.43, s * 0.7], 0.07, 0.05);
      b.bar(paint, [-1.78, 0.96, s * 0.72], [-1.28, 1.45, s * 0.7], 0.1, 0.05);
      b.box(paint, 0.09, 0.5, 0.04, -0.38, 0.94, s * 0.715);
      b.box(paint, 0.16, 0.12, 0.2, 0.86, 0.95, s * 0.9);
      b.box(plain(0xf6f6ee, { rough: 0.2, emissive: 0xfff4d8, emissiveIntensity: 0.25 }), 0.06, 0.13, 0.36, 2.1, 0.6, s * 0.6);
      b.box(plain(0xa3201b, { rough: 0.3 }), 0.06, 0.13, 0.36, -2.13, 0.72, s * 0.6);
    }
    b.box(dark, 4.2, 0.14, 1.76, 0, 0.24, 0);
  });
  for (const s of [-1, 1]) for (const z of [1.3, -1.32]) wheel(b, s * 0.8, 0.33, z, 0.33, 0.22);
}

export function tractor(b, colour = 0x3f7d3a) {
  const paint = plain(colour, { rough: 0.35, metal: 0.25 }), yellow = 0xe6b93a;
  b.at(0, 0, 0, -Math.PI / 2, () => {
    b.extrude(paint, [[0.15, 0.75], [1.75, 0.75], [1.8, 1.3], [0.15, 1.48]], -0.36, 0.36);
    b.box(plain(0x222527), 0.1, 0.42, 0.62, 1.8, 0.8, 0);
    b.extrude(paint, [[-1.15, 0.7], [0.15, 0.7], [0.15, 1.05], [-1.15, 1.15]], -0.55, 0.55);
    b.extrude(glass(), [[-1.0, 1.1], [0.15, 1.1], [0.05, 2.2], [-0.95, 2.2]], -0.55, 0.55);
    b.box(paint, 1.25, 0.1, 1.3, -0.45, 2.2, 0);
    for (const s of [-1, 1]) {
      b.bar(paint, [0.15, 1.05, s * 0.55], [0.05, 2.22, s * 0.55], 0.07);
      b.bar(paint, [-1.0, 1.1, s * 0.55], [-0.95, 2.22, s * 0.55], 0.07);
    }
  });
  b.tube(mat.dark(), 0.045, 0.045, 0.95, 0.2, 1.35, 1.1, 8);
  for (const s of [-1, 1]) {
    wheel(b, s * 0.82, 0.78, -0.6, 0.78, 0.4, yellow);
    wheel(b, s * 0.66, 0.46, 1.3, 0.46, 0.26, yellow);
  }
}

export function rowboat(b, colour = 0x4f7f94) {
  const hull = plain(colour, { rough: 0.5, side: THREE.DoubleSide }), wood = mat.deck(0xc79a66);
  const ribs = [[-1.7, 0.5, 0.52], [-0.9, 0.66, 0.48], [0.2, 0.66, 0.47], [1.1, 0.46, 0.55], [1.85, 0.04, 0.72]];
  for (let i = 0; i + 1 < ribs.length; i += 1) {
    const [za, wa, ha] = ribs[i], [zb, wb, hb] = ribs[i + 1];
    for (const s of [-1, 1]) {
      const p = [v(s * wa, ha, za), v(s * wb, hb, zb), v(s * wb * 0.55, 0.02, zb * 0.92), v(s * wa * 0.6, 0, za)];
      b.face(hull, s > 0 ? p : p.reverse());
      b.bar(wood, [s * wa, ha, za], [s * wb, hb, zb], 0.06);
    }
    b.face(wood, [v(-wa * 0.6, 0.06, za), v(wa * 0.6, 0.06, za), v(wb * 0.55, 0.07, zb * 0.92), v(-wb * 0.55, 0.07, zb * 0.92)].reverse());
  }
  b.box(hull, 1.0, 0.5, 0.04, 0, 0.02, -1.7);
  for (const z of [-0.9, 0.3]) b.box(wood, 1.2, 0.05, 0.28, 0, 0.32, z);
}

// MARK: - Livestock

function drawGoat(b, x, y, z, turn, colour) {
  const coat = plain(colour, { rough: 1 }), horn = plain(0x5a5046, { rough: 0.8 });
  b.at(x, y, z, turn, () => {
    b.ball(coat, 0.26, 0, 0.62, 0, [0.85, 0.95, 1.75], 10);
    b.bar(coat, [0, 0.7, 0.34], [0, 1.0, 0.56], 0.17, 0.2);
    b.ball(coat, 0.125, 0, 1.03, 0.64, [0.8, 0.9, 1.5], 8);
    for (const s of [-1, 1]) {
      for (const lz of [0.3, -0.3]) b.box(coat, 0.075, 0.48, 0.085, s * 0.13, 0, lz);
      b.bar(horn, [s * 0.05, 1.12, 0.56], [s * 0.08, 1.3, 0.44], 0.035);
      b.ball(coat, 0.06, s * 0.14, 1.04, 0.54, [1.5, 0.4, 0.7], 6);
    }
    b.bar(coat, [0, 0.72, -0.42], [0, 0.86, -0.52], 0.06);
  });
}

/// A dairy cow, 1.4 m at the shoulder, grazing or looking up.
function drawCow(b, x, y, z, turn, colour, patch, grazing = false) {
  const coat = plain(colour, { rough: 1 }), spot = plain(patch, { rough: 1 }), pink = plain(0xdba894, { rough: 0.9 }), horn = plain(0xe6dcc6, { rough: 0.7 }), hoof = plain(0x3a332d, { rough: 0.9 });
  b.at(x, y, z, turn, () => {
    b.ball(coat, 0.44, 0, 1.0, 0, [0.82, 0.92, 2.05], 14);
    b.ball(spot, 0.36, 0.13, 1.07, 0.36, [0.72, 0.9, 1.05], 12);
    b.ball(spot, 0.34, -0.12, 1.08, -0.42, [0.74, 0.92, 1.1], 12); b.ball(spot, 0.2, 0.2, 1.05, -0.5, [0.7, 1, 1.2], 10);
    const head = grazing ? [0, 0.32, 1.42] : [0, 1.42, 1.34];
    // The neck narrows towards the head.
    const from = [0, 1.02, 0.6], to = [head[0], head[1] + 0.03, head[2] - 0.1], long = Math.hypot(to[1] - from[1], to[2] - from[2]);
    b.tilt(...from, Math.atan2(to[2] - from[2], to[1] - from[1]), 0, 0, () => b.tube(coat, 0.12, 0.29, long, 0, 0, 0, 12));
    b.ball(coat, 0.15, ...head, [0.85, 0.95, 1.7], 10);
    b.ball(pink, 0.1, head[0], head[1] - 0.05, head[2] + 0.24, [1.05, 0.85, 0.7], 8);
    b.ball(pink, 0.17, 0, 0.66, -0.42, [1, 0.8, 1.1], 8);
    for (const s of [-1, 1]) {
      b.bar(horn, [s * 0.1, head[1] + 0.13, head[2] - 0.12], [s * 0.22, head[1] + 0.27, head[2] - 0.08], 0.045);
      b.ball(coat, 0.09, s * 0.23, head[1] + 0.06, head[2] - 0.14, [1.5, 0.5, 0.8], 6);
      for (const lz of [0.62, -0.68]) { b.box(coat, 0.15, 0.78, 0.17, s * 0.23, 0.08, lz); b.box(hoof, 0.16, 0.1, 0.18, s * 0.23, 0, lz); }
    }
    b.bar(coat, [0, 1.25, -0.88], [0.03, 0.55, -0.98], 0.05); b.ball(spot, 0.07, 0.03, 0.5, -0.98, [0.8, 1.6, 0.8], 6);
  });
}

function drawPig(b, x, y, z, turn, colour) {
  const coat = plain(colour, { rough: 0.95 }), snout = plain(0xd98f86, { rough: 0.85 });
  b.at(x, y, z, turn, () => {
    b.ball(coat, 0.27, 0, 0.45, 0, [0.9, 0.95, 1.9], 12);
    b.ball(coat, 0.19, 0, 0.5, 0.5, [0.95, 0.95, 1.15], 10);
    b.tilt(0, 0.46, 0.68, Math.PI / 2, 0, 0, () => b.tube(snout, 0.075, 0.08, 0.1, 0, 0, 0, 10));
    for (const s of [-1, 1]) {
      b.tilt(s * 0.12, 0.62, 0.52, 0.7, 0, s * -0.4, () => b.box(coat, 0.13, 0.16, 0.03, 0, 0, 0));
      for (const lz of [0.32, -0.34]) b.box(coat, 0.1, 0.26, 0.11, s * 0.14, 0, lz);
    }
    b.bar(coat, [0, 0.55, -0.5], [0.06, 0.66, -0.56], 0.035);
  });
}

function drawRabbit(b, x, y, z, turn, colour) {
  const coat = plain(colour, { rough: 1 });
  b.at(x, y, z, turn, () => {
    b.ball(coat, 0.1, 0, 0.1, -0.03, [0.85, 0.95, 1.35], 8); b.ball(coat, 0.065, 0, 0.19, 0.11, [0.9, 0.95, 1.2], 8); b.ball(plain(0xf6f3ec, { rough: 1 }), 0.035, 0, 0.1, -0.17, [1, 1, 1], 6);
    for (const s of [-1, 1]) b.bar(coat, [s * 0.025, 0.23, 0.08], [s * 0.04, 0.37, 0.03], 0.03, 0.045);
  });
}

function drawHen(b, x, y, z, turn, colour) {
  const coat = plain(colour, { rough: 1 });
  b.at(x, y, z, turn, () => {
    b.ball(coat, 0.13, 0, 0.2, 0, [0.85, 0.95, 1.25], 8);
    b.ball(coat, 0.065, 0, 0.37, 0.13, [1, 1.15, 1], 7);
    b.bar(coat, [0, 0.24, -0.1], [0, 0.38, -0.2], 0.1, 0.05);
    b.box(plain(0xc63a2f), 0.02, 0.06, 0.08, 0, 0.42, 0.13);
    b.box(plain(0xe0a53a), 0.025, 0.02, 0.05, 0, 0.35, 0.2);
    for (const s of [-1, 1]) b.box(plain(0xe0a53a), 0.015, 0.1, 0.015, s * 0.04, 0, 0);
  });
}

export { clearGlass, glass, plain, surface };

// Snow does not lie on anything warm.
const warm = (draw) => (...given) => indoors(() => draw(...given));
export const goat = warm(drawGoat), cow = warm(drawCow), pig = warm(drawPig), rabbit = warm(drawRabbit), hen = warm(drawHen);
