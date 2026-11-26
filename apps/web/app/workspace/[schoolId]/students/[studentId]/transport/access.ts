import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {staffAssignmentCapability} from '../../../../../../lib/transport-assignment-api';
import {staffAssignmentPath,TRANSPORT_ASSIGNMENT_MANAGE} from '../../../../../../lib/transport-assignment-contracts';
import {transportId} from '../../../../../../lib/transport-staff-contracts';
import {studentRecord} from '../../../../../../lib/student-record-api';
import {STUDENT_READ} from '../../../../../../lib/student-record-contracts';

export async function exactTransportStudent(rawSchool:string,rawStudent:string){
  const id=transportId.safeParse(rawStudent);
  if(!id.success)notFound();
  const access=await signedSchool(rawSchool);
  if(![STUDENT_READ,TRANSPORT_ASSIGNMENT_MANAGE].every((grant)=>access.school.permissions.includes(grant)))notFound();
  const capability=await academicView(staffAssignmentCapability(access.token,access.school.id));
  if(!capability.canManage)notFound();
  const record=await academicView(studentRecord(access.token,access.school.id,id.data));
  return {...access,student:record,base:staffAssignmentPath(access.school.id,record.id)};
}
