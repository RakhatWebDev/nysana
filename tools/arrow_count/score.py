"""Сравнение предсказаний с правильными числами попаданий.

python score.py labels.csv predictions.csv [--report report.md]

labels.csv:      file,discipline,arrows_shot,true_hits[,view][,notes]
predictions.csv: file,predicted_hits[,confidence][,model]
Только стандартная библиотека Python 3.9+.
"""
import argparse
import csv
import sys
from collections import defaultdict

PASS_EXACT = 0.90      # порог «строим»: точное число в 9 из 10 серий
PASS_FAR = 0.03        # ошибка больше чем на 1 стрелу — не чаще 3 %


def read_csv(path):
    with open(path, newline='', encoding='utf-8-sig') as f:
        return list(csv.DictReader(f))


def view_of(row):
    if row.get('view'):
        return row['view'].strip()
    for part in (row.get('notes') or '').split(';'):
        if part.startswith('view='):
            return part[5:]
    return '-'


def metrics(pairs):
    """pairs: list of (true, predicted). Возвращает словарь метрик."""
    n = len(pairs)
    if n == 0:
        return dict(n=0, exact=0.0, within1=0.0, far=0.0, mae=0.0, bias=0.0)
    errs = [p - t for t, p in pairs]
    return dict(
        n=n,
        exact=sum(e == 0 for e in errs) / n,
        within1=sum(abs(e) <= 1 for e in errs) / n,
        far=sum(abs(e) > 1 for e in errs) / n,
        mae=sum(abs(e) for e in errs) / n,
        bias=sum(errs) / n,
    )


def join(labels, preds):
    by_file = {p['file'].strip(): p for p in preds}
    rows, missing = [], []
    for lab in labels:
        f = lab['file'].strip()
        p = by_file.get(f)
        if p is None or (p.get('predicted_hits') or '').strip() == '':
            missing.append(f)
            continue
        rows.append(dict(file=f, discipline=lab.get('discipline', '-').strip() or '-',
                         view=view_of(lab), true=int(lab['true_hits']),
                         pred=int(float(p['predicted_hits'])),
                         confidence=(p.get('confidence') or '').strip()))
    return rows, missing


def pct(x):
    return f'{x * 100:.0f} %'


def table(title, groups):
    out = [f'### {title}', '', '| Группа | Фото | Точно | ±1 | Ошибка >1 | Ср. ошибка | Сдвиг |',
           '| --- | --- | --- | --- | --- | --- | --- |']
    for name, pairs in groups:
        m = metrics(pairs)
        out.append(f"| {name} | {m['n']} | {pct(m['exact'])} | {pct(m['within1'])} | {pct(m['far'])} "
                   f"| {m['mae']:.2f} | {m['bias']:+.2f} |")
    return '\n'.join(out) + '\n'


def build_report(rows, missing):
    allp = [(r['true'], r['pred']) for r in rows]
    m = metrics(allp)
    ok = m['n'] > 0 and m['exact'] >= PASS_EXACT and m['far'] <= PASS_FAR
    verdict = 'ПРОХОДИТ порог' if ok else 'НЕ проходит порог'
    lines = [
        '# Распознавание стрел по фото: результат', '',
        f"Фото: {m['n']}. Точное число: {pct(m['exact'])}. В пределах ±1: {pct(m['within1'])}. "
        f"Ошибка больше 1 стрелы: {pct(m['far'])}. Средняя ошибка {m['mae']:.2f} стрелы, "
        f"сдвиг {m['bias']:+.2f} (минус — модель недосчитывает).", '',
        f"Вердикт: **{verdict}** (нужно точно ≥ {pct(PASS_EXACT)} и ошибка >1 ≤ {pct(PASS_FAR)}).", '',
    ]
    by_view, by_disc, by_conf = defaultdict(list), defaultdict(list), defaultdict(list)
    for r in rows:
        by_view[r['view']].append((r['true'], r['pred']))
        by_disc[r['discipline']].append((r['true'], r['pred']))
        by_conf[r['confidence'] or '-'].append((r['true'], r['pred']))
    lines.append(table('По ракурсу', sorted(by_view.items())))
    lines.append(table('По дисциплине', sorted(by_disc.items())))
    if len(by_conf) > 1:
        lines.append(table('По уверенности модели', sorted(by_conf.items())))
    wrong = [r for r in rows if r['true'] != r['pred']]
    lines += ['### Ошибки', '']
    if wrong:
        lines += ['| Фото | Правильно | Модель | Ракурс |', '| --- | --- | --- | --- |']
        lines += [f"| {r['file']} | {r['true']} | {r['pred']} | {r['view']} |" for r in wrong]
    else:
        lines.append('Ошибок нет.')
    if missing:
        lines += ['', f"Нет предсказания для {len(missing)} фото: {', '.join(missing)}"]
    return '\n'.join(lines) + '\n'


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('labels')
    ap.add_argument('predictions')
    ap.add_argument('--report', help='куда записать отчёт (markdown)')
    a = ap.parse_args(argv)
    rows, missing = join(read_csv(a.labels), read_csv(a.predictions))
    rep = build_report(rows, missing)
    if a.report:
        with open(a.report, 'w', encoding='utf-8') as f:
            f.write(rep)
    sys.stdout.write(rep)


if __name__ == '__main__':
    main()
