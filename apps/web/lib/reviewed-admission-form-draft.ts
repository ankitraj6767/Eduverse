import {createHmac} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {parseExactPipelineJson} from './reviewed-pipeline-copy-wire.ts';
import {reviewedFormBasis,reviewedFormReceipt,sameReviewedForm,type ReviewedFormBasis,type ReviewedFormReceipt} from './reviewed-admission-form-draft-contracts.ts';

const invalid=()=>Error('Unverified reviewed admission form draft');
const MAX=32_768,privateDirectives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
export async function exactReviewedFormWire(result:Response,status:200|201):Promise<ReviewedFormReceipt>{
  const h=result.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
    encoding=h.get('content-encoding')?.trim().toLowerCase(),length=h.get('content-length'),age=h.get('age');
  if(result.status!==status||result.redirected||h.has('content-range')||!cache.includes('no-store')||
    !cache.every(v=>privateDirectives.has(v))||new Set(cache).size!==cache.length||(age!==null&&age!=='0')||
    (encoding!==undefined&&!['identity','gzip','br','deflate'].includes(encoding))||
    (length!==null&&(!/^(?:0|[1-9][0-9]{0,4})$/.test(length)||Number(length)>MAX))||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??'')){
    void result.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=result.body?.getReader();if(!reader)throw invalid();
  try{
    let size=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>MAX)throw invalid();raw+=decoder.decode(value,{stream:true});}
    if((!encoding||encoding==='identity')&&length!==null&&Number(length)!==size)throw invalid();
    raw+=decoder.decode();
    const parsed=parseExactPipelineJson(raw);
    // Only revision is numeric. Do not accept alternate fractional or exponent
    // spellings, escaped keys, or duplicate property names at any depth.
    const colon=/[ \t\r\n]*:/y;
    for(const match of raw.matchAll(/"(?:[^"\\]|\\.)*"|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
      if(match[0][0]==='"'){
        colon.lastIndex=match.index+match[0].length;
        if(colon.test(raw)&&match[0]!==JSON.stringify(JSON.parse(match[0])))throw invalid();
      }else if(match[0]!=='0')throw invalid();
    }
    return reviewedFormReceipt.parse(parsed);
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

const proof=(key:Uint8Array,token:string)=>createHmac('sha256',key).update('reviewed-admission-form-bearer-v1\0').update(token).digest('hex');
const ticket=z.strictObject({basis:reviewedFormBasis,bearer:z.string().regex(/^[0-9a-f]{64}$/)});
const issuer='eduverse-web',audience='eduverse-reviewed-admission-form-draft-v1';
export async function sealReviewedForm(key:Uint8Array,token:string,basis:ReviewedFormBasis){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(ticket.parse({basis,bearer:proof(key,token)})).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+300).encrypt(key);
}
export async function openReviewedForm(key:Uint8Array,token:string,school:string,selection:unknown):Promise<ReviewedFormBasis|null>{
  if(typeof selection!=='string'||selection.length>65_536)return null;
  try{
    const {payload}=await jwtDecrypt(selection,key,{issuer,audience,maxTokenAge:'5m',keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp']});
    if(Object.keys(payload).sort().join(',')!=='aud,basis,bearer,exp,iat,iss'||payload.iss!==issuer||payload.aud!==audience||
      typeof payload.iat!=='number'||typeof payload.exp!=='number'||!Number.isSafeInteger(payload.iat)||!Number.isSafeInteger(payload.exp)||
      payload.iat<=0||payload.exp<=payload.iat||payload.exp-payload.iat>300)return null;
    const parsed=ticket.parse({basis:payload.basis,bearer:payload.bearer});
    return parsed.bearer===proof(key,token)&&parsed.basis.school===school?parsed.basis:null;
  }catch{return null;}
}

// Process-local replay fence; native school-key uniqueness is authoritative
// across processes and restarts. The UI never retries an uncertain result.
type Fence={pending:boolean;until:number;owner:symbol};
const registry=globalThis as typeof globalThis&{eduverseReviewedFormDraftFenceV1?:Map<string,Fence>};
const fences=registry.eduverseReviewedFormDraftFenceV1??=new Map<string,Fence>();
const fenceTtl=20*60_000;
export function claimReviewedForm(key:Uint8Array,token:string,basis:ReviewedFormBasis){
  const now=Date.now();
  for(const [k,v] of fences)if(!v.pending&&v.until<=now)fences.delete(k);
  const id=createHmac('sha256',key).update('reviewed-admission-form-code-v1\0')
    .update(JSON.stringify([token,basis.school,basis.fields.formKey])).digest('hex');
  if(fences.has(id)||fences.size>=8192)return null;
  const owner=Symbol();fences.set(id,{pending:true,until:0,owner});return {id,owner};
}
export function finishReviewedForm(claim:{id:string;owner:symbol}){
  const current=fences.get(claim.id);if(current?.owner===claim.owner){current.pending=false;current.until=Date.now()+fenceTtl;}
}
export type ReviewedFormOutcome='not-sent'|'recorded'|'uncertain';
type Claim={id:string;owner:symbol};
type Dependencies={
  fresh:()=>Promise<boolean>;
  claim:()=>Claim|null;
  finish:(claim:Claim)=>void;
  post:()=>Promise<Response>;
  point:(id:string)=>Promise<Response>;
};
export async function runReviewedForm(basis:ReviewedFormBasis,deps:Dependencies):Promise<ReviewedFormOutcome>{
  let claimed:Claim|null=null;
  try{
    if(!await deps.fresh())return 'not-sent';
    claimed=deps.claim();if(!claimed)return 'not-sent';
    const receipt=await exactReviewedFormWire(await deps.post(),201);
    if(!sameReviewedForm(basis.fields,receipt)||!await deps.fresh())return 'uncertain';
    const current=await exactReviewedFormWire(await deps.point(receipt.id),200);
    if(current.id!==receipt.id||!sameReviewedForm(receipt,current)||!await deps.fresh())return 'uncertain';
    return 'recorded';
  }catch{return claimed?'uncertain':'not-sent';}
  finally{if(claimed)deps.finish(claimed);}
}
