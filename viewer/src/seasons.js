// What time of year it is, and what that does to everything drawn.
//
// The month is turned into weather by the plot's own temperatures, never by
// the calendar: July is midwinter south of the equator, and January is green
// on the coast of Florida. Nothing is rebuilt when the month changes. Every
// material that minds the season reads the numbers kept here.

import * as THREE from 'three';

const smooth = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };

/// When a plan comes without temperatures: an ordinary year in the middle of Europe.
const ORDINARY = [0, 1, 5, 10, 14, 18, 20, 20, 15, 10, 5, 1];
const known = (warmth) => (warmth?.length === 12 ? warmth : ORDINARY);

/// The warmest month, its neighbours having a say.
function peakOf(warmth) {
  const t = warmth.map((w, m) => w + 0.3 * (warmth[(m + 1) % 12] + warmth[(m + 11) % 12]));
  return t.indexOf(Math.max(...t));
}

/// The month a plan is first shown in: harvest, when there is most to see.
export const harvestMonth = (warmth) => (peakOf(known(warmth)) + 1) % 12;

/// Everything the season decides, in plain numbers.
export function seasonOf(warmth, month) {
  const year = known(warmth), t = year[month], isGreenAllYear = Math.min(...year) >= 12;
  // Months from the height of summer: negative while it is still coming.
  const d = ((month - peakOf(year) + 18) % 12) - 6, isRising = d <= 0;
  const leaf = isGreenAllYear ? 1 : isRising ? smooth(4, 11.5, t) : d === 1 ? 1 : smooth(2, 9.5, t);
  const autumn = isGreenAllYear || isRising || d < 2 ? 0 : smooth(14.5, 7, t);
  const crop = isGreenAllYear ? 1 : isRising ? Math.min(smooth(8, 16, t), [1, 0.85, 0.6][-d] ?? 0.45) : smooth(7, 12, t);
  const at = (table, otherwise = 0) => table[d] ?? otherwise;
  const wheat = d >= 2 ? [0.24, 0] : d >= -1 ? [1, at({ '-1': 0.6 })] : [0.12 + 0.88 * smooth(4, 16, t), 1];
  return {
    temperature: t, leaf, autumn, crop,
    snow: smooth(0.6, -3.2, t),
    ice: smooth(-1, -5, t), riverIce: smooth(-4, -9, t),
    bloom: isRising && !isGreenAllYear ? smooth(6.5, 9.5, t) * smooth(15.5, 12.5, t) : 0,
    dormant: isGreenAllYear ? 0 : smooth(7, 1, t),
    fresh: isRising ? smooth(3, 9, t) * smooth(20, 13, t) : 0,
    wheat: { size: wheat[0], green: wheat[1] },
    potato: d >= 2 && !isGreenAllYear ? 0 : crop,
    potatoFlower: at({ '-1': 1, 0: 0.7 }) * (crop > 0.5 ? 1 : 0),
    produce: { size: d >= 0 || isGreenAllYear ? crop : 0, ripe: d === 0 ? 0.75 : 1 },
    apple: { size: at({ '-1': 0.45, 0: 0.75, 1: 1, 2: 1, 3: 0.6 * smooth(6, 11, t) }), ripe: at({ '-1': 0, 0: 0.35, 1: 0.9 }, 1) },
    berry: { size: at({ '-1': 0.7, 0: 1, 1: 0.9 }), ripe: at({ '-1': 0.45 }, 1) },
    grape: { size: at({ 0: 0.6, 1: 0.9, 2: 1, 3: 0.5 * smooth(6, 11, t) }), ripe: at({ 0: 0, 1: 0.65 }, 1) },
    flower: isGreenAllYear ? 1 : smooth(8, 13, t) * at({ 2: 0.5, 3: 0, 4: 0, 5: 0 }, 1),
    isMild: t >= 9,
  };
}

// MARK: - What the shaders read

const number = (value = 0) => ({ value });
/// Snow lying, and ice on still and on running water.
export const snow = number(), ice = number(), riverIce = number();
/// What the season makes of grass, of the straw under a field, and how much of
/// the ground is bare of growth.
export const turf = { value: new THREE.Color(1, 1, 1) }, field = { value: new THREE.Color(1, 1, 1) };

const FALL = {
  tree: [0xd9a02c, 0xb4501f], birch: [0xe8bf3a, 0xd6a02c], fruit: [0xcf9a35, 0xa9602c], shrub: [0xb8482e, 0xc98a34], vine: [0xc9a032, 0xa23a2c],
  grass: [0xa9905c, 0xb7a26c], wheat: [0x8fb84e, 0xa3c75c],
};
const kinds = new Map();
/// The numbers of one kind of plant: how many of its leaves are out, how many
/// have turned, how many are blossom, how far it has grown.
function kind(name) {
  if (!kinds.has(name)) {
    const [a, b] = FALL[name] ?? FALL.tree;
    kinds.set(name, { leaf: number(1), autumn: number(), bloom: number(), size: number(1), fallA: { value: new THREE.Color(a) }, fallB: { value: new THREE.Color(b) }, white: number(), unripe: number() });
  }
  return kinds.get(name);
}

const listeners = [];
/// Calls `apply(season)` now and whenever the season changes.
let current = seasonOf(null, 7);
function follow(apply) { listeners.push(apply); apply(current); }

export function setSeason(warmth, month) {
  current = seasonOf(warmth, month);
  snow.value = current.snow; ice.value = current.ice; riverIce.value = current.riverIce;
  const { dormant, fresh, autumn } = current;
  turf.value.setRGB(1 + dormant * 0.1 - fresh * 0.08 + autumn * 0.06, 1 - dormant * 0.16 - fresh * 0.02, 1 - dormant * 0.3 - fresh * 0.02);
  // Under the corn: straw at harvest, earth when it is sown, green between.
  field.value.setRGB(1, 1, 1).lerp(new THREE.Color(0.42, 0.5, 0.62).lerp(new THREE.Color(0.42, 0.78, 0.42), smooth(0.1, 0.5, current.wheat.size)), Math.min(1, current.wheat.green * 1.5));
  const put = (name, values) => { const k = kind(name); for (const [key, value] of Object.entries(values)) k[key].value = value; };
  for (const name of ['tree', 'birch', 'fruit', 'shrub', 'vine']) put(name, { leaf: current.leaf, autumn: current.autumn, white: current.snow });
  put('fruit', { bloom: current.bloom * 0.62 });
  put('ever', { white: current.snow });
  put('produce', { size: current.crop, white: current.snow });
  put('potato', { size: current.potato, white: current.snow });
  put('wheat', { size: current.wheat.size, autumn: current.wheat.green, white: current.snow });
  put('grass', { size: 1 - current.snow * 0.8, autumn: Math.max(current.dormant, current.autumn * 0.4), white: current.snow * 0.6 });
  for (const apply of listeners) apply(current);
}

const LYING = /* glsl */`
uniform float snow;
float flake(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float drift(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.-2.*f);
  return mix(mix(flake(i), flake(i+vec2(1,0)), f.x), mix(flake(i+vec2(0,1)), flake(i+vec2(1,1)), f.x), f.y); }
`;

function patch(material, name, change) {
  const before = material.onBeforeCompile, key = Object.hasOwn(material, 'customProgramCacheKey') ? material.customProgramCacheKey() : '';
  material.onBeforeCompile = (shader, renderer) => { before?.call(material, shader, renderer); change(shader); };
  material.customProgramCacheKey = () => key + '+' + name;
  return material;
}

/// Snow lies on whatever faces up.
export function snowy(material) {
  return patch(material, 'snow', (shader) => {
    shader.uniforms.snow = snow;
    shader.fragmentShader = shader.fragmentShader
      .replace('#include <common>', `#include <common>\n${LYING}`)
      .replace('#include <normal_fragment_maps>', `#include <normal_fragment_maps>
        if (snow > 0.) {
          vec3 upwards = normalize((viewMatrix * vec4(0., 1., 0., 0.)).xyz);
          vec3 here = cameraPosition - (vec4(vViewPosition, 0.) * viewMatrix).xyz;
          float level = dot(mix(nonPerturbedNormal, normal, .3), upwards), ragged = drift(here.xz * 2.3) * .6 + drift(here.xz * 7.) * .4;
          float lies = smoothstep(.34, .6, level + (ragged - .5) * .22) * smoothstep(0., .3, snow * 1.3 - drift(here.xz * .7 + 3.));
          diffuseColor.rgb = mix(diffuseColor.rgb, vec3(.86, .89, .93) * mix(.95, 1.04, ragged), lies);
          roughnessFactor = mix(roughnessFactor, .92, lies);
          metalnessFactor *= 1. - lies;
          normal = normalize(mix(normal, nonPerturbedNormal, lies * .8));
        }`);
  });
}

/// A plant that follows the year. `card` on each vertex says which leaf it
/// belongs to, so that leaves come and go one by one.
export function living(material, name) {
  const own = kind(name), shadow = new THREE.MeshDepthMaterial();
  const grow = (shader) => {
    Object.assign(shader.uniforms, { leaf: own.leaf, size: own.size });
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', `#include <common>
        attribute float card; uniform float leaf, size;
        float mine(float salt) {
          #ifdef USE_INSTANCING
            return fract(card * 7.31 + salt + fract(sin(dot(instanceMatrix[3].xz, vec2(12.9898, 78.233))) * 43758.5453));
          #else
            return fract(card * 7.31 + salt);
          #endif
        }`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        transformed *= size;
        if (mine(0.) >= leaf + .001) transformed = vec3(0., .3, 0.);`);
  };
  patch(material, 'living', (shader) => {
    grow(shader);
    Object.assign(shader.uniforms, { autumn: own.autumn, bloom: own.bloom, fallA: own.fallA, fallB: own.fallB, white: own.white });
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nuniform float autumn, bloom, white; uniform vec3 fallA, fallB;')
      .replace('#include <color_vertex>', `#include <color_vertex>
        {
          float lit = color.r, tree = 0.;
          #ifdef USE_INSTANCING
            tree = fract(sin(dot(instanceMatrix[3].xz, vec2(39.346, 11.135))) * 24634.6345);
          #endif
          // No two trees turn on the same day, nor to the same colour.
          float turned = clamp(autumn * 1.7 - .7 * fract(tree * 5.7 + mine(.37) * .5), 0., 1.);
          vColor.rgb = mix(vColor.rgb, lit * mix(fallA, fallB, clamp(tree + (mine(.61) - .5) * .5, 0., 1.)), turned);
          if (mine(.83) < bloom) vColor.rgb = vec3(1., .80, .84) * (.55 + .5 * lit);
          vColor.rgb = mix(vColor.rgb, vec3(.84, .88, .94), white * smoothstep(.05, .6, normal.y) * smoothstep(.1, .5, mine(.19)));
        }`);
  });
  shadow.map = material.map; shadow.alphaTest = material.alphaTest;
  patch(shadow, 'living', grow);
  material.userData.shadow = shadow;
  follow(() => { material.visible = own.leaf.value > 0.02 && own.size.value > 0.02; });
  return material;
}

/// The same for a tree too far off to have leaves: a colour is all it is.
export function turning(material) {
  const own = kind('tree');
  return patch(material, 'turning', (shader) => {
    Object.assign(shader.uniforms, { leaf: own.leaf, autumn: own.autumn, fallA: own.fallA, fallB: own.fallB });
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nuniform float leaf, autumn; uniform vec3 fallA, fallB;')
      .replace('#include <color_vertex>', `#include <color_vertex>
        #ifdef USE_INSTANCING
          float tree = fract(sin(dot(instanceMatrix[3].xz, vec2(39.346, 11.135))) * 24634.6345);
          vColor.rgb = mix(vColor.rgb, mix(fallA, fallB, tree), clamp(autumn * 1.6 - .6 * fract(tree * 5.7), 0., 1.));
          vColor.rgb = mix(vec3(.16, .125, .10), vColor.rgb, leaf);
        #endif`);
  });
}

/// Bare boughs, only worth drawing once the leaves let them be seen.
export function bareWood(material) {
  follow((s) => { material.visible = s.leaf < 0.8; });
  return material;
}

/// Fruit and flowers: `pick(season)` says how big, and how ripe.
export function inSeason(material, pick) {
  const size = number(1), ripe = number(1);
  patch(material, 'fruit', (shader) => {
    Object.assign(shader.uniforms, { size, ripe });
    shader.vertexShader = shader.vertexShader
      .replace('#include <common>', '#include <common>\nuniform float size, ripe;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\n transformed *= size;')
      .replace('#include <color_vertex>', `#include <color_vertex>
        #ifdef USE_INSTANCING_COLOR
          vColor.rgb = mix(vec3(.36, .47, .10), vColor.rgb, ripe);
        #endif`);
  });
  follow((s) => { const v = pick(s); size.value = v.size ?? v; ripe.value = v.ripe ?? 1; material.visible = size.value > 0.05; });
  return material;
}

/// Taken in for the winter.
export function forFairWeather(material) {
  follow((s) => { material.visible = s.isMild; });
  return material;
}
/// Calls back whenever the season turns.
export const onSeason = follow;
