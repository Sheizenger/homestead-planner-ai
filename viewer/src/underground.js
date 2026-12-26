// What is under the plot: the ground lifted off like the lid of a museum
// model, with the pipes and cables hanging at their own depth, soil in layers
// on the walls, and the frost line drawn on them.
//
// How far the lid is off is one number. At 1 the whole plot is open; below
// that the far part stays covered, and the wall between is a section through
// the ground that can be pulled back and forth.

import * as THREE from 'three';

/// Depth is drawn this many times over: two metres is nothing beside eighty.
export const STRETCH = 3;
export const KINDS = { water: 0x3b8df0, garden: 0x12b89a, sewer: 0xf07a35, power: 0xf5b81c };
const RADIUS = { water: 0.17, garden: 0.13, sewer: 0.27, power: 0.13 };

const EARTH = {
  loam: [0x3d2a1c, 0x7a5436, 0xa27a50], clay: [0x40291d, 0x8a4f30, 0xb06b42], sandy: [0x5a4329, 0xb08d57, 0xd1b27a],
  rocky: [0x423528, 0x7c7468, 0x9a9286], unknown: [0x3d2a1c, 0x7a5436, 0xa27a50],
};

/// The part of a polygon where n·p ≤ c.
function clip(points, nx, ny, c) {
  const out = [];
  points.forEach((a, i) => {
    const b = points[(i + 1) % points.length], da = nx * a.x + ny * a.y - c, db = nx * b.x + ny * b.y - c;
    if (da <= 0) out.push(a);
    if (da * db < 0) { const t = da / (da - db); out.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }); }
  });
  return out;
}

const signedArea = (p) => p.reduce((s, a, i) => { const b = p[(i + 1) % p.length]; return s + a.x * b.y - b.x * a.y; }, 0) / 2;

function mesh(position, index, uv, material) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
  if (uv) g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(index); g.computeVertexNormals();
  return new THREE.Mesh(g, material);
}

/// Uniforms the ground's own shader reads to leave the opened part out.
export const openGround = { count: { value: 0 }, shape: { value: Array.from({ length: 24 }, () => new THREE.Vector2()) } };

export class Underground {
  constructor(plan, land) {
    this.plan = plan; this.land = land;
    this.group = new THREE.Group();
    this.lines = plan.services ?? [];
    this.deep = Math.max(1.6, plan.frost + 0.3, ...this.lines.flatMap((l) => l.points.map((p) => p.depth + 0.45)));
    this.hidden = new Set();
    this.pit = new THREE.Group(); this.pipes = new THREE.Group();
    this.group.add(this.pit, this.pipes);
    this.makeSoil(); this.makePipes();
  }

  under(x, z, depth) { return this.land.grade(x, z) - depth * STRETCH; }

  makeSoil() {
    const layers = EARTH[this.plan.soil] ?? EARTH.loam;
    this.soil = new THREE.ShaderMaterial({
      uniforms: {
        top: { value: new THREE.Color(layers[0]) }, mid: { value: new THREE.Color(layers[1]) }, low: { value: new THREE.Color(layers[2]) },
        frost: { value: this.plan.frost }, stony: { value: this.plan.soil === 'rocky' ? 1 : this.plan.soil === 'sandy' ? 0.1 : 0.4 }, sunny: { value: 1 },
      },
      vertexShader: `varying vec2 vUv; varying vec3 vN; void main() { vUv = uv; vN = normal; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }`,
      fragmentShader: `
        uniform vec3 top, mid, low; uniform float frost, stony, sunny; varying vec2 vUv; varying vec3 vN;
        float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 45758.5453); }
        float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
        void main() {
          // u runs along the wall in metres, v is the true depth.
          vec2 p = vec2(vUv.x, vUv.y * ${STRETCH.toFixed(1)});
          float wave = (noise(vec2(p.x * .35, 3.)) - .5) * .16 + (noise(vec2(p.x * 1.7, 9.)) - .5) * .06;
          float d = vUv.y + wave;
          vec3 c = mix(top, mid, smoothstep(.24, .36, d));
          c = mix(c, low, smoothstep(.95, 1.35, d + wave));
          c *= .82 + .32 * noise(p * vec2(1.1, 3.6)) + .12 * (noise(p * 9.) - .5);
          // Stones, more of them further down.
          vec2 cell = floor(p * 1.5), at = fract(p * 1.5) - .5; float r = hash(cell);
          float stone = smoothstep(.03, .0, length((at - (vec2(hash(cell + 7.), hash(cell + 3.)) - .5) * .5) * vec2(1., 1.35)) - .19 * hash(cell + 11.) - .03);
          c = mix(c, vec3(.60, .57, .52) * (.75 + .4 * hash(cell + 5.)), stone * step(1. - stony * .55, r) * smoothstep(.3, .7, d));
          // Turf at the lip.
          c = mix(vec3(.33, .47, .16), c, smoothstep(.03, .07, vUv.y + (noise(p * vec2(6., 1.)) - .5) * .05));
          // Frozen ground is paler, down to a dashed line.
          if (frost > .05) {
            c = mix(c, vec3(.66, .80, .93), .20 * step(vUv.y, frost));
            float line = smoothstep(.022, .012, abs(vUv.y - frost)) * step(.38, fract(vUv.x * .55));
            c = mix(c, vec3(.86, .95, 1.), line);
          }
          float half_ = abs(fract(vUv.y * 2. + .5) - .5) / 2.;
          c = mix(c, vec3(1.), .20 * smoothstep(.010, .004, half_) * step(.2, vUv.y));
          float shade = .74 + .30 * abs(vN.x) * .6 + .16 * max(0., vN.z);
          gl_FragColor = vec4(c * shade * 1.12 * sunny * (1. - .20 * smoothstep(.0, 3., vUv.y)), 1.);
          #include <colorspace_fragment>
        }`,
      side: THREE.FrontSide,
    });
  }

  /// Opens the ground on the side towards `theta`, as far as `share` says.
  open(share, theta) {
    const { land } = this;
    let dry = this.plan.boundary;
    if (land.water) {
      // The pit stops at the bank: water is not dug.
      const reach = Math.max(...land.bank.map((b) => b[1])) + 1.6, edge = this.plan.water.edge;
      const [nx, ny, c] = { north: [0, -1, -(land.z0 + reach)], south: [0, 1, land.z1 - reach], west: [-1, 0, -(land.x0 + reach)], east: [1, 0, land.x1 - reach] }[edge];
      dry = clip(dry, nx, ny, c);
    }
    // Square to the plot, on whichever side is nearest the eye.
    const quarter = Math.round(theta / (Math.PI / 2)), way = [[0, 1], [1, 0], [0, -1], [-1, 0]][((quarter % 4) + 4) % 4];
    const along = dry.map((p) => p.x * way[0] + p.y * way[1]), low = Math.min(...along), high = Math.max(...along);
    let opened = share >= 0.995 ? dry : clip(dry, -way[0], -way[1], -(high - (high - low) * Math.max(0.02, share)));
    if (opened.length < 3) opened = [];
    if (opened.length > 24) opened = opened.slice(0, 24);
    if (signedArea(opened) < 0) opened = [...opened].reverse();
    this.opened = opened;
    openGround.count.value = opened.length;
    opened.forEach((p, i) => openGround.shape.value[i].set(p.x, p.y));

    for (const m of this.pit.children) m.geometry.dispose();
    this.pit.clear();
    if (!opened.length) return;
    const position = [], uv = [], index = [];
    let run = 0;
    opened.forEach((a, i) => {
      const b = opened[(i + 1) % opened.length], length = Math.hypot(b.x - a.x, b.y - a.y), k = position.length / 3;
      for (const [p, u] of [[a, run], [b, run + length]]) for (const d of [0, this.deep]) { position.push(p.x, this.under(p.x, p.y, d), p.y); uv.push(u, d); }
      // Facing in, so the near walls are never in the way.
      index.push(k, k + 1, k + 2, k + 1, k + 3, k + 2);
      run += length;
    });
    this.pit.add(mesh(position, index, uv, this.soil));
    const shape = opened.map((p) => new THREE.Vector2(p.x, p.y)), faces = THREE.ShapeUtils.triangulateShape(shape, []);
    const floor = mesh(opened.flatMap((p) => [p.x, this.under(p.x, p.y, this.deep), p.y]), faces.flatMap(([a, b, c]) => [a, c, b]), opened.map(() => [0, 0]).flat(), this.floorMaterial());
    // It takes no shadow: the ground between it and the sun is there, only not drawn.
    this.pit.add(floor, this.outlines());
  }

  floorMaterial() {
    this.bed ??= new THREE.MeshStandardMaterial({ color: new THREE.Color((EARTH[this.plan.soil] ?? EARTH.loam)[2]).multiplyScalar(0.62), roughness: 1, side: THREE.DoubleSide });
    return this.bed;
  }

  /// Where paths and buildings are on the ground that is no longer drawn.
  outlines() {
    const position = [];
    for (const path of this.plan.paths) path.points.forEach((a, i) => {
      const b = path.points[i + 1];
      if (!b) return;
      const l = Math.hypot(b.x - a.x, b.y - a.y) || 1, nx = -(b.y - a.y) / l * path.width / 2, ny = (b.x - a.x) / l * path.width / 2;
      const [p, q, r, s] = [[a.x + nx, a.y + ny], [b.x + nx, b.y + ny], [b.x - nx, b.y - ny], [a.x - nx, a.y - ny]].map(([x, z]) => [x, this.land.grade(x, z) + 0.03, z]);
      position.push(...p, ...q, ...r, ...p, ...r, ...s);
    });
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
    this.faint ??= new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.13, side: THREE.DoubleSide, depthWrite: false });
    const m = new THREE.Mesh(g, this.faint);
    m.renderOrder = 5;
    return m;
  }

  // Pipes --------------------------------------------------------------------

  makePipes() {
    this.materials = {};
    for (const [kind, colour] of Object.entries(KINDS)) {
      const c = document.createElement('canvas'); c.width = 64; c.height = 1;
      const x = c.getContext('2d'), g = x.createLinearGradient(0, 0, 64, 0);
      for (const [at, light] of [[0, 0], [0.5, 0.02], [0.8, 1], [0.86, 0], [1, 0]]) g.addColorStop(at, `rgb(${light * 255},${light * 255},${light * 255})`);
      x.fillStyle = g; x.fillRect(0, 0, 64, 1);
      const pulse = new THREE.CanvasTexture(c);
      pulse.wrapS = THREE.RepeatWrapping;
      const solid = new THREE.MeshStandardMaterial({ color: colour, roughness: 0.42, metalness: 0.05, emissive: 0xffffff, emissiveMap: pulse, emissiveIntensity: 0.55 });
      // Seen through whatever ground is still in the way.
      const through = new THREE.MeshBasicMaterial({ color: colour, transparent: true, opacity: 0.22, depthTest: false, depthWrite: false });
      this.materials[kind] = { solid, through, pulse };
    }
    for (const line of this.lines) {
      const path = this.route(line), group = new THREE.Group(), { solid, through } = this.materials[line.kind];
      const length = path.getLength(), r = RADIUS[line.kind];
      const tube = new THREE.TubeGeometry(path, Math.max(8, Math.round(length * 2)), r, 10, false);
      const uv = tube.attributes.uv;
      for (let i = 0; i < uv.count; i += 1) uv.setX(i, uv.getX(i) * length / 5);
      const body = new THREE.Mesh(tube, solid), ghost = new THREE.Mesh(tube, through);
      ghost.renderOrder = 15;
      const grip = new THREE.Mesh(new THREE.TubeGeometry(path, Math.max(8, Math.round(length)), r + 0.55, 6, false), new THREE.MeshBasicMaterial({ visible: false }));
      grip.userData.service = line.id;
      group.add(body, ghost, grip);
      // A collar at each end, and at the tee.
      for (const end of [line.points[0], line.points.at(-1)]) {
        const ball = new THREE.Mesh(new THREE.SphereGeometry(r * 1.65, 16, 12), solid);
        ball.position.set(end.x, this.under(end.x, end.y, end.depth), end.y);
        group.add(ball);
      }
      group.userData = { line, r };
      this.pipes.add(group);
    }
  }

  /// Along the trench, up at the ends, with the corners eased.
  route(line) {
    const at = (p, depth = p.depth) => new THREE.Vector3(p.x, this.under(p.x, p.y, depth), p.y);
    const corners = line.points.map((p) => at(p));
    if (line.rises[0]) corners.unshift(at(line.points[0], 0));
    if (line.rises[1]) corners.push(at(line.points.at(-1), 0));
    const path = new THREE.CurvePath();
    let from = corners[0];
    for (let i = 1; i < corners.length; i += 1) {
      const here = corners[i], next = corners[i + 1];
      if (!next) { path.add(new THREE.LineCurve3(from, here)); break; }
      const ease = Math.min(0.8, from.distanceTo(here) * 0.45, here.distanceTo(next) * 0.45);
      const a = here.clone().lerp(from, ease / Math.max(1e-6, here.distanceTo(from))), b = here.clone().lerp(next, ease / Math.max(1e-6, here.distanceTo(next)));
      path.add(new THREE.LineCurve3(from, a)); path.add(new THREE.QuadraticBezierCurve3(a, here, b));
      from = b;
    }
    return path;
  }

  flow(seconds) { for (const { pulse } of Object.values(this.materials)) pulse.offset.x = -seconds * 0.28 % 1; }

  has(id) { return this.pipes.children.some((g) => g.userData.line.id === id); }

  show(kind, on) {
    if (on) this.hidden.delete(kind); else this.hidden.add(kind);
    for (const g of this.pipes.children) g.visible = !this.hidden.has(g.userData.line.kind);
  }

  highlight(id) {
    for (const g of this.pipes.children) {
      const on = g.userData.line.id === id;
      g.children[1].material = on ? (this.bright ??= new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.75, depthTest: false, depthWrite: false })) : this.materials[g.userData.line.kind].through;
    }
  }

  pick(ray) {
    const grips = this.pipes.children.filter((g) => g.visible).map((g) => g.children[2]);
    grips.forEach((g) => { g.material.visible = true; });
    const id = ray.intersectObjects(grips, false)[0]?.object.userData.service ?? null;
    grips.forEach((g) => { g.material.visible = false; });
    return id;
  }

  /// Where to write depths: on the corner of the pit furthest from the eye.
  marks(eye) {
    if (!this.opened?.length) return [];
    let best = null;
    for (const p of this.opened) { const d = Math.hypot(p.x - eye.x, p.y - eye.z); if (!best || d > best.d) best = { d, p }; }
    const list = [];
    for (let d = 0.5; d < this.deep - 0.1; d += 0.5) list.push({ depth: d, at: new THREE.Vector3(best.p.x, this.under(best.p.x, best.p.y, d), best.p.y) });
    if (this.plan.frost > 0.05) {
      const other = this.opened.reduce((a, p) => { const d = Math.hypot(p.x - best.p.x, p.y - best.p.y) - Math.hypot(p.x - eye.x, p.y - eye.z) * -0.6; return !a || d > a.d ? { d, p } : a; }, null).p;
      const x = (best.p.x + other.x) / 2, z = (best.p.y + other.y) / 2;
      list.push({ frost: this.plan.frost, at: new THREE.Vector3(x, this.under(x, z, this.plan.frost), z) });
    }
    return list;
  }

  dispose() {
    openGround.count.value = 0;
    this.group.traverse((n) => { if (n.isMesh) n.geometry.dispose(); });
    for (const { solid, through, pulse } of Object.values(this.materials)) { solid.dispose(); through.dispose(); pulse.dispose(); }
    for (const m of [this.soil, this.bed, this.faint, this.bright]) m?.dispose();
  }
}

/// Buildings as glass: their shape without their weight.
export const glassy = new THREE.ShaderMaterial({
  uniforms: { tint: { value: new THREE.Color(0xdff0ff) } },
  vertexShader: `varying vec3 vN, vV; void main() { vec4 p = modelViewMatrix * vec4(position, 1.); vN = normalize(normalMatrix * normal); vV = normalize(-p.xyz); gl_Position = projectionMatrix * p; }`,
  fragmentShader: `uniform vec3 tint; varying vec3 vN, vV; void main() { float f = 1. - abs(dot(normalize(vN), normalize(vV))); gl_FragColor = vec4(tint, .055 + .34 * pow(f, 2.2)); }`,
  transparent: true, depthWrite: false, side: THREE.FrontSide,
});
