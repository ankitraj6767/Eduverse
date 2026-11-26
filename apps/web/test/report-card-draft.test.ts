import { test } from 'node:test';
import assert from 'node:assert/strict';
import { reportCardContextSchema, reportCardDraftInputSchema, reportCardDraftQuery, reportCardDraftSchema, reportCardDraftUrl } from '../lib/report-card-draft-contracts.ts';

const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const input = { templateId: id, expectedRevision: '0', teacherRemarks: '<em>Plain remark</em>\nA second line', principalRemarks: null };
const scope = { schoolId: id, yearId: id, termId: id, studentId: id };
const content = {
  studentName: 'Fixture learner', classLabel: 'Grade 7', section: 'A', termLabel: 'Term one', templateLabel: 'Fixture template',
  sections: [{ kind: 'EXAM_RESULTS', heading: 'Results' }, { kind: 'TEACHER_REMARKS', heading: 'Teacher remarks' }],
  exams: [{ examId: id, markVersion: 2, examTitle: 'Science exam', subjectLabel: 'Science', status: 'SCORED',
    points: 9.05, maximumPoints: 10, gradeLabel: 'A' }], attendance: [], teacherRemarks: input.teacherRemarks, principalRemarks: null,
};

test('card draft input uses exact revision and bounded plain remarks', () => {
  assert.deepEqual(reportCardDraftInputSchema.parse(input), { ...input, expectedRevision: 0 });
  for (const expectedRevision of ['00', '1e1', '9007199254740991', '-1', '1.5'])
    assert.equal(reportCardDraftInputSchema.safeParse({ ...input, expectedRevision }).success, false);
  for (const teacherRemarks of ['x'.repeat(1601), 'Hidden\u202eControl', 'Contains\tTab'])
    assert.equal(reportCardDraftInputSchema.safeParse({ ...input, teacherRemarks }).success, false);
  assert.equal(reportCardDraftQuery.safeParse({ version: '0' }).success, false);
  assert.equal(reportCardDraftUrl(scope, { version: 3 }), '/workspace/' + id + '/report-cards/' + id + '/' + id + '/' + id + '?version=3');
});
test('report snapshots carry only authorized fields, ordered template sections and bounded released data', () => {
  const definition = { id, templateId: id, cardRevision: 3, version: 2, content };
  assert.deepEqual(reportCardDraftSchema.parse({ ...definition, draftContact: 'ignore', content: { ...content, email: 'ignore' } }), definition);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, version: 4 }).success, false);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, content: { ...content, sections: [content.sections[1]] } }).success, false);
  assert.equal(reportCardDraftSchema.safeParse({ ...definition, content: { ...content, principalRemarks: 'Unexpected field for sections' } }).success, false);
  assert.equal(reportCardContextSchema.safeParse({ classId: id, classLabel: 'Grade 7', section: 'A', studentName: 'Fixture learner',
    termLabel: 'Term one', startsOn: '2099-12-30', endsOn: '2099-01-01' }).success, false);
});
