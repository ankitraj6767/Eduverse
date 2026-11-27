import { createHash } from 'node:crypto';
import { EncryptJWT,jwtDecrypt } from 'jose';
import { z } from 'zod';
import { memberRecognitionChoice,type MemberRecognitionChoice } from './member-recognition-contracts.ts';

const audience='eduverse-member-recognition';
const issuer='eduverse-web';
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({school:z.uuid(),fingerprint:z.string().regex(/^[a-f0-9]{64}$/),choice:memberRecognitionChoice});
export async function sealMemberRecognition(key:Uint8Array,token:string,school:string,choice:MemberRecognitionChoice){
  return new EncryptJWT(claims.parse({school,fingerprint:hash(token),choice})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMemberRecognition(key:Uint8Array,token:string,school:string,selection:string){
  if(selection.length>2600)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const result=claims.parse(payload);
    return result.school===school&&result.fingerprint===hash(token)?result.choice:null;
  }catch{return null;}
}
