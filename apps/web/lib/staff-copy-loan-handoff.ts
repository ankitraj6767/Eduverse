import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,response} from './api';
import {key} from './auth';

const issuer='eduverse-web',audience='eduverse-staff-copy-loan';
const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const claims=z.object({school:id,book:id,copy:id,after:id.optional(),session:z.string().regex(/^[a-f0-9]{64}$/)})
  .refine(value=>!value.after||value.after<value.copy);
const binding=(token:string)=>createHash('sha256').update(token).digest('hex');
const positive=z.strictObject({loanId:id});
export const staffCopyLoanQuery=z.strictObject({selection:z.string().min(1).max(2048)});

const detail=(school:string,book:string)=>'/workspace/'+id.parse(school)+'/library/'+id.parse(book);
export function staffCopyLoanPath(school:string,book:string,selection:string) {
  return detail(school,book)+'/current-copy-loan?'+new URLSearchParams({selection});
}
export function staffCopyOrigin(school:string,book:string,after?:string) {
  return detail(school,book)+(after?'?'+new URLSearchParams({after:id.parse(after)}):'');
}
export async function createStaffCopyLoanHref(token:string,school:string,book:string,copy:string,after?:string) {
  const selected=claims.safeParse({school,book,copy,after,session:binding(token)});
  if(!selected.success)return null;
  const sealed=await new EncryptJWT(selected.data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer(issuer).setAudience(audience).setIssuedAt().setExpirationTime('10m').encrypt(key());
  return staffCopyLoanPath(school,book,sealed);
}
export async function openStaffCopyLoan(raw:string,token:string,school:string,book:string) {
  if(!staffCopyLoanQuery.safeParse({selection:raw}).success)return null;
  try {
    const {payload}=await jwtDecrypt(raw,key(),{issuer,audience,keyManagementAlgorithms:['dir'],
      contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:'10m'});
    const signed=claims.parse(payload);
    return signed.school===school&&signed.book===book&&signed.session===binding(token)
      ? {copy:signed.copy,after:signed.after} : null;
  }catch{return null;}
}

export async function readStaffCurrentCopyLoan(token:string,school:string,book:string,copy:string) {
  const path='/api/v1/schools/'+id.parse(school)+'/library/books/'+id.parse(book)+'/copies/'+id.parse(copy)+'/current-loan';
  try{
    const reply=await response(path,token);
    const mime=reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
    const cache=reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase());
    if(reply.status!==200||reply.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
      void reply.body?.cancel().catch(()=>{});
      return null;
    }
    const result=positive.safeParse(await reply.json());
    return result.success?result.data:null;
  }catch(cause){
    if(cause instanceof ApiError&&[404,429,502,503,504].includes(cause.status)||
      cause instanceof SyntaxError||cause instanceof TypeError||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  }
}
