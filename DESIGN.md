---
name: Nysana Live
description: Приложение традиционной стрельбы из лука Казахстана — синий и графит
colors:
  bg: "#F3F6FA"
  surface: "#FFFFFF"
  surface-nested: "#EDF2F8"
  ink: "#111B2B"
  muted: "#58677D"
  line: "#DFE6EF"
  accent: "#245BEA"
  tint: "#E8EFFF"
  success: "#06794D"
  success-bg: "#E2F6EC"
  danger: "#BD3142"
  danger-bg: "#FDE9EC"
  warn: "#8B5608"
  warn-bg: "#FFF0D2"
  primary: "#245BEA"
  on-primary: "#FFFFFF"
  destructive: "#BE3142"
  timer-warning: "#B91F2D"
  medal-gold: "#E7BE5A"
  dark-bg: "#101722"
  dark-surface: "#192331"
  dark-surface-nested: "#202E40"
  dark-ink: "#F2F5FC"
  dark-muted: "#A9B7CD"
  dark-line: "#304054"
  dark-accent: "#79A1FF"
  dark-tint: "#203960"
  dark-success: "#6AE4B1"
  dark-success-bg: "#193B35"
  dark-danger: "#FF9BA6"
  dark-danger-bg: "#432A39"
  dark-warn: "#FFD080"
  dark-warn-bg: "#403523"
typography:
  metric:
    fontFamily: "Inter"
    fontSize: "34px"
    fontWeight: 700
    lineHeight: "41px"
  page-title:
    fontFamily: "Inter"
    fontSize: "22px"
    fontWeight: 700
    lineHeight: "27px"
  section:
    fontFamily: "Inter"
    fontSize: "15px"
    fontWeight: 700
    lineHeight: "20px"
  body:
    fontFamily: "Inter"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: "18px"
  small:
    fontFamily: "Inter"
    fontSize: "12px"
    fontWeight: 400
  caption:
    fontFamily: "Inter"
    fontSize: "11px"
    fontWeight: 400
    lineHeight: "15px"
rounded:
  status: "8px"
  input: "10px"
  button: "12px"
  card: "16px"
  sheet: "24px"
spacing:
  xxs: "4px"
  xs: "8px"
  sm: "12px"
  md: "16px"
  lg: "20px"
  xl: "24px"
  xxl: "32px"
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.button}"
    height: "48px"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.accent}"
    rounded: "{rounded.button}"
    height: "48px"
  button-disabled:
    backgroundColor: "{colors.surface-nested}"
    textColor: "{colors.muted}"
    rounded: "{rounded.button}"
  chip-selected:
    backgroundColor: "{colors.tint}"
    textColor: "{colors.accent}"
    rounded: "{rounded.button}"
  card:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.card}"
    padding: "16px"
  input:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "{rounded.input}"
  sheet:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.sheet}"
---

# Nysana Live — DESIGN

Полные правила — `design-system/nysana-live/MASTER.md`; значения в коде —
`packages/ui/lib/src/tokens.dart` (они главнее этого файла, если разошлись). Источник —
пакет референсов владельца «Nysana Live — 80 экранов и дизайн-система» (светлая и тёмная темы).
Ключи `dark-*` — те же роли в тёмной теме.

## Overview
Спокойный спортивный интерфейс: синий — действие и выбор, графит — основа тёмной темы.
Главное число экрана (счёт, стрелы, %) крупно, остальное приглушено. Режим — Operate:
человек на стрельбище делает дело, интерфейс не мешает. 
**Creative North Star: «Спокойное табло на рубеже»** (выбран владельцем 2026-12-21).
Экран читается как табло: одно крупное главное число, рядом только то, что нужно для
следующего действия. Ничего не мигает и не спорит за внимание; контраст держится
на солнце, кнопки нажимаются в перчатке и одной рукой. Если элемент не помогает
стрелку, судье или зрителю у рубежа прямо сейчас, его нет на экране.

## Colors
`primary`/`accent` — только интерактивное и выбранное. `success`, `warn`, `danger` — статусы,
всегда с подписью. `medal-gold` — только медали и рекорды, без текста на светлом фоне.
Цвета зон мишени (Жамбы, Қалқан, Пута, «Орта Азия») берутся из каталога мишеней и синим не заменяются.

## Typography
Inter 400 и 700. Шкала пакета выше; в коде body 14–16 (решение для улицы, см. MASTER.md).
Цифры счёта и таймера — `metric`.

## Layout
Экран 390×844, поля 18–20, шаг 4. Нижняя панель: Главная / Турниры / **Тренировка**
(круглая синяя кнопка в центре) / Лига / Профиль. Действие экрана закреплено внизу.

## Elevation & Depth
Плоско: разделители `line` и вложенная поверхность `surface-nested` вместо теней.
Нижняя шторка затемняет фон.

Стекло (Liquid Glass, `NysanaGlass`, стиль `NysanaGlassStyle`) — только слой навигации над
контентом: нижняя панель — плавающая стеклянная капсула, Главная и Тренировки прокручиваются под
ней. Карточки, цифры и табло стеклом не делаются. Заливка стекла держит 4,5:1 для подписей над
любой поверхностью и синим (тест `glass_contrast_test`). При «Повышенном контрасте» системы или
`NysanaGlassStyle.enabled == false` стекло становится сплошной поверхностью. Шторки со страниц под
стеклом открываются в корневом навигаторе (`useRootNavigator: true`), поверх панели.

## Shapes
Скругления: статус 8, поле 10, кнопка 12, карточка 16, шторка 24.

## Components
Кнопка (главная заливкой, вторичная контуром, удаление — красная с подтверждением), чипы-сегменты
(выбранный — `tint` + рамка `accent` + галочка), статус-бейджи, карточка-метрика, клавиатура счёта
0…N, нижняя шторка, таблицы с выровненными столбцами. Цель касания не меньше 44×44.

## Do's and Don'ts
- Делать: одно главное действие на экран; статус текстом; крупные цифры; казахские названия дисциплин без искажений.
- Не делать: цветовые литералы в `apps/`; тени вместо разделителей; «Калкан», «Пұта»; выдуманные данные в примерах.
