# Ежегодный отчёт «Традиционная стрельба Казахстана в цифрах»

Отчёт для федерации, министерства и прессы (идея 3 из «Nysana: куда расти
дальше»; модель — ежегодный Growth Report UDisc). Каждый январь — за прошедший год.

Из чего собирается:

- `report.sql` — агрегаты года из базы, **только чтение, без имён и ID людей**:
  турниры, лучники (пол, возраст, страна), итоги квалификации по дисциплинам,
  матчи (посев, аутсайдеры, разница счёта), платформа (клубы, тренировки).
- `context/<год>.json` — то, чего нет в базе: мировые турниры, госфинансирование,
  пробелы в данных, сравнение с другими странами, просьбы к федерации. Пишется
  руками, у каждой цифры номер источника из `sources`.
- `model.mjs` → `render.mjs` — страница отчёта (один HTML). `summary.mjs` —
  короткая сводка для GitHub.

Запуск в облаке: **Actions → annual-report → Run workflow**, год на входе
(сам запускается 5 января за прошедший год). Артефакт запуска: `report.json` и
`index.html`, плюс `report.json` аннотациями запуска (их отдаёт REST API
`check-runs/{id}/annotations`, если артефакт не скачать); страницу публикуем как Artifact и добавляем в «Документы Nysana».

Локально (нужен доступ к базе):

```
psql "$DB_URL" -v year=2026 -tA -f tools/annual_report/report.sql > report.json
node tools/annual_report/render.mjs report.json tools/annual_report/context/2026.json index.html
node --test tools/annual_report/model.test.mjs
```

`fixtures/sample.json` — агрегаты квалификации ALTYN ORDA Атырау 2026 из
`acceptance/atyrau/expected/protocol_qualification.csv` (для тестов и вёрстки).
