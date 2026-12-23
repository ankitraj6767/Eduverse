import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
export const reviewedYearScope=z.strictObject({schoolId:id});
type Scope=z.output<typeof reviewedYearScope>;
const strip=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu;
const label=z.string().min(1).max(100).refine(v=>v===v.replace(strip,'')&&!/[\u0000\uFFFD\p{Cs}]/u.test(v));
const date=z.iso.date().refine(v=>v.length===10&&v>='1900-01-01'&&v<='9999-12-31');
const input=z.strictObject({label,startsOn:date,endsOn:date}).refine(v=>v.startsOn<=v.endsOn);
type Input=z.output<typeof input>;
const review=z.strictObject({schoolId:id,label,startsOn:date,endsOn:date,observation:z.literal('UNUSED_AT_REVIEW')});
const record=z.strictObject({id,label,startsOn:date,endsOn:date});
const state=z.discriminatedUnion('kind',[z.strictObject({kind:z.literal('initial'),scope:reviewedYearScope}),
 z.strictObject({kind:z.literal('reviewed'),scope:reviewedYearScope,input})]);
type State=z.output<typeof state>;
const hex=z.string().length(64).regex(/^[a-f0-9]{64}$/),tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const ticket=z.string().max(3000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const issuer='eduverse-web',audience='eduverse-reviewed-academic-year-creation-v1',ttl=480;
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:hex,state});
const digest=(v:unknown)=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
const invalid=()=>Error('Unverified reviewed academic year');
const root=(x:Scope)=>'/api/v1/schools/'+x.schoolId+'/academic-years';
const sameInput=(a:Input,b:Input)=>a.label===b.label&&a.startsOn===b.startsOn&&a.endsOn===b.endsOn;
const directives=new Set(['no-store','no-cache','private','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parseWire(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>3)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
  if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
  if(token[0][0]!=='"'){
   if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();
   continue;
  }
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){const name:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(name))throw invalid();set.add(name);}
 }
 return JSON.parse(raw);
}
async function wire(reply:Response,max:number,expected=200,privateResponse=true){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(value=>value.trim().toLowerCase()),
  mime=h.get('content-type')??'',age=h.get('age'),length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(reply.status!==expected||reply.redirected||h.has('content-range')||(privateResponse&&(!cache.includes('no-store')||!cache.every(value=>directives.has(value))||new Set(cache).size!==cache.length))||(age!==null&&age!=='0')||
  (coding!==undefined&&!encodings.has(coding))||(length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>max))||
  !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime)){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let bytes=0,raw='';const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const {done,value}=await reader.read();if(done)break;bytes+=value.byteLength;if(bytes>max)throw invalid();raw+=decoder.decode(value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&Number(length)!==bytes)throw invalid();
  return parseWire(raw+decoder.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}


async function same(token:string){if(await sessionToken()!==token)throw new ApiError(403);}
export async function currentYearCreationSchool(token:string,raw:Scope){
 const x=reviewedYearScope.parse(raw);await same(token);
 const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)throw new ApiError(403);
 const school=rows.find(v=>v.id===x.schoolId);
 if(!school||!['academics.read','academics.manage'].every(g=>school.permissions.includes(g)))throw new ApiError(403);return school;
}
async function seal(key:Uint8Array,token:string,value:State){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(value)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export const sealYearCreation=(key:Uint8Array,token:string,x:Scope)=>seal(key,token,{kind:'initial',scope:x});
export async function openYearCreation(key:Uint8Array,token:string,x:Scope,raw:unknown){
 if(!ticket.safeParse(raw).success||!reviewedYearScope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.parse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
   p.iat>now||p.exp<=now||p.exp<=p.iat||p.exp-p.iat>ttl||p.binding!==digest(token)||p.state.scope.schoolId!==x.schoolId)return null;
  return p.state;
 }catch{return null;}
}
export function parseYearCreation(form:FormData){
 if(['label','startsOn','endsOn','confirmed'].some(k=>form.getAll(k).length!==1)||form.get('confirmed')!=='yes')return null;
 const raw=form.get('label');if(typeof raw!=='string'||raw.length>100)return null;
 const p=input.safeParse({label:raw.replace(strip,''),startsOn:form.get('startsOn'),endsOn:form.get('endsOn')});
 return p.success?p.data:null;
}
async function nativeReview(token:string,x:Scope,p:Input){
 await currentYearCreationSchool(token,x);await same(token);
 const v=review.parse(await wire(await response(root(x)+'/creation-review',token,p,'POST'),8192));
 if(v.schoolId!==x.schoolId||!sameInput(v,p))throw invalid();
 await currentYearCreationSchool(token,x);return v;
}
export async function reviewYearCreation(key:Uint8Array,token:string,x:Scope,p:Input,initial:State){
 if(initial.kind!=='initial'||initial.scope.schoolId!==x.schoolId)throw invalid();
 input.parse(p);await nativeReview(token,x,p);
 const selected=await seal(key,token,{kind:'reviewed',scope:x,input:p});await same(token);
 return {ticket:selected,...p};
}
function checked(x:Scope,raw:State){if(raw.kind!=='reviewed'||raw.scope.schoolId!==x.schoolId)throw invalid();return raw.input;}
const attempts=new Map<string,number>();
function claim(x:Scope,p:Input){
 const now=Math.floor(Date.now()/1000);for(const [key,expires] of attempts)if(expires<now)attempts.delete(key);
 // Exact native school/label identity, deliberately independent of dates and
 // session rotation. Process-local defence only; native uniqueness is final.
 const key=digest([x.schoolId,p.label]);
 if(attempts.has(key)||attempts.size>=4096)throw invalid();attempts.set(key,now+ttl);
}
export async function observeYearCreation(token:string,x:Scope,raw:State){
 const p=checked(x,raw);await currentYearCreationSchool(token,x);await same(token);
 const v=record.parse(await wire(await response(root(x)+'/creation-observation',token,p,'POST'),8192));
 if(!sameInput(v,p))throw invalid();await currentYearCreationSchool(token,x);return v;
}
export async function confirmYearCreation(token:string,x:Scope,raw:State){
 const p=checked(x,raw);await nativeReview(token,x,p);await same(token);claim(x,p);
 const saved=record.parse(await wire(await response(root(x),token,p,'POST'),8192,201));
 if(!sameInput(saved,p))throw invalid();
 const current=await observeYearCreation(token,x,raw);if(current.id!==saved.id)throw invalid();
 return current;
}
