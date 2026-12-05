import assert from 'node:assert/strict';
import test from 'node:test';
import { createStudentSchema } from '../lib/contracts.ts';
import { STUDENT_RECORD_SAMPLE } from '../lib/student-record-sample.ts';
import {
  previewStudentCsv, STUDENT_CSV_PREVIEW_MAX_BYTES, STUDENT_CSV_PREVIEW_MAX_ROWS,
} from '../lib/student-record-csv-preview.ts';

const encode = (text: string) => new TextEncoder().encode(text);
const header = 'studentNumber,displayName';
const preview = (text: string) => previewStudentCsv(encode(text));
const body = (text: string) => preview(header + '\n' + text);
const invalid = (code: string, row?: number) => ({
  kind: 'invalid',
  issues: [row === undefined ? { code } : { code, row }],
});

test('the existing sample remains usable and explicitly fictional', () => {
  assert.deepEqual(preview(STUDENT_RECORD_SAMPLE), {
    kind: 'dry-preview',
    rows: [{ row: 2, studentNumber: 'EXAMPLE-001', displayName: 'Sample learner (fictional)' }],
  });
});

test('one optional BOM and exact header fields, including equivalent CSV quoting', () => {
  assert.deepEqual(preview('\uFEFF"studentNumber","displayName"\r\n"EX-001","Fictional person"\r\n'),
    body('EX-001,Fictional person'));
  for (const line of [
    'displayName,studentNumber', 'studentnumber,displayName', 'studentNumber,displayName ',
    'studentNumber;displayName', 'studentNumber,displayName,email', 'studentNumber',
    '\uFEFF\uFEFFstudentNumber,displayName', 'sep=,',
  ]) {
    assert.deepEqual(preview(line + '\nEX-001,Fictional person'), invalid('INVALID_HEADER', 1));
  }
  assert.deepEqual(preview(''), invalid('INVALID_HEADER', 1));
});

test('quoted separators and escaped quotes are literal text, not extra cells', () => {
  assert.deepEqual(body('"EX-001","  Fictitious, said ""hello""  "\r\nEX-002,Fictional two'), {
    kind: 'dry-preview',
    rows: [
      { row: 2, studentNumber: 'EX-001', displayName: 'Fictitious, said "hello"' },
      { row: 3, studentNumber: 'EX-002', displayName: 'Fictional two' },
    ],
  });
  assert.deepEqual(body('EX-001,""""'), {
    kind: 'dry-preview', rows: [{ row: 2, studentNumber: 'EX-001', displayName: '"' }],
  });
});

test('CRLF and LF work and a final terminator does not create a phantom row', () => {
  assert.deepEqual(body('EX-001,Fictional\r\n'), body('EX-001,Fictional'));
  assert.deepEqual(body('EX-001,Fictional\n'), body('EX-001,Fictional'));
  assert.deepEqual(body('EX-001,Fictional\r'), invalid('INVALID_CSV', 2));
  assert.deepEqual(body('EX-001,Fictional\n\n'), invalid('WRONG_COLUMN_COUNT', 3));
  assert.deepEqual(preview(header + '\n'), invalid('NO_DATA_ROWS', 2));
  assert.deepEqual(preview(header), invalid('NO_DATA_ROWS', 2));
});

test('rejects malformed quoting and partial CSV without returning any successful earlier rows', () => {
  const start = 'EX-001,Fictional\n';
  for (const line of [
    'EX-002,"Unterminated', 'EX-002,Fic"tional', 'EX-002,"Fictional"junk',
    'EX-002,"Fictional" ', 'EX-002, "Fictional"', 'EX-002,"Fictional""',
  ]) {
    assert.deepEqual(body(start + line), invalid('INVALID_CSV', 3));
  }
  for (const line of ['EX-002,"Fic\ntional"', 'EX-002,"Fic\r\ntional"']) {
    assert.deepEqual(body(start + line), invalid('MULTILINE_FIELD', 3));
  }
  for (const line of ['EX-002', 'EX-002,', 'EX-002,Fictional,extra']) {
    const code = line === 'EX-002,' ? 'INVALID_DISPLAY_NAME' : 'WRONG_COLUMN_COUNT';
    assert.deepEqual(body(start + line), invalid(code, 3));
  }
});

test('fatal UTF-8 and control checks run before personal content could leak in an issue', () => {
  const input = Uint8Array.from([...encode(header + '\nEX-001,'), 0xc3, 0x28]);
  assert.deepEqual(previewStudentCsv(input), invalid('INVALID_UTF8'));
  const truncated = Uint8Array.from([...encode(header + '\nEX-001,'), 0xf0, 0x9f]);
  assert.deepEqual(previewStudentCsv(truncated), invalid('INVALID_UTF8'));
  for (const control of ['\u0000', '\u001f', '\t', '\u007f', '\u0085']) {
    assert.deepEqual(body('EX-001,"Before' + control + 'After"'), invalid('CONTROL_CHARACTER', 2));
  }
});

test('independent field validation uses the exact single-create rules for eligible CSV text', () => {
  const fixtures = [
    [' EX_1.test-09 ', '  Fictitious नमूना  '],
    ['A'.repeat(40), 'X'.repeat(160)],
    ['A'.repeat(41), 'Names'],
    ['_EXAMPLE-001', 'Names'],
    ['１２３', 'Names'],
    ['EXAMPLE-001', '  \u00A0  '],
    ['EXAMPLE-001', '😀'.repeat(80)],
    ['EXAMPLE-001', '😀'.repeat(81)],
    ['EXAMPLE-001', 'X'.repeat(161)],
  ];
  for (const [studentNumber, displayName] of fixtures) {
    const expected = createStudentSchema.safeParse({ studentNumber, displayName });
    const result = body(studentNumber + ',' + displayName);
    if (expected.success) {
      assert.deepEqual(result, { kind: 'dry-preview', rows: [{ row: 2, ...expected.data }] });
    } else {
      assert.equal(result.kind, 'invalid');
      if (result.kind === 'invalid') assert.deepEqual(result.issues,
        expected.error.issues.map(issue => ({
          code: issue.path[0] === 'studentNumber' ? 'INVALID_STUDENT_NUMBER' : 'INVALID_DISPLAY_NAME',
          row: 2,
        })));
    }
  }
});

test('nonempty formula-looking display names remain uninterpreted strings', () => {
  for (const value of ['=1+1', '+text', '-text', '@text']) {
    assert.deepEqual(body('EX-001,' + value), {
      kind: 'dry-preview', rows: [{ row: 2, studentNumber: 'EX-001', displayName: value }],
    });
  }
  assert.deepEqual(body('0001,Fictional'), {
    kind: 'dry-preview', rows: [{ row: 2, studentNumber: '0001', displayName: 'Fictional' }],
  });
});

test('reports exact normalized repeats only within the given input, with both line numbers', () => {
  assert.deepEqual(body('Ab-01,One\nab-01,Two\n" Ab-01 ",Three\r\nAb-01,Four'),
    { kind: 'invalid', issues: [
      { code: 'DUPLICATE_IN_FILE', row: 4, firstRow: 2 },
      { code: 'DUPLICATE_IN_FILE', row: 5, firstRow: 2 },
    ] });
  assert.equal(body('Ab-01,One\nab-01,Two').kind, 'dry-preview');
  assert.equal(body('Ab-01,One').kind, 'dry-preview');
});

test('invalid results contain only stable issue codes and row numbers', () => {
  const result = body('EXAMPLE-001,Fictitious first\n$invalid-value,Fictitious second\nVALID-003, ');
  assert.deepEqual(result, { kind: 'invalid', issues: [
    { code: 'INVALID_STUDENT_NUMBER', row: 3 },
    { code: 'INVALID_DISPLAY_NAME', row: 4 },
  ] });
});

test('exact row and UTF-8 byte boundaries do not permit truncated success', () => {
  const lines = Array.from({ length: STUDENT_CSV_PREVIEW_MAX_ROWS },
    (_, index) => 'EX-' + index + ',Fictitious').join('\n');
  const within = body(lines);
  assert.equal(within.kind, 'dry-preview');
  if (within.kind === 'dry-preview') assert.equal(within.rows.length, STUDENT_CSV_PREVIEW_MAX_ROWS);
  assert.deepEqual(body(lines + '\nEX-EXTRA,Fictitious'),
    invalid('TOO_MANY_ROWS', STUDENT_CSV_PREVIEW_MAX_ROWS + 2));

  const base = header + '\nEX-001,Fictitious नमूना';
  const exactlyMax = base + ' '.repeat(STUDENT_CSV_PREVIEW_MAX_BYTES - encode(base).byteLength);
  assert.equal(encode(exactlyMax).byteLength, STUDENT_CSV_PREVIEW_MAX_BYTES);
  assert.deepEqual(preview(exactlyMax), preview(base));
  assert.deepEqual(preview(exactlyMax + ' '), invalid('FILE_TOO_LARGE'));
});
