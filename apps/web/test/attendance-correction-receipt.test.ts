import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as correction from '../lib/attendance-correction-contracts.ts';
import * as attendance from '../lib/attendance-contracts.ts';
import {
  correctionAppliedMark, correctionExactCursor, correctionReceiptPath, correctionReceiptQuery, correctionView,
} from '../lib/attendance-correction-contracts.ts';

const schoolId = 'a8fb70a0-bc49-4d63-9c48-44889a4f10b0';
const classId = '266ec2d9-d684-49d8-8c9b-ab8410aff407';
const studentId = '3c043a47-d842-4cee-804b-3cc8eda79617';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const date = '2025-07-10';
const scope = { schoolId, yearId: schoolId, classId, date };
const saved = correctionView.parse({ id, studentId, studentName: 'Synthetic Learner', originalStatus: 'ABSENT',
  requestedStatus: 'PRESENT', originalRevision: 5, state: 'APPROVED', revision: 1, reason: 'Synthetic reason',
  decisionReason: 'Reviewed.' , canDecide: false });
const mark = { studentId, status: 'PRESENT', revision: 6 } as const;

test('receipt link is exact to one correction and keeps only a safe optional list cursor', () => {
  const path = correctionReceiptPath(scope, id.toUpperCase(), classId);
  const url = new URL(path, 'https://local.test');
  assert.equal(url.pathname, '/workspace/' + schoolId + '/attendance/corrections/' + id);
  assert.deepEqual(Object.fromEntries(url.searchParams), { year: schoolId, class: classId, date, after: classId });
  assert.equal(correctionReceiptQuery.safeParse({ year: schoolId, class: classId, date, after: [id, classId] }).success, false);
  assert.equal(correctionReceiptQuery.safeParse({ year: schoolId, class: classId, date, student: studentId }).success, false);
  assert.throws(() => correctionReceiptPath(scope, '../'));
});

test('native byte-order bounds include the immediate exact row without scanning roster pages', () => {
  assert.equal(correctionExactCursor(id), '266ec2d9-d684-49d8-8c9b-ab8410aff407');
  assert.equal(correctionExactCursor('00000000-0000-0000-0000-000000000000'), null);
  assert.equal(correctionExactCursor('00000000-0000-4000-8000-000000000000'), '00000000-0000-4000-7fff-ffffffffffff');
});

test('only exact student, approved revision and status verify the current applied mark', () => {
  assert.equal(correctionAppliedMark(saved, mark), 'matches');
  assert.equal(correctionAppliedMark(saved, { ...mark, revision: 7, status: 'ABSENT' }), 'later');
  assert.equal(correctionAppliedMark(saved, { ...mark, revision: 5 }), 'unverified');
  assert.equal(correctionAppliedMark(saved, { ...mark, status: 'ABSENT' }), 'unverified');
  assert.equal(correctionAppliedMark(saved, { ...mark, studentId: id }), 'unverified');
  assert.equal(correctionAppliedMark(saved, null), 'unverified');
  assert.equal(correctionAppliedMark({ ...saved, state: 'REJECTED' }, mark), 'unverified');
});

test('only complete single exact native rows may corroborate receipt and current official mark', async () => {
  type Api = typeof import('../lib/attendance-correction-api.ts');
  const file = new URL('../lib/attendance-correction-api.ts', import.meta.url);
  const { outputText } = ts.transpileModule(readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 }, fileName: file.pathname,
  });
  const calls: unknown[][] = [];
  let result: Response;
  const native = async (...args: unknown[]) => { calls.push(args); return result; };
  const deps = (name: string) => {
    if (name === 'server-only') return {};
    if (name === './api') return { response: native, ApiError: Error };
    if (name === './attendance-contracts') return attendance;
    if (name === './attendance-correction-contracts') return correction;
    return createRequire(import.meta.url)(name);
  };
  const api = {} as Api;
  compileFunction(outputText, ['require', 'exports'])(deps, api);
  const path = '/api/v1/schools/' + schoolId + '/academic-years/' + schoolId + '/classes/' + classId + '/attendance/' + date;
  const receiptHeaders = { 'Cache-Control': 'Private, No-Store, max-age=0', 'Content-Type': 'Application/JSON; charset=utf-8' };
  const correctionRead = (rows: unknown[], init: { status?: number; headers?: Record<string, string> } = {}) =>
    Response.json(rows, { ...init, headers: { ...receiptHeaders, ...init.headers } });
  result = correctionRead([{ ...saved, sourceSubject: 'private fixture data' }]);
  assert.deepEqual(await api.exactAttendanceCorrection('signed', scope, id), saved);
  result = Response.json([mark]);
  assert.deepEqual(await api.exactOfficialCorrectionMark('signed', scope, studentId), mark);
  assert.deepEqual(calls, [[path + '/corrections?limit=1&after=' + correctionExactCursor(id), 'signed'],
    [path + '?limit=1&after=' + correctionExactCursor(studentId), 'signed']]);
  result = correctionRead([]);
  assert.equal(await api.exactAttendanceCorrection('signed', scope, id), null);
  result = correctionRead([{ ...saved, id: 'ffffffff-ffff-4fff-bfff-ffffffffffff' }]);
  assert.equal(await api.exactAttendanceCorrection('signed', scope, id), null);
  result = correctionRead([{ ...saved, id: classId }]);
  await assert.rejects(api.exactAttendanceCorrection('signed', scope, id), api.CorrectionReadResponseError);
  result = correctionRead([saved], { status: 206 });
  await assert.rejects(api.exactAttendanceCorrection('signed', scope, id), api.CorrectionReadResponseError);
  result = correctionRead([saved], { headers: { 'Content-Range': 'items 0-0/2' } });
  await assert.rejects(api.exactAttendanceCorrection('signed', scope, id), api.CorrectionReadResponseError);
  const invalidHeaders: Record<string, string>[] = [
    { 'Content-Type': 'application/json' },
    { 'Content-Type': 'application/json', 'Cache-Control': 'private' },
    { 'Content-Type': 'application/json', 'Cache-Control': 'no-store, max-age=10' },
    { 'Cache-Control': 'no-store' },
    { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' },
    { 'Content-Type': 'application/json; charset=utf-8, application/json', 'Cache-Control': 'no-store' },
  ];
  for (const headers of invalidHeaders) {
    result = new Response(JSON.stringify([saved]), { headers });
    await assert.rejects(api.exactAttendanceCorrection('signed', scope, id), api.CorrectionReadResponseError);
  }
  result = correctionRead([saved, saved]);
  await assert.rejects(api.exactAttendanceCorrection('signed', scope, id));
});
