'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { exactStudentNameRead, exactStudentNameWrite } from '../../../../../lib/student-name-edit-api';
import { STUDENT_READ, STUDENT_UPDATE, studentRevisionSchema, type StudentRecord } from '../../../../../lib/student-record-contracts';

export type StudentEditState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed'; message?: string; saved?: StudentRecord };
const fail = (message: string): StudentEditState => ({ kind: 'error', message });

const conflict:StudentEditState={kind:'conflict',
  message:'Another editor changed this record. Your draft was not saved. Copy anything you want to keep, then reload before trying again.'};
const unconfirmed:StudentEditState={kind:'unconfirmed',
  message:'We could not confirm the save. Reload the student record before trying again.'};
// Native SchoolService.studentDisplayName uses Java String.strip(), then
// the existing record schema trims the returned display name.
function confirmedDisplayName(value:string){
  return value.replace(/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu,'').trim();
}
async function currentEditor(token:string,schoolId:string){
  if(await sessionToken()!==token)return null;
  const rows=await memberships(token,{requireCompleteResponse:true});
  if(await sessionToken()!==token||new Set(rows.map(item=>item.id)).size!==rows.length)return null;
  const school=rows.find(item=>item.id===schoolId);
  return school&&[STUDENT_READ,STUDENT_UPDATE].every(grant=>school.permissions.includes(grant))?school:null;
}
function sameExactRecord(a:StudentRecord,b:StudentRecord){
  return a.id===b.id&&a.revision===b.revision&&a.displayName===b.displayName&&a.studentNumber===b.studentNumber;
}

export async function saveStudentName(schoolId: string, studentId: string, form: FormData): Promise<StudentEditState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const school = schoolIdSchema.safeParse(schoolId);
  const student = schoolIdSchema.safeParse(studentId);
  if (!school.success || !student.success) return fail('The student record is not available.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again before changing this record.');
  const body = studentRevisionSchema.safeParse({ displayName: form.get('displayName'), expectedRevision: form.get('expectedRevision') });
  if (!body.success || form.getAll('displayName').length!==1 || form.getAll('expectedRevision').length!==1 ||
      form.get('expectedRevision')!==String(body.data.expectedRevision))
    return fail('Enter a valid display name and try again.');
  let sent=false,acknowledged=false;
  try {
    const membership=await currentEditor(token,school.data);
    if (!membership) {
      return fail('You do not have permission to edit this record.');
    }
    const before=await exactStudentNameRead(token,school.data,student.data);
    if(before.revision!==body.data.expectedRevision)return conflict;
    const fresh=await currentEditor(token,school.data);
    if(!fresh||fresh.slug!==membership.slug)return fail('Current student edit authority could not be verified. No save was sent.');
    sent=true;
    const saved=await exactStudentNameWrite(token,school.data,student.data,body.data);
    acknowledged=true;
    if(saved.revision!==body.data.expectedRevision+1||saved.displayName!==confirmedDisplayName(body.data.displayName)||
      saved.studentNumber!==before.studentNumber)return unconfirmed;
    const after=await currentEditor(token,school.data);
    if(!after||after.slug!==membership.slug)return unconfirmed;
    const readback=await exactStudentNameRead(token,school.data,student.data);
    const final=await currentEditor(token,school.data);
    if(!final||final.slug!==membership.slug||!sameExactRecord(saved,readback))return unconfirmed;
    const workspace = '/workspace/' + school.data;
    revalidatePath(workspace);
    revalidatePath(workspace + '/academics');
    revalidatePath(workspace + '/attendance');
    revalidatePath(workspace + '/students/' + student.data);
    return { kind: 'success', message: 'Display name saved.', saved };
  } catch (error) {
    if(acknowledged)return unconfirmed;
    if (error instanceof ApiError) {
      if (error.status === 400) return fail('Check the display name and try again.');
      if (error.status === 401) return fail('Sign in again before changing this record.');
      if (error.status === 403) return fail('You do not have permission to edit this record.');
      if (error.status === 404) return fail('The student record is no longer available.');
      if (error.status === 409) return conflict;
    }
    return sent?unconfirmed:fail('The current student record could not be verified. No save was sent.');
  }
}
