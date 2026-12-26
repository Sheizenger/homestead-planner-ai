// Bundles the viewer — code, three.js and every texture — into one HTML file
// that needs nothing from the network. The app ships that file as a resource.
//
//   node build.mjs           write it
//   node build.mjs --check   fail if the committed one is out of date
import { build } from 'esbuild';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const target = here('../Homestead/Homestead/SceneViewer.html');

const { outputFiles } = await build({
  entryPoints: [here('src/main.js')], absWorkingDir: here('.'), bundle: true, minify: true, write: false, format: 'iife',
  target: ['safari17'], loader: { '.jpg': 'dataurl' }, legalComments: 'inline', logLevel: 'warning',
});
// A literal closing tag inside the script would end it early.
const script = outputFiles[0].text.replaceAll('</script', '<\\/script');
const page = readFileSync(here('src/index.html'), 'utf8')
  .replace('/* STYLE */', () => readFileSync(here('src/style.css'), 'utf8'))
  .replace('/* SCRIPT */', () => script);

if (process.argv.includes('--check')) {
  let committed = '';
  try { committed = readFileSync(target, 'utf8'); } catch { /* missing counts as stale */ }
  if (committed !== page) {
    console.error('SceneViewer.html does not match viewer/src. Run: cd viewer && npm ci && npm run build');
    process.exit(1);
  }
  console.log('SceneViewer.html is up to date.');
} else {
  writeFileSync(target, page);
  console.log(`SceneViewer.html: ${(page.length / 1e6).toFixed(2)} MB`);
}
