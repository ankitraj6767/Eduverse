import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,response} from './api';
import {reportCardScopeSchema,type ReportCardScope} from './report-card-draft-contracts';
import {reportCardReviewUrl,reviewedReportSchema,type ReviewedReport} from './report-card-review-contracts';

const id=z.uuid();
const version=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
const tokenText=z.string().min(32).max(1600).regex(/^[A-Za-z0-9_.-]+$/);
const snapshotDigest=z.string().regex(/^[a-f0-9]{64}$/);
const proofSchema=z.strictObject({scope:reportCardScopeSchema,card:id,template:id,version,before:revision,snapshot:snapshotDigest});
const claims=z.object({check:proofSchema,viewer:snapshotDigest});
const audience='eduverse-report-card-release-check-v1',issuer='eduverse-web',ttl=300;
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
// Both snapshots were normalized by the same fixed report schema. Preserve
// the order of captured exam and section arrays; JSON object wire order is not evidence.
const fingerprint=(content:ReviewedReport['current']['content'])=>
  createHash('sha256').update('eduverse-reviewed-report-snapshot-v1\0').update(JSON.stringify(content)).digest('hex');
export const reportReleaseCheckQuery=z.strictObject({selection:tokenText});
export const reportReleaseCheckPath=(scope:ReportCardScope,selection:string)=>
  reportCardReviewUrl(scope)+'/release-check?'+new URLSearchParams({selection:tokenText.parse(selection)});
type Proof=z.output<typeof proofSchema>;
const sameScope=(left:ReportCardScope,right:ReportCardScope)=>
  left.schoolId===right.schoolId&&left.yearId===right.yearId&&left.termId===right.termId&&left.studentId===right.studentId;

export async function sealReportReleaseCheck(key:Uint8Array,token:string,scope:ReportCardScope,previous:ReviewedReport){
  return new EncryptJWT(claims.parse({viewer:binding(token),check:{
    scope,card:previous.current.id,template:previous.current.templateId,version:previous.current.version,
    before:previous.review.reviewRevision,snapshot:fingerprint(previous.current.content),
  }})).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience).setIssuedAt()
    .setExpirationTime(Math.floor(Date.now()/1000)+ttl).encrypt(key);
}

export async function openReportReleaseCheck(key:Uint8Array,token:string,scope:ReportCardScope,ticket:string){
  if(!tokenText.safeParse(ticket).success)return null;
  try {
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:ttl});
    const parsed=claims.parse(payload);
    return parsed.viewer===binding(token)&&sameScope(parsed.check.scope,scope)?parsed.check:null;
  } catch { return null; }
}

export async function readExactReportRelease(token:string,check:Proof){
  const {schoolId,yearId,termId,studentId}=reportCardScopeSchema.parse(check.scope);
  const path='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/terms/'+termId+'/students/'+studentId+'/report-card/review';
  try {
    const wire=await response(path,token);
    const directives=wire.headers.get('Cache-Control')?.split(',').map(value=>value.trim().toLowerCase())??[];
    // Accept only the native private cache contract as exact release evidence.
    const allowed=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
    const noStore=directives.includes('no-store')&&new Set(directives).size===directives.length&&
      directives.every(value=>allowed.has(value));
    if(wire.status!==200||wire.headers.has('Content-Range')||!noStore||
      wire.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
      void wire.body?.cancel().catch(()=>{});
      return 'unavailable' as const;
    }
    const parsed=reviewedReportSchema.safeParse(await wire.json());
    if(!parsed.success)return 'unavailable' as const;
    const {current,review}=parsed.data;
    if(current.id!==check.card||current.templateId!==check.template||current.version!==check.version||
      review.reviewRevision!==check.before+1||review.approvedVersion!==check.version||
      review.releasedVersion!==check.version||fingerprint(current.content)!==check.snapshot)return 'unverified' as const;
    return 'recorded' as const;
  } catch(error) {
    if(error instanceof ApiError&&[502,503,504].includes(error.status)||
      error instanceof SyntaxError||error instanceof TypeError||
      (error instanceof DOMException&&error.name==='TimeoutError'))return 'unavailable' as const;
    throw error;
  }
}
