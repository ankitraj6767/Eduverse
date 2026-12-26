import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {campusCreateInput,campusId,campusRow,type CampusRow} from './campus-directory-contracts.ts';

const issuer='eduverse-web',audience='eduverse-campus-directory-review-v1',ttl='8m';
const scopeSchema=z.strictObject({school:campusId,schoolLabel:z.string().min(1).max(240),prior:campusRow.nullable()});
type CampusScope={school:string;schoolLabel:string;prior:CampusRow|null};
const bind=(session:string)=>createHash('sha256').update('eduverse-campus-directory-review/v1\0').update(session).digest('hex');
export async function makeCampusReview(key:Uint8Array,session:string,scope:CampusScope){
  if(!session)throw Error('Campus directory review requires a session');
  return new EncryptJWT({scope:scopeSchema.parse(scope),binding:bind(session)})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openCampusReview(key:Uint8Array,session:string,ticket:unknown){
  if(!session||typeof ticket!=='string'||ticket.length>3_500)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,requiredClaims:['iat','exp'],maxTokenAge:ttl,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM']});
    return payload.binding===bind(session)?scopeSchema.parse(payload.scope):null;
  }catch{return null;}
}

const observationAudience='eduverse-campus-creation-observation-v1';
const observationScope=z.strictObject({school:campusId,schoolLabel:z.string().min(1).max(240),
  proposal:campusCreateInput,bearer:z.string().regex(/^[0-9a-f]{64}$/)});
type ObservationScope={school:string;schoolLabel:string;proposal:z.output<typeof campusCreateInput>};
const bearerBinding=(token:string)=>createHash('sha256').update('eduverse-campus-observation/v1\0').update(token).digest('hex');
export async function makeCampusCreationObservation(key:Uint8Array,session:string,token:string,scope:ObservationScope){
  if(!session||!token)throw Error('Observation requires current access');
  return new EncryptJWT({scope:observationScope.parse({...scope,bearer:bearerBinding(token)}),binding:bind(session)})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(observationAudience)
    .setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openCampusCreationObservation(key:Uint8Array,session:string,ticket:unknown){
  if(!session||typeof ticket!=='string'||ticket.length>3_500)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience:observationAudience,requiredClaims:['iat','exp'],maxTokenAge:ttl,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM']});
    return payload.binding===bind(session)?observationScope.parse(payload.scope):null;
  }catch{return null;}
}
export function matchesCampusObservationBearer(token:string,hash:string){return !!token&&bearerBinding(token)===hash;}
