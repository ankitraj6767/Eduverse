import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {staffNoteScope,staffNoteSelection,type StaffNoteScope,type StaffNoteSelection} from './staff-helpdesk-messages-contracts.ts';

const audience='eduverse-staff-helpdesk-message';
const issuer='eduverse-web';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.strictObject({...staffNoteScope.shape,binding:z.string().regex(/^[a-f0-9]{64}$/),selection:staffNoteSelection,
  attempt:z.union([z.literal(0),z.literal(1)])});
export type StaffNoteReviewToken={selection:StaffNoteSelection;attempt:0|1};
export async function sealStaffHelpdeskMessage(key:Uint8Array,token:string,scope:StaffNoteScope,selection:StaffNoteSelection,attempt:0|1=0){
  return new EncryptJWT(claims.parse({...scope,binding:binding(token),selection,attempt})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openStaffHelpdeskMessage(key:Uint8Array,token:string,scope:StaffNoteScope,sealed:string):Promise<StaffNoteReviewToken|null>{
  if(sealed.length>20_000)return null;
  try{
    const {payload}=await jwtDecrypt(sealed,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const parsed=claims.parse({school:payload.school,ticket:payload.ticket,binding:payload.binding,selection:payload.selection,attempt:payload.attempt});
    return parsed.school===scope.school&&parsed.ticket===scope.ticket&&parsed.binding===binding(token)?{selection:parsed.selection,attempt:parsed.attempt}:null;
  }catch{return null;}
}
