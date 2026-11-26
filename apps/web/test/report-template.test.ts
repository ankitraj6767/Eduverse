import { test } from 'node:test';
import assert from 'node:assert/strict';
import { newReportTemplate, reportTemplateQuery, reportTemplateSchema, reportTemplateUrl } from '../lib/report-template-contracts.ts';

const id = '34f5f2c8-2150-4499-ac5d-13715ae96e2f';
const sections = [{ kind: 'ATTENDANCE_SUMMARY', heading: 'Attendance snapshot' }, { kind: 'EXAM_RESULTS', heading: '<b>Exam summary</b>' }];
const definition = { key: 'midyear', label: 'Midyear report', expectedVersion: 0, sections };

test('report definitions retain exact ordered kinds and plain headings without student data', () => {
  assert.deepEqual(newReportTemplate.parse({ ...definition, label: ' Midyear report ' }), definition);
  assert.deepEqual(reportTemplateSchema.parse({ ...definition, id, version: 2, studentId: id, marks: [100] }),
    { id, version: 2, key: definition.key, label: definition.label, sections });
  assert.equal(reportTemplateQuery.safeParse({ version: [id, id] }).success, false);
  assert.equal(reportTemplateUrl(id, undefined, id), '/workspace/' + id + '/report-card-templates?version=' + id);
});

test('report definitions reject duplicate and unsupported sections, invalid key and unsafe version', () => {
  for (const change of [
    { key: '1report' }, { key: 'Upper-case' }, { expectedVersion: Number.MAX_SAFE_INTEGER }, { expectedVersion: '0' },
    { sections: [] }, { sections: [sections[0], sections[0]] }, { sections: [{ kind: 'PERSONAL_PROFILE', heading: 'Other' }] },
    { sections: [{ ...sections[0], heading: 'Line\nBreak' }] }, { sections: [{ ...sections[0], heading: 'A\u202eB' }] },
  ]) assert.equal(newReportTemplate.safeParse({ ...definition, ...change }).success, false);
});
