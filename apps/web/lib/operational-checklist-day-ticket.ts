import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {checklistDaySelection,operationalChecklistPath,type ChecklistDaySelection,type OperationalChecklistPath} from './operational-checklist-day-contracts.ts';

const issuer='eduverse-web',audience='eduverse-workbench-checklist-item-v1';
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({fingerprint:z.string().regex(/^[a-f0-9]{64}$/),scope:operationalChecklistPath,choice:checklistDaySelection});
export async function sealOperationalChecklistDay(key:Uint8Array,token:string,scope:OperationalChecklistPath,choice:ChecklistDaySelection) {
  return new EncryptJWT(claims.parse({fingerprint:hash(token),scope,choice})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('7m').encrypt(key);
}
export async function openOperationalChecklistDay(key:Uint8Array,token:string,value:string) {
  if(typeof value!=='string'||value.length>2200)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:'7m'});
    const entry=claims.parse(payload);
    return entry.fingerprint===hash(token)?{scope:entry.scope,choice:entry.choice}:null;
  }catch{return null;}
}
