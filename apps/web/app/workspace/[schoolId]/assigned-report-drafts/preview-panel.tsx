'use client';

import { useLayoutEffect, useRef, useState } from 'react';
import {
  projectedAssignedDraft, readAssignedReportJson, type AssignedDraftContent,
} from '../../../../lib/assigned-report-draft-wire';

type Result = 'ready'|'loading'|'unavailable'|'stale'|'denied'|AssignedDraftContent;

export function AssignedDraftPreviewPanel({href, ticket, statusHref}:{href:string;ticket:string;statusHref:string}) {
  const view = useRef<HTMLDivElement>(null);
  const pending = useRef<AbortController|null>(null);
  const retired = useRef(false);
  const [result, setResult] = useState<Result>('ready');

  useLayoutEffect(() => {
    const hide = () => {
      retired.current = true;
      pending.current?.abort();
      pending.current = null;
      if (view.current) {
        view.current.inert = true;
        view.current.style.setProperty('display','none','important');
      }
      setResult('ready');
    };
    addEventListener('pagehide',hide);
    const hidden = () => { if (document.visibilityState === 'hidden') hide(); };
    const visible = () => {
      if (document.visibilityState === 'visible' && retired.current && view.current?.isConnected) {
        // A paused visit never reinstates its result or sealed selection.
        window.location.reload();
      }
    };
    document.addEventListener('visibilitychange',hidden);
    document.addEventListener('visibilitychange',visible);
    return () => {
      pending.current?.abort();
      pending.current = null;
      removeEventListener('pagehide',hide);
      document.removeEventListener('visibilitychange',hidden);
      document.removeEventListener('visibilitychange',visible);
    };
  },[]);

  async function read() {
    if (retired.current || pending.current || document.visibilityState !== 'visible' ||
        (result !== 'ready' && result !== 'unavailable')) return;
    const request = new AbortController();
    pending.current = request;
    setResult('loading');
    try {
      const response = await fetch(href,{cache:'no-store',redirect:'error',
        headers:{'X-Eduverse-Assigned-Draft':ticket},signal:AbortSignal.any([request.signal,AbortSignal.timeout(25_000)])});
      if (pending.current !== request || retired.current) return;
      if ([401,403,404,409].includes(response.status)) {
        void response.body?.cancel().catch(() => {});
        setResult(response.status === 409 ? 'stale' : 'denied');
        return;
      }
      const preview = projectedAssignedDraft(await readAssignedReportJson(response,264*1024));
      if (pending.current === request && !retired.current) setResult(preview ?? 'unavailable');
    } catch {
      if (pending.current === request && !retired.current) setResult('unavailable');
    } finally {
      if (pending.current === request) pending.current = null;
    }
  }

  return <div ref={view}>
    <button type="button" aria-disabled={result !== 'ready' && result !== 'unavailable'} onClick={() => void read()}>
      {result === 'unavailable' ? 'Retry this same draft' : 'Preview this saved draft'}
    </button>
    <p role="status">{result === 'loading' ? 'Checking this saved draft…' :
      result === 'unavailable' ? 'The saved draft could not be verified. No draft is shown.' :
      result === 'denied' ? 'This saved draft is no longer available in this view.' :
      result === 'stale' ? 'This selection changed. No draft is shown.' :
      typeof result === 'object' ? 'Saved draft preview shown below.' : ''}</p>
    {result === 'stale' && <p><a href={statusHref}>Check this report’s saved status again</a></p>}
    {typeof result === 'object' && <section aria-label="Captured saved draft preview">
      <h2>{result.templateLabel}</h2>
      <p>Captured draft only. This is not a released report or a check of current source records.</p>
      {result.sections.map(({kind,heading}) => <section key={kind} aria-label={heading}>
        <h3>{heading}</h3>
        {kind === 'EXAM_RESULTS' && (result.exams.length ? <ul>{result.exams.map((exam,index) =>
          <li key={index}>{exam.examTitle} · {exam.subjectLabel} · {exam.status === 'SCORED' ?
            [exam.points + ' / ' + exam.maximumPoints,exam.gradeLabel].filter(Boolean).join(' · ') : exam.status === 'ABSENT' ? 'Absent' : 'Exempt'}</li>)}</ul> :
          <p>No exam rows are captured in this draft.</p>)}
        {kind === 'ATTENDANCE_SUMMARY' && (result.attendance.length ? <ul>{result.attendance.map((row) =>
          <li key={row.status}>{row.status}: {row.recordedDays} recorded {row.recordedDays === 1 ? 'day' : 'days'}</li>)}</ul> :
          <p>No attendance rows are captured in this draft.</p>)}
        {kind === 'TEACHER_REMARKS' && <p style={{whiteSpace:'pre-wrap'}}>{result.teacherRemarks ?? 'No remarks are captured in this draft.'}</p>}
        {kind === 'PRINCIPAL_REMARKS' && <p style={{whiteSpace:'pre-wrap'}}>{result.principalRemarks ?? 'No remarks are captured in this draft.'}</p>}
      </section>)}
    </section>}
  </div>;
}
