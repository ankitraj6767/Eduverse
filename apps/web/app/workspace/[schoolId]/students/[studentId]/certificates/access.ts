import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {staffCertificateCapability} from '../../../../../../lib/staff-certificate-api';
import {CERT_GRANTS,certificateGrants,type CertificateScope} from '../../../../../../lib/staff-certificate-contracts';

export async function exactStudentCertificateAccess(scope:CertificateScope){
  const access=await signedSchool(scope.schoolId);
  if(!CERT_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(staffCertificateCapability(access.token,scope));
  const grants=certificateGrants(caps,access.school.permissions);
  if(!grants.canDraft&&!grants.canReview&&!grants.canPublish)notFound();
  return {...access,caps,grants};
}
