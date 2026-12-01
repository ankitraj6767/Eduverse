import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError } from '../../../../../lib/api';
import { attendanceBatchContext, attendanceBatchQuery } from '../../../../../lib/attendance-batch-contracts';
import { loadBatchPage, proveAttendanceBatch } from '../../../../../lib/attendance-batch-api';
import { sessionToken } from '../../../../../lib/auth';
import { requireReviewedAttendance } from '../../../../../lib/reviewed-attendance-api';
import { reviewedAttendanceUrl } from '../../../../../lib/reviewed-attendance-contracts';
import { EduverseMark } from '../../../../mark';
import { BatchEditor } from './editor';

export const metadata: Metadata = { title: 'Batch attendance', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

async function checked<T>(request: Promise<T>) {
  try { return await request; }
  catch (cause) {
    if (cause instanceof ApiError && cause.status === 401) redirect('/workspace');
    if (cause instanceof ApiError && [400, 403, 404].includes(cause.status)) notFound();
    throw cause;
  }
}

export default async function BatchAttendancePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = attendanceBatchQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { year, class: classId, date, after, view } = query.data;
  const scope = attendanceBatchContext.safeParse({ ...(await params), yearId: year, classId, date, after: after ?? '', view });
  if (!scope.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const { schoolName, classLabel, section, yearLabel, canRequestCorrection } = await checked(proveAttendanceBatch(token, scope.data));
  const snapshot = await checked(loadBatchPage(token, scope.data));
  const receiptsEnabled = await requireReviewedAttendance(token, scope.data).then(() => true, () => false);
  const root = '/workspace/' + scope.data.schoolId;
  const back = root + (view === 'assigned' ? '/my-classes' : '/attendance') + '?' + new URLSearchParams({
    year, class: classId, date, ...(view === 'assigned' && after ? { after } : {}),
  });

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={root}>{schoolName}</Link>
        <span aria-hidden="true">/</span><a href={back}>Class attendance</a></nav>
      <p className="eyebrow">{yearLabel} · {classLabel} · Section {section}</p>
      <h1>Batch attendance</h1>
      <p>Attendance date: <time dateTime={date}>{date}</time> (school local).</p>
      {receiptsEnabled && <p><a className="button secondary" href={reviewedAttendanceUrl(scope.data)}>Receipt-enabled batch attendance</a></p>}
      <BatchEditor context={scope.data} initial={snapshot} canRequestCorrection={canRequestCorrection} />
    </main>
  </div>;
}
