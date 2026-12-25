import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {sessionToken} from './auth';
import {membershipSchema} from './contracts';
import {LIBRARY_MANAGE} from './staff-library-contracts';
import {readPrivatePageJson} from './custom-page-private-wire';
import {replacementBase,replacementReview,replacementBody,verifyReplacement,type ReplacementScope,type ReplacementSelection} from './library-draft-replacement-contracts';

const memberSchema=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
export async function replacementMember(token:string,school:string){
  if(token!==await sessionToken())return null;
  const rows=z.array(memberSchema).max(400).parse(await readPrivatePageJson(await response('/api/v1/me/schools',token),[200]));
  if(new Set(rows.map(r=>r.id.toLowerCase())).size!==rows.length)return null;
  const row=rows.find(r=>r.id===school);
  return row&&new Set(row.permissions).size===row.permissions.length&&row.permissions.includes(LIBRARY_MANAGE)&&token===await sessionToken()?row:null;
}
const sameMember=(a:{id:string;slug:string;displayName:string},b:{id:string;slug:string;displayName:string})=>a.id===b.id&&a.slug===b.slug&&a.displayName===b.displayName;
export async function currentReplacementReview(token:string,scope:ReplacementScope){
  const before=await replacementMember(token,scope.school);if(!before)return null;
  // Exact native review independently checks module and all recorded history.
  const value=replacementReview.parse(await readPrivatePageJson(await response(replacementBase(scope)+'/draft-replacement-review',token),[200]));
  if(value.schoolId!==scope.school||value.originalId!==scope.book)throw Error('Unverified exact library review');
  const after=await replacementMember(token,scope.school);
  return after&&sameMember(before,after)?{member:after,review:value}:null;
}
export async function submitReplacement(token:string,scope:ReplacementScope,selection:ReplacementSelection){
  const receipt=verifyReplacement(await readPrivatePageJson(await response(replacementBase(scope)+'/reviewed-draft-replacement',token,replacementBody(selection),'POST'),[201]),scope,selection);
  const current=await replacementMember(token,scope.school);
  return current?receipt:null;
}
