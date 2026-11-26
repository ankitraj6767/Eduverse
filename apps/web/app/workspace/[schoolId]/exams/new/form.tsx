'use client';

import Link from 'next/link';
import { useActionState, useState, useSyncExternalStore } from 'react';
import type { z } from 'zod';
import type { academicClassSchema } from '../../../../../lib/contracts';
import type { subjectSchema, termSchema } from '../../../../../lib/curriculum-contracts';
import { addExamDraft, type ExamActionState } from '../actions';
import styles from '../exam.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function NewExamForm({ schoolId, yearId, classes, terms, subjects }: {
  schoolId: string; yearId: string;
  classes: z.output<typeof academicClassSchema>[]; terms: z.output<typeof termSchema>[]; subjects: z.output<typeof subjectSchema>[];
}) {
  const ready = useSyncExternalStore(subscribe, client, server);
  const [termId, selectTerm] = useState('');
  const [state, dispatch, pending] = useActionState<ExamActionState, FormData>(
    (_prior, form) => addExamDraft(schoolId, form), { kind: 'idle' },
  );
  const term = terms.find(({ id }) => id === termId);
  const blocked = !ready || pending;
  if (state.kind === 'success') return <div className={styles.form}>
    <p role="status" className="success">{state.message}</p>
    <div className={styles.actions}><Link className="button" href={'/workspace/' + schoolId + '/exams'}>Review exam drafts</Link></div>
  </div>;
  return <form action={dispatch} className={styles.form} aria-label="Schedule exam draft" onReset={(event) => event.preventDefault()}>
    <input type="hidden" name="yearId" value={yearId} />
    <div className={styles.fields}>
      <label>Class<select name="classId" required defaultValue="" disabled={blocked}>
        <option value="">Choose class</option>{classes.map((row) => <option key={row.id} value={row.id}>{row.label} · Section {row.section}</option>)}
      </select></label>
      <label>Term<select name="termId" required value={termId} onChange={(event) => selectTerm(event.target.value)} disabled={blocked}>
        <option value="">Choose term</option>{terms.map((row) => <option key={row.id} value={row.id}>{row.label} ({row.startsOn} to {row.endsOn})</option>)}
      </select></label>
      <label>Subject<select name="subjectId" required defaultValue="" disabled={blocked}>
        <option value="">Choose subject</option>{subjects.map((row) => <option key={row.id} value={row.id}>{row.code} · {row.label}</option>)}
      </select></label>
      <label>Exam title<input name="title" required maxLength={140} disabled={blocked} /></label>
      <label>Exam date<input name="examOn" type="date" required min={term?.startsOn} max={term?.endsOn} disabled={blocked || !term}
        aria-describedby="exam-date-hint" /></label>
      <label>Room (optional)<input name="room" maxLength={100} disabled={blocked} /></label>
      <label>Local start time<input name="startsAt" type="time" step={60} required disabled={blocked} /></label>
      <label>Local end time<input name="endsAt" type="time" step={60} required disabled={blocked} /></label>
    </div>
    <p className="hint" id="exam-date-hint">{term ? 'Select a date from ' + term.startsOn + ' to ' + term.endsOn + '.' :
      'Select a term to set an exam date.'}</p>
    <div className={styles.actions}><button className="button" type="submit" disabled={blocked || !term}>
      {pending ? 'Saving…' : 'Save exam draft'}</button></div>
    {state.message && <p role="alert" className="alert">{state.message}</p>}
  </form>;
}
