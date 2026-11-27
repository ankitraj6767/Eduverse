import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {graduationScope,graduationSelection,type GraduationScope,type GraduationSelection} from './graduation-contracts.ts';

const issuer='eduverse-web',audience='eduverse-private-graduation-v1',ttl='8m';
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({actor:z.string().regex(/^[a-f0-9]{64}$/),scope:graduationScope,selection:graduationSelection});
export async function sealGraduation(key:Uint8Array,token:string,scope:GraduationScope,selection:GraduationSelection) {
  return new EncryptJWT(claims.parse({actor:hash(token),scope,selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openGraduation(key:Uint8Array,token:string,scope:GraduationScope,value:string) {
  if(typeof value!=='string'||value.length>1900)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const proven=claims.parse(payload);
    return proven.actor===hash(token)&&proven.scope.schoolId===scope.schoolId&&proven.scope.studentId===scope.studentId
      ? proven.selection : null;
  }catch{return null;}
}
