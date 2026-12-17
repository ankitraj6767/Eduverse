import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { z } from 'zod';
import { academicView, signedSchool } from '../../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../../lib/api';
import { attendanceStatusLabels } from '../../../../../../../../lib/attendance-contracts';
import { exactLinkedChildAttendancePoint } from '../../../../../../../../lib/family-attendance-api';
import { familyAttendanceUrl, linkedAttendancePointQuery, linkedAttendancePointUrl } from '../../../../../../../../lib/family-attendance-contracts';
import { linkedChildren } from '../../../../../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../../../../../lib/guardian-contracts';
import { ownAttendancePoint } from '../../../../../../../../lib/own-attendance-point';
import { HomeworkFrame } from '../../../../../homework/frame';
import { RetainedAttendanceGuard } from '../../../../history-guard';

export const metadata: Metadata = {
  title: 'Linked child attendance mark', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

function currentRead<T>(result: Promise<T>) {
  return academicView(result.catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return undefined;
  }));
}

function exactChild(links:Awaited<ReturnType<typeof linkedChildren>>|undefined,child:string) {
  const selected = links?.slice(0, CHILD_PAGE_SIZE).find((link) => link.studentId === child);
  if (links && (!selected || links.filter((link) => link.studentId === child).length !== 1)) notFound();
  return selected;
}

export default async function LinkedChildAttendanceMark({ params, searchParams }: {
  params: Promise<{ schoolId: string; child: string; date: string; year: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId, child, date, year } = await params;
  const input = linkedAttendancePointQuery.safeParse(await searchParams);
  if (!z.uuid().safeParse(child).success || !ownAttendancePoint(date, year) || !input.success) notFound();
  const { childAfter } = input.data;
  const { school, token } = await signedSchool(schoolId);
  const readChildPage = () => currentRead(linkedChildren(token, school.id, childAfter, CHILD_PAGE_SIZE + 1, { requireCompleteResponse: true }));
  const selected = exactChild(await readChildPage(), child);
  const mark = selected ? await currentRead(exactLinkedChildAttendancePoint(token, school.id, child, date, year)) : undefined;
  if (mark === null) notFound();
  // Do not join a successful mark response to the earlier child link after an independent read.
  const confirmed = mark ? exactChild(await readChildPage(), child) : undefined;

  const back = familyAttendanceUrl(school.id, { mode: 'children', child, childAfter }, { from: date, to: date });
  const retry = linkedAttendancePointUrl(school.id, child, date, year, childAfter);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Linked child attendance mark" caption="Private school portal"
    beforeMain={<RetainedAttendanceGuard />}>
    <p><a href={back}>Back to linked-child attendance for this date</a></p>
    {mark === undefined || !confirmed ? <section className="panel" aria-labelledby="linked-mark-unavailable">
      <h2 id="linked-mark-unavailable">Attendance mark unavailable</h2>
      <p role="status">The current attendance mark could not be verified. No mark is shown.</p>
      <a className="button secondary" href={retry}>Retry this exact mark</a>
    </section> : <section className="panel" aria-labelledby="linked-mark-status">
      <h2 id="linked-mark-status">Current recorded mark</h2>
      <dl>
        <div><dt>Linked child</dt><dd>{confirmed.displayName}</dd></div>
        <div><dt>School-local date</dt><dd><time dateTime={mark.date}>{mark.date}</time></dd></div>
        <div><dt>Attendance</dt><dd>{attendanceStatusLabels[mark.status]}</dd></div>
        <div><dt>Class</dt><dd>{mark.classLabel} · Section {mark.section}</dd></div>
        <div><dt>Academic year</dt><dd>{mark.yearLabel}</dd></div>
      </dl>
      <p>You can check this mark again after a school update. This only shows the current recorded mark, not an absence reason, a correction decision, or a change to a report.</p>
      <a className="button secondary" href={retry}>Check current mark again</a>
    </section>}
  </HomeworkFrame>;
}
