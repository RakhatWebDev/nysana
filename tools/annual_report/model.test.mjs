import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { model, qualRow, median, cutStory } from './model.mjs';

const sample = JSON.parse(readFileSync(new URL('./fixtures/sample.json', import.meta.url), 'utf8'));

test('median', () => {
  assert.equal(median([]), 0);
  assert.equal(median([3, 1, 2]), 2);
  assert.equal(median([1, 2, 3, 4]), 2.5);
});

test('qualRow: max, cut line of the 1/16 bracket, zeros', () => {
  const totals = Array.from({ length: 40 }, (_, i) => 40 - i); // 40..1
  const r = qualRow({ discipline: 'qalqan', sex: 'm', ends: 7, arrows: 9, max_zone: 1, totals: [0, 0, ...totals] });
  assert.equal(r.max_possible, 63);
  assert.equal(r.max, 40);
  assert.equal(r.cut, 9); // 32nd best
  assert.equal(r.zeros, 2);
  assert.equal(r.name, 'Қалқан');
});

test('no cut line when the field fits the bracket', () => {
  assert.equal(qualRow({ discipline: 'jamby', sex: 'f', ends: 5, arrows: 5, totals: [5, 4, 3] }).cut, null);
});

test('Atyrau protocol (fixture): Jamby men 19 archers on 10 for the last 11 places', () => {
  const m = model(sample);
  const jm = m.qual.find((x) => x.discipline === 'jamby' && x.sex === 'm');
  assert.equal(jm.cut, 10);
  assert.equal(jm.atCut, 19);
  assert.equal(cutStory(m.qual).big, '19 на 11');
  assert.match(m.qualHeadline, /^Жамбы — самая трудная мишень/);
  assert.equal(m.peopleHeadline, 'Каждый третий лучник — женщина');
});

test('Пута spelled without ұ', () => {
  assert.equal(qualRow({ discipline: 'puta', totals: [1] }).name, 'Пута');
});
