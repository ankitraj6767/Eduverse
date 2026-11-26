import assert from 'node:assert/strict';
import test from 'node:test';
import { familyHomeworkSchema, homeworkPublicationSchema, newHomeworkSchema } from '../lib/homework-contracts.ts';

const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const base = { termId: uid, subjectId: uid, title: '  Practice fractions  ', instructions: 'Read page 2.', dueOn: '2028-02-29' };
test('homework accepts plain class-wide content with bounded text and valid calendar dates', () => {
  assert.equal(newHomeworkSchema.parse(base).title, 'Practice fractions');
  for (const extra of [{instructions: '   '}, {title: 'a'.repeat(141)}, {instructions: 'a'.repeat(4001)}, {dueOn: '2027-02-29'}, {termId: 'not-a-term'}])
    assert.equal(newHomeworkSchema.safeParse({...base, ...extra}).success, false);
});
test('publication uses exact safe revision and family reads drop private extras', () => {
  assert.deepEqual(homeworkPublicationSchema.parse({ id: uid, published: 'false', expectedRevision: '0' }),
    { id: uid, published: false, expectedRevision: 0 });
  for (const expectedRevision of ['9007199254740991', '-1', '+2', '01', '1e2', '']) {
    assert.equal(homeworkPublicationSchema.safeParse({ id: uid, published: 'true', expectedRevision }).success, false);
  }
  const row = familyHomeworkSchema.parse({ ...base, id: uid, classLabel: 'Example', section: 'A', subjectLabel: 'Math', studentId: uid, revision: 1, actor: 'Private' });
  assert.deepEqual(Object.keys(row).sort(), ['classLabel', 'dueOn', 'id', 'instructions', 'section', 'subjectLabel', 'title']);
});
