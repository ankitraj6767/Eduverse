import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../lib/api';
import { attendanceStatusLabels } from '../../../../../../lib/attendance-contracts';
import { exactOwnAttendancePoint } from '../../../../../../lib/family-attendance-api';
import { familyAttendanceUrl } from '../../../../../../lib/family-attendance-contracts';
import { ownAttendancePoint } from '../../../../../../lib/own-attendance-point';
import { ownStudent } from '../../../../../../lib/student-homework-api';
import { HomeworkFrame } from '../../../homework/frame';
import { RevalidatePrivatePage } from '../../../my-report-cards/print-controls';

export const metadata: Metadata = {
  title: 'Recorded attendance mark', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function OwnAttendanceMark({ params }: {
  params: Promise<{ schoolId: string; date: string; year: string }>;
}) {
  const { schoolId, date, year } = await params;
  if (!ownAttendancePoint(date, year)) notFound();
  const { school, token } = await signedSchool(schoolId);
  await academicView(ownStudent(token, school.id));
  const mark = await academicView(exactOwnAttendancePoint(token, school.id, date, year).catch((cause: unknown) => {
    if (cause instanceof ApiError && (cause.status === 401 || cause.status === 403 || cause.status === 404)) throw cause;
    return undefined;
  }));
  if (mark === null) notFound();

  const attendance = familyAttendanceUrl(school.id);
  const retry = attendance + '/' + date + '/' + year;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Recorded attendance mark" caption="Private school portal">
    <RevalidatePrivatePage />
    <p><a href={familyAttendanceUrl(school.id, { mode: 'student' }, { from: date, to: date })}>Back to my attendance for this date</a></p>
    {mark === undefined ? <section className="panel" aria-labelledby="recorded-point-unavailable">
      <h2 id="recorded-point-unavailable">Attendance mark unavailable</h2>
      <p role="status">The current attendance mark could not be verified. No mark is shown.</p>
      <a className="button secondary" href={retry}>Check again</a>
    </section> : <section className="panel" aria-labelledby="recorded-point-status">
      <h2 id="recorded-point-status">Your current recorded mark</h2>
      <dl>
        <div><dt>School-local date</dt><dd><time dateTime={mark.date}>{mark.date}</time></dd></div>
        <div><dt>Attendance</dt><dd>{attendanceStatusLabels[mark.status]}</dd></div>
        <div><dt>Class</dt><dd>{mark.classLabel} · Section {mark.section}</dd></div>
        <div><dt>Academic year</dt><dd>{mark.yearLabel}</dd></div>
      </dl>
      <p>This is the current recorded mark only. It does not show whether a correction was approved or whether a report has changed.</p>
      <a className="button secondary" href={retry}>Check current mark again</a>
    </section>}
  </HomeworkFrame>;
}
