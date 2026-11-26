import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../lib/academic-view';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { studentAccount } from '../../../../../../lib/student-account-api';
import { STUDENT_ACCOUNT_MANAGE } from '../../../../../../lib/student-account-contracts';
import { studentRecord } from '../../../../../../lib/student-record-api';
import { STUDENT_READ } from '../../../../../../lib/student-record-contracts';
import { HomeworkFrame } from '../../../homework/frame';
import { RevokeStudentAccountForm, StudentAccountInviteForm } from './forms';

export const metadata: Metadata = { title: 'Student account access', robots: { index: false, follow: false } };

export default async function StudentAccountPage({ params }: { params: Promise<{ schoolId: string; studentId: string }> }) {
  const raw = await params;
  const student = schoolIdSchema.safeParse(raw.studentId);
  if (!student.success) notFound();
  const { school, token } = await signedSchool(raw.schoolId);
  if (![STUDENT_READ, STUDENT_ACCOUNT_MANAGE].every((key) => school.permissions.includes(key))) notFound();
  const [record, link] = await Promise.all([
    academicView(studentRecord(token, school.id, student.data)),
    academicView(studentAccount(token, school.id, student.data)),
  ]);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Student account access" title={record.displayName}>
    <p><Link className="text-link" href={'/workspace/' + school.id + '/students/' + record.id}>Back to student record</Link></p>
    <div className="academic-layout">
      <section className="panel" aria-labelledby="student-account-status">
        <h2 id="student-account-status">Account status</h2>
        <p>{link?.active ? 'A verified student account is linked.' : link ? 'Student workspace access was removed.' : 'No verified student account is linked.'}</p>
        {link?.active && <RevokeStudentAccountForm schoolId={school.id} studentId={student.data} />}
      </section>
      <StudentAccountInviteForm schoolId={school.id} studentId={student.data} />
    </div>
  </HomeworkFrame>;
}
