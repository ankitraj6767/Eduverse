import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {staffHostelAllocationCapability} from '../../../../../../lib/hostel-allocation-staff-api';
import {HOSTEL_ALLOCATE,staffHostelAllocationPath} from '../../../../../../lib/hostel-allocation-staff-contracts';
import {studentRecord} from '../../../../../../lib/student-record-api';
import {STUDENT_READ} from '../../../../../../lib/student-record-contracts';

export async function exactHostelStudent(rawSchool:string,rawStudent:string){
  const id=schoolIdSchema.safeParse(rawStudent);
  if(!id.success)notFound();
  const access=await signedSchool(rawSchool);
  if(![STUDENT_READ,HOSTEL_ALLOCATE].every(grant=>access.school.permissions.includes(grant)))notFound();
  const capability=await academicView(staffHostelAllocationCapability(access.token,access.school.id));
  if(!capability.canManage)notFound();
  const student=await academicView(studentRecord(access.token,access.school.id,id.data));
  return {...access,student,base:staffHostelAllocationPath(access.school.id,student.id)};
}
