import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {sessionToken} from './auth';
import {membershipSchema} from './contracts';
import {readPrivatePageJson} from './custom-page-private-wire';
import {PROFILE_CONFIGURE,profileApiPath,profileChange,profileView,sameProfile,expectedProfile,
  type ProfileSelection,type ProfileView} from './institution-profile-contracts';

const strictMembership=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
export async function profileMember(token:string,school:string){
  if(token!==await sessionToken())return null;
  const raw=await readPrivatePageJson(await response('/api/v1/me/schools',token),[200]);
  const rows=z.array(strictMembership).max(400).parse(raw);
  if(new Set(rows.map(r=>r.id.toLowerCase())).size!==rows.length)return null;
  const row=rows.find(r=>r.id===school);
  if(!row||new Set(row.permissions).size!==row.permissions.length||!row.permissions.includes(PROFILE_CONFIGURE)||
     token!==await sessionToken())return null;
  return row;
}
function sameMember(a:{id:string;slug:string;displayName:string},b:{id:string;slug:string;displayName:string}){
  return a.id===b.id&&a.slug===b.slug&&a.displayName===b.displayName;
}
async function exactProfile(token:string,school:string,selection?:ProfileSelection){
  const result=await response(profileApiPath(school),token,selection?profileChange(selection):undefined,selection?'PUT':'GET');
  const value=profileView.parse(await readPrivatePageJson(result,[200]));
  if(value.schoolId!==school)throw Error('Unverified exact institution profile');
  return value;
}
// Native exact GET checks the independent default-off module AND the literal
// grant. Never require unrelated modules.manage or infer access from role labels.
export async function currentProfile(token:string,school:string){
  const before=await profileMember(token,school);
  if(!before)return null;
  const view=await exactProfile(token,school);
  const after=await profileMember(token,school);
  return after&&sameMember(before,after)?{member:after,view}:null;
}
export async function saveExactProfile(token:string,selection:ProfileSelection):Promise<ProfileView|null>{
  const {before}=selection;
  const receipt=await exactProfile(token,before.schoolId,selection);
  if(!sameProfile(receipt,expectedProfile(selection)))return null;
  const current=await currentProfile(token,before.schoolId);
  return current&&sameProfile(current.view,receipt)?receipt:null;
}
