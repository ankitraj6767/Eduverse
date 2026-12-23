import 'server-only';
import {memberships,response} from './api';
import {sessionToken} from './auth';
import {hasAcademicRolloverGrants} from './academic-rollover-contracts';
import {readReviewedLearnerCapability} from './academic-rollover-learner-review-api';
import {selectedCohortScope,selectedCohortResult,selectedLearners,selectedRosterPage,selectedCohortApiPath,exactSelectedResult,
 type SelectedCohortScope} from './selected-cohort-rollover-contracts';
const LIMIT=32768;
const bad=()=>Error('Selected rollover preview unavailable');
const safeDirectives=new Set(['no-store','no-cache','max-age=0','must-revalidate','private']);
export function parseSelectedCohortJson(raw:string):unknown{
 if(new TextEncoder().encode(raw).byteLength>LIMIT)throw bad();
 const result:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;let depth=0;
 for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/gs)){
   if(token[0]==='{'||token[0]==='['){if(++depth>8)throw bad();if(token[0]==='{')objects.push(new Set());continue;}
   if(token[0]==='}'||token[0]===']'){if(--depth<0)throw bad();if(token[0]==='}')objects.pop();continue;}
   if(token[0][0]!=='"'){
     if(!/^(?:0|[1-9][0-9]*)$/.test(token[0])||!Number.isSafeInteger(Number(token[0])))throw bad();
     continue;
   }
   property.lastIndex=token.index+token[0].length;
   if(property.test(raw)){const key:string=JSON.parse(token[0]),set=objects.at(-1);if(!set||set.has(key))throw bad();set.add(key);}
 }
 return result;
}
async function privateJson(reply:Response,roster=false){
 const h=reply.headers,cache=(h.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase()),
  length=h.get('content-length'),age=h.get('age'),encoding=h.get('content-encoding')?.trim().toLowerCase();
 const acceptedCache=roster?cache.includes('no-store')&&cache.every(v=>safeDirectives.has(v))&&new Set(cache).size===cache.length:
  cache.length===1&&cache[0]==='no-store';
 if(reply.status!==200||reply.redirected||h.has('content-range')||!acceptedCache||(age!==null&&age!=='0')||
   (encoding!==undefined&&!['identity','gzip','deflate','br'].includes(encoding))||
   (length!==null&&(!/^(?:0|[1-9][0-9]{0,5})$/.test(length)||Number(length)>LIMIT))||
   !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(h.get('content-type')??'')){
   void reply.body?.cancel().catch(()=>{});throw bad();
 }
 const reader=reply.body?.getReader();if(!reader)throw bad();
 const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});let size=0,raw='';
 try{
   for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>LIMIT)throw bad();raw+=decoder.decode(value,{stream:true});}
   if((encoding===undefined||encoding==='identity')&&length!==null&&Number(length)!==size)throw bad();
   return parseSelectedCohortJson(raw+decoder.decode());
 }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function currentSelectedCohortAuthority(token:string,scope:SelectedCohortScope){
 if(!selectedCohortScope.safeParse(scope).success||await sessionToken()!==token)return null;
 const list=await memberships(token,{requireCompleteResponse:true});
 if(await sessionToken()!==token||new Set(list.map(row=>row.id)).size!==list.length)return null;
 const school=list.find(row=>row.id===scope.school);
 if(!school||!hasAcademicRolloverGrants(school.permissions))return null;
 await readReviewedLearnerCapability(token,scope.school);
 return await sessionToken()===token?school:null;
}
export async function readSelectedCohort(token:string,raw:SelectedCohortScope,known:string[]){
 const scope=selectedCohortScope.parse(raw),studentIds=selectedLearners.parse(known);
 if(!await currentSelectedCohortAuthority(token,scope)||await sessionToken()!==token)throw bad();
 const {targetYearId,targetClassId}=scope;
 const wire=await privateJson(await response(selectedCohortApiPath(scope),token,{targetYearId,targetClassId,studentIds},'POST'));
 if(await sessionToken()!==token)throw bad();
 const parsed=selectedCohortResult.safeParse(wire);
 if(!parsed.success||!exactSelectedResult(scope,studentIds,parsed.data))throw bad();
 if(!await currentSelectedCohortAuthority(token,scope)||await sessionToken()!==token)throw bad();
 return parsed.data;
}
/** Only explicit first-page read of the existing broad-authorized source roster.
 * No fallback to class assignment, no pagination discovery or lookahead row disclosure. */
export async function readSelectedCohortRoster(token:string,raw:SelectedCohortScope){
 const scope=selectedCohortScope.parse(raw),school=await currentSelectedCohortAuthority(token,scope);
 if(!school?.permissions.includes('academics.read')||await sessionToken()!==token)throw bad();
 const path='/api/v1/schools/'+scope.school+'/academic-years/'+scope.sourceYearId+'/classes/'+scope.sourceClassId+'/students?'+
  new URLSearchParams({after:'',limit:'25'});
 const page=selectedRosterPage.parse(await privateJson(await response(path,token),true));
 if(await sessionToken()!==token)throw bad();
 const current=await currentSelectedCohortAuthority(token,scope);
 if(!current?.permissions.includes('academics.read')||await sessionToken()!==token)throw bad();
 return page.slice(0,24);
}
