import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {lessonSelection,type LessonSelection} from './dated-lesson-plan-contracts.ts';

const issuer='eduverse-web',audience='eduverse-dated-lesson-plan-v1',ttl='9m';
const claims=z.object({fingerprint:z.string().regex(/^[0-9a-f]{64}$/),selection:lessonSelection});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');

export async function sealLessonSelection(key:Uint8Array,token:string,selection:LessonSelection) {
  return new EncryptJWT(claims.parse({fingerprint:hash(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openLessonSelection(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>2500)return null;
  try {
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=claims.parse(payload);
    const currentSchool=result.selection.kind==='period'?result.selection.period.school:result.selection.scope.school;
    return currentSchool===school&&result.fingerprint===hash(token)?result.selection:null;
  }catch{return null;}
}
