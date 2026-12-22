import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {issueReviewSchema,type IssueReview} from './transport-supervisor-issue.ts';

const issuer='eduverse-web';
const audience='eduverse-transport-supervisor-issue';
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const claims=z.object({review:issueReviewSchema,binding:z.string().regex(/^[a-f0-9]{64}$/)});

export async function sealIssueReview(key:Uint8Array,token:string,review:IssueReview){
  const data=claims.parse({review,binding:binding(token)});
  return new EncryptJWT(data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('5m').encrypt(key);
}

export async function openIssueReview(key:Uint8Array,token:string,raw:string,school:string,route:string){
  if(typeof raw!=='string'||raw.length>4096)return null;
  try{
    const {payload}=await jwtDecrypt(raw,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'5m'});
    const data=claims.parse(payload);
    return data.binding===binding(token)&&data.review.school===school&&data.review.route.id===route?data.review:null;
  }catch{return null;}
}
