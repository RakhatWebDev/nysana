"""Нарисованные серии для ранней пробы: казахский Қалқан со стрелами. Правильные числа пишутся в labels_hidden.csv.

python synth_gen.py ПАПКА [СЕРИЙ] [SEED]; нужен numpy и pillow, рисунок мишени — /mnt/project-files/targets/qalqan_kazakh.png.
"""
import csv, math, random, sys
from PIL import Image, ImageDraw, ImageFilter
import numpy as np

SRC = '/mnt/project-files/targets/qalqan_kazakh.png'
OUT = sys.argv[1]
N_SCENES = int(sys.argv[2]) if len(sys.argv) > 2 else 12
W, H = 1600, 1200
S = 2  # supersample

def noise_tex(w, h, base, amp, seed, scale=1):
    rng = np.random.default_rng(seed)
    n = rng.normal(0, amp, (h // scale + 1, w // scale + 1, 1))
    n = np.kron(n, np.ones((scale, scale, 1)))[:h, :w]
    arr = np.clip(np.array(base, float)[None, None, :] + n, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, 'RGB')

def scene(idx, rng):
    # background: sky, earth berm, grass
    img = Image.new('RGB', (W * S, H * S))
    sky = noise_tex(W * S, H * S, (150, 185, 215), 4, idx)
    img.paste(sky)
    berm_top = int(H * S * rng.uniform(0.12, 0.22))
    ground_y = int(H * S * rng.uniform(0.78, 0.86))
    berm = noise_tex(W * S, ground_y - berm_top, (150, 125, 90), 14, idx + 100, 3)
    img.paste(berm, (0, berm_top))
    grass = noise_tex(W * S, H * S - ground_y, (95, 120, 60), 16, idx + 200, 3)
    img.paste(grass, (0, ground_y))
    d = ImageDraw.Draw(img)
    # target disc with mild perspective (ellipse squeeze)
    diam = int(H * S * rng.uniform(0.42, 0.55))
    sq = rng.uniform(0.82, 1.0)
    tgt = Image.open(SRC).convert('RGB').crop((200, 200, 1800, 1800)).resize((int(diam * sq), diam))
    mask = Image.new('L', tgt.size, 0)
    ImageDraw.Draw(mask).ellipse([0, 0, tgt.size[0] - 1, tgt.size[1] - 1], fill=255)
    cx = int(W * S * rng.uniform(0.38, 0.62)); cy = int((berm_top + ground_y) / 2 + rng.uniform(-0.05, 0.02) * H * S)
    x0, y0 = cx - tgt.size[0] // 2, cy - tgt.size[1] // 2
    # stand legs
    for lx in (cx - diam * 0.25, cx + diam * 0.25):
        d.line([(lx, cy), (lx + rng.uniform(-20, 20), ground_y + 40)], fill=(90, 65, 40), width=int(14 * S))
    img.paste(tgt, (x0, y0), mask)
    rx, ry = tgt.size[0] / 2, tgt.size[1] / 2
    return img, d, (cx, cy, rx, ry), ground_y

def draw_arrow(d, p, vec, fletch, shaft_col, S):
    x, y = p; dx, dy = vec
    L = math.hypot(dx, dy); ux, uy = dx / L, dy / L; nx, ny = -uy, ux
    # shadow
    d.line([(x + 6 * S, y + 6 * S), (x + dx + 10 * S, y + dy + 14 * S)], fill=(60, 50, 40), width=int(3 * S))
    d.line([(x, y), (x + dx, y + dy)], fill=shaft_col, width=int(4 * S))
    # vanes near tail
    vl = min(L * 0.35, 60 * S)
    tx, ty = x + dx, y + dy
    for k, off in enumerate((-1, 0.2, 1)):
        hw = (9 * S) * off
        poly = [(tx - ux * 6 * S, ty - uy * 6 * S), (tx - ux * vl, ty - uy * vl),
                (tx - ux * (vl * 0.9) + nx * hw * 1.6, ty - uy * (vl * 0.9) + ny * hw * 1.6),
                (tx - ux * 10 * S + nx * hw * 1.8, ty - uy * 10 * S + ny * hw * 1.8)]
        d.polygon(poly, fill=fletch[k % len(fletch)])
    d.ellipse([tx - 4 * S, ty - 4 * S, tx + 4 * S, ty + 4 * S], fill=fletch[0])

def make(idx, view, rng_seed, plan):
    rng = random.Random(rng_seed)
    img, d, (cx, cy, rx, ry), ground_y = scene(idx, rng)
    shots = []
    for i in range(plan['hits']):
        while True:
            if plan['cluster'] and i > 0 and rng.random() < 0.6:
                bx, by = shots[rng.randrange(len(shots))][0]
                px, py = bx + rng.gauss(0, rx * 0.08), by + rng.gauss(0, ry * 0.08)
            else:
                a = rng.uniform(0, 2 * math.pi); r = math.sqrt(rng.random()) * 0.93
                px, py = cx + math.cos(a) * r * rx, cy + math.sin(a) * r * ry
            if ((px - cx) / rx) ** 2 + ((py - cy) / ry) ** 2 < 0.93 ** 2:
                break
        shots.append(((px, py), 'hit'))
    for _ in range(plan['miss_visible']):
        if rng.random() < 0.5:   # ground in front/below
            px = cx + rng.uniform(-1.8, 1.8) * rx; py = ground_y + rng.uniform(20, 160) * S
        else:                     # berm beside the target
            side = rng.choice((-1, 1))
            px = cx + side * rx * rng.uniform(1.08, 1.6); py = cy + rng.uniform(-0.9, 0.9) * ry
        shots.append(((px, py), 'miss'))
    lean = rng.uniform(-0.6, 0.6)
    for (px, py), _ in sorted(shots, key=lambda s: s[0][1]):
        if view == 'front':
            L = rng.uniform(25, 70) * S; ang = rng.uniform(0, 2 * math.pi)
        else:
            L = rng.uniform(230, 340) * S; ang = math.pi * (1.1 + lean * 0.3) + rng.gauss(0, 0.08)
            if plan['side_dir'] > 0: ang = math.pi - ang
        vec = (math.cos(ang) * L, math.sin(ang) * L * 0.8 - (10 * S if view == 'side' else 0))
        draw_arrow(d, (px, py), vec, plan['fletch'], plan['shaft'], S)
    img = img.resize((W, H), Image.LANCZOS).filter(ImageFilter.GaussianBlur(plan['blur']))
    arr = np.array(img, float) * plan['light'] + np.random.default_rng(rng_seed).normal(0, 4, (H, W, 3))
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))

FLETCH = [[(230, 40, 40), (240, 240, 240)], [(250, 220, 30), (40, 40, 40)], [(255, 120, 0), (255, 255, 255)], [(40, 170, 60), (240, 240, 240)], [(120, 60, 200), (250, 250, 250)]]
master = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 2027)
rows = []
for i in range(N_SCENES):
    hits = master.choice([9, 9, 8, 8, 7, 7, 6, 5, 4, 3, 0, 9])
    plan = dict(hits=hits, miss_visible=master.randint(0, 9 - hits), cluster=master.random() < 0.5,
                fletch=master.choice(FLETCH), shaft=master.choice([(30, 30, 30), (170, 120, 70), (200, 200, 205)]),
                blur=master.choice([0, 0.6, 1.2]), light=master.choice([1.0, 0.75, 1.15]), side_dir=master.choice((-1, 1)))
    seed = master.randrange(10 ** 9)
    for view in ('front', 'side'):
        name = f's{i + 1:02d}_{view}.jpg'
        make(i, view, seed, plan).save(f'{OUT}/{name}', quality=88)
        rows.append(dict(file=name, discipline='qalqan', arrows_shot=9, true_hits=hits, notes=f'synthetic;view={view};miss_visible={plan["miss_visible"]};cluster={plan["cluster"]}'))
with open(f'{OUT}/labels_hidden.csv', 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
print('ok', len(rows))
