import 'server-only';
import {ApiError,memberships,response} from './api';
import {decodeJwt} from 'jose';
import {canCopyTermCatalogue,catalogueCopyPath,catalogueCopyReview,catalogueCopyReceipt,provesNativeCatalogueReview,provesNativeCatalogueReceipt,catalogueNativeOperation,termOptions,matchesOptions,matchesTermOptionsComparison,catalogueCopyScope,termPlan,planFromReview,matchesExplicitReview,
  recoveryFor,type CatalogueCopyScope,type CatalogueCopyRecovery,type CatalogueCopyReview,type TermPlan,type TermOptions} from './academic-term-catalogue-plan-contracts';
import type {ConfigurationComparison} from './academic-configuration-comparison-contracts';


function catalogueActor(token:string){
  const actor=decodeJwt(token).sub;
  if(typeof actor!=='string'||!actor.trim()||actor.length>255||[...actor].some(c=>c==='\u0000'||(c.length===1&&/[\ud800-\udfff]/.test(c))))throw Error('Invalid authenticated actor');
  return actor;
}
export function termPlanEnabled(){return process.env.EDUVERSE_REVIEWED_TERM_CATALOGUE_PLAN_ENABLED==='true';}
export async function currentCatalogueCopyAuthority(token:string,school:string){
  if(!termPlanEnabled())return false;
  catalogueActor(token);
  const rows=await memberships(token,{requireCompleteResponse:true});
  if(new Set(rows.map(row=>row.id)).size!==rows.length)return false;
  const exact=rows.find(row=>row.id===school);
  return !!exact&&canCopyTermCatalogue(exact.permissions);
}
export class UnverifiedCatalogueCopy extends ApiError{constructor(){super(502);}}
const bound=96_000;
// Same strict no-store, duplicate-field and UTF-8 checks as the small
// learner-review decoder, with an explicitly bounded full catalogue body.
export async function cataloguePrivateJson(res:Response,statuses:readonly number[]):Promise<unknown>{
  const fail=()=>new UnverifiedCatalogueCopy(),length=res.headers.get('content-length'),age=res.headers.get('age'),
    encoding=res.headers.get('content-encoding')?.trim().toLowerCase(),identity=encoding===undefined||encoding==='identity';
  if(!statuses.includes(res.status)||res.redirected||res.headers.has('content-range')||
    res.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||(age!==null&&age!=='0')||
    (encoding!==undefined&&!['identity','gzip','deflate','br'].includes(encoding))||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(res.headers.get('content-type')?.trim()??'')||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>bound))||!res.body){
    void res.body?.cancel().catch(()=>{});throw fail();
  }
  const reader=res.body.getReader(),bytes=new Uint8Array(bound);let offset=0;
  try{
    for(;;){const {done,value}=await reader.read();if(done)break;
      if(value.byteLength>bound-offset)throw fail();bytes.set(value,offset);offset+=value.byteLength;}
    if(identity&&length!==null&&offset!==Number(length))throw fail();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const name:string=JSON.parse(token[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw fail();fields.add(name);
    }
    return parsed;
  }catch{throw fail();}finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}
export async function readTermOptions(token:string,scope:CatalogueCopyScope){
  if(!termPlanEnabled())throw new UnverifiedCatalogueCopy();
  const parsed=termOptions.safeParse(await cataloguePrivateJson(await response(catalogueCopyPath(scope)+'/options',token),[200]));
  if(!parsed.success||!matchesOptions(scope,parsed.data))throw new UnverifiedCatalogueCopy();
  return parsed.data;
}
export async function readCatalogueCopyReview(token:string,scope:CatalogueCopyScope,plan:TermPlan,options:TermOptions){
  if(!termPlanEnabled()||!matchesOptions(scope,options))throw new UnverifiedCatalogueCopy();
  const raw=await cataloguePrivateJson(await response(catalogueCopyPath(scope)+'/review',token,termPlan.parse(plan),'POST'),[200]);
  const proof=catalogueCopyReview.safeParse(raw);
  if(!proof.success||!provesNativeCatalogueReview(catalogueActor(token),scope,proof.data)||!matchesExplicitReview(options,plan,proof.data))throw new UnverifiedCatalogueCopy();
  return proof.data;
}
export async function submitCatalogueCopy(token:string,scope:CatalogueCopyScope,review:CatalogueCopyReview){
  if(!termPlanEnabled())throw new UnverifiedCatalogueCopy();
  const actor=catalogueActor(token);
  if(!provesNativeCatalogueReview(actor,scope,review))throw new UnverifiedCatalogueCopy();
  const recovery=recoveryFor(review);
  const raw=await cataloguePrivateJson(await response(catalogueCopyPath(scope)+'/confirm',token,{...recovery,...planFromReview(review)},'POST'),[200,201]);
  const receipt=catalogueCopyReceipt.safeParse(raw);
  if(!receipt.success||!provesNativeCatalogueReceipt(actor,scope,recovery,receipt.data,review))throw new UnverifiedCatalogueCopy();
  return receipt.data;
}
export async function readCatalogueCopyReceipt(token:string,scope:CatalogueCopyScope,recovery:CatalogueCopyRecovery,review?:CatalogueCopyReview){
  if(!termPlanEnabled())throw new UnverifiedCatalogueCopy();
  const actor=catalogueActor(token);
  const {reviewedSchoolDay,reviewedTimezone,expectedFingerprint,operationId}=recovery;
  if(operationId!==catalogueNativeOperation(actor,scope,expectedFingerprint)||review&&!provesNativeCatalogueReview(actor,scope,review))throw new UnverifiedCatalogueCopy();
  const raw=await cataloguePrivateJson(await response(catalogueCopyPath(scope)+'/receipts/'+operationId+'?'+
    new URLSearchParams({reviewedSchoolDay,reviewedTimezone,expectedFingerprint}),token),[200]);
  const receipt=catalogueCopyReceipt.safeParse(raw);
  if(!receipt.success||!provesNativeCatalogueReceipt(catalogueActor(token),scope,recovery,receipt.data,review))throw new UnverifiedCatalogueCopy();
  return receipt.data;
}


// Only GET the authoritative native options. A status from an authorized
// conflict/bounded request can offer receipt recovery, never a new plan.
export async function termPlanNavigation(token:string,rawScope:CatalogueCopyScope,comparison:ConfigurationComparison,
  currentToken:()=>Promise<string|null|undefined>):Promise<'plan'|'receipt'|null>{
  if(!termPlanEnabled())return null;
  const scope=catalogueCopyScope.safeParse(rawScope);
  if(!scope.success||comparison.schoolId!==scope.data.school||comparison.source.id!==scope.data.sourceYearId||comparison.target.id!==scope.data.targetYearId)return null;
  const authorized=async()=>await currentToken()===token&&await currentCatalogueCopyAuthority(token,scope.data.school)&&await currentToken()===token;
  try{
    if(!await authorized())return null;
    let mode:'plan'|'receipt';
    try{
      const options=await readTermOptions(token,scope.data);
      if(!matchesTermOptionsComparison(options,comparison))return null;
      mode='plan';
    }catch(cause){
      if(!(cause instanceof ApiError&&[409,422].includes(cause.status)))return null;
      mode='receipt';
    }
    return await authorized()?mode:null;
  }catch{return null;}
}
