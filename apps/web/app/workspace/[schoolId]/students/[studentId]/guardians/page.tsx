import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../../../lib/api';
import { sessionToken } from '../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { studentGuardians } from '../../../../../../lib/guardian-api';
import { GUARDIAN_MANAGE, GUARDIAN_PAGE_SIZE, guardianSubjectSchema } from '../../../../../../lib/guardian-contracts';
import { studentRecord } from '../../../../../../lib/student-record-api';
import { STUDENT_READ } from '../../../../../../lib/student-record-contracts';
import { EduverseMark } from '../../../../../mark';
import { GuardianInviteForm, GuardianRevokeForm } from './forms';

export const metadata: Metadata = { title: 'Guardian access', robots: { index: false, follow: false } };

export default async function GuardianAccess({ params, searchParams }: {
  params: Promise<{ schoolId: string; studentId: string }>; searchParams: Promise<{ after?: string }>;
}) {
  const path = await params;
  const school = schoolIdSchema.safeParse(path.schoolId);
  const student = schoolIdSchema.safeParse(path.studentId);
  const { after } = await searchParams;
  if (!school.success || !student.success || (after !== undefined && !guardianSubjectSchema.safeParse(after).success)) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const { record, links } = await (async () => {
    try {
      const membership = (await memberships(token)).find(({ id }) => id === school.data);
      if (!membership || ![STUDENT_READ, GUARDIAN_MANAGE].every((permission) => membership.permissions.includes(permission))) notFound();
      const [record, links] = await Promise.all([
        studentRecord(token, school.data, student.data), studentGuardians(token, school.data, student.data, after),
      ]);
      return { record, links };
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      throw error;
    }
  })();
  const studentPath = '/workspace/' + school.data + '/students/' + student.data;
  const base = studentPath + '/guardians';
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={'/workspace/' + school.data}>Student directory</Link>
        <span aria-hidden="true">/</span><Link href={studentPath}>Student record</Link></nav>
      <p className="eyebrow">{record.displayName}</p><h1>Guardian access</h1>
      <div className="academic-layout">
        <section className="panel" aria-labelledby="active-guardian-heading">
          <h2 id="active-guardian-heading">Linked guardian accounts</h2>
          <p className="hint">These are verified app access links, not a record of legal custody.</p>
          {links.length ? <ul className="academic-list">{links.slice(0, GUARDIAN_PAGE_SIZE).map((link) =>
            <li key={link.subject}><div><strong>{link.subject}</strong>
              <p className="hint">Verified <time dateTime={link.verifiedAt}>{link.verifiedAt.slice(0, 10)}</time></p>
              <GuardianRevokeForm schoolId={school.data} studentId={student.data} subject={link.subject} /></div></li>)}</ul> :
            <p className="hint">No active guardian accounts are listed on this page.</p>}
          {(after || links.length > GUARDIAN_PAGE_SIZE) && <nav className="workspace-tools academic-pages" aria-label="Guardian account pages">
            {after && <Link className="button secondary" href={base}>First page</Link>}
            {links.length > GUARDIAN_PAGE_SIZE && <Link className="button secondary" href={base + '?' + new URLSearchParams({ after: links[GUARDIAN_PAGE_SIZE - 1].subject })}>Next page</Link>}
          </nav>}
        </section>
        <GuardianInviteForm schoolId={school.data} studentId={student.data} />
      </div>
    </main>
  </div>;
}
