import 'server-only';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response} from './api';
import {sessionToken} from './auth';
import {canManageSubjectGroups} from './subject-group-contracts';
const id=z.string().length(36).regex(/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/).refine(v=>v!=='00000000-0000-0000-0000-000000000000');
export const reviewedGroupScope=z.strictObject({schoolId:id,yearId:id});
type Scope=z.output<typeof reviewedGroupScope>;
const code=z.string().min(1).max(24).regex(/^[A-Z0-9][A-Z0-9_-]{0,23}(?![\s\S])/);
const label=z.string().min(1).max(256).refine(v=>[...v].length<=80&&v===v.normalize('NFC')&&/^[\p{L}\p{N}][\p{L}\p{M}\p{N} .&()/'’+-]*(?![\s\S])/u.test(v)&&!v.toLowerCase().includes('www.'));
const strip=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu;
const neutral=z.string().min(1).max(100).refine(v=>!!v.trim()&&!/[\p{Cc}\p{Cs}]/u.test(v));
const date=z.iso.date().refine(v=>v.length===10&&v>='1900-01-01'&&v<='9999-12-31');
const year=z.strictObject({id,label:neutral,startsOn:date,endsOn:date}).refine(y=>y.startsOn<=y.endsOn);
const subject=z.strictObject({id,code,label:neutral});
const subjects=z.array(subject).min(1).max(16).refine(s=>new Set(s.map(v=>v.id)).size===s.length&&new Set(s.map(v=>v.code)).size===s.length);
const catalog=z.array(subject).max(400).refine(s=>new Set(s.map(v=>v.id)).size===s.length&&new Set(s.map(v=>v.code)).size===s.length);
const ids=z.array(id).min(1).max(16).refine(s=>new Set(s).size===s.length);
const proposal=z.strictObject({code,label,subjectIds:ids});
type Proposal=z.output<typeof proposal>;
const review=reviewedGroupScope.extend({code,label,expectedRevision:z.literal(0),subjects,observation:z.literal('UNUSED_AT_REVIEW')});
type Review=z.output<typeof review>;
const receipt=z.strictObject({code,label,state:z.literal('ACTIVE'),revision:z.literal(1)});
const detail=receipt.extend({subjects});
const fingerprint=z.string().length(64).regex(/^[a-f0-9]{64}$/);
const ticket=z.string().max(24000).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const state=z.discriminatedUnion('kind',[z.strictObject({kind:z.literal('initial'),scope:reviewedGroupScope,basis:fingerprint}),
 z.strictObject({kind:z.literal('reviewed'),scope:reviewedGroupScope,basis:fingerprint,review})]);
type State=z.output<typeof state>;
const issuer='eduverse-web',audience='eduverse-reviewed-subject-group-creation-v1',ttl=480;
const tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:fingerprint,state});
const digest=(v:unknown)=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
const equal=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
const sameScope=(a:Scope,b:Scope)=>a.schoolId===b.schoolId&&a.yearId===b.yearId;
const invalid=()=>Error('Unverified subject group creation');
const root=(x:Scope)=>'/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId;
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
async function member(token:string,x:Scope){
 await same(token);const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)throw new ApiError(403);
 const school=rows.find(v=>v.id===x.schoolId);if(!school||!canManageSubjectGroups(school.permissions))throw new ApiError(403);return school;
}
export async function groupCreationCatalogue(token:string,raw:Scope){
 const x=reviewedGroupScope.parse(raw);await member(token,x);await same(token);
 // Existing catalogue GETs do not promise a no-store response; require full
 // exact bounded wire without inventing a new native response header contract.
 const years=z.array(year).max(200).refine(v=>new Set(v.map(y=>y.id)).size===v.length)
  .parse(await wire(await response('/api/v1/schools/'+x.schoolId+'/academic-years',token),262144,200,false));
 const selected=years.find(y=>y.id===x.yearId);if(!selected)throw invalid();
 await member(token,x);await same(token);
 const rows=catalog.parse(await wire(await response(root(x)+'/subjects',token),524288,200,false));
 const school=await member(token,x);
 return {school,year:selected,subjects:rows,basis:digest([selected,[...rows].sort((a,b)=>a.id.localeCompare(b.id))])};
}
async function seal(key:Uint8Array,token:string,value:State){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(value)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export const sealGroupCreation=(key:Uint8Array,token:string,x:Scope,basis:string)=>seal(key,token,{kind:'initial',scope:x,basis});
export async function openGroupCreation(key:Uint8Array,token:string,x:Scope,raw:unknown){
 if(!ticket.safeParse(raw).success||!reviewedGroupScope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.parse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||
   p.iat>now||p.exp<=now||p.exp<=p.iat||p.exp-p.iat>ttl||p.binding!==digest(token)||!sameScope(x,p.state.scope))return null;
  return p.state;
 }catch{return null;}
}
export function parseGroupCreation(form:FormData){
 if(form.getAll('code').length!==1||form.getAll('label').length!==1||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')return null;
 const groupCode=form.get('code'),groupLabel=form.get('label');
 if(typeof groupCode!=='string'||typeof groupLabel!=='string'||groupLabel.length>256||
  !/^[A-Za-z0-9][A-Za-z0-9_-]{0,23}(?![\s\S])/.test(groupCode))return null;
 const value=proposal.safeParse({code:groupCode.toUpperCase(),label:groupLabel.replace(strip,'').normalize('NFC'),subjectIds:form.getAll('subjectId')});
 return value.success?value.data:null;
}
const groupPath=(x:Scope,c:string)=>root(x)+'/subject-groups/'+code.parse(c);
const request=(p:Proposal)=>({expectedRevision:0,label:p.label,subjectIds:p.subjectIds});
function project(c:Awaited<ReturnType<typeof groupCreationCatalogue>>,p:Proposal){
 return subjects.parse(p.subjectIds.map(id=>c.subjects.find(s=>s.id===id)));
}
function exactReview(x:Scope,v:Review,p:Proposal,selected:z.output<typeof subjects>){
 if(!sameScope(x,v)||v.code!==p.code||v.label!==p.label||!equal(v.subjects,selected))throw invalid();
}
async function nativeReview(token:string,x:Scope,p:Proposal,c:Awaited<ReturnType<typeof groupCreationCatalogue>>){
 const selected=project(c,p);await same(token);
 const v=review.parse(await wire(await response(groupPath(x,p.code)+'/creation-review',token,request(p),'POST'),32768));
 exactReview(x,v,p,selected);
 const fresh=await groupCreationCatalogue(token,x);if(fresh.basis!==c.basis)throw invalid();
 return v;
}
export async function reviewGroupCreation(key:Uint8Array,token:string,x:Scope,p:Proposal,initial:State){
 if(initial.kind!=='initial'||!sameScope(x,initial.scope))throw invalid();proposal.parse(p);
 const current=await groupCreationCatalogue(token,x);if(current.basis!==initial.basis)throw invalid();
 const v=await nativeReview(token,x,p,current);
 return {ticket:await seal(key,token,{kind:'reviewed',scope:x,basis:current.basis,review:v}),code:v.code,label:v.label,subjects:v.subjects};
}
function checked(x:Scope,raw:State){if(raw.kind!=='reviewed'||!sameScope(x,raw.scope)||!sameScope(x,raw.review))throw invalid();return raw.review;}
const attempts=new Map<string,number>();
function claim(token:string,x:Scope,c:string){
 const now=Math.floor(Date.now()/1000);for(const [key,expiry] of attempts)if(expiry<now)attempts.delete(key);
 const key=digest([token,x.schoolId,x.yearId,c]);
 if(attempts.has(key)||attempts.size>=4096)throw invalid();attempts.set(key,now+ttl);
}
export async function recoverGroupCreation(token:string,x:Scope,raw:State){
 const v=checked(x,raw);
 await groupCreationCatalogue(token,x);await same(token);
 const exact=detail.parse(await wire(await response(groupPath(x,v.code),token),32768));
 if(exact.code!==v.code||exact.label!==v.label||!equal(exact.subjects,v.subjects))throw invalid();
 await groupCreationCatalogue(token,x);await same(token);
}
export async function confirmGroupCreation(token:string,x:Scope,raw:State){
 const v=checked(x,raw);if(raw.kind!=='reviewed')throw invalid();
 const p=proposal.parse({code:v.code,label:v.label,subjectIds:v.subjects.map(s=>s.id)});
 const current=await groupCreationCatalogue(token,x);if(current.basis!==raw.basis)throw invalid();
 const fresh=await nativeReview(token,x,p,current);if(!equal(v,fresh))throw invalid();
 await same(token);claim(token,x,v.code);
 const saved=receipt.parse(await wire(await response(groupPath(x,v.code),token,request(p),'PUT'),8192,201));
 if(saved.code!==v.code||saved.label!==v.label)throw invalid();
 await recoverGroupCreation(token,x,raw);
}
