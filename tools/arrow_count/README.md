# Распознавание стрел по фото (эксперимент)

Проверяем, может ли модель по фото мишени после серии сказать, сколько стрел попало
(Пута и Қалқан: 1 очко за попадание, стрелы остаются в мишени). Если точность
хорошая, в тренировке появится «Сфотографировать»: приложение предлагает число,
лучник подтверждает.

Документ эксперимента (инструкция по съёмке, подходы, ранняя проба):
https://claude.ai/artifact/4YjcmYiaC6wme41GvVpR2T

## Файлы

| Файл | Что делает |
| --- | --- |
| `count_arrows.py` | Отправляет каждое фото в Claude (vision) и пишет `predictions.csv`. Правильные числа модели не передаются. |
| `score.py` | Сравнивает `predictions.csv` с `labels.csv`, пишет отчёт: точно, ±1, ошибка >1, сдвиг; по ракурсу, дисциплине, уверенности. Только стандартная библиотека. |
| `labels_template.csv` | Формат разметки. |
| `synth_gen.py` | Генератор нарисованных серий для ранней пробы. |
| `test_score.py` | Тесты `score.py`: `python -m unittest test_score`. |

## Разметка

`labels.csv`: `file,discipline,arrows_shot,true_hits,view,notes`

- `discipline`: `qalqan` или `puta`
- `true_hits`: попадания по правилам судьи (отскочившая стрела тоже попадание, отметь в `notes`)
- `view`: `front` или `side`

## Запуск

```bash
pip install anthropic pillow
ant auth login            # или задать ANTHROPIC_API_KEY
python count_arrows.py photos/ photos/labels.csv --out predictions.csv            # Claude Opus 5.5
python count_arrows.py photos/ photos/labels.csv --out pred_haiku.csv --model claude-haiku-5-5
python score.py photos/labels.csv predictions.csv --report report.md
```

Порог «строим»: точное число в ≥ 90 % фото и ошибка больше чем на 1 стрелу не чаще 3 %.

## Ранняя проба (2026-12-17)

24 нарисованные серии (Қалқан, спереди и сбоку), считал Claude Opus 5.5 вслепую:
точно 71 %, ±1 100 %, все ошибки на плотных кучках стрел (без кучек 12 из 12).
Это ориентир, не вывод: реальные фото решают. Картинки и отчёт: папка проекта
`arrow-count/synthetic/`.
