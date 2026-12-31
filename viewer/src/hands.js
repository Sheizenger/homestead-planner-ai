// What the hand does to a plan: how far things are from each other, what a
// corner pulled out makes of a thing, and where a tape catches. Plan
// coordinates throughout, in metres; nothing here draws.
import { footprint } from './land.js';

const cross = (ax, ay, bx, by) => ax * by - ay * bx;

/// How far from `p` along the unit vector `d` the first of these outlines is.
function reach(p, d, outlines) {
  let best = Infinity;
  for (const line of outlines) for (let i = 0; i < line.length; i += 1) {
    const a = line[i], b = line[(i + 1) % line.length], ex = b.x - a.x, ey = b.y - a.y, k = cross(d.x, d.y, ex, ey);
    if (Math.abs(k) < 1e-9) continue;
    const t = cross(a.x - p.x, a.y - p.y, ex, ey) / k, u = cross(a.x - p.x, a.y - p.y, d.x, d.y) / k;
    if (t > 1e-6 && t < best && u >= -1e-6 && u <= 1 + 1e-6) best = t;
  }
  return best;
}

/// The clear ground on each of the four sides of `o`, up to whatever comes
/// first: another thing or the edge of the plot. Lines to draw, with a length.
export function gaps(plan, o) {
  const others = plan.objects.filter((x) => x.id !== o.id && !x.roofOf).map((x) => footprint(x)), all = [...others, plan.boundary], corners = footprint(o), found = [];
  for (let i = 0; i < 4; i += 1) {
    const a = corners[i], b = corners[(i + 1) % 4], l = Math.hypot(b.x - a.x, b.y - a.y) || 1, out = { x: (b.y - a.y) / l, y: -(b.x - a.x) / l };
    let best = null;
    // Not from the middle alone: what stands a little aside is as near.
    for (const k of [0.5, 0.02, 0.98, 0.26, 0.74]) {
      const from = { x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k }, t = reach(from, out, all);
      if (t < (best?.length ?? Infinity) - 0.05) best = { a: from, b: { x: from.x + out.x * t, y: from.y + out.y * t }, length: t };
    }
    if (best && best.length >= 0.1 && Number.isFinite(best.length)) found.push(best);
  }
  return found;
}

/// `o` with its corner `k` (as `footprint` counts them) pulled to `to`, the one
/// across from it staying where it is. No smaller than `o.least`.
export function pulled(o, k, to, snap = (n) => n) {
  const still = footprint(o)[(k + 2) % 4], a = o.rot * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), dx = to.x - still.x, dy = to.y - still.y;
  const right = k === 1 || k === 2 ? 1 : -1, down = k >= 2 ? 1 : -1, [lw, ld] = o.least ?? [1, 1];
  const w = Math.min(200, Math.max(lw, snap((dx * c + dy * s) * right))), d = Math.min(200, Math.max(ld, snap((-dx * s + dy * c) * down)));
  const hx = w / 2 * right, hy = d / 2 * down;
  return { ...o, w, d, x: still.x + hx * c - hy * s, y: still.y + hx * s + hy * c };
}

/// Where a tape laid at `p` catches: a corner if there is one near, or a wall.
export function caught(plan, p, within = 0.9) {
  let corner = null, wall = null;
  for (const line of [...plan.objects.filter((o) => !o.roofOf).map((o) => footprint(o)), plan.boundary]) for (let i = 0; i < line.length; i += 1) {
    const a = line[i], b = line[(i + 1) % line.length], far = Math.hypot(a.x - p.x, a.y - p.y);
    if (far < within && far < (corner?.far ?? Infinity)) corner = { x: a.x, y: a.y, far };
    const ex = b.x - a.x, ey = b.y - a.y, l = ex * ex + ey * ey || 1, t = Math.min(1, Math.max(0, ((p.x - a.x) * ex + (p.y - a.y) * ey) / l)), at = { x: a.x + ex * t, y: a.y + ey * t }, off = Math.hypot(at.x - p.x, at.y - p.y);
    if (off < within * 0.6 && off < (wall?.far ?? Infinity)) wall = { ...at, far: off };
  }
  const best = corner ?? wall;
  return best ? { x: best.x, y: best.y } : p;
}

/// Which way an arrow on the keyboard goes on the plan, seen from `azimuth`:
/// along the sides of the plot, whichever is nearest to what is up on screen.
export function step(key, azimuth) {
  const turn = Math.round(azimuth / (Math.PI / 2)) * Math.PI / 2, [x, y] = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] }[key];
  const c = Math.round(Math.cos(turn)), s = Math.round(Math.sin(turn));
  return { x: x * c + y * s, y: -x * s + y * c };
}
