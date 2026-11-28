import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as markContracts from '../lib/exam-mark-contracts.ts';
import { policySchema, markInputSchema, markPolicyInput, markQuery, markRosterRowSchema, markTransitionInput, staffMarkSchema } from '../lib/exam-mark-contracts.ts';

test('mark input parses exact scale without scientific notation and distinguishes scores from absences', () => {
  assert.equal(markPolicyInput.parse({ maximumPoints: '999999.99' }).maximumPoints, 999999.99);
  for (const maximumPoints of ['0', '1e2', '00.1', '.5', '0.001', '1000000'])
    assert.equal(markPolicyInput.safeParse({ maximumPoints }).success, false);
  assert.deepEqual(markInputSchema.parse({ status: 'SCORED', points: '0.00', expectedRevision: '0' }), { status: 'SCORED', points: 0, expectedRevision: 0 });
  assert.deepEqual(markInputSchema.parse({ status: 'ABSENT', points: null, expectedRevision: '1' }), { status: 'ABSENT', points: null, expectedRevision: 1 });
  assert.equal(markInputSchema.safeParse({ status: 'EXEMPT', points: '1', expectedRevision: '1' }).success, false);
});
test('mark views preserve separate released and current versions, approval and exact optimistic versions', () => {
  const row = { status: 'SCORED', points: 8.25, maximumPoints: 10, revision: 5, version: 2, approvedVersion: null, releasedVersion: 1 };
  assert.deepEqual(staffMarkSchema.parse(row), row);
  assert.equal(staffMarkSchema.safeParse({ ...row, points: 10.001 }).success, false);
  assert.equal(staffMarkSchema.safeParse({ ...row, approvedVersion: 1 }).success, false);
  assert.equal(markTransitionInput.parse({ action: 'WITHDRAW', expectedRevision: '5', version: '1' }).version, 1);
  assert.equal(markTransitionInput.safeParse({ action: 'RELEASE', expectedRevision: '9007199254740991', version: '5' }).success, false);
});
test('roster strips private extras and refuses an independent student URL', () => {
  const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  const row = { studentId: uid, studentName: 'Synthetic Learner' };
  assert.deepEqual(markRosterRowSchema.parse({ ...row, studentNumber: 'Not needed', birthDate: '2000-01-01' }), row);
  assert.equal(markQuery.safeParse({ student: uid }).success, false);
});

test('policy setup accepts only an explicit immutable scale ID and keeps scale and roster routes separate', () => {
  const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
  assert.equal(markPolicyInput.parse({ maximumPoints: '100' }).gradingScaleId, null);
  assert.equal(markPolicyInput.parse({ maximumPoints: '100', gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markPolicyInput.safeParse({ maximumPoints: '100', gradingScaleId: 'latest' }).success, false);
  assert.equal(policySchema.parse({ maximumPoints: 100, gradingScaleId: id }).gradingScaleId, id);
  assert.equal(markQuery.safeParse({ exam: id, scale: id, student: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scale: id }).success, false);
  assert.equal(markQuery.safeParse({ exam: id, pickScale: '1', scaleAfter: id }).success, true);
});

const external = createRequire(import.meta.url);
const receiptSchool = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const receiptExam = '266ec2d9-d684-49d8-8c9b-ab8410aff409';
const receiptLearner = '266ec2d9-d684-49d8-8c9b-ab8410aff410';
const receiptBase = '/api/v1/schools/' + receiptSchool + '/exam-sessions/' + receiptExam + '/students/' + receiptLearner + '/mark';
const syntheticToken = 'synthetic-mark-review';

function receiptFixture(payload: markContracts.StaffMark) {
  const calls: unknown[][] = [];
  const file = new URL('../lib/exam-mark-api.ts', import.meta.url);
  const {outputText, diagnostics} = ts.transpileModule(readFileSync(file, 'utf8'), {
    fileName: file.pathname, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  });
  assert.deepEqual(diagnostics, []);
  const implementation = {} as typeof import('../lib/exam-mark-api.ts');
  const fakeApi = {
    ApiError: Error,
    response: async (...args: unknown[]) => {
      calls.push(args);
      return Response.json(payload);
    },
  };
  compileFunction(outputText, ['require', 'exports'])((name: string) => {
    if (name === 'server-only') return {};
    if (name === './api') return fakeApi;
    if (name === './exam-mark-contracts') return markContracts;
    assert.equal(name, 'zod');
    return external(name);
  }, implementation);
  return { implementation, calls };
}

test('first mark receipt cannot claim a released version, and a correction can preserve the prior released version', async () => {
  const first: markContracts.MarkInput = {status: 'SCORED', points: 8.25, expectedRevision: 0};
  const row: markContracts.StaffMark = {status: 'SCORED', points: 8.25, maximumPoints: 10, revision: 1,
    version: 1, approvedVersion: null, releasedVersion: null};
  const good = receiptFixture(row);
  assert.deepEqual(await good.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, first), row);
  assert.deepEqual(good.calls, [[receiptBase, syntheticToken, first, 'PUT']]);
  const impossible = receiptFixture({...row, releasedVersion: 1});
  await assert.rejects(impossible.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, first),
    /Unexpected saved examination mark/);
  assert.deepEqual(impossible.calls, [[receiptBase, syntheticToken, first, 'PUT']]);
  const correction = {...first, expectedRevision: 4};
  const correctedRow = {...row, revision: 5, version: 2, releasedVersion: 1};
  const corrected = receiptFixture(correctedRow);
  assert.deepEqual(await corrected.implementation.saveExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, correction), correctedRow);
  assert.deepEqual(corrected.calls, [[receiptBase, syntheticToken, correction, 'PUT']]);
});

test('mark release confirms only the exact current approved and released version', async () => {
  const release: markContracts.MarkTransition = {action: 'RELEASE', expectedRevision: 4, version: 2};
  const exact: markContracts.StaffMark = {status:'SCORED',points:8.25,maximumPoints:10,revision:5,version:2,approvedVersion:2,releasedVersion:2};
  for (const payload of [{...exact, version:3, approvedVersion:3}, {...exact, approvedVersion:null},
    {...exact, releasedVersion:1}, {...exact, revision:6}]) {
    assert.equal(staffMarkSchema.safeParse(payload).success, true, 'Test real schema-valid inconsistent receipt');
    const f = receiptFixture(payload);
    await assert.rejects(f.implementation.transitionExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, release),
      /Unexpected examination mark transition/);
    assert.deepEqual(f.calls, [[receiptBase + '/state', syntheticToken, release, 'PUT']]);
  }
  const f = receiptFixture(exact);
  assert.deepEqual(await f.implementation.transitionExamMark(syntheticToken, receiptSchool, receiptExam, receiptLearner, release), exact);
  assert.deepEqual(f.calls, [[receiptBase + '/state', syntheticToken, release, 'PUT']]);
});
