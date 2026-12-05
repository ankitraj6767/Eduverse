'use client';

import { useCallback, useEffect, useId, useRef, useState, type ChangeEvent } from 'react';
import {
  previewStudentCsv, STUDENT_CSV_PREVIEW_MAX_BYTES, STUDENT_CSV_PREVIEW_MAX_ROWS, type StudentCsvIssue,
} from '../../../lib/student-record-csv-preview.ts';

type Status =
  | { kind: 'reading' | 'unreadable' }
  | { kind: 'valid'; count: number }
  | { kind: 'invalid'; issues: StudentCsvIssue[] };

const messages: Record<Exclude<StudentCsvIssue['code'], 'DUPLICATE_IN_FILE'>, string> = {
  FILE_TOO_LARGE: 'The file is larger than the local preview limit.',
  INVALID_UTF8: 'Save the file as UTF-8 CSV and try again.',
  INVALID_HEADER: 'Use exactly these columns in order: studentNumber,displayName.',
  NO_DATA_ROWS: 'Add at least one data row below the column names.',
  TOO_MANY_ROWS: 'The file contains more than the supported number of data rows.',
  WRONG_COLUMN_COUNT: 'Each row must contain exactly two fields.',
  INVALID_CSV: 'Check the CSV quoting and line endings.',
  CONTROL_CHARACTER: 'Remove control characters such as tabs.',
  MULTILINE_FIELD: 'Keep each field on one line.',
  INVALID_STUDENT_NUMBER: 'Enter a student number of up to 40 characters. Start with a letter or number; use only letters A–Z, numbers, dots, underscores or hyphens.',
  INVALID_DISPLAY_NAME: 'Enter a display name of up to 160 characters.',
};

function describe(issue: StudentCsvIssue): string {
  if (issue.code === 'DUPLICATE_IN_FILE') {
    return 'Row ' + issue.row + ': Repeated student number in this file (first seen on row ' + issue.firstRow + ').';
  }
  return ('row' in issue ? 'Row ' + issue.row + ': ' : '') + messages[issue.code];
}

export function StudentCsvLocalPreview() {
  const section = useId();
  const [attached, setAttached] = useState(false);
  const [open, setOpen] = useState(false);
  useEffect(() => { setAttached(true); }, []);

  return <section aria-label="Student CSV local preview">
    <button className="button secondary" type="button" disabled={!attached} aria-expanded={open}
      aria-controls={open ? section : undefined} onClick={() => setOpen((current) => !current)}>
      {open ? 'Close CSV preview' : 'Preview a student CSV'}
    </button>
    {open && <LocalChooser id={section} />}
  </section>;
}

function LocalChooser({ id }: { id: string }) {
  const [status, setStatus] = useState<Status>();
  const readerRef = useRef<FileReader | null>(null);
  const cancelRead = useCallback(() => {
    const reader = readerRef.current;
    readerRef.current = null;
    if (!reader) return;
    reader.onload = reader.onerror = reader.onabort = null;
    if (reader.readyState === FileReader.LOADING) reader.abort();
  }, []);

  useEffect(() => {
    const discard = () => { cancelRead(); setStatus(undefined); };
    const restored = (event: PageTransitionEvent) => { if (event.persisted) discard(); };
    window.addEventListener('pagehide', discard);
    window.addEventListener('pageshow', restored);
    return () => {
      cancelRead();
      window.removeEventListener('pagehide', discard);
      window.removeEventListener('pageshow', restored);
    };
  }, [cancelRead]);

  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    // No native filename remains visible or attached to a later interaction.
    event.currentTarget.value = '';
    cancelRead();
    setStatus(undefined);
    if (!file) return;
    if (file.size > STUDENT_CSV_PREVIEW_MAX_BYTES) {
      setStatus({ kind: 'invalid', issues: [{ code: 'FILE_TOO_LARGE' }] });
      return;
    }

    setStatus({ kind: 'reading' });
    try {
      const reader = new FileReader();
      readerRef.current = reader;
      const unreadable = () => {
        if (readerRef.current !== reader) return;
        cancelRead();
        setStatus({ kind: 'unreadable' });
      };
      reader.onerror = reader.onabort = unreadable;
      reader.onload = () => {
        if (readerRef.current !== reader) return;
        const result = reader.result;
        cancelRead();
        if (!(result instanceof ArrayBuffer)) {
          setStatus({ kind: 'unreadable' });
          return;
        }
        try {
          const preview = previewStudentCsv(new Uint8Array(result));
          if (preview.kind === 'invalid') setStatus(preview);
          else setStatus({ kind: 'valid', count: preview.rows.length });
        } catch {
          setStatus({ kind: 'unreadable' });
        }
      };
      reader.readAsArrayBuffer(file);
    } catch {
      cancelRead();
      setStatus({ kind: 'unreadable' });
    }
  }

  return <div id={id}>
    <p className="hint" id={id + '-help'}>This checks file format on this device only. Nothing is uploaded, saved, added to the directory or checked against school records.
      Choose a UTF-8 CSV with at most {STUDENT_CSV_PREVIEW_MAX_ROWS} data rows and {STUDENT_CSV_PREVIEW_MAX_BYTES / 1024} KiB.</p>
    <label htmlFor={id + '-file'}>Choose student CSV</label>
    <input id={id + '-file'} type="file" accept=".csv,text/csv" aria-describedby={id + '-help'}
      onChange={picked} />
    <p role="status">
      {status?.kind === 'reading' && 'Checking the CSV on this device…'}
      {status?.kind === 'unreadable' && 'Could not read this file. Choose it again to retry.'}
      {status?.kind === 'valid' && (status.count === 1 ? '1 data row passes' : status.count + ' data rows pass')
        + ' the local format check. No student records were created.'}
      {status?.kind === 'invalid' && 'CSV format check did not pass. Review the issues below.'}
    </p>
    {status?.kind === 'invalid' && <ul aria-label="CSV format issues">
      {status.issues.map((issue) => <li key={issue.code + ('row' in issue ? ':' + issue.row : '')}>
        {describe(issue)}
      </li>)}
    </ul>}
  </div>;
}
