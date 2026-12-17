// Короткая сводка запуска (GitHub step summary): без имён, только числа.
import { readFileSync } from 'node:fs';
import { model } from './model.mjs';
const m = model(JSON.parse(readFileSync(process.argv[2], 'utf8')));
const out = [`### Отчёт ${m.year}`, '',
  `- Турниров: ${m.tournaments.total} (опубликовано ${m.tournaments.list.length})`,
  `- Лучников: ${m.people.total}, участий: ${m.people.entries || 0}`,
  `- Матчей: ${m.matches.total || 0}, с посевом и победителем: ${m.matches.seeded_decided || 0}`,
  '', '| Дисциплина | Пол | N | Лучший | Проход в 1/16 | Медиана* | Нулей |', '|---|---|---|---|---|---|---|',
  ...m.qual.map((x) => `| ${x.name} | ${x.sexName} | ${x.n} | ${x.max}/${x.max_possible} | ${x.cut ?? '—'} | ${x.median_nz} | ${x.zeros} |`),
  '', 'Страница отчёта и report.json — в артефакте запуска.'];
console.log(out.join('\n'));
