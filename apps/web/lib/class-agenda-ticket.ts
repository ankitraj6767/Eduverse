import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {classAgendaScope,type ClassAgendaScope} from './class-agenda-contracts.ts';

const issuer='eduverse-web',audience='eduverse-exact-class-agenda-v1',ttl='10m';
const parse=z.object({actor:z.string().regex(/^[0-9a-f]{64}$/),scope:classAgendaScope});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealClassAgenda(key:Uint8Array,token:string,scope:ClassAgendaScope) {
  return new EncryptJWT(parse.parse({actor:hash(token),scope})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openClassAgenda(key:Uint8Array,token:string,school:string,value:string) {
  if(typeof value!=='string'||value.length>1900)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const data=parse.parse(payload);
    return data.actor===hash(token)&&data.scope.school===school?data.scope:null;
  }catch{return null;}
}
