import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {cursorSchema} from './contracts';
import {participationScope,type ParticipationScope,type ParticipationStudent} from './class-participation-contracts';

const issuer='eduverse-web',audience='eduverse-class-participation-read-v1',ttl='8m';
const envelope=z.strictObject({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:participationScope,
  after:cursorSchema,student:z.uuid()});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealParticipationStudent(key:Uint8Array,token:string,scope:ParticipationScope,after:string,student:ParticipationStudent){
  return new EncryptJWT(envelope.parse({actor:hash(token),scope,after,student:student.id}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openParticipationStudent(key:Uint8Array,token:string,scope:ParticipationScope,after:string,value:string){
  if(value.length>1800)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const result=envelope.parse({actor:payload.actor,scope:payload.scope,after:payload.after,student:payload.student});
    if(result.actor!==hash(token)||result.after!==after||
      Object.keys(scope).some(k=>scope[k as keyof ParticipationScope]!==result.scope[k as keyof ParticipationScope]))return null;
    return result.student;
  }catch{return null;}
}
