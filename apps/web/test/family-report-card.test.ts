import assert from 'node:assert/strict';
import test from 'node:test';
import {
  familyReportCard, familyReportQuery, familyReportSummary, matchesReleasedSummary,
} from '../lib/family-report-card-contracts.ts';

const uuid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const summary = { cursor: uuid, yearId: uuid, termId: uuid, termLabel: 'Term One', templateLabel: 'Released template', version: 2 };
const fixture = {
  ...summary, studentName: 'Fixture Report Learner', classLabel: 'Grade 1', section: 'A',
  sections: [{ kind: 'TEACHER_REMARKS', heading: 'What went well' }, { kind: 'EXAM_RESULTS', heading: 'Exam results' }],
  exams: [{ examTitle: 'Math Test', subjectLabel: 'Math', status: 'SCORED', points: 8.25, maximumPoints: 10, gradeLabel: 'A', examId: uuid, markVersion: 10 }],
  attendance: [], teacherRemarks: '<strong>Plain text only</strong>\nNext line', guardianEmail: 'omit@example.test',
};
test('linked report and list schemas expose only private projections and preserve section order', () => {
  const info = familyReportSummary.parse(fixture);
  const report = familyReportCard.parse(fixture);
  assert.deepEqual(info, summary);
  assert.equal('studentName' in info, false);
  assert.equal('guardianEmail' in report, false);
  assert.equal('examId' in report.exams[0], false);
  assert.equal('markVersion' in report.exams[0], false);
  assert.equal(report.sections[0].kind, 'TEACHER_REMARKS');
  assert.equal(report.teacherRemarks, fixture.teacherRemarks);
  assert.equal(familyReportCard.safeParse({ ...fixture, principalRemarks: 'Hidden section' }).success, false);
  assert.equal(familyReportCard.safeParse({ ...fixture, exams: [{ ...fixture.exams[0], points: 8.251 }] }).success, false);
  assert.equal(matchesReleasedSummary(info, report), true);
  assert.equal(matchesReleasedSummary(info, { ...report, version: 3 }), false);
  assert.equal(matchesReleasedSummary(info, { ...report, termLabel: 'Another term' }), false);
});
test('a report deep link must contain exact release version, scope, and linked child when needed', () => {
  assert.equal(familyReportQuery.safeParse({ report: uuid, version: '2' }).success, false);
  assert.equal(familyReportQuery.safeParse({ mode: 'children', report: uuid, version: '2' }).success, false);
  assert.equal(familyReportQuery.safeParse({ mode: 'student', child: uuid, report: uuid, version: '2' }).success, false);
  assert.equal(familyReportQuery.safeParse({ mode: 'student', report: uuid }).success, false);
  assert.equal(familyReportQuery.safeParse({ mode: 'student', report: uuid, version: '2e1' }).success, false);
  assert.equal(familyReportQuery.parse({ mode: 'children', child: uuid, report: uuid, version: '2' }).version, 2);
});
