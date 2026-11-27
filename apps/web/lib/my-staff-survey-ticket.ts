import { createHash } from 'node:crypto';
import { EncryptJWT,jwtDecrypt } from 'jose';
import { z } from 'zod';
import { mySurveyChoice,type MySurveyChoice,type MySurveyBallot } from './my-staff-survey-contracts.ts';

const audience='eduverse-my-staff-survey';
const issuer='eduverse-web';
const hash=(text:string)=>createHash('sha256').update(text).digest('hex');
const claims=z.object({school:z.uuid(),binding:z.string().regex(/^[a-f0-9]{64}$/),selection:mySurveyChoice});
export const staffBallotDigest=(ballot:MySurveyBallot)=>hash(JSON.stringify({
  id:ballot.id,title:ballot.title,questions:ballot.questions,privacyNotice:ballot.privacyNotice,
}));
export async function sealMySurvey(key:Uint8Array,token:string,school:string,selection:MySurveyChoice){
  return new EncryptJWT(claims.parse({school,binding:hash(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openMySurvey(key:Uint8Array,token:string,school:string,selection:string){
  if(selection.length>3500)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const result=claims.parse(payload);
    return result.school===school&&result.binding===hash(token)?result.selection:null;
  }catch{return null;}
}
