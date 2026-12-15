// Builds docs/screens/index.html (the screen map) from screens.json.
//   node docs/screens/build_screens.mjs
// Screenshots live in docs/screens/shots/<shot>.webp (390 px wide).
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const data = JSON.parse(readFileSync(join(here, 'screens.json'), 'utf8'));
const tpl = readFileSync(join(here, 'map_template.html'), 'utf8');
const json = JSON.stringify(data).replace(/</g, '\\u003c');
writeFileSync(join(here, 'index.html'), tpl.replace('/*DATA*/null', json));
console.log(`index.html: ${data.screens.length} screens, ${data.edges.length} transitions`);
