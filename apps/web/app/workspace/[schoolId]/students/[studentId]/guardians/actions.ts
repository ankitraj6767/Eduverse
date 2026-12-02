'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../../lib/api';
import {canUseAdmissionGuardianHandoff,currentAdmissionGuardianLinks,currentAdmissionGuardianTarget,openAdmissionGuardianHandoff} from '../../../../../../lib/admission-guardian-handoff';
import { appOrigin, key, sessionToken } from '../../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { issueGuardianInvite, revokeGuardian, revokeGuardianInvite } from '../../../../../../lib/guardian-api';
import { GUARDIAN_MANAGE, guardianEmailSchema, guardianSubjectSchema, type GuardianInvite } from '../../../../../../lib/guardian-contracts';
import { STUDENT_READ } from '../../../../../../lib/student-record-contracts';

type Context = { schoolId: string; studentId: string; admission?:string };
export type GuardianState = { kind: 'idle' | 'error' | 'success' | 'unconfirmed'; message?: string; invite?: GuardianInvite };
type Mutation = { kind: 'invite' } | { kind: 'revoke-link'; subject: string } | { kind: 'revoke-invite'; inviteId: string };
const fail = (message: string): GuardianState => ({ kind: 'error', message });

export async function changeGuardianAccess(context: Context, operation: Mutation, form: FormData): Promise<GuardianState> {
  if ((await headers()).get('origin') !== appOrigin()) return fail('Request not permitted.');
  const { schoolId, studentId } = context;
  if (!schoolIdSchema.safeParse(schoolId).success || !schoolIdSchema.safeParse(studentId).success) return fail('Student record unavailable.');
  const token = await sessionToken();
  if (!token) return fail('Sign in again to manage guardian access.');
  try {
    const membership = (await memberships(token)).find(({ id }) => id === schoolId);
    if (!membership || ![STUDENT_READ, GUARDIAN_MANAGE].every((permission) => membership.permissions.includes(permission))) {
      return fail('You do not have permission to manage guardian access.');
    }
    if (operation.kind === 'invite') {
      const email = guardianEmailSchema.safeParse(form.get('email'));
      if (!email.success) return fail('Enter a valid email address for the verified account.');
      if(context.admission!==undefined){
        if(!canUseAdmissionGuardianHandoff(membership.permissions))return fail('This account cannot manage guardian onboarding from admissions.');
        if(form.get('confirmEnrollment')!=='yes')return fail('Confirm the enrolled student and intended verified account before creating an invitation.');
        const selection=await openAdmissionGuardianHandoff(key(),token,schoolId,context.admission);
        if(!selection||selection.student!==studentId)return fail('Reopen the exact approved admission before creating an invitation.');
        try{
          const student=await currentAdmissionGuardianTarget(token,selection);
          if(!student)return fail('The selected enrollment changed. Reopen the exact admission; no invitation was created.');
          await currentAdmissionGuardianLinks(token,selection);
        }catch{return fail('The enrollment or guardian access could not be verified. No invitation was created by this request.');}
      }
      let invite:GuardianInvite;
      try {
        invite=await issueGuardianInvite(token,schoolId,studentId,email.data,{requireCompleteReceipt:context.admission!==undefined});
      }catch(error){
        if(context.admission!==undefined&&(!(error instanceof ApiError)||![400,401,403,404].includes(error.status)))
          return {kind:'unconfirmed',message:'Invitation creation could not be confirmed. This screen cannot recover a lost code or prove that one was issued. Check the exact student before deciding whether to try again.'};
        throw error;
      }
      return { kind: 'success', message: 'Invitation created. The code is shown only here.', invite };
    }
    if (form.get('confirm') !== 'on') return fail('Confirm the revocation before continuing.');
    let message: string;
    if (operation.kind === 'revoke-link') {
      if (!guardianSubjectSchema.safeParse(operation.subject).success) return fail('Guardian identity not available.');
      await revokeGuardian(token, schoolId, studentId, operation.subject);
      message = 'Guardian access removed for this student.';
    } else if (operation.kind === 'revoke-invite') {
      if (!schoolIdSchema.safeParse(operation.inviteId).success) return fail('Invitation not available.');
      await revokeGuardianInvite(token, schoolId, studentId, operation.inviteId);
      message = 'Pending invitation revoked.';
    } else return fail('Request not permitted.');
    revalidatePath('/workspace/' + schoolId + '/students/' + studentId + '/guardians');
    revalidatePath('/workspace/' + schoolId + '/my-children');
    revalidatePath('/workspace/' + schoolId);
    return { kind: 'success', message };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 400) return fail('Check the information you entered and try again.');
      if (error.status === 401) return fail('Sign in again to manage guardian access.');
      if (error.status === 403) return fail('You do not have permission to manage guardian access.');
      if (error.status === 404) return fail('The student or pending invitation is no longer available in this school.');
    }
    return fail('We could not confirm this change. Check the record before retrying.');
  }
}
