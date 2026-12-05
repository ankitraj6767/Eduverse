import { createStudentSchema } from './contracts.ts';

export const STUDENT_CSV_PREVIEW_MAX_BYTES = 64 * 1024;
export const STUDENT_CSV_PREVIEW_MAX_ROWS = 250;

type FileIssue = { code: 'FILE_TOO_LARGE' | 'INVALID_UTF8' };
type RecordIssue = {
  code: 'INVALID_HEADER' | 'NO_DATA_ROWS' | 'TOO_MANY_ROWS' | 'WRONG_COLUMN_COUNT'
    | 'INVALID_CSV' | 'CONTROL_CHARACTER' | 'MULTILINE_FIELD'
    | 'INVALID_STUDENT_NUMBER' | 'INVALID_DISPLAY_NAME';
  row: number;
};
type DuplicateIssue = { code: 'DUPLICATE_IN_FILE'; row: number; firstRow: number };
export type StudentCsvIssue = FileIssue | RecordIssue | DuplicateIssue;

type StudentCsvRow = { row: number; studentNumber: string; displayName: string };
export type StudentCsvPreview =
  | { kind: 'invalid'; issues: StudentCsvIssue[] }
  | { kind: 'dry-preview'; rows: StudentCsvRow[] };

const invalid = (...issues: StudentCsvIssue[]): StudentCsvPreview => ({ kind: 'invalid', issues });
const expectedHeader = ['studentNumber', 'displayName'] as const;

type CsvSyntaxIssue = Extract<RecordIssue['code'],
  'WRONG_COLUMN_COUNT' | 'INVALID_CSV' | 'CONTROL_CHARACTER' | 'MULTILINE_FIELD'>;
type CsvRecord =
  | { cells: string[]; next: number }
  | { code: CsvSyntaxIssue };

function readRecord(source: string, start: number): CsvRecord {
  let i = start;
  let state: 'start' | 'plain' | 'quoted' | 'closed' = 'start';
  let cell = '';
  const cells: string[] = [];
  while (i < source.length) {
    const ch = source[i];
    if (ch === '\r' || ch === '\n') {
      if (state === 'quoted') return { code: 'MULTILINE_FIELD' };
      if (ch === '\r' && source[i + 1] !== '\n') return { code: 'INVALID_CSV' };
      return { cells: [...cells, cell], next: i + (ch === '\r' ? 2 : 1) };
    }
    const unit = source.charCodeAt(i);
    if (unit < 0x20 || (unit >= 0x7f && unit <= 0x9f)) return { code: 'CONTROL_CHARACTER' };
    if (state === 'quoted') {
      if (ch !== '"') cell += ch;
      else if (source[i + 1] === '"') { cell += '"'; i++; }
      else state = 'closed';
    } else if (ch === ',') {
      if (cells.length === 1) return { code: 'WRONG_COLUMN_COUNT' };
      cells.push(cell);
      cell = '';
      state = 'start';
    } else if (ch === '"' && state === 'start') {
      state = 'quoted';
    } else {
      if (state === 'closed' || ch === '"') return { code: 'INVALID_CSV' };
      cell += ch;
      state = 'plain';
    }
    i++;
  }
  if (state === 'quoted') return { code: 'INVALID_CSV' };
  return { cells: [...cells, cell], next: i };
}

// A dry shape check only. Neither row count nor a successful preview establishes
// permission, approval, or identifier availability. Cells are once-decoded
// plain text; never render them as HTML or use them as spreadsheet formulas.
export function previewStudentCsv(bytes: Uint8Array): StudentCsvPreview {
  if (bytes.byteLength > STUDENT_CSV_PREVIEW_MAX_BYTES) return invalid({ code: 'FILE_TOO_LARGE' });
  let source: string;
  try {
    // The default BOM handling consumes a single leading UTF-8 BOM.
    source = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    return invalid({ code: 'INVALID_UTF8' });
  }
  const header = readRecord(source, 0);
  if ('code' in header) {
    const code = header.code === 'WRONG_COLUMN_COUNT' ? 'INVALID_HEADER' : header.code;
    return invalid({ code, row: 1 });
  }
  if (header.cells.length !== expectedHeader.length
    || expectedHeader.some((column, i) => header.cells[i] !== column)) {
    return invalid({ code: 'INVALID_HEADER', row: 1 });
  }
  if (header.next === source.length) return invalid({ code: 'NO_DATA_ROWS', row: 2 });

  const firstByNumber = new Map<string, number>();
  const rows: StudentCsvRow[] = [];
  const issues: StudentCsvIssue[] = [];
  let offset = header.next;
  let row = 2;
  while (offset < source.length) {
    if (row > STUDENT_CSV_PREVIEW_MAX_ROWS + 1) return invalid({ code: 'TOO_MANY_ROWS', row });
    const record = readRecord(source, offset);
    if ('code' in record) return invalid({ code: record.code, row });
    if (record.cells.length !== 2) return invalid({ code: 'WRONG_COLUMN_COUNT', row });

    const [numberCell, nameCell] = record.cells;
    const number = createStudentSchema.shape.studentNumber.safeParse(numberCell);
    const name = createStudentSchema.shape.displayName.safeParse(nameCell);
    let duplicate = false;
    if (!number.success) issues.push({ code: 'INVALID_STUDENT_NUMBER', row });
    else {
      // Compare only exact normalized number strings within this file.
      const firstRow = firstByNumber.get(number.data);
      if (firstRow === undefined) firstByNumber.set(number.data, row);
      else {
        duplicate = true;
        issues.push({ code: 'DUPLICATE_IN_FILE', row, firstRow });
      }
    }
    if (!name.success) issues.push({ code: 'INVALID_DISPLAY_NAME', row });
    if (number.success && name.success && !duplicate) {
      rows.push({ row, studentNumber: number.data, displayName: name.data });
    }
    offset = record.next;
    row++;
  }
  return issues.length === 0 ? { kind: 'dry-preview', rows } : invalid(...issues);
}
