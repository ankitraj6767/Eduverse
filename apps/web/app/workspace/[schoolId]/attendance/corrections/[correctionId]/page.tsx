import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ZodError } from 'zod';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import {
  attendanceCorrectionCapabilities, CorrectionReadResponseError, exactAttendanceCorrection, exactOfficialCorrectionMark,
} from '../../../../../../lib/attendance-correction-api';
import {
  CORRECTIONS_DECIDE, CORRECTIONS_REQUEST, correctionAppliedMark, correctionReceiptPath, correctionReceiptQuery, correctionsUrl,
} from '../../../../../../lib/attendance-correction-contracts';
import { ATTENDANCE_READ, attendanceStatusLabels } from '../../../../../../lib/attendance-contracts';
import { HomeworkFrame } from '../../../homework/frame';

export const metadata: Metadata = { title: 'Saved attendance correction', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';
const states = { PENDING: 'Awaiting independent review', APPROVED: 'Approved', REJECTED: 'Rejected' };

function temporary(cause: unknown) {
  return (cause instanceof ApiError && cause.status >= 500 && cause.status <= 599)
    || (cause instanceof DOMException && cause.name === 'TimeoutError');
}

export default async function SavedAttendanceCorrection({ params, searchParams }: {
  params: Promise<{ schoolId: string; correctionId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, correctionId: rawId } = await params;
  const { school, token } = await signedSchool(schoolId);
  const request = school.permissions.includes(CORRECTIONS_REQUEST);
  const decide = school.permissions.includes(CORRECTIONS_DECIDE);
  if (!request && !decide) notFound();
  const id = schoolIdSchema.safeParse(rawId);
  const query = correctionReceiptQuery.safeParse(await searchParams);
  if (!id.success || !query.success) notFound();
  const { year, class: classId, date, after } = query.data;
  const scope = { schoolId: school.id, yearId: year, classId, date };
  const back = correctionsUrl(scope, { after });
  const again = correctionReceiptPath(scope, id.data, after);
  const selected = await academicView((async () => {
    const rights = await attendanceCorrectionCapabilities(token, scope);
    if (!(request && rights.canRequest) && !(decide && rights.canDecide)) notFound();
    const row = await exactAttendanceCorrection(token, scope, id.data);
    return { rights, row };
  })().catch((cause: unknown) => {
    if (cause instanceof ApiError && cause.status === 400) notFound();
    if (temporary(cause) || cause instanceof SyntaxError || cause instanceof ZodError || cause instanceof CorrectionReadResponseError) return null;
    throw cause;
  }));
  if (selected && !selected.row) notFound();
  const receipt = selected?.row;
  const mayCheckOfficial = receipt?.state === 'APPROVED' && school.permissions.includes(ATTENDANCE_READ);
  const mark = mayCheckOfficial && receipt ? await academicView(exactOfficialCorrectionMark(token, scope, receipt.studentId)
    .catch((cause: unknown) => {
      if (cause instanceof ApiError && cause.status === 401) throw cause;
      // This is a separate optional read. Its refusal or incomplete response is
      // never evidence about the current mark and does not widen correction scope.
      return null;
    })) : null;
  const evidence = receipt ? correctionAppliedMark(receipt, mark) : 'unverified';
  const rights = selected?.rights;
  const caption = rights ? [rights.yearLabel, rights.classLabel, 'Section ' + rights.section, date].join(' · ') : school.displayName;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Saved attendance correction" caption={caption}>
    <p><a className="button secondary" href={back}>Back to class correction requests</a></p>
    {!receipt ? <section className="panel" aria-labelledby="correction-unverified">
      <h2 id="correction-unverified">Saved correction unavailable</h2>
      <p role="status">We couldn’t verify this saved correction. Nothing was resent.</p>
      <p><a className="button secondary" href={again}>Check this correction again</a></p>
    </section> : <section className="panel" aria-labelledby="correction-status">
      <h2 id="correction-status">{receipt.studentName}</h2>
      <p>This is the saved request for <time dateTime={date}>{date}</time>. It does not identify who acted on it.</p>
      <dl>
        <dt>Correction state</dt><dd>{states[receipt.state]}</dd>
        <dt>Original mark</dt><dd>{attendanceStatusLabels[receipt.originalStatus]} · Revision {receipt.originalRevision}</dd>
        <dt>Requested mark</dt><dd>{attendanceStatusLabels[receipt.requestedStatus]}</dd>
        <dt>Request reason</dt><dd>{receipt.reason}</dd>
        {receipt.decisionReason && <><dt>Decision reason</dt><dd>{receipt.decisionReason}</dd></>}
      </dl>
      {receipt.state === 'PENDING' && <p>The request does not change the official attendance mark until approved.</p>}
      {receipt.state === 'REJECTED' && <p>This correction did not change the official attendance mark.</p>}
      {receipt.state === 'APPROVED' && <section aria-labelledby="official-mark">
        <h3 id="official-mark">Current official mark</h3>
        {evidence === 'matches' ? <p>The current official mark matches this approval: {attendanceStatusLabels[receipt.requestedStatus]}.</p> :
          evidence === 'later' ? <p>A later official mark revision was recorded after this correction.</p> :
            <p>The correction is approved. We couldn’t verify the current official mark.</p>}
      </section>}
      <p><a className="text-link" href={again}>Check saved correction again</a></p>
    </section>}
  </HomeworkFrame>;
}
