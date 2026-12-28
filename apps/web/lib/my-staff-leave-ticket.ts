import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { myStaffLeaveSelection, type MyStaffLeaveSelection } from './my-staff-leave-contracts.ts';

const observationAudience = 'eduverse-my-staff-leave-observation';
const audience = 'eduverse-my-staff-leave';
const issuer = 'eduverse-web';
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const claims = z.object({ school: z.uuid(), binding: z.string().regex(/^[a-f0-9]{64}$/), choice: myStaffLeaveSelection });

export async function sealMyStaffLeave(key: Uint8Array, token: string, school: string, choice: MyStaffLeaveSelection) {
  return new EncryptJWT(claims.parse({ school, binding: binding(token), choice }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' })
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMyStaffLeave(key: Uint8Array, sealed: string, token: string, school: string) {
  if (sealed.length > 1800) return null;
  try {
    const { payload } = await jwtDecrypt(sealed, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const data = claims.parse(payload);
    return data.school === school && data.binding === binding(token) ? data.choice : null;
  } catch { return null; }
}

// This separate audience is observation-only; the write/page opener cannot decode it.
const observationClaims=z.strictObject({school:z.uuid(),binding:z.string().regex(/^[a-f0-9]{64}$/),
  observation:z.strictObject({category:z.uuid(),operation:z.uuid(),startsOn:z.iso.date(),endsOn:z.iso.date()})});
type SubmitReview=Extract<MyStaffLeaveSelection,{kind:'submit-review'}>;
export async function sealMyStaffLeaveObservation(key:Uint8Array,token:string,school:string,review:SubmitReview){
  const {category,operation,startsOn,endsOn}=review;
  return new EncryptJWT(observationClaims.parse({school,binding:binding(token),observation:{category,operation,startsOn,endsOn}}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(observationAudience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMyStaffLeaveObservation(key:Uint8Array,sealed:string,token:string,school:string):Promise<SubmitReview|null>{
  if(sealed.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(sealed,key,{issuer,audience:observationAudience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const {school:bound,binding:hash,observation}=observationClaims.parse(
      {school:payload.school,binding:payload.binding,observation:payload.observation});
    const choice=myStaffLeaveSelection.parse({kind:'submit-review',...observation});
    return bound===school&&hash===binding(token)&&choice.kind==='submit-review'?choice:null;
  }catch{return null;}
}
