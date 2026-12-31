// Films the demo: node film.cjs [--shot name] [--frame seconds] → docs/demo
//
// Every frame is asked for by its time, so the film is the same on any
// machine however slow, and can be shot in parts by several browsers at once.
// Needs ffmpeg and Playwright; the plans are the ones in plans/.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path'), os = require('os');
const { execFileSync } = require('child_process');

const WIDTH = 1280, HEIGHT = 720, RATE = 24, FADE = 0.4;
const out = path.join(__dirname, '..', 'docs', 'demo');
const option = (name) => { const i = process.argv.indexOf('--' + name); return i < 0 ? null : process.argv[i + 1]; };

const SHOTS = [
  {
    name: 'plan', plan: 'riverside', seconds: 8,
    en: ['Say what you want on your land', 'House, barn, pool, goats, a dock on the river'],
    ru: ['Скажите, что хотите на своей земле', 'Дом, сарай, бассейн, козы, причал на реке'],
    at: (t) => ({ theta: 0.15 + t * 0.95, phi: 1.02 - 0.12 * Math.sin(t * Math.PI), zoom: 1.02 - t * 0.14, hour: 0.3 + t * 0.35, grown: t / 0.55 }),
  },
  {
    name: 'close', plan: 'riverside', seconds: 5.5,
    en: ['A place, not a diagram', 'Turn it, walk the camera in, change the hour and the month'],
    ru: ['Место, а не схема', 'Крутите, приближайте, меняйте час и месяц'],
    at: (t) => ({ theta: 0.95 - t * 0.75, phi: 1.24, zoom: 0.5, focus: [-6 + t * 9, 4 - t * 2], hour: 0.6 + t * 0.29 }),
  },
  {
    name: 'gates', plan: 'riverside', seconds: 6, fences: ['hedge', 'picket', 'stone', 'boards'],
    en: ['A gate for the car, a gate for you', 'A hedge, pickets, stone or boards: around the plot or only along the road'],
    ru: ['Ворота для машины, калитка для вас', 'Живая изгородь, штакетник, камень или доски — вокруг участка или только вдоль дороги'],
    at: (t) => ({ theta: 0.62 - t * 0.5, phi: 1.13, zoom: 0.4, focus: [-4 + t * 2, 18.5], hour: 0.42 + t * 0.12 }),
  },
  {
    name: 'under', plan: 'riverside', seconds: 8, under: true,
    en: ['Look under the ground', 'Water, drains and cables, laid below the frost of the place'],
    ru: ['Загляните под землю', 'Вода, канализация и кабели — глубже промерзания этого места'],
    at: (t) => ({ theta: 0.45 + t * 0.35, phi: 1.02, zoom: 0.92 - 0.1 * t, hour: 0.55, share: t < 0.12 ? 0 : t < 0.55 ? (t - 0.12) / 0.43 : t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3 * 0.45 }),
  },
  {
    name: 'hills', plan: 'alps', seconds: 6.5,
    en: ['Put it on a real plot', 'Paste the listing: hills, roads, woods and climate come from open data'],
    ru: ['Поставьте план на реальный участок', 'Вставьте объявление: холмы, дороги, лес и климат — из открытых данных'],
    at: (t) => ({ theta: 1.55 + t * 0.95, phi: 1.41 - t * 0.08, zoom: 1.75 - 0.75 * t, hour: 0.42 + t * 0.2 }),
  },
  {
    name: 'forest', plan: 'forest', seconds: 9, months: [0, 4, 7, 9],
    en: ['All the year round', 'Near Moscow: snow and lit windows, blossom, harvest, autumn leaves'],
    ru: ['Круглый год', 'Подмосковье: снег и свет в окнах, цветение, урожай, осенняя листва'],
    at: (t) => ({ theta: 0.25 + t * 0.7, phi: 1.1, zoom: 0.92 - t * 0.14, hour: t < 0.25 ? 0.93 : 0.42 + t * 0.2 }),
  },
  {
    name: 'shape', plan: 'drawn', seconds: 7, outline: 0.36,
    en: ['Any shape of plot', 'Draw the outline; the plan is fitted to it'],
    ru: ['Участок любой формы', 'Нарисуйте контур — план подстроится'],
    at: (t) => { const k = Math.min(1, Math.max(0, (t - 0.36) / 0.4)), e = k * k * (3 - 2 * k); return { theta: 0.0001 + e * 0.75, phi: 0.02 + e * 0.95, zoom: 1.24 - e * 0.32, focus: [0, 8 - e * 8], hour: 0.5, grown: (t - 0.36) / 0.5 }; },
  },
  {
    name: 'figures', plan: 'riverside', seconds: 5.5,
    en: ['And what it adds up to', 'Food, power, water, work, bills and the cost of building'],
    ru: ['И во что это сложится', 'Еда, свет, вода, труд, счета и цена стройки'],
    tiles: [['60%', 'of the food'], ['86%', 'of the power'], ['19 h', 'of work a week'], ['$1,410', 'of bills a year']],
    at: (t) => ({ theta: 0.8 + t * 0.4, phi: 1.1, zoom: 1.05 + 0.1 * t, hour: 0.74 + t * 0.15 }),
  },
];

const STYLE = `
  #film { position: fixed; inset: 0; pointer-events: none; font-family: -apple-system, "SF Pro Display", Inter, "Open Sans", "Liberation Sans", sans-serif; color: #fff; }
  #film .veil { position: absolute; inset: auto 0 0 0; height: 46%; background: linear-gradient(transparent, rgba(8, 20, 14, .62)); }
  #film .words { position: absolute; left: 56px; bottom: 46px; right: 56px; }
  #film h1 { margin: 0 0 8px; font-size: 46px; font-weight: 700; letter-spacing: -.02em; line-height: 1.05; }
  #film p { margin: 0; font-size: 23px; opacity: .92; }
  #film svg { position: absolute; inset: 0; width: 100%; height: 100%; }
  #film .tiles { position: absolute; right: 48px; top: 48px; display: grid; gap: 12px; width: 250px; }
  #film .tile { background: rgba(255, 255, 255, .93); color: #17301f; border-radius: 16px; padding: 13px 20px; }
  #film .tile b { display: block; font-size: 33px; letter-spacing: -.02em; line-height: 1.1; }
  #film .tile span { font-size: 16px; opacity: .7; }
  #film .black { position: absolute; inset: 0; background: #10241a; }
  #tools, #sun, #pipes, #card { display: none !important; }
`;

async function open(browser, shot) {
  const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT } });
  page.on('pageerror', (e) => { throw e; });
  await page.goto('file://' + path.join(__dirname, '..', 'Homestead', 'Homestead', 'SceneViewer.html'));
  await page.waitForFunction(() => window.homestead?.ready, null, { timeout: 60000 });
  await page.addStyleTag({ content: STYLE });
  await page.evaluate(([plan, shot]) => {
    homestead.freeze(true); homestead.setPlan(plan);
    if (shot.under) homestead.underground(true);
    const film = document.createElement('div'); film.id = 'film';
    film.innerHTML = `<svg></svg><div class="veil"></div><div class="words"><h1></h1><p></p></div><div class="tiles"></div><div class="black"></div>`;
    document.body.append(film);
    film.querySelector('h1').textContent = shot.en[0]; film.querySelector('p').textContent = shot.en[1];
    film.querySelector('.tiles').innerHTML = (shot.tiles ?? []).map(([a, b]) => `<div class="tile"><b>${a}</b><span>${b}</span></div>`).join('');
    // Nothing is there until the outline has been drawn round it.
    const bare = { ...plan, objects: [], paths: [], fences: [], zones: [], services: [] };
    let isBare = false, fence = null;
    window.filmed = (pose, now) => {
      const early = !!now.outline && now.outline.drawn < 1.05;
      if (early !== isBare) { homestead.setPlan(early ? bare : plan); isBare = early; }
      const style = shot.fences?.[Math.min(shot.fences.length - 1, Math.floor(now.at / shot.seconds * shot.fences.length))];
      if (style && style !== fence) { fence = style; homestead.setPlan({ ...plan, fences: plan.fences.map((f) => (f.type === 'perimeter' ? { ...f, style } : f)) }); }
      const month = shot.months?.[Math.min(shot.months.length - 1, Math.floor(now.at / shot.seconds * shot.months.length))];
      if (month !== undefined) homestead.setOptions({ month });
      const { probe } = homestead, { camera, controls, land, pieces, renderer, THREE } = probe;
      const ease = (x) => { const c = Math.min(1, Math.max(0, x)); return 1 - (1 - c) ** 3; };
      if (pose.hour !== undefined) homestead.setOptions({ hour: pose.hour });
      homestead.view(pose.theta, pose.phi);
      const step = camera.position.clone().sub(controls.target).multiplyScalar(pose.zoom ?? 1);
      if (pose.focus) controls.target.set(pose.focus[0], land.height(pose.focus[0] + land.cx, pose.focus[1] + land.cz) + 1.5, pose.focus[1]);
      camera.position.copy(controls.target).add(step); camera.lookAt(controls.target);
      if (pose.share !== undefined) homestead.setOptions({ share: pose.share });
      if (pose.grown !== undefined) {
        const all = [...pieces.values()];
        all.forEach((g, i) => {
          const k = Math.min(1, Math.max(0, pose.grown * 1.35 - i / all.length)) / 0.35, c = Math.min(1, Math.max(0, k)) - 1;
          const s = k <= 0 ? 0 : 1 + 2.1 * c ** 3 + 1.1 * c ** 2;
          g.visible = s > 0.01; g.scale.setScalar(Math.max(0.01, s));
        });
        renderer.shadowMap.needsUpdate = true;
      }
      homestead.freeze(true, 4000 + now.clock * 1000);
      const words = film.querySelector('.words'), k = ease((now.at - 0.25) / 0.7);
      words.style.opacity = k; words.style.transform = `translateY(${(1 - k) * 22}px)`;
      film.querySelectorAll('.tile').forEach((tile, i) => { const e = ease((now.at - 0.7 - i * 0.35) / 0.6); tile.style.opacity = e; tile.style.transform = `translateX(${(1 - e) * 40}px)`; });
      film.querySelector('.black').style.opacity = Math.max(0, 1 - now.at / now.fade, 1 - now.left / now.fade);
      const svg = film.querySelector('svg'); svg.innerHTML = '';
      if (now.outline) {
        const b = homestead.probe.land.plan.boundary, seen = b.map((p) => { const v = new THREE.Vector3(p.x - land.cx, land.height(p.x, p.y) + 0.4, p.y - land.cz).project(camera); return [(v.x + 1) / 2 * innerWidth, (1 - v.y) / 2 * innerHeight]; });
        const done = Math.min(b.length, now.outline.drawn * (b.length + 0.4)), whole = Math.floor(done);
        const points = seen.slice(0, Math.min(b.length, whole + 1)); if (whole >= b.length) points.push(seen[0]);
        else if (whole < b.length) { const a = seen[whole], c = seen[(whole + 1) % b.length], f = ease(done - whole); points.push([a[0] + (c[0] - a[0]) * f, a[1] + (c[1] - a[1]) * f]); }
        svg.style.opacity = now.outline.shown;
        svg.innerHTML = `<polyline points="${points.map((p) => p.join()).join(' ')}" fill="rgba(47,158,92,.2)" stroke="#2f9e5c" stroke-width="5" stroke-linejoin="round" stroke-linecap="round"/>` + points.map((p) => `<circle cx="${p[0]}" cy="${p[1]}" r="8" fill="#fff" stroke="#2f9e5c" stroke-width="4"/>`).join('');
      }
    };
  }, [JSON.parse(fs.readFileSync(path.join(__dirname, 'plans', shot.plan + '.json'))), { ...shot, at: undefined }]);
  return page;
}

async function shoot(page, shot, frame, clock) {
  const at = frame / RATE, t = at / shot.seconds;
  const outline = shot.outline ? { drawn: Math.max(0, t - 0.03) / (shot.outline - 0.06), shown: Math.min(1, Math.max(0, (shot.outline + 0.16 - t) / 0.12)) } : null;
  await page.evaluate(([pose, now]) => window.filmed(pose, now), [shot.at(t), { at, left: shot.seconds - at, clock: clock + at, fade: FADE, outline }]);
  return page.screenshot({ type: 'jpeg', quality: 96 });
}

(async () => {
  const only = option('shot'), still = option('frame');
  const launch = () => chromium.launch({ channel: process.env.BROWSER_CHANNEL || undefined, args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  // Each draws on one core, so every hand gets a browser of its own.
  const hands = +(option('hands') ?? Math.max(1, os.cpus().length - 1));
  const browsers = await Promise.all(Array.from({ length: hands }, launch));
  let clock = 0;
  const shots = SHOTS.map((shot) => { const start = clock; clock += shot.seconds; return { ...shot, start }; });
  const folder = option('out') ?? fs.mkdtempSync(path.join(os.tmpdir(), 'film-'));
  fs.mkdirSync(folder, { recursive: true });
  if (still !== null) {
    await Promise.all(shots.filter((s) => !only || s.name === only).map(async (shot, i) => {
      const page = await open(browsers[i % hands], shot);
      for (const s of still.split(',')) fs.writeFileSync(path.join(folder, `${shot.name}-${s}.jpg`), await shoot(page, shot, Math.round(shot.seconds * RATE * +s), shot.start));
    }));
    await Promise.all(browsers.map((b) => b.close()));
    return console.log(folder);
  }
  // Every hand takes every n-th frame, and passes over those already there.
  for (const shot of shots.filter((s) => !only || s.name === only)) {
    const frames = Math.round(shot.seconds * RATE), began = Date.now();
    await Promise.all(browsers.map(async (browser, hand) => {
      const page = await open(browser, shot);
      for (let f = hand; f < frames; f += hands) {
        const file = path.join(folder, `${shot.name}-${String(f).padStart(5, '0')}.jpg`);
        if (!fs.existsSync(file)) fs.writeFileSync(file, await shoot(page, shot, f, shot.start));
      }
      await page.close();
    }));
    execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(RATE), '-i', path.join(folder, `${shot.name}-%05d.jpg`), '-c:v', 'libx264', '-crf', '17', '-preset', 'medium', '-pix_fmt', 'yuv420p', path.join(folder, shot.name + '.mp4')]);
    console.log(shot.name, frames, 'frames', Math.round((Date.now() - began) / 1000), 's');
  }
  await Promise.all(browsers.map((b) => b.close()));
  if (only) return console.log(folder);
  publish(shots, folder);
})().catch((e) => { console.error(e); process.exit(1); });

function publish(shots, folder) {
  fs.mkdirSync(out, { recursive: true });
  const ffmpeg = (...args) => execFileSync('ffmpeg', ['-y', '-loglevel', 'error', ...args]);
  const size = (file) => fs.statSync(path.join(out, file)).size;
  const list = path.join(folder, 'list.txt');
  fs.writeFileSync(list, shots.map((s) => `file '${path.join(folder, s.name + '.mp4')}'`).join('\n'));
  ffmpeg('-f', 'concat', '-safe', '0', '-i', list, '-c:v', 'libx264', '-crf', '28', '-preset', 'slow', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', path.join(out, 'homestead-demo.mp4'));
  // GitHub plays no video that lies in the repository, but it does show this,
  // as long as it is under 10 MB.
  ffmpeg('-i', path.join(out, 'homestead-demo.mp4'), '-vf', 'fps=10,scale=640:-2:flags=lanczos', '-c:v', 'libwebp', '-quality', '36', '-compression_level', '6', '-loop', '0', '-an', path.join(out, 'homestead-demo.webp'));
  for (const s of shots) {
    ffmpeg('-i', path.join(folder, s.name + '.mp4'), '-c:v', 'libx264', '-crf', '28', '-preset', 'slow', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', path.join(out, `${s.name}.mp4`));
    ffmpeg('-ss', String(s.seconds * 0.62), '-i', path.join(folder, s.name + '.mp4'), '-frames:v', '1', '-q:v', '3', path.join(out, `${s.name}.jpg`));
  }
  fs.copyFileSync(path.join(out, 'plan.jpg'), path.join(out, 'poster.jpg'));
  const both = (s, i) => ({ en: s.en[i], ru: s.ru[i] });
  fs.writeFileSync(path.join(out, 'manifest.json'), JSON.stringify({
    title: { en: 'Homestead Planner AI', ru: 'Homestead Planner AI' },
    description: { en: 'Say what you want on your land, and get a plan of it in 3D.', ru: 'Скажите, что хотите на своей земле, и получите её план в 3D.' },
    video: { file: 'homestead-demo.mp4', type: 'video/mp4', width: WIDTH, height: HEIGHT, seconds: clockOf(shots), bytes: size('homestead-demo.mp4') },
    animation: { file: 'homestead-demo.webp', type: 'image/webp', bytes: size('homestead-demo.webp') },
    poster: 'poster.jpg',
    chapters: shots.map((s) => ({ id: s.name, start: s.start, seconds: s.seconds, title: both(s, 0), caption: both(s, 1), video: `${s.name}.mp4`, poster: `${s.name}.jpg`, bytes: size(`${s.name}.mp4`) })),
  }, null, 2) + '\n');
}
function clockOf(shots) { return shots.reduce((sum, s) => sum + s.seconds, 0); }
