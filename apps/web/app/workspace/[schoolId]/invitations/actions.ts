'use server';

import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { invitationEmailSchema, issueInvite, revokeInvite } from '../../../../lib/invitations';
import { currentOrdinaryInvitationManager, ordinaryInviteId } from '../../../../lib/ordinary-invitation-wire';

export type InviteState = {
  kind: 'idle' | 'error' | 'unconfirmed' | 'issued' | 'revoked';
  message?: string;
  invitation?: { id: string; token: string; expiresAt: string };
};
const denied:InviteState={kind:'error',message:'Current authority to manage invitations could not be verified.'};
function unknown(operation:'issue'|'revoke'):InviteState{
  return {kind:'unconfirmed',message:operation==='issue'?
    'We could not confirm whether an invitation was created. Do not create another invitation for this recipient automatically. The original code cannot be recovered here.':
    'We could not confirm whether the pending invitation was revoked. Do not assume the code is invalid or automatically repeat the request.'};
}

export async function changeInvitation(school:string,operation:'issue'|'revoke',previous:InviteState,form:FormData):Promise<InviteState>{
  if(previous.kind==='unconfirmed')return unknown(operation);
  if((await headers()).get('origin')!==appOrigin()||!ordinaryInviteId.safeParse(school).success||
    !['issue','revoke'].includes(operation))return {kind:'error',message:'Request not allowed.'};
  const access=await sessionToken();if(!access)return {kind:'error',message:'Sign in again to manage invitations.'};
  const email=invitationEmailSchema.safeParse(form.get('email')),id=ordinaryInviteId.safeParse(form.get('inviteId'));
  if(operation==='issue'&&(form.getAll('email').length!==1||!email.success))return {kind:'error',message:'Enter one valid email address.'};
  if(operation==='revoke'&&(form.getAll('inviteId').length!==1||!id.success||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes'))
    return {kind:'error',message:'Enter the exact invitation ID and confirm revocation.'};
  const authorized=async()=>!!await currentOrdinaryInvitationManager(access,school)&&await sessionToken()===access;
  try{if(!await authorized())return denied;}catch{return denied;}
  let invitation:InviteState['invitation'];
  try{
    if(operation==='issue'&&email.success)invitation=await issueInvite(access,school,email.data);
    else if(operation==='revoke'&&id.success)await revokeInvite(access,school,id.data);
    else return denied;
  }catch(error){
    if(error instanceof ApiError){
      if(error.status===400)return {kind:'error',message:'Check the invitation details.'};
      if(error.status===401)return {kind:'error',message:'Sign in again to manage invitations.'};
      if(error.status===403)return denied;
      if(error.status===404&&operation==='revoke')return {kind:'error',message:'This invitation is not currently pending in this school.'};
    }
    return unknown(operation);
  }
  try{if(!await authorized())return unknown(operation);}catch{return unknown(operation);}
  return operation==='issue'&&invitation?{kind:'issued',invitation,message:'Invitation created. Save the code before leaving this page.'}:
    operation==='revoke'?{kind:'revoked',message:'Invitation revoked.'}:unknown(operation);
}
