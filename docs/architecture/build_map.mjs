// Builds map.html from map.json and map.template.html.
// Usage: node docs/architecture/build_map.mjs
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = dirname(fileURLToPath(import.meta.url));
const data = JSON.parse(readFileSync(join(dir, 'map.json'), 'utf8'));

const statuses = Object.keys(data.statuses);
const areas = new Set([data.center.id, ...data.domains.map((d) => d.id)]);
const taskIds = new Set(data.tasks.map((t) => t.id));
const problems = [];
for (const t of data.tasks) {
  if (!statuses.includes(t.status)) problems.push(`${t.id}: unknown status ${t.status}`);
}
for (const sc of data.scenarios) {
  for (const [status, text, task, stepAreas] of sc.steps) {
    if (!statuses.includes(status)) problems.push(`${sc.id}: unknown status ${status} («${text}»)`);
    if (task && !taskIds.has(task)) problems.push(`${sc.id}: unknown task ${task}`);
    if ((status === 'todo' || status === 'partial') && !task) problems.push(`${sc.id}: «${text}» is ${status} without a task`);
    for (const a of stepAreas) if (!areas.has(a)) problems.push(`${sc.id}: unknown area ${a}`);
  }
}
if (problems.length) {
  console.error(problems.join('\n'));
  process.exit(1);
}

const json = JSON.stringify(data).replace(/</g, '\\u003c');
const html = readFileSync(join(dir, 'map.template.html'), 'utf8').replace('/*MAP_JSON*/', () => json);
writeFileSync(join(dir, 'map.html'), html);
console.log('map.html written');
