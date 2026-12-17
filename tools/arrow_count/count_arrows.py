"""Считает попадания на фото мишени через модель Claude (vision).

python count_arrows.py ФОТО_ПАПКА labels.csv --out predictions.csv [--model claude-opus-5-5] [--effort medium]

Ключ: `ant auth login` или переменная ANTHROPIC_API_KEY.
Зависимости: pip install anthropic pillow
Правильные числа из labels.csv модели НЕ передаются: берётся только имя файла,
дисциплина и сколько стрел выпущено (это знает и приложение).
"""
import argparse
import base64
import csv
import io
import json
import re
import sys
import time
from pathlib import Path

import anthropic

try:
    from PIL import Image, ImageOps
except ImportError:  # без Pillow фото уходит как есть (до 5 МБ)
    Image = None

LONG_EDGE = 1568  # больше модель всё равно уменьшает

TARGETS = {
    'qalqan': 'Қалқан: круглая мишень-щит (красный диск, жёлто-оранжевое кольцо, металлический купол в центре).',
    'puta': 'Пута: мишень-силуэт 77×110 см.',
}

PROMPT = """Это фото мишени после серии в традиционной казахской стрельбе из лука.
{target}
Выпущено стрел в серии: {shot}.

Задача: посчитать стрелы, которые торчат в самой мишени (это попадания).
Не считай стрелы, воткнутые в землю, в вал или щит за мишенью, в стойку — это промахи.
Стрела, которая вошла точно в край мишени, считается попаданием.
Стрелы могут перекрывать друг друга: считай по хвостовикам (оперение, ушко) и по древкам,
проверь каждый кластер отдельно. Попаданий не может быть больше, чем выпущено стрел.

Ответь ТОЛЬКО одним JSON без пояснений:
{{"hits": <целое>, "misses_visible": <целое>, "confidence": "high"|"medium"|"low", "note": "<коротко, что мешало>"}}"""


def load_image(path):
    data = Path(path).read_bytes()
    media = 'image/png' if str(path).lower().endswith('.png') else 'image/jpeg'
    if Image is not None:
        im = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert('RGB')
        im.thumbnail((LONG_EDGE, LONG_EDGE))
        buf = io.BytesIO()
        im.save(buf, 'JPEG', quality=90)
        data, media = buf.getvalue(), 'image/jpeg'
    return base64.standard_b64encode(data).decode('ascii'), media


def parse_answer(text):
    m = re.search(r'\{.*\}', text, re.S)
    if not m:
        raise ValueError(f'нет JSON в ответе: {text[:200]!r}')
    obj = json.loads(m.group(0))
    return int(obj['hits']), obj


def ask(client, model, effort, img_b64, media, prompt):
    resp = client.messages.create(
        model=model,
        max_tokens=16000,
        output_config={'effort': effort},
        messages=[{'role': 'user', 'content': [
            {'type': 'image', 'source': {'type': 'base64', 'media_type': media, 'data': img_b64}},
            {'type': 'text', 'text': prompt},
        ]}],
    )
    if resp.stop_reason == 'refusal':
        raise RuntimeError('модель отказалась отвечать')
    text = ''.join(b.text for b in resp.content if b.type == 'text')
    return text, resp.usage


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('photos', help='папка с фото')
    ap.add_argument('labels', help='labels.csv (нужны колонки file, discipline, arrows_shot)')
    ap.add_argument('--out', default='predictions.csv')
    ap.add_argument('--model', default='claude-opus-5-5')
    ap.add_argument('--effort', default='medium', choices=['low', 'medium', 'high', 'xhigh', 'max'])
    a = ap.parse_args(argv)

    client = anthropic.Anthropic()
    with open(a.labels, newline='', encoding='utf-8-sig') as f:
        labels = list(csv.DictReader(f))
    fields = ['file', 'predicted_hits', 'misses_visible', 'confidence', 'note', 'model', 'seconds',
              'input_tokens', 'output_tokens']
    with open(a.out, 'w', newline='', encoding='utf-8') as out:
        w = csv.DictWriter(out, fieldnames=fields)
        w.writeheader()
        for lab in labels:
            name = lab['file'].strip()
            disc = (lab.get('discipline') or 'qalqan').strip().lower()
            prompt = PROMPT.format(target=TARGETS.get(disc, ''), shot=(lab.get('arrows_shot') or '9').strip())
            row = dict(file=name, model=a.model)
            t0 = time.time()
            try:
                img, media = load_image(Path(a.photos) / name)
                text, usage = ask(client, a.model, a.effort, img, media, prompt)
                hits, obj = parse_answer(text)
                row.update(predicted_hits=hits, misses_visible=obj.get('misses_visible', ''),
                           confidence=obj.get('confidence', ''), note=obj.get('note', ''),
                           input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
            except (OSError, ValueError, KeyError, RuntimeError, anthropic.APIError) as e:
                row.update(note=f'ошибка: {e}')
            row['seconds'] = f'{time.time() - t0:.1f}'
            w.writerow(row)
            out.flush()
            print(f"{name}: {row.get('predicted_hits', '?')} ({row.get('confidence', '')})", file=sys.stderr)


if __name__ == '__main__':
    main()
