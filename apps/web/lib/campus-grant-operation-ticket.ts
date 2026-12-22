import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {campusIssueReview,campusRevokeReview,type CampusIssueReview,type CampusRevokeReview} from './campus-grant-operation-contracts.ts';

const issuer='eduverse-web',audience=(phase:string)=>'eduverse-campus-grant-'+phase;
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const issue=z.object({review:campusIssueReview,binding:z.string().regex(/^[a-f0-9]{64}$/)});
const revoke=z.object({review:campusRevokeReview,binding:z.string().regex(/^[a-f0-9]{64}$/)});
async function seal(key:Uint8Array,token:string,phase:string,review:CampusIssueReview|CampusRevokeReview){
  return new EncryptJWT({review,binding:binding(token)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience(phase)).setIssuedAt().setExpirationTime('5m').encrypt(key);
}
async function open(key:Uint8Array,phase:string,ticket:string){
  if(typeof ticket!=='string'||ticket.length>4096)throw new Error('Invalid review');
  return (await jwtDecrypt(ticket,key,{issuer,audience:audience(phase),keyManagementAlgorithms:['dir'],
    contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'5m'})).payload;
}
export const sealCampusIssue=(key:Uint8Array,token:string,review:CampusIssueReview)=>seal(key,token,'issue',campusIssueReview.parse(review));
export const sealCampusRevoke=(key:Uint8Array,token:string,review:CampusRevokeReview)=>seal(key,token,'revoke',campusRevokeReview.parse(review));
export async function openCampusIssue(key:Uint8Array,token:string,school:string,ticket:string){
  try{const data=issue.parse(await open(key,'issue',ticket));
    return data.binding===binding(token)&&data.review.school===school?data.review:null;
  }catch{return null;}
}
export async function openCampusRevoke(key:Uint8Array,token:string,school:string,ticket:string){
  try{const data=revoke.parse(await open(key,'revoke',ticket));
    return data.binding===binding(token)&&data.review.school===school?data.review:null;
  }catch{return null;}
}
