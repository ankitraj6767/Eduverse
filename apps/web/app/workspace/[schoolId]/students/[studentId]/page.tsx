import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../../lib/api';
import { key, sessionToken } from '../../../../../lib/auth';
import { academicPlacementPath, admissionPlacementReturnPath, canOpenAcademicPlacement, openAcademicPlacement, sealAcademicPlacement } from '../../../../../lib/academic-placement-entry';
import { cursorSchema, schoolIdSchema } from '../../../../../lib/contracts';
import { GUARDIAN_MANAGE } from '../../../../../lib/guardian-contracts';
import { getGraduationCapabilities } from '../../../../../lib/graduation-api';
import { GRADUATION_GRANTS, graduationGrants, graduationPath } from '../../../../../lib/graduation-contracts';
import { STUDENT_ACCOUNT_MANAGE } from '../../../../../lib/student-account-contracts';
import { staffAssignmentCapability } from '../../../../../lib/transport-assignment-api';
import { staffAssignmentPath, TRANSPORT_ASSIGNMENT_MANAGE } from '../../../../../lib/transport-assignment-contracts';
import { staffHostelAllocationCapability } from '../../../../../lib/hostel-allocation-staff-api';
import { HOSTEL_ALLOCATE, staffHostelAllocationPath } from '../../../../../lib/hostel-allocation-staff-contracts';
import { staffCertificateCapability } from '../../../../../lib/staff-certificate-api';
import { CERT_GRANTS, certificateGrants, certificatePath } from '../../../../../lib/staff-certificate-contracts';
import { getStaffRecognitionCapability } from '../../../../../lib/staff-recognition-api';
import { RECOGNITION_GRANTS, recognitionGrants, staffRecognitionPath } from '../../../../../lib/staff-recognition-contracts';
import { canReadRecordedPlacementHistory, recordedPlacementHistoryPath } from '../../../../../lib/recorded-placement-history';
import { studentRecord } from '../../../../../lib/student-record-api';
import {withdrawalAvailable} from '../../../../../lib/withdrawal-lifecycle-api';
import {hasWithdrawalGrant,wholeSchoolWithdrawal,withdrawalPath} from '../../../../../lib/withdrawal-lifecycle-contracts';
import { STUDENT_READ, STUDENT_UPDATE } from '../../../../../lib/student-record-contracts';
import { EduverseMark } from '../../../../mark';
import { StudentNameForm } from './form';

export const metadata: Metadata = { title: 'Student record', robots: { index: false, follow: false } };

export default async function StudentProfile({ params, searchParams }: {
  params: Promise<{ schoolId: string; studentId: string }>;
  searchParams: Promise<{ from?: string; placement?: string | string[] }>;
}) {
  const path = await params;
  const schoolId = schoolIdSchema.safeParse(path.schoolId);
  const studentId = schoolIdSchema.safeParse(path.studentId);
  const query = await searchParams;
  const from = cursorSchema.safeParse(query.from ?? '');
  if (!schoolId.success || !studentId.success || !from.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const { school, record } = await (async () => {
    try {
      const school = (await memberships(token)).find(({ id }) => id === schoolId.data);
      if (!school?.permissions.includes(STUDENT_READ)) notFound();
      return { school, record: await studentRecord(token, schoolId.data, studentId.data) };
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      throw error;
    }
  })();
  const canAssignTransport = school.permissions.includes(TRANSPORT_ASSIGNMENT_MANAGE) &&
    await staffAssignmentCapability(token, school.id).then((value) => value.canManage).catch(() => false);
  const canAllocateHostel = school.permissions.includes(HOSTEL_ALLOCATE) &&
    await staffHostelAllocationCapability(token, school.id).then((value) => value.canManage).catch(() => false);
  const certificateScope={schoolId:school.id,studentId:record.id};
  const canOpenCertificates=CERT_GRANTS.some((grant)=>school.permissions.includes(grant))&&
    await staffCertificateCapability(token,certificateScope).then((caps)=>{
      const access=certificateGrants(caps,school.permissions);
      return access.canDraft||access.canReview||access.canPublish;
    }).catch(()=>false);
  const canOpenRecognition = RECOGNITION_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getStaffRecognitionCapability(token, school.id).then((caps) =>
      Object.values(recognitionGrants(school.permissions, caps)).some(Boolean)).catch(() => false);
  const canOpenGraduation = GRADUATION_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    await getGraduationCapabilities(token,school.id).then((cap) =>
      Object.values(graduationGrants(school.permissions,cap)).some(Boolean)).catch(() => false);
  const withdrawalScope=wholeSchoolWithdrawal(school.id,record.id);
  const withdrawalAccess=await Promise.all([
    hasWithdrawalGrant(school.permissions,'author')?withdrawalAvailable(token,withdrawalScope,'author'):false,
    hasWithdrawalGrant(school.permissions,'reviewer')?withdrawalAvailable(token,withdrawalScope,'reviewer'):false,
  ]);
  const canOpenWithdrawal=withdrawalAccess.some(Boolean);
  const canPlace = canOpenAcademicPlacement(school.permissions);
  const receivedSelection = typeof query.placement === 'string' ? query.placement : null;
  const entry = canPlace && receivedSelection && school.permissions.includes('admissions.read')
    ? await openAcademicPlacement(key(), receivedSelection, token, school.id) : null;
  const admissionReturn = entry?.student === record.id && !entry.target ? entry.admissionReturn : undefined;
  const placementPath = canPlace
    ? academicPlacementPath(school.id, (admissionReturn && receivedSelection) || await sealAcademicPlacement(key(), token, school.id, record.id)) : null;
  const historyPath = canReadRecordedPlacementHistory(school.permissions)
    ? recordedPlacementHistoryPath(school.id,record.id,from.data) : null;
  const directoryPath = '/workspace/' + school.id + (from.data ? '?' + new URLSearchParams({ after: from.data }) : '');
  const guardianPath = '/workspace/' + school.id + '/students/' + record.id + '/guardians' +
    (from.data ? '?' + new URLSearchParams({ from: from.data }) : '');

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={directoryPath}>Student directory</Link>
      </nav>
      <p className="eyebrow">{school.displayName} · Student record</p><h1>{record.displayName}</h1>
      {admissionReturn && <p><Link className="text-link" href={admissionPlacementReturnPath(school.id, admissionReturn)}
        prefetch={false}>Back to this admission case</Link></p>}
      {(placementPath || historyPath || canOpenWithdrawal || canOpenGraduation || canOpenRecognition || canOpenCertificates || canAllocateHostel || canAssignTransport || [GUARDIAN_MANAGE, STUDENT_ACCOUNT_MANAGE].some((key) => school.permissions.includes(key))) && <nav className="workspace-tools" aria-label="Student record tools">
        {canOpenWithdrawal && <Link className="button secondary" href={withdrawalPath(withdrawalScope)} prefetch={false}>School-wide withdrawal review <span aria-hidden="true">→</span></Link>}
        {historyPath && <Link className="button secondary" href={historyPath} prefetch={false}>Recorded academic placements <span aria-hidden="true">→</span></Link>}
        {placementPath && <Link className="button secondary" href={placementPath} prefetch={false}>Place this student <span aria-hidden="true">→</span></Link>}
        {school.permissions.includes(GUARDIAN_MANAGE) && <Link className="button secondary" href={guardianPath}>Guardian access <span aria-hidden="true">→</span></Link>}
        {canAssignTransport && <a className="button secondary" href={staffAssignmentPath(school.id, record.id)}>Transport assignment <span aria-hidden="true">→</span></a>}
        {canAllocateHostel && <a className="button secondary" href={staffHostelAllocationPath(school.id, record.id)}>Hostel allocation <span aria-hidden="true">→</span></a>}
        {canOpenRecognition && <a className="button secondary" href={staffRecognitionPath({schoolId:school.id,studentId:record.id})}>Private recognition <span aria-hidden="true">→</span></a>}
        {canOpenGraduation && <a className="button secondary" href={graduationPath({schoolId:school.id,studentId:record.id},undefined,from.data)}>Graduation record <span aria-hidden="true">→</span></a>}
        {canOpenCertificates && <a className="button secondary" href={certificatePath(certificateScope)}>Bonafide certificates <span aria-hidden="true">→</span></a>}
        {school.permissions.includes(STUDENT_ACCOUNT_MANAGE) && <Link className="button secondary" href={'/workspace/' + school.id + '/students/' + record.id + '/account'}>Student account access <span aria-hidden="true">→</span></Link>}
      </nav>}
      <div className="academic-layout">
        <section className="panel" aria-labelledby="student-identity">
          <h2 id="student-identity">Student identity</h2>
          <dl><dt className="hint">Student number</dt><dd>{record.studentNumber}</dd></dl>
          {!school.permissions.includes(STUDENT_UPDATE) && <p className="hint">Your account can view this record but cannot edit it.</p>}
        </section>
        {school.permissions.includes(STUDENT_UPDATE) &&
          <StudentNameForm key={record.id} schoolId={school.id} record={record} />}
      </div>
    </main>
  </div>;
}
