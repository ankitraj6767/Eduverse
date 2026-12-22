import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {staffIntakeEnvelope,type StaffIntakeEnvelope,type StaffIntakeScope} from './reviewed-staff-intake-contracts.ts';

const issuer='eduverse-web',audience='eduverse-reviewed-staff-intake-v1',ttl='5m';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const custom=z.strictObject({envelope:staffIntakeEnvelope,binding:z.string().regex(/^[a-f0-9]{64}$/)});
const time=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const claims=custom.extend({iss:z.literal(issuer),aud:z.literal(audience),iat:time,exp:time})
  .refine(v=>v.exp>v.iat&&v.exp-v.iat<=300);
const header=z.strictObject({alg:z.literal('dir'),enc:z.literal('A256GCM')});
export async function sealStaffIntakeReview(key:Uint8Array,token:string,envelope:StaffIntakeEnvelope){
  return new EncryptJWT(custom.parse({envelope,binding:binding(token)})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openStaffIntakeReview(key:Uint8Array,token:string,scope:StaffIntakeScope,raw:unknown){
  if(typeof raw!=='string'||raw.length>10000)return null;
  try{
    const {payload,protectedHeader}=await jwtDecrypt(raw,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    header.parse(protectedHeader);
    const data=claims.parse(payload),s=data.envelope.scope;
    return data.binding===binding(token)&&s.school===scope.school&&s.pipelineId===scope.pipelineId&&s.pipelineLabel===scope.pipelineLabel&&
      s.entryStage===scope.entryStage&&s.entryStageLabel===scope.entryStageLabel?data.envelope:null;
  }catch{return null;}
}
