import assert from 'node:assert/strict';
import test from 'node:test';
import { scaleDetailSchema, scaleDraftSchema, percentLabel } from '../lib/grading-scale-contracts.ts';
const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const fields = { key: 'main-v', label: ' School scale ' };
const baseline = { minimumPercent: '0.00', gradeLabel: 'Base' };

test('grading scales sort exact percentage strings without rounding or evaluating grades', () => {
  const value = scaleDraftSchema.parse({ ...fields, bands: [baseline, { minimumPercent: '98.15', gradeLabel: ' High ' }] });
  assert.deepEqual(value.bands, [{ minimumPercent: 98.15, gradeLabel: 'High' }, { minimumPercent: 0, gradeLabel: 'Base' }]);
  assert.equal(percentLabel(value.bands[0].minimumPercent), '98.15%');
  for (const minimumPercent of ['1e2', '02.0', '.5', '100.01', '0.001', '-1', '8.20 '])
    assert.equal(scaleDraftSchema.safeParse({ ...fields, bands: [baseline, { minimumPercent, gradeLabel: 'High' }] }).success, false);
});
test('missing zero, duplicate percent and labels, and hidden control characters are rejected', () => {
  for (const bands of [
    [{ minimumPercent: '50', gradeLabel: 'A' }], [baseline, { minimumPercent: '0', gradeLabel: 'G' }],
    [baseline, { minimumPercent: '10', gradeLabel: ' BASE ' }], [baseline, { minimumPercent: '90', gradeLabel: 'A\u200f' }],
  ]) assert.equal(scaleDraftSchema.safeParse({ ...fields, bands }).success, false);
  const row = scaleDetailSchema.parse({ ...fields, id: uid, version: 2, bands: [{ minimumPercent: 0, gradeLabel: 'Base', private: 'omitted' }] });
  assert.deepEqual(row.bands, [{ minimumPercent: 0, gradeLabel: 'Base' }]);
});
