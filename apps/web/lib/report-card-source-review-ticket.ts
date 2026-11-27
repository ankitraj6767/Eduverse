import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {reportSourceProof,type ReleasedReportScope,type ReportSourceProof} from './report-card-source-review-contracts.ts';

const issuer='eduverse-web',audience='eduverse-exact-released-report-source-review-v1',ttl='8m';
const claims=z.object({actor:z.string().regex(/^[a-f0-9]{64}$/),selection:reportSourceProof});
const hash=(token:string)=>createHash('sha256').update(token).digest('hex');
export async function sealReportSourceReview(key:Uint8Array,token:string,selection:ReportSourceProof){
  return new EncryptJWT(claims.parse({actor:hash(token),selection})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime(ttl).encrypt(key);
}
export async function openReportSourceReview(key:Uint8Array,token:string,scope:ReleasedReportScope,value:string){
  if(typeof value!=='string'||value.length>1700)return null;
  try{
    const {payload}=await jwtDecrypt(value,key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload), selection=parsed.selection;
    return parsed.actor===hash(token)&&selection.schoolId===scope.schoolId&&selection.yearId===scope.yearId&&
      selection.termId===scope.termId&&selection.studentId===scope.studentId?selection:null;
  }catch{return null;}
}
