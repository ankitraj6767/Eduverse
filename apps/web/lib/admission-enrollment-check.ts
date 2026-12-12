import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,response} from './api';
import {admissionEnrollment,admissionReturnScope} from './admission-contracts';

const audience='eduverse-admission-enrollment-check-v1';
const ttl=300;
const id=z.uuid();
const digest=z.string().regex(/^[0-9a-f]{64}$/);
const proof=z.string().min(32).max(1200).regex(/^[A-Za-z0-9_.-]+$/);
const returnContext=admissionReturnScope.omit({caseId:true});
const claims=z.object({school:id,caseId:id,viewer:digest,numberDigest:digest,returnContext:returnContext.optional()});
export const enrollmentCheckQuery=z.strictObject({selection:proof});
const hash=(value:string)=>createHash('sha256').update(value).digest('hex');
export const enrollmentCheckPath=(school:string,caseId:string,selection:string)=>'/workspace/'+id.parse(school)+
  '/admissions/'+id.parse(caseId)+'/enrollment-check?'+new URLSearchParams({selection:proof.parse(selection)});

export function sealEnrollmentCheck(key:Uint8Array,token:string,school:string,caseId:string,studentNumber:string,source?:unknown){
  // These cursors are navigation only. Bad hints must not suppress recovery.
  const context=returnContext.safeParse(source);
  return new EncryptJWT(claims.parse({school,caseId,viewer:hash(token),numberDigest:hash(studentNumber),
    ...(context.success?{returnContext:context.data}:{})}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(audience).setIssuedAt()
    .setExpirationTime(Math.floor(Date.now()/1000)+ttl).encrypt(key);
}
export async function openEnrollmentCheck(key:Uint8Array,token:string,school:string,caseId:string,selection:string){
  if(!proof.safeParse(selection).success)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{
      issuer:'eduverse-web',audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:ttl,
    });
    const parsed=claims.safeParse(payload);
    return parsed.success&&parsed.data.school===school&&parsed.data.caseId===caseId&&parsed.data.viewer===hash(token)
      ?{numberDigest:parsed.data.numberDigest,returnContext:parsed.data.returnContext}:null;
  }catch{return null;}
}

export async function checkRecordedEnrollment(token:string,school:string,caseId:string,numberDigest:string){
  const expected=digest.parse(numberDigest);
  const exactSchool=id.parse(school),exactCase=id.parse(caseId);
  try{
    const result=await response('/api/v1/schools/'+exactSchool+'/admission-cases/'+exactCase+'/enrollment',token);
    if(result.status!==200||result.headers.has('content-range')||
      result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
      void result.body?.cancel().catch(()=>{});
      return 'unverified' as const;
    }
    const row=admissionEnrollment.safeParse(await result.json());
    // A match corroborates this current relationship, not who created it or
    // whether the uncertain request was responsible. Never reveal other rows.
    return row.success&&row.data.caseId===exactCase&&hash(row.data.studentNumber)===expected
      ?'recorded' as const:'unverified' as const;
  }catch(error){
    if(error instanceof ApiError&&[404,502,503,504].includes(error.status))return 'unverified' as const;
    if(error instanceof SyntaxError||error instanceof TypeError||(error instanceof DOMException&&error.name==='TimeoutError'))
      return 'unverified' as const;
    throw error;
  }
}
