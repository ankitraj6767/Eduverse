import 'server-only';
import {createHash} from 'node:crypto';
import {decodeJwt,EncryptJWT,jwtDecrypt} from 'jose';
import {z} from 'zod';
import {ApiError,memberships,response,academicClasses} from './api';
import {assignedClasses} from './assigned-class-api';
import {sessionToken} from './auth';
import {homeworkOptions} from './homework-api';
import {exactHomeworkScopeSchema,exactHomeworkIdSchema,HOMEWORK_MANAGE,type HomeworkScope} from './homework-contracts';
const id=exactHomeworkIdSchema,scope=exactHomeworkScopeSchema;
const nonce=z.uuid({version:'v4'}).refine(v=>id.safeParse(v).success);
const day=z.iso.date().refine(v=>v.length===10&&v>='0001-01-01');
const rawText=(n:number)=>z.string().min(1).max(n).refine(v=>!!v.trim()&&!/[\u0000\uFFFD\p{Cs}]/u.test(v));
const javaEdgeWhitespace=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/g;
const normalized=(v:string)=>v.replace(javaEdgeWhitespace,'').trim();
const intent= z.strictObject({termId:id,subjectId:id,dueOn:day,title:rawText(140),instructions:rawText(4000)})
 .refine(v=>v.title===normalized(v.title)&&v.instructions===normalized(v.instructions));
type Intent=z.output<typeof intent>;
const fingerprint=z.string().regex(/^[a-f0-9]{64}(?![\s\S])/);
const review=scope.extend({termId:id,subjectId:id,termStartsOn:day,termEndsOn:day,dueOn:day,title:rawText(140),instructions:rawText(4000),
 operationId:nonce,expectedFingerprint:fingerprint});
type Review=z.output<typeof review>;
const receipt=scope.extend({operationId:nonce,homeworkId:id,intentFingerprint:fingerprint});
const state=z.discriminatedUnion('kind',[
 z.strictObject({kind:z.literal('initial'),scope,catalogueDigest:fingerprint}),
 z.strictObject({kind:z.literal('reviewed'),scope,review}),
]);
type State=z.output<typeof state>;
const issuer='eduverse-web',audience='eduverse-reviewed-homework-creation-v1',ttl=480;
const tick=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const claims=z.strictObject({iss:z.literal(issuer),aud:z.literal(audience),iat:tick,exp:tick,binding:fingerprint,state});
// Review content is bounded by native title/instructions size and stored once,
// only in an encrypted in-memory action selection, never a navigation URL.
const ticket=z.string().max(48*1024).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+(?![\s\S])/);
const digest=(v:string)=>createHash('sha256').update(v).digest('hex');
type Catalogue=Awaited<ReturnType<typeof homeworkOptions>>;
const sort=<T extends {id:string}>(v:T[])=>[...v].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
const catalogueDigest=(v:Catalogue)=>digest(JSON.stringify({terms:sort(v.terms),subjects:sort(v.subjects),canManage:v.canManage}));
export const sameReviewedHomeworkCatalogue=(a:Catalogue,b:Catalogue)=>catalogueDigest(a)===catalogueDigest(b);
const sameScope=(a:HomeworkScope,b:HomeworkScope)=>a.schoolId===b.schoolId&&a.yearId===b.yearId&&a.classId===b.classId;
function proposal(v:Review):Intent{return intent.parse({termId:v.termId,subjectId:v.subjectId,dueOn:v.dueOn,title:v.title,instructions:v.instructions});}
const sameIntent=(a:Intent,b:Intent)=>a.termId===b.termId&&a.subjectId===b.subjectId&&a.dueOn===b.dueOn&&a.title===b.title&&a.instructions===b.instructions;
function actor(token:string){
 const sub=decodeJwt(token).sub;if(typeof sub!=='string'||!sub.trim()||sub.length>255||/[\p{Cc}\p{Cs}]/u.test(sub))throw invalid();return sub;
}
function framed(domain:string,subject:string,x:HomeworkScope,op:string,values:string[]=[]){
 const hash=createHash('sha256');for(const value of [domain,subject,x.schoolId,x.yearId,x.classId,op,...values]){
  const bytes=Buffer.from(value,'utf8'),len=Buffer.alloc(4);len.writeInt32BE(bytes.length);hash.update(len);hash.update(bytes);
 }
 return hash.digest();
}
export function homeworkCreationFingerprint(subject:string,x:HomeworkScope,op:string,p:Intent){
 return framed('eduverse:homework-creation-intent-v1',subject,x,op,[p.termId,p.subjectId,p.dueOn,p.title,p.instructions]).toString('hex');
}
export function homeworkCreationId(subject:string,x:HomeworkScope,op:string){
 const hash=framed('eduverse:homework-creation-row-v1',subject,x,op);hash[6]=(hash[6]&15)|128;hash[8]=(hash[8]&63)|128;
 const hex=hash.subarray(0,16).toString('hex');return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20,32)].join('-');
}
const root=(x:HomeworkScope)=>'/api/v1/schools/'+x.schoolId+'/academic-years/'+x.yearId+'/classes/'+x.classId+'/homework/reviewed-creation';
const invalid=()=>Error('Unverified reviewed homework creation');
const directives=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const encodings=new Set(['identity','gzip','br','deflate']);
function parse(raw:string):unknown{
 const objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
  if(token[0]==='{'||token[0]==='['){if(++depth>8)throw invalid();if(token[0]==='{')objects.push(new Set());continue;}
  if(token[0]==='}'||token[0]===']'){if(--depth<0)throw invalid();if(token[0]==='}')objects.pop();continue;}
  if(token[0][0]!=='"'){if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw invalid();continue;}
  property.lastIndex=token.index+token[0].length;
  if(property.test(raw)){const key:string=JSON.parse(token[0]),object=objects.at(-1);if(!object||object.has(key))throw invalid();object.add(key);}
 }
 return JSON.parse(raw);
}
async function wire(reply:Response,max:number,expected:readonly number[]=[200]){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),length=h.get('content-length'),
  age=h.get('age'),coding=h.get('content-encoding')?.trim().toLowerCase();
 if(!expected.includes(reply.status)||reply.redirected||h.has('content-range')||!cache.includes('no-store')||
   new Set(cache).size!==cache.length||!cache.every(v=>directives.has(v))||(age!==null&&age!=='0')||
   (coding!==undefined&&!encodings.has(coding))||
   (length!==null&&(!/^(?:0|[1-9][0-9]{0,6})$/.test(length)||Number(length)>max))||
   !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??'')){
  void reply.body?.cancel().catch(()=>{});throw invalid();
 }
 const reader=reply.body?.getReader();if(!reader)throw invalid();
 try{
  let raw='',bytes=0;const utf8=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  for(;;){const part=await reader.read();if(part.done)break;bytes+=part.value.byteLength;if(bytes>max)throw invalid();raw+=utf8.decode(part.value,{stream:true});}
  if((!coding||coding==='identity')&&length!==null&&bytes!==Number(length))throw invalid();
  return parse(raw+utf8.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}



async function same(token:string){if(await sessionToken()!==token)throw new ApiError(403);}
async function member(token:string,x:HomeworkScope){
 await same(token);const rows=await memberships(token,{requireCompleteResponse:true});await same(token);
 if(rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length)throw new ApiError(403);
 const school=rows.find(v=>v.id===x.schoolId);if(!school?.permissions.includes(HOMEWORK_MANAGE))throw new ApiError(403);return school;
}
export async function currentReviewedHomeworkCatalogue(token:string,raw:HomeworkScope){
 const x=scope.parse(raw);await member(token,x);await same(token);
 const catalogue=await homeworkOptions(token,x,{complete:true});
 if(!catalogue.canManage||[catalogue.terms,catalogue.subjects].some(rows=>rows.some(v=>!id.safeParse(v.id).success)||new Set(rows.map(v=>v.id)).size!==rows.length))throw new ApiError(403);
 const school=await member(token,x);return {school,catalogue};
}
// Use exactly the same existing class-choice authority as the legacy homework
// workspace. These labels describe the selected class, not new discovery rights.
export async function reviewedHomeworkClassLabel(token:string,x:HomeworkScope){
 const current=await member(token,x);
 if(current.permissions.includes('academics.read')){
  const rows=await academicClasses(token,x.schoolId,x.yearId);
  if(rows.some(v=>!id.safeParse(v.id).success||v.yearId!==x.yearId)||new Set(rows.map(v=>v.id)).size!==rows.length)throw invalid();
  await member(token,x);
  const exact=rows.find(v=>v.id===x.classId);return exact?exact.label+' · Section '+exact.section:null;
 }
 const rows=await assignedClasses(token,x.schoolId,{requireCompleteResponse:true});
 if(rows.some(v=>!id.safeParse(v.yearId).success||!id.safeParse(v.classId).success)||new Set(rows.map(v=>v.yearId+'/'+v.classId)).size!==rows.length)throw invalid();
 await member(token,x);
 const exact=rows.find(v=>v.yearId===x.yearId&&v.classId===x.classId);return exact?exact.label+' · Section '+exact.section+' · '+exact.yearLabel:null;
}
async function seal(key:Uint8Array,token:string,v:State){
 const now=Math.floor(Date.now()/1000);
 return ticket.parse(await new EncryptJWT({binding:digest(token),state:state.parse(v)}).setProtectedHeader({alg:'dir',enc:'A256GCM'})
  .setIssuer(issuer).setAudience(audience).setIssuedAt(now).setExpirationTime(now+ttl).encrypt(key));
}
export const sealInitialHomeworkCreation=(key:Uint8Array,token:string,x:HomeworkScope,c:Catalogue)=>seal(key,token,{kind:'initial',scope:x,catalogueDigest:catalogueDigest(c)});
export async function openHomeworkCreation(key:Uint8Array,token:string,x:HomeworkScope,raw:unknown){
 if(!ticket.safeParse(raw).success||!scope.safeParse(x).success)return null;
 try{
  const {payload,protectedHeader}=await jwtDecrypt(ticket.parse(raw),key,{issuer,audience,keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iss','aud','iat','exp'],maxTokenAge:ttl});
  const p=claims.safeParse(payload),now=Math.floor(Date.now()/1000);
  if(Object.keys(protectedHeader).sort().join(',')!=='alg,enc'||protectedHeader.alg!=='dir'||protectedHeader.enc!=='A256GCM'||!p.success||
   p.data.iat>now||p.data.exp<=now||p.data.exp<=p.data.iat||p.data.exp-p.data.iat>ttl||p.data.binding!==digest(token)||!sameScope(x,p.data.state.scope))return null;
  return p.data.state;
 }catch{return null;}
}
export function parseHomeworkCreationIntent(form:FormData){
 const fields=['termId','subjectId','dueOn','title','instructions','confirmed'];
 if(fields.some(k=>form.getAll(k).length!==1)||form.get('confirmed')!=='yes')return null;
 const title=form.get('title'),instructions=form.get('instructions');
 if(typeof title!=='string'||typeof instructions!=='string'||title.length>140||instructions.length>4000||/[\u0000\uFFFD\p{Cs}]/u.test(title+instructions))return null;
 const p=intent.safeParse({termId:form.get('termId'),subjectId:form.get('subjectId'),dueOn:form.get('dueOn'),title:normalized(title),instructions:normalized(instructions)});
 return p.success?p.data:null;
}
function validTerm(c:Catalogue,p:Intent){
 const term=c.terms.find(v=>v.id===p.termId),subject=c.subjects.find(v=>v.id===p.subjectId);
 if(!term||!subject||p.dueOn<term.startsOn||p.dueOn>term.endsOn)throw invalid();return {term,subject};
}
export async function reviewHomeworkCreation(key:Uint8Array,token:string,x:HomeworkScope,p:Intent,initial:State){
 if(initial.kind!=='initial'||!sameScope(x,initial.scope))throw invalid();intent.parse(p);
 const {catalogue}=await currentReviewedHomeworkCatalogue(token,x);
 if(catalogueDigest(catalogue)!==initial.catalogueDigest)throw invalid();
 const {term,subject}=validTerm(catalogue,p);
 await same(token);
 const v=review.parse(await wire(await response(root(x)+'/review',token,p,'POST'),64*1024));
 const fresh=await currentReviewedHomeworkCatalogue(token,x);
 if(!sameReviewedHomeworkCatalogue(catalogue,fresh.catalogue))throw invalid();
 if(!sameScope(x,v)||!sameIntent(proposal(v),p)||v.termStartsOn!==term.startsOn||v.termEndsOn!==term.endsOn||
   v.expectedFingerprint!==homeworkCreationFingerprint(actor(token),x,v.operationId,p))throw invalid();
 const selected=await seal(key,token,{kind:'reviewed',scope:x,review:v});
 return {ticket:selected,term:term.label,subject:subject.code+' · '+subject.label,title:v.title,instructions:v.instructions,dueOn:v.dueOn};
}
function validReviewed(token:string,x:HomeworkScope,v:State){
 if(v.kind!=='reviewed'||!sameScope(x,v.scope)||!sameScope(x,v.review)||
 v.review.expectedFingerprint!==homeworkCreationFingerprint(actor(token),x,v.review.operationId,proposal(v.review)))throw invalid();
 return v.review;
}
function exactReceipt(token:string,x:HomeworkScope,v:Review,raw:unknown){
 const r=receipt.parse(raw);
 if(!sameScope(x,r)||r.operationId!==v.operationId||r.homeworkId!==homeworkCreationId(actor(token),x,v.operationId)||r.intentFingerprint!==v.expectedFingerprint)
  throw invalid();
}
const attempts=new Map<string,number>();
function claim(token:string,x:HomeworkScope,operation:string){
 const now=Math.floor(Date.now()/1000);
 for(const [k,expiry] of attempts)if(expiry<now)attempts.delete(k);
 const key=digest(JSON.stringify([digest(token),x.schoolId,x.yearId,x.classId,operation]));
 // Defense in depth within this process only. Never clear on unknown or success;
 // expiry exceeds the original ticket lifetime, and native durable operation is final.
 if(attempts.has(key)||attempts.size>=4096)throw invalid();attempts.set(key,now+ttl);
}
async function verifyReceipt(token:string,x:HomeworkScope,v:Review){
 await currentReviewedHomeworkCatalogue(token,x);
 exactReceipt(token,x,v,await wire(await response(root(x)+'/receipts/'+v.operationId,token),4096));
 await currentReviewedHomeworkCatalogue(token,x);
 // Receipt is native exact immutable creation evidence, not current draft/publication.
}
export async function confirmHomeworkCreation(token:string,x:HomeworkScope,raw:State){
 const v=validReviewed(token,x,raw),p=proposal(v),{catalogue}=await currentReviewedHomeworkCatalogue(token,x);
 const {term}=validTerm(catalogue,p);
 if(term.startsOn!==v.termStartsOn||term.endsOn!==v.termEndsOn)throw invalid();
 await same(token);claim(token,x,v.operationId);
 exactReceipt(token,x,v,await wire(await response(root(x)+'/confirm',token,{...p,operationId:v.operationId,expectedFingerprint:v.expectedFingerprint},'POST'),4096,[200,201]));
 await verifyReceipt(token,x,v);
}
export async function recoverHomeworkCreation(token:string,x:HomeworkScope,raw:State){
 await verifyReceipt(token,x,validReviewed(token,x,raw));
}
