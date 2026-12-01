import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {academicProgramsExpectedRevision} from './academic-programs-draft-contracts';
import {schoolIdSchema} from './contracts';

const issuer='eduverse-web',audience='eduverse-private-academic-programs-draft-v1',ttl='9m';
const fingerprint=(token:string)=>createHash('sha256').update(token).digest('hex');
const selection=z.object({school:schoolIdSchema,revision:academicProgramsExpectedRevision,actor:z.string().regex(/^[0-9a-f]{64}$/)});
export async function sealProgramsDraft(key:Uint8Array,token:string,school:string,revision:number){
  return new EncryptJWT(selection.parse({school,revision,actor:fingerprint(token)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openProgramsDraft(key:Uint8Array,token:string,school:string,ticket:unknown){
  if(typeof ticket!=='string'||ticket.length>1400)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=selection.parse(payload);
    return parsed.school===school&&parsed.actor===fingerprint(token)?parsed.revision:null;
  }catch{return null;}
}
