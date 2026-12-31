// Where the sun is, and what colour that makes everything.

import * as THREE from 'three';

const RAD = Math.PI / 180;
export const LATITUDE = { cold: 62, continental: 52, temperate: 48, mediterranean: 40, arid: 32, subtropical: 28 };

/// Solar time in hours, month 0–11. Azimuth is clockwise from true north.
export function sunPosition(hour, month, latitude) {
  const day = month * 30.4 + 21;
  const declination = -23.44 * RAD * Math.cos((2 * Math.PI / 365) * (day + 10));
  const angle = (hour - 12) * 15 * RAD, phi = latitude * RAD;
  const altitude = Math.asin(Math.sin(phi) * Math.sin(declination) + Math.cos(phi) * Math.cos(declination) * Math.cos(angle));
  const azimuth = Math.PI + Math.atan2(Math.sin(angle), Math.cos(angle) * Math.sin(phi) - Math.tan(declination) * Math.cos(phi));
  return { altitude, azimuth };
}

/// First and last light, in solar hours.
export function daylight(month, latitude) {
  const day = month * 30.4 + 21;
  const declination = -23.44 * RAD * Math.cos((2 * Math.PI / 365) * (day + 10));
  const half = Math.acos(Math.min(1, Math.max(-1, -Math.tan(latitude * RAD) * Math.tan(declination)))) / RAD / 15;
  return [12 - half, 12 + half];
}

/// Plan axes: x east, z south, before the plot's own turn against true north.
export function sunDirection({ altitude, azimuth }, northDeg) {
  const a = azimuth + northDeg * RAD;
  return new THREE.Vector3(Math.sin(a) * Math.cos(altitude), Math.sin(altitude), -Math.cos(a) * Math.cos(altitude));
}

const mix = (a, b, t) => new THREE.Color(a).lerp(new THREE.Color(b), Math.min(1, Math.max(0, t)));

/// By altitude, and by how much snow there is to throw the light back up.
/// Below the horizon it is dusk: what light there is comes off the sky.
export function light(altitude, snow = 0) {
  const t = altitude / RAD, day = (t - 4) / 24, dusk = Math.min(1, Math.max(0, (1.5 - t) / 7));
  const late = (a, b) => a.lerp(new THREE.Color(b), dusk);
  return {
    dusk,
    sun: late(mix(0xff9a52, 0xfff1dc, day).lerp(new THREE.Color(0xffe8d0), snow * 0.55), 0x8fa3d8), power: 4.4 * Math.min(1, Math.max(0.2, (t + 5) / 16)) * (1 - dusk * 0.5),
    zenith: late(mix(0x5b78b0, 0x3f86d0, day), 0x3c5596), horizon: late(mix(0xffc08a, 0xbfdcf0, day), 0xb7a3bd),
    ground: late(mix(0x8a7663, 0x8d9a6c, day).lerp(new THREE.Color(0xc4cdd8), snow * 0.8), 0x6d7088),
    ambient: (0.46 + 0.1 * snow + 0.06 * Math.min(1, Math.max(0, (t + 2) / 16))) * (1 + dusk * 0.5),
  };
}

/// What the renderer's film curve makes of a colour.
export function asSeen(colour, exposure) {
  const [r, g, b] = colour.toArray().map((c) => c * exposure / 0.6);
  const curve = (v) => (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081);
  const [x, y, z] = [0.59719 * r + 0.35458 * g + 0.04823 * b, 0.07600 * r + 0.90834 * g + 0.01566 * b, 0.02840 * r + 0.13383 * g + 0.83777 * b].map(curve);
  const cap = (v) => Math.min(1, Math.max(0, v));
  return new THREE.Color().setRGB(cap(1.60475 * x - 0.53108 * y - 0.07367 * z), cap(-0.10208 * x + 1.10813 * y - 0.00605 * z), cap(-0.00327 * x - 0.07276 * y + 1.07602 * z));
}

export function skyDome() {
  const material = new THREE.ShaderMaterial({
    side: THREE.BackSide, depthWrite: false, fog: false,
    uniforms: { zenith: { value: new THREE.Color() }, horizon: { value: new THREE.Color() }, ground: { value: new THREE.Color() }, glow: { value: new THREE.Color() }, toSun: { value: new THREE.Vector3() }, clouds: { value: 1 } },
    vertexShader: 'varying vec3 vDir; void main(){ vDir = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
    fragmentShader: /* glsl */`
      varying vec3 vDir; uniform vec3 zenith, horizon, ground, glow, toSun; uniform float clouds;
      float hash(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
      float n(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.-2.*f); return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y); }
      float fbm(vec2 p){ float s = 0., a = .5; for (int i = 0; i < 5; i++) { s += a * n(p); p = p * 2.03 + 11.; a *= .5; } return s; }
      void main(){
        vec3 d = normalize(vDir);
        vec3 c = mix(horizon, zenith, pow(max(d.y, 0.), .55));
        float s = max(dot(d, toSun), 0.);
        c += glow * (pow(s, 6.) * .18 + pow(s, 60.) * .35);
        if (d.y > .015) {
          vec2 p = d.xz / (d.y + .16) * 1.15;
          float k = smoothstep(.5, .78, fbm(p)) * smoothstep(.015, .2, d.y) * clouds;
          c = mix(c, mix(horizon, vec3(1.), .72), k * .8);
        }
        c = mix(c, ground, smoothstep(0., -.12, d.y));
        gl_FragColor = vec4(c, 1.);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }`,
  });
  const dome = new THREE.Mesh(new THREE.SphereGeometry(1, 48, 24), material);
  dome.frustumCulled = false;
  dome.renderOrder = -10;
  return dome;
}
