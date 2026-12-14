import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseAssignedDraftContent, readAssignedDraftContent} from '../lib/assigned-report-draft-wire.ts';

const id = (n: number) => '97ca2295-88fb-4723-b195-' + String(n).padStart(12, '0');
const exact = {schoolId:id(1), yearId:id(2), termId:id(3), classId:id(4), studentId:id(5), cardId:id(6), currentDraftVersion:2, reviewRevision:0};
const content = {
  templateLabel: 'Captured term',
  sections: [{kind:'EXAM_RESULTS', heading:'Captured exams'}, {kind:'TEACHER_REMARKS', heading:'Captured remarks'}],
  exams: [{examTitle:'Written test', subjectLabel:'Mathematics', status:'SCORED', points:47.25, maximumPoints:50.5, gradeLabel:'A'}],
  attendance: [], teacherRemarks:'Line one\nLine two', principalRemarks:null,
};
const value = {...exact, content};

function response(body: BodyInit | null, options: ResponseInit = {}) {
  const headers = new Headers({'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
  new Headers(options.headers).forEach((value, key) => headers.set(key, value));
  return new Response(body, {...options, headers});
}

test('one complete native exact captured preview projects content only', async () => {
  assert.deepEqual(await readAssignedDraftContent(response(JSON.stringify(value)), exact), content);
  const prepared = response(JSON.stringify(value), {headers: {'Cache-Control':'private, no-store'}});
  assert.deepEqual(await readAssignedDraftContent(prepared, exact), content);
});
test('different school, cohort, learner, card or draft/review revision cannot project content', () => {
  for (const key of Object.keys(exact) as (keyof typeof exact)[]) {
    const changed = {...value, [key]: typeof exact[key] === 'string' ? id(11) : 3};
    assert.equal(parseAssignedDraftContent(changed, exact), null, key);
  }
});
test('alternate identities, contradictory section data, invalid scores or extra fields are unavailable', () => {
  for (const changed of [
    {...value, authorSubject:id(7)},
    {...value, content:{...content, studentName:'Not in this contract'}},
    {...value, content:{...content, sections:[...content.sections, ...content.sections]}},
    {...value, content:{...content, attendance:[{status:'PRESENT',recordedDays:3}]}},
    {...value, content:{...content, exams:[{...content.exams[0], points:47.255}]}},
    {...value, content:{...content, exams:[{...content.exams[0], status:'ABSENT'}]}},
    {...value, content:{...content, teacherRemarks:'unexpected\u202evalue'}},
  ]) assert.equal(parseAssignedDraftContent(changed, exact), null);
});

test('ranged, cacheable, conflicting, redirected, malformed and truncated HTTP responses never project', async () => {
  const bytes = JSON.stringify(value);
  for (const res of [
    response(bytes, {status:206}),
    response(bytes, {headers:{'Content-Range':'bytes 0-12/20'}}),
    response(bytes, {headers:{'Cache-Control':'private'}}),
    response(bytes, {headers:{'Cache-Control':'public, no-store'}}),
    response(bytes, {headers:{'Content-Type':'application/json, text/html'}}),
    response(bytes, {headers:{'Content-Length':String(bytes.length + 1)}}),
    response(null, {status:302, headers:{Location:'/some-other-report'}}),
    response('{'),
    response(new Uint8Array([0xC0, 0x80])),
  ]) assert.equal(await readAssignedDraftContent(res, exact), null);
});
test('underreported or chunked oversized response returns neutral without waiting for cleanup', async () => {
  let cancelled = false;
  const body = new ReadableStream<Uint8Array>({
    start(controller) { controller.enqueue(new Uint8Array(264 * 1024 + 1)); },
    cancel() { cancelled = true; return new Promise<void>(() => {}); },
  });
  assert.equal(await readAssignedDraftContent(response(body, {headers:{'Content-Length':'500'}}), exact), null);
  assert.equal(cancelled, true);
});
