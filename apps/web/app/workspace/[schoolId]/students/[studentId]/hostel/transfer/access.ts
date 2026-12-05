import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../lib/academic-view';
import {schoolIdSchema} from '../../../../../../../lib/contracts';
import {HOSTEL_ALLOCATE,staffHostelAllocationPath} from '../../../../../../../lib/hostel-allocation-staff-contracts';
import {transferCapability,transferStudent} from '../../../../../../../lib/hostel-transfer-api';
import {STUDENT_READ} from '../../../../../../../lib/student-record-contracts';

export async function exactTransferAccess(rawSchool:string,rawStudent:string){
  const studentId=schoolIdSchema.safeParse(rawStudent);
  if(!studentId.success)notFound();
  const access=await signedSchool(rawSchool);
  if(![STUDENT_READ,HOSTEL_ALLOCATE].every(grant=>access.school.permissions.includes(grant)))notFound();
  const cap=await academicView(transferCapability(access.token,access.school.id));
  if(!cap.canManage)notFound();
  const student=await academicView(transferStudent(access.token,access.school.id,studentId.data));
  return {...access,student,base:staffHostelAllocationPath(access.school.id,student.id)};
}
