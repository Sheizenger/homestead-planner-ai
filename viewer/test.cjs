// Drives the bundled viewer the way a hand on a trackpad does, in a real
// browser: what the app shows is this same file.
//
//   node test.cjs plan.json [more.json …]
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const page_ = path.resolve(__dirname, '../Homestead/Homestead/SceneViewer.html');

let failed = 0;
const check = (name, ok, detail = '') => { if (!ok) { failed++; console.log(`✘ ${name} ${detail}`); } else console.log(`✔ ${name}`); };

async function run(browser, file) {
  const plan = JSON.parse(fs.readFileSync(file)), tag = path.basename(file, '.json');
  const page = await browser.newPage({ viewport: { width: 640, height: 440 } });
  const problems = [];
  page.on('console', (m) => m.type() === 'error' && problems.push(m.text()));
  page.on('pageerror', (e) => problems.push(e.message));
  page.on('request', (r) => { if (!/^(file|data|blob):/.test(r.url())) problems.push('asked the network for ' + r.url()); });
  await page.addInitScript(() => { window.sent = []; window.webkit = { messageHandlers: { homestead: { postMessage: (m) => window.sent.push(m) } } }; });
  await page.goto('file://' + page_);
  await page.waitForFunction(() => window.homestead?.ready, null, { timeout: 60000 });
  const tell = (f, a) => page.evaluate(f, a);
  const last = (type) => tell((type) => window.sent.filter((m) => m.type === type).at(-1), type);
  // Asked by the clock and not by frames: without a graphics card the next
  // frame can be many seconds away, and what is waited for needs none.
  const told = (type) => page.waitForFunction((type) => window.sent.some((m) => m.type === type), type, { timeout: 30000, polling: 100 });
  // Frozen: drawn when asked, because the software renderer this runs on is
  // too slow to animate water and be clicked at once.
  const redraw = () => tell(() => homestead.freeze(true));
  await tell((plan) => { homestead.freeze(true); homestead.setOptions({ editable: true }); homestead.setPlan(plan); homestead.view(0.5, 0.8); homestead.freeze(true); }, plan);

  // Where on the screen is the middle of an object, at a given height?
  const spot = (id) => tell((id) => {
    const { THREE, camera, land, pieces } = homestead.probe, o = pieces.get(id).userData.object;
    const box = o.roofOf && new THREE.Box3().setFromObject(pieces.get(id)); // up on a roof, not on the ground under it
    const v = (box ? box.getCenter(new THREE.Vector3()).setY(box.max.y) : new THREE.Vector3(o.x - land.cx, land.grade(o.x, o.y) + 0.3, o.y - land.cz)).project(camera), c = document.getElementById('view');
    return { x: (v.x + 1) / 2 * c.clientWidth, y: (1 - v.y) / 2 * c.clientHeight };
  }, id);

  check(`${tag}: says it is ready`, (await last('ready'))?.type === 'ready');

  // Every object can be picked by pointing at it. What stands in front of
  // another is allowed to win, so ask from straight above, where nothing does.
  await tell(() => { homestead.view(0, 0.001); homestead.freeze(true); });
  const missed = [];
  for (const o of plan.objects) {
    const at = await spot(o.id), id = await tell((at) => { homestead.probe.aim({ clientX: at.x, clientY: at.y }); return homestead.probe.hit(); }, at);
    if (id !== o.id && !plan.objects.some((p) => p.roofOf === o.id && p.id === id)) missed.push(`${o.type} → ${id}`);
  }
  check(`${tag}: every object answers to a click on it`, !missed.length, missed.join(', '));

  // A Mac takes sixteen textures in one material and draws nothing of it at
  // the seventeenth; the renderer this runs on takes thirty-two.
  const most = await tell(() => {
    const { renderer } = homestead.probe, gl = renderer.getContext(), samplers = [gl.SAMPLER_2D, gl.SAMPLER_CUBE, gl.SAMPLER_2D_SHADOW, gl.SAMPLER_3D, gl.SAMPLER_2D_ARRAY];
    return Math.max(...renderer.info.programs.map(({ program }) => {
      let n = 0;
      for (let i = gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS) - 1; i >= 0; i -= 1) { const u = gl.getActiveUniform(program, i); if (samplers.includes(u.type)) n += u.size; }
      return n;
    }));
  });
  check(`${tag}: no material needs more textures than a Mac has room for`, most > 4 && most <= 16, `${most}`);

  // Two surfaces in one plane flicker through each other. Undersides do not
  // count, nor do scraps too small to see.
  const sharing = () => tell(() => {
    const { THREE, pieces, scene } = homestead.probe, found = [];
    for (const group of [...pieces.values(), scene.getObjectByName('fences')]) {
      const planes = new Map(), areas = new Map();
      group.children.filter((m) => m.isMesh && !m.isInstancedMesh).forEach((mesh) => {
        const p = mesh.geometry.attributes.position, index = mesh.geometry.index;
        mesh.updateMatrix();
        for (let i = 0; i < (index?.count ?? p.count); i += 3) {
          const t = [0, 1, 2].map((k) => new THREE.Vector3().fromBufferAttribute(p, index ? index.getX(i + k) : i + k).applyMatrix4(mesh.matrix));
          const n = t[1].clone().sub(t[0]).cross(t[2].clone().sub(t[0]));
          if (n.length() < 2e-3 || n.normalize().y < -0.5) continue;
          const key = n.toArray().map((a) => Math.round(a * 200)).join();
          planes.set(key, [...(planes.get(key) ?? []), { mesh, t, n, d: n.dot(t[0]) }]);
        }
      });
      for (const list of planes.values()) {
        list.sort((a, b) => a.d - b.d);
        for (let i = 0; i < list.length; i += 1) for (let j = i + 1; j < list.length && list[j].d - list[i].d < 0.002; j += 1) {
          const a = list[i], b = list[j];
          if (a.mesh === b.mesh) continue;
          // One triangle cut by the three sides of the other.
          let poly = a.t;
          for (let k = 0; k < 3 && poly.length; k += 1) {
            const from = b.t[k], side = b.n.clone().cross(b.t[(k + 1) % 3].clone().sub(from)), within = (q) => side.dot(q.clone().sub(from));
            poly = poly.flatMap((q, m) => { const r = poly[(m + 1) % poly.length], u = within(q), w = within(r); return [...(u >= 0 ? [q] : []), ...((u >= 0) !== (w >= 0) ? [q.clone().lerp(r, u / (u - w))] : [])]; });
          }
          let area = 0;
          for (let m = 1; m + 1 < poly.length; m += 1) area += poly[m].clone().sub(poly[0]).cross(poly[m + 1].clone().sub(poly[0])).length() / 2;
          const pair = [a.mesh, b.mesh].map((m) => m.material.uuid).sort().join();
          areas.set(pair, (areas.get(pair) ?? 0) + area);
        }
      }
      const worst = Math.max(0, ...areas.values());
      if (worst > 0.2) found.push(`${group.userData.object?.type ?? 'fences'} ${worst.toFixed(2)} m²`);
    }
    return found;
  });
  const shared = await sharing();
  check(`${tag}: no two surfaces share a plane`, !shared.length, shared.join(', '));

  // Whatever the boundary is made of: drawn, with a way in through it at the
  // gate and at the front door, and nothing flickering.
  if (plan.wicket) {
    for (const style of ['rails', 'picket', 'boards', 'metal', 'mesh', 'hedge', 'stone']) {
      const blocked = await tell(([plan, style]) => {
        const p = structuredClone(plan);
        for (const f of p.fences) if (f.type === 'perimeter') f.style = style;
        homestead.setPlan(p); homestead.freeze(true);
        const { THREE, land, scene } = homestead.probe, fences = scene.getObjectByName('fences'), from = new THREE.Vector3(), found = [];
        for (const way of ['gate', 'wicket']) {
          const inwards = plan.paths.find((q) => q.id === (way === 'gate' ? 'path-driveway' : 'path-entrance')).points[1], at = plan[way];
          const l = Math.hypot(inwards.x - at.x, inwards.y - at.y), dir = new THREE.Vector3((inwards.x - at.x) / l, 0, (inwards.y - at.y) / l);
          for (const aside of [-0.35, 0, 0.35]) {
            from.set(at.x - land.cx - dir.x * 1.2 - dir.z * aside, land.height(at.x, at.y) + 0.8, at.y - land.cz - dir.z * 1.2 + dir.x * aside);
            if (new THREE.Raycaster(from, dir, 0, 2).intersectObject(fences, true).length) found.push(way);
          }
        }
        if (!fences.children.length) found.push('nothing drawn');
        return found;
      }, [plan, style]);
      const both = await sharing();
      check(`${tag}: ${style} round the plot, open at the gates`, !blocked.length && !both.length, [...blocked, ...both].join(', '));
    }
    await tell((plan) => { homestead.setPlan(plan); homestead.view(0, 0.001); homestead.freeze(true); }, plan);
  }

  const movable = plan.objects.find((o) => o.type === 'shed') ?? plan.objects.find((o) => !o.roofOf && o.type !== 'house');
  let at = await spot(movable.id);
  await page.mouse.click(at.x, at.y);
  check(`${tag}: a click selects`, (await last('select'))?.id === movable.id, JSON.stringify(await last('select')));
  check(`${tag}: a click moves nothing`, !(await last('move')));

  await page.mouse.move(at.x, at.y); await page.mouse.down();
  await page.mouse.move(at.x + 30, at.y + 12, { steps: 4 }); await page.mouse.move(at.x + 45, at.y + 20, { steps: 3 });
  await page.mouse.up();
  const moved = await last('move');
  check(`${tag}: a drag moves the selected object`, moved?.id === movable.id && moved.x > movable.x + 1 && moved.y > movable.y + 0.2, JSON.stringify(moved));
  check(`${tag}: and lands on the half-metre grid`, moved && [moved.x, moved.y].every((v) => Math.abs(v * 2 - Math.round(v * 2)) < 1e-6), JSON.stringify(moved));

  await page.keyboard.press('Backspace');
  check(`${tag}: Delete is passed on to the app`, (await last('key'))?.key === 'delete');

  // By the arrows: a step each, told to the app once, and the way it looks.
  const words = () => tell(() => [...document.querySelectorAll('.length')].map((t) => t.textContent));
  await tell((plan) => { homestead.setPlan(plan); homestead.view(0, 0.001); window.sent = []; }, plan);
  await tell((id) => homestead.select(id), movable.id); await redraw();
  // In one breath: how long a machine takes from one tap to the next is not
  // what this is about.
  const clear = await tell(() => {
    for (const key of ['ArrowRight', 'ArrowRight', 'ArrowUp']) window.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
    return [...document.querySelectorAll('.length')].map((t) => t.textContent);
  });
  check(`${tag}: how far the rest is shows meanwhile`, clear.length >= 2 && clear.length <= 4 && clear.every((t) => /^\d+(\.\d)? m$/.test(t)), clear.join(', '));
  await told('move');
  const steps = await tell(() => window.sent.filter((m) => m.type === 'move'));
  check(`${tag}: three taps on the arrows are one move`, steps.length === 1 && Math.abs(steps[0].x - movable.x - 1) < 1e-6 && Math.abs(steps[0].y - movable.y + 0.5) < 1e-6, JSON.stringify(steps));
  await redraw();
  check(`${tag}: and then the figures go`, !(await words()).length);
  await tell(() => { window.sent = []; });
  await page.keyboard.press('ArrowLeft');
  await told('move');
  check(`${tag}: and a real key does the same`, Math.abs((await last('move')).x - movable.x - 0.5) < 1e-6, JSON.stringify(await last('move')));

  // By a corner: larger on that side, the corner across staying put.
  await tell((plan) => { homestead.setPlan(plan); homestead.view(0, 0.001); window.sent = []; }, plan);
  await tell((id) => homestead.select(id), movable.id); await redraw();
  const pullable = await tell(() => [...document.querySelectorAll('.corner')].filter((c) => !c.hidden).map((c) => { const b = c.getBoundingClientRect(); return { x: b.x + b.width / 2, y: b.y + b.height / 2, k: Number(c.dataset.corner) }; }));
  check(`${tag}: the selected thing has four corners to pull`, pullable.length === 4);
  const far = pullable.reduce((a, b) => (b.x + b.y > a.x + a.y ? b : a));
  await page.mouse.move(far.x, far.y); await page.mouse.down(); await page.mouse.move(far.x + 20, far.y + 14, { steps: 3 }); await page.mouse.move(far.x + 40, far.y + 30, { steps: 3 }); await page.mouse.up();
  const larger = await last('resize');
  const across = (o) => { const a = (movable.rot || 0) * Math.PI / 180, k = (far.k + 2) % 4, x = (k === 1 || k === 2 ? 1 : -1) * o.w / 2, y = (k >= 2 ? 1 : -1) * o.d / 2; return [o.x + x * Math.cos(a) - y * Math.sin(a), o.y + x * Math.sin(a) + y * Math.cos(a)]; };
  check(`${tag}: a corner pulled makes it larger`, larger?.id === movable.id && larger.w > movable.w && larger.d > movable.d && [larger.w, larger.d].every((v) => Math.abs(v * 2 - Math.round(v * 2)) < 1e-6), JSON.stringify(larger));
  check(`${tag}: and the corner across stays`, larger && across(larger).every((v, i) => Math.abs(v - across(movable)[i]) < 1e-6));
  await tell((id) => { homestead.select(id); window.sent = []; }, movable.id); await redraw();

  // The hand taken away half way, by the system or by a new plan: the thing is
  // where it was, nothing is told to the app and the view turns again.
  const held = () => tell((id) => {
    const o = homestead.probe.plan.objects.find((o) => o.id === id), at = homestead.probe.pieces.get(id).position;
    return { isFree: homestead.probe.controls.enabled, isBack: Math.hypot(at.x - o.x, at.z - o.y) < 1e-6, sent: window.sent.filter((m) => m.type !== 'select').length, lengths: [...document.querySelectorAll('.length')].length };
  }, movable.id);
  const free = (h) => h.isFree && h.isBack && !h.sent && !h.lengths;
  const again = await tell(() => { const c = [...document.querySelectorAll('.corner')].filter((c) => !c.hidden).map((c) => { const b = c.getBoundingClientRect(); return { x: b.x + b.width / 2, y: b.y + b.height / 2 }; }); return c.reduce((a, b) => (b.x + b.y > a.x + a.y ? b : a)); });
  await page.mouse.move(again.x, again.y); await page.mouse.down(); await page.mouse.move(again.x + 30, again.y + 20, { steps: 3 });
  const taken = await tell(() => { const was = homestead.probe.controls.enabled; window.dispatchEvent(new Event('blur')); return !was; });
  check(`${tag}: a corner let go of by the system goes back`, taken && free(await held()), JSON.stringify(await held()));
  await page.mouse.up();
  await redraw(); at = await spot(movable.id);
  await page.mouse.move(at.x, at.y); await page.mouse.down(); await page.mouse.move(at.x + 30, at.y + 12, { steps: 4 });
  const caughtUp = await tell((plan) => { const was = homestead.probe.controls.enabled; homestead.setPlan(plan); return !was; }, plan);
  check(`${tag}: a plan that arrives during a drag leaves the view free`, caughtUp && free(await held()), JSON.stringify(await held()));
  await page.mouse.up();
  await tell((id) => { homestead.view(0, 0.001); homestead.select(id); window.sent = []; }, movable.id); await redraw();

  // On a page of its own it says whose plan it is, and cannot be changed.
  const alone = await tell((id) => {
    const wasShown = !document.getElementById('about').hidden;
    homestead.setOptions({ editable: false }); homestead.about({ title: '<b>Ours</b>', facts: [['Food', '50 %']], note: 'Note' }); homestead.select(id); homestead.freeze(true);
    const box = document.getElementById('about'), out = { wasShown, text: box.innerText, tags: box.querySelectorAll('b').length, corners: [...document.querySelectorAll('.corner')].filter((c) => !c.hidden).length };
    box.hidden = true; homestead.setOptions({ editable: true });
    return out;
  }, movable.id);
  check(`${tag}: a page of its own names the plan and leaves it alone`, !alone.wasShown && alone.text.includes('<b>Ours</b>') && alone.text.includes('50 %') && !alone.tags && !alone.corners, JSON.stringify(alone));

  // With the tape: from one click to the next, and no thing selected by it.
  // Along a wall in the middle of the view, clear of the tools at its edge.
  const wall = [...plan.objects].filter((o) => !o.roofOf && !o.rot).sort((a, b) => Math.hypot(a.x - 45, a.y - 30) - Math.hypot(b.x - 45, b.y - 30)).find((o) => o.w > 4);
  await tell((plan) => { homestead.setPlan(plan); homestead.select(null); homestead.view(0, 0.001); homestead.tape(true); window.sent = []; }, plan);
  await redraw();
  const [one, two] = await tell((b) => {
    const { THREE, camera, land } = homestead.probe, canvas = document.getElementById('view');
    return [b[0], b[1]].map((p) => { const v = new THREE.Vector3(p.x - land.cx, land.grade(p.x, p.y), p.y - land.cz).project(camera); return { x: (v.x + 1) / 2 * canvas.clientWidth, y: (1 - v.y) / 2 * canvas.clientHeight }; });
  }, [{ x: wall.x - wall.w / 2, y: wall.y - wall.d / 2 }, { x: wall.x + wall.w / 2, y: wall.y - wall.d / 2 }]);
  await page.mouse.click(one.x, one.y); await page.mouse.move(two.x, two.y, { steps: 2 }); await page.mouse.click(two.x, two.y); await redraw();
  const side = wall.w, said = await words();
  check(`${tag}: the tape says how long a wall is`, said.length === 1 && Math.abs(parseFloat(said[0]) - side) < 0.06, `${said} for ${side}`);
  check(`${tag}: and selects nothing`, !(await last('select')));
  await page.keyboard.press('Escape'); await redraw();
  check(`${tag}: Escape puts it away`, !(await words()).length && !(await last('key')));

  await tell((plan) => { homestead.setPlan(plan); homestead.view(0, 0.001); }, plan);
  // A pinned object stays where it is.
  await tell(([plan, id]) => { const p = structuredClone(plan); p.objects.find((o) => o.id === id).locked = true; window.sent = []; homestead.setPlan(p); homestead.select(id); }, [plan, movable.id]);
  at = await spot(movable.id);
  await page.mouse.move(at.x, at.y); await page.mouse.down(); await page.mouse.move(at.x + 50, at.y + 20, { steps: 5 }); await page.mouse.up();
  check(`${tag}: a locked object does not move`, !(await last('move')));

  // Something out of the app's list, dragged over the ground and let go.
  const letGo = (text) => tell(([text, at]) => {
    const canvas = document.getElementById('view'), dataTransfer = new DataTransfer(), rope = () => homestead.probe.scene.children.length, before = rope();
    dataTransfer.setData('text/plain', text);
    const send = (type) => { const event = new DragEvent(type, { dataTransfer, clientX: at.x, clientY: at.y, bubbles: true, cancelable: true }); canvas.dispatchEvent(event); return event.defaultPrevented; };
    const isTaken = send('dragover'), shown = rope() - before;
    send('drop');
    return { isTaken, shown, left: rope() - before };
  }, [text, at]);
  at = await spot(movable.id); // the last drag turned the view
  await tell(() => homestead.setOptions({ incoming: { w: 4, d: 3 } }));
  const over = await letGo('homestead:gazebo'), dropped = await last('drop');
  check(`${tag}: a thing dragged in shows where it would go`, over.isTaken && over.shown === 1 && over.left === 0, JSON.stringify(over));
  check(`${tag}: and is let go there`, dropped?.what === 'gazebo' && Math.abs(dropped.x - movable.x) < 0.5 && Math.abs(dropped.y - movable.y) < 0.5, JSON.stringify(dropped));
  await tell(() => { window.sent = []; });
  await letGo('https://example.com/');
  check(`${tag}: any other text is not a plan`, !(await last('drop')));

  // Turning the view is a drag on open ground, and changes no plan.
  await tell((plan) => { homestead.setPlan(plan); homestead.select(null); homestead.view(0.5, 0.8); window.sent = []; }, plan);
  const before = await tell(() => homestead.probe.camera.position.toArray());
  await page.mouse.move(8, 400); await page.mouse.down(); await page.mouse.move(150, 370, { steps: 5 }); await page.mouse.up(); await redraw();
  const after = await tell(() => homestead.probe.camera.position.toArray());
  check(`${tag}: dragging the ground turns the view`, Math.hypot(...after.map((v, i) => v - before[i])) > 2);
  check(`${tag}: and moves nothing`, !(await last('move')));
  const kept = await tell(() => homestead.probe.camera.position.toArray());
  await tell((plan) => homestead.setPlan(plan), plan);
  check(`${tag}: an edit keeps the camera where it is`, (await tell(() => homestead.probe.camera.position.toArray())).every((v, i) => Math.abs(v - kept[i]) < 1e-6));

  await page.click('#names'); await redraw();
  const labels = await page.$$eval('.label', (all) => all.filter((l) => l.style.visibility !== 'hidden').map((l) => l.textContent));
  check(`${tag}: names can be shown`, labels.length >= plan.objects.length * 0.3, `${labels.length} of ${plan.objects.length}`);
  await page.click('#fit'); await page.click('#compass'); await page.click('#top'); await redraw();

  if (plan.services?.length) {
    // The ground opens, everything under it is there to be picked, and it
    // closes again without a trace.
    await tell(() => { homestead.view(0.5, 0.8); homestead.underground(true); homestead.freeze(true); });
    const kinds = new Set(plan.services.map((s) => s.kind));
    check(`${tag}: under the ground there is a switch for each kind of pipe`, (await page.$$('.kind')).length === kinds.size);
    check(`${tag}: and every pipe is drawn`, await tell((ids) => ids.every((id) => homestead.probe.underground.has(id)), plan.services.map((s) => s.id)));
    await tell(() => { homestead.setOptions({ share: 0.4 }); homestead.freeze(true); });
    await page.click('.kind');
    check(`${tag}: a kind can be put away`, (await page.getAttribute('.kind', 'aria-pressed')) === 'false');
    await page.click('.kind');
    // How many fences stand, and how many of those over the hole.
    const standing = () => tell(() => {
      const { scene, underground } = homestead.probe, hole = underground?.opened ?? [];
      const inside = (p) => hole.reduce((hit, a, i) => { const b = hole[(i + 1) % hole.length]; return (a.y > p.y) !== (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x ? !hit : hit; }, false);
      const seen = scene.getObjectByName('fences').children.filter((f) => f.userData.along && f.visible);
      return { all: seen.length, hanging: seen.filter((f) => f.userData.along.some(inside)).length };
    });
    const hanging = [];
    for (const share of [0.2, 0.4, 0.6, 0.8, 1]) { await tell((s) => { homestead.setOptions({ share: s }); homestead.freeze(true); }, share); hanging.push((await standing()).hanging); }
    check(`${tag}: no fence is left hanging over ground that is gone`, hanging.every((n) => n === 0), hanging.join());
    await tell(() => { homestead.underground(false); homestead.setOptions({ share: 1 }); homestead.freeze(true); });
    check(`${tag}: and they are back with it`, (await standing()).all === plan.fences.filter((f) => f.type !== 'perimeter').length);
    check(`${tag}: and the ground closes`, await page.isHidden('#pipes'));
  }
  // The year turns without anything being built again, and by the weather of
  // the place, not by the calendar.
  const white = (month, hour) => tell(async ([month, hour]) => {
    homestead.setOptions({ month, hour }); homestead.freeze(true);
    const image = new Image(); image.src = homestead.picture(360); await image.decode(); homestead.freeze(true);
    const c = Object.assign(document.createElement('canvas'), { width: image.width, height: image.height }), ctx = c.getContext('2d');
    ctx.drawImage(image, 0, 0);
    const p = ctx.getImageData(0, 0, c.width, c.height).data, n = p.length / 4;
    let pale = 0, green = 0, glow = 0;
    for (let i = 0; i < p.length; i += 4) { const [r, g, b] = [p[i], p[i + 1], p[i + 2]]; if (Math.min(r, g, b) > 125 && Math.max(r, g, b) - Math.min(r, g, b) < 45) pale += 1; if (g > b * 1.25 && g > r * 0.95) green += 1; if (r > 215 && g > 165 && b < 175) glow += 1; }
    return { pale: pale / n, green: green / n, glow, made: homestead.probe.renderer.info.memory.geometries };
  }, [month, hour]);
  const year = (warmth) => tell(([plan, warmth]) => { homestead.setOptions({ month: null }); homestead.setPlan({ ...plan, warmth }); homestead.view(0.62, 0.9); homestead.freeze(true); return document.getElementById('month').value; }, [plan, warmth]);
  const north = [-10, -8, -2, 7, 13, 17, 19, 17, 12, 5, -2, -7], isRunning = plan.water?.type === 'river';
  check(`${tag}: a plan opens at harvest`, (await year(north)) === '7');
  const july = await white(6, 0.5), january = await white(0, 0.5);
  check(`${tag}: a hard winter is white`, january.pale > july.pale + 0.3 && january.green < 0.12, JSON.stringify([july, january]));
  check(`${tag}: and summer is green`, july.green > 0.3 && july.pale < 0.25, JSON.stringify(july));
  const dusk = await white(6, 1);
  if (plan.objects.some((o) => o.type.startsWith('house'))) {
    // Against the same evening with nobody home: straw is as yellow by day.
    await tell(([plan, warmth]) => { homestead.setPlan({ ...plan, warmth, objects: plan.objects.filter((o) => !/^house|banya|workshop/.test(o.type) && !o.roofOf) }); homestead.view(0.62, 0.9); homestead.freeze(true); }, [plan, north]);
    const empty = await white(6, 1);
    check(`${tag}: windows light up in the evening`, dusk.glow > 8 && dusk.glow > empty.glow * 2, `${empty.glow} → ${dusk.glow}`);
    await year(north);
  }
  check(`${tag}: and none of it builds anything`, january.made === (await white(6, 0.5)).made);
  await year(north.map((t) => 18 + t / 6));
  const mild = await white(0, 0.5);
  check(`${tag}: no snow where it never freezes`, mild.pale < 0.25 && mild.green > 0.3, JSON.stringify(mild));
  check(`${tag}: south of the equator harvest is in February`, (await year([...north.slice(6), ...north.slice(0, 6)])) === '1');
  await tell((plan) => { homestead.setPlan(plan); homestead.setOptions({ month: 6, hour: 0.62 }); homestead.view(0.5, 0.8); homestead.freeze(true); }, plan);

  if (plan.around) check(`${tag}: a real place says whose map it is`, (await page.isVisible('#credit')));

  // Something is on the screen, and it is not one flat colour.
  const picture = await tell(() => homestead.picture(1200));
  check(`${tag}: makes a picture for export`, picture.startsWith('data:image/png') && picture.length > 300000, String(picture.length));

  // Rebuilding over and over, as editing does, must not pile up.
  const count = () => tell(() => { const m = homestead.probe.renderer.info.memory; return m.geometries + m.textures; });
  const settle = async (n) => { for (let i = 0; i < n; i++) await tell((plan) => { homestead.setPlan(plan); homestead.freeze(true); }, plan); return count(); };
  const first = await settle(2), later = await settle(4);
  check(`${tag}: rebuilding leaks nothing`, later <= first + 2, `${first} → ${later}`);

  check(`${tag}: no errors, and nothing asked of the network`, !problems.length, problems.slice(0, 3).join(' | '));
  await page.close();
}

(async () => {
  const browser = await chromium.launch({ channel: process.env.BROWSER_CHANNEL || undefined, args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  await Promise.all(process.argv.slice(2).map((file) => run(browser, file)));
  await browser.close();
  console.log(failed ? `${failed} failed` : 'viewer ok');
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.log(e.stack); process.exit(1); });
