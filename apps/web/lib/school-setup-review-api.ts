import 'server-only';
import {z} from 'zod';
import {academicClassSchema,academicYearSchema,brandConfigurationSchema,membershipSchema,schoolIdSchema} from './contracts';
import {subjectSchema,termSchema} from './curriculum-contracts';
import {CAMPUS_PAGE_SIZE,parseCampusPage} from './campus-directory-contracts';
import {homepageCmsWorkspace} from './homepage-cms-contracts';
import {moduleSettingSchema} from './school-module-contracts';
import {ApiError,response} from './api';
import {FEES_MANAGE,FEE_PAGE_SIZE,feeSummarySchema} from './fee-plan-contracts';
import {EXAMS_MANAGE} from './exam-contracts';
import {SCALE_PAGE,scaleSummarySchema} from './grading-scale-contracts';
import {parseExactPageJson} from './custom-page-private-wire';
import {pipelineSummary} from './admission-contracts';
import {managedFormSchema} from './managed-admission-form-contracts';
import {sessionToken} from './auth';
import {ACADEMIC_PROGRAMS_DRAFT,academicProgramsDraft} from './academic-programs-draft-contracts';

type SetupRead<T>={kind:'available';data:T}|{kind:'unavailable'|'forbidden'};
class InvalidSetupResponse extends Error {}
const base=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school);
function unique<T>(rows:T[],by:(item:T)=>string){
  if(new Set(rows.map(by)).size!==rows.length)throw new InvalidSetupResponse();
  return rows;
}
async function evidence<T>(token:string,path:string,read:(json:unknown)=>T):Promise<SetupRead<T>>{
  return privateReview(token,path,read);
}

export const setupBrand=(token:string,school:string,slug:string)=>evidence(token,base(school)+'/branding',json=>{
  const value=brandConfigurationSchema.strict().parse(json);
  if(value.slug!==slug)throw new InvalidSetupResponse();
  return value;
});

export const setupHomepage=(token:string,school:string)=>evidence(token,base(school)+'/website/homepage',json=>{
  const {revision,draft,published}=homepageCmsWorkspace.parse(json);
  return {revision,hasDraft:draft!==null,draftBlocks:draft?.blocks.length??0,draftMatches:draft!==null&&draft.id===published?.id,
    publishedBlocks:published?.blocks.length??0};
});

export const setupModules=(token:string,school:string)=>evidence(token,base(school)+'/modules',json=>
  unique(z.array(moduleSettingSchema.strict()).max(100).parse(json),row=>row.key));

export const setupCampus=(token:string,school:string)=>evidence(token,base(school)+'/campuses?limit='+String(CAMPUS_PAGE_SIZE+1),json=>{
  // Campus parser verifies the entire ordered bounded page. Don't report the total or labels.
  let page;
  try{page=parseCampusPage(json);}catch{throw new InvalidSetupResponse();}
  return {someActive:page.rows.some(row=>row.state==='ACTIVE'),more:!!page.next,recordCount:page.rows.length};
});

export const setupYears=(token:string,school:string)=>evidence(token,base(school)+'/academic-years',json=>
  unique(z.array(academicYearSchema.strict()).max(200).parse(json),row=>row.id).map(row=>{
    if(row.startsOn>row.endsOn)throw new InvalidSetupResponse();
    return row;
  }));

type Year=z.output<typeof academicYearSchema>;
export function setupYearDetails(token:string,school:string,year:Year){
  const path=base(school)+'/academic-years/'+schoolIdSchema.parse(year.id);
  return Promise.all([
    evidence(token,path+'/terms',json=>{
      const rows=unique(z.array(termSchema).max(100).parse(json),row=>row.id);
      if(rows.some(row=>row.startsOn<year.startsOn||row.endsOn>year.endsOn))throw new InvalidSetupResponse();
      return rows.length;
    }),
    evidence(token,path+'/classes',json=>{
      const rows=unique(z.array(academicClassSchema.strict()).max(400).parse(json),row=>row.id);
      if(rows.some(row=>row.yearId!==year.id))throw new InvalidSetupResponse();
      return rows.length;
    }),
    evidence(token,path+'/subjects',json=>unique(z.array(subjectSchema.strict()).max(400).parse(json),row=>row.id).length),
  ]);
}

type CountReview={count:number;more:boolean};
export type ConfigurationReview=SetupRead<CountReview>|{kind:'disabled'};
type ConfigurationSchool=z.output<typeof membershipSchema>;
type ModuleReview=SetupRead<z.output<typeof moduleSettingSchema>[]>;

// Only existing private summary routes; no detail, invoice, band, mark or student record.
const setupCache=new Set(['no-store','private','no-cache','must-revalidate','max-age=0']);
const setupEncodings=new Set(['identity','gzip','br','deflate']);
const setupBytes=128*1024;
async function privateSetupJson(token:string,path:string,limit=setupBytes):Promise<unknown>{
  const result=await response(path,token);
  const h=result.headers,media=h.get('content-type')?.trim()??'';
  const cache=(h.get('cache-control')??'').split(',').map(value=>value.trim().toLowerCase());
  const age=h.get('age'),length=h.get('content-length'),coding=h.get('content-encoding')?.trim().toLowerCase();
  if(result.status!==200||result.redirected||h.has('Content-Range')||!cache.includes('no-store')||
      cache.some(v=>!setupCache.has(v))||new Set(cache).size!==cache.length||
      (age!==null&&age!=='0')||(coding!==undefined&&!setupEncodings.has(coding))||
      (length!==null&&(!/^(?:0|[1-9][0-9]{0,5})$/.test(length)||Number(length)>limit))||
      !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)||!result.body){
    void result.body?.cancel().catch(()=>{});throw new InvalidSetupResponse();
  }
  const reader=result.body.getReader(),decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
  let done=false,timer:ReturnType<typeof setTimeout>|undefined;
  const read=async()=>{
    let raw='',bytes=0;
    while(true){
      const part=await reader.read();
      if(part.done){done=true;break;}
      bytes+=part.value.byteLength;
      if(bytes>limit)throw new InvalidSetupResponse();
      raw+=decoder.decode(part.value,{stream:true});
    }
    if((!coding||coding==='identity')&&length!==null&&bytes!==Number(length))throw new InvalidSetupResponse();
    return parseExactPageJson(raw+decoder.decode(),limit);
  };
  try{
    return await Promise.race([read(),new Promise<never>((_,reject)=>{timer=setTimeout(()=>reject(new InvalidSetupResponse()),8_000);})]);
  }catch{throw new InvalidSetupResponse();}
  finally{
    if(timer!==undefined)clearTimeout(timer);
    if(!done)void reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}

async function privateReview<T>(token:string,path:string,parse:(json:unknown)=>T,limit=setupBytes):Promise<SetupRead<T>>{
  try{return {kind:'available',data:parse(await privateSetupJson(token,path,limit))};}
  catch(error){
    if(error instanceof ApiError&&[403,404].includes(error.status))return {kind:'forbidden'};
    if(error instanceof ApiError&&(error.status===429||error.status>=500)||error instanceof InvalidSetupResponse||
      error instanceof z.ZodError||error instanceof TypeError||error instanceof DOMException&&error.name==='TimeoutError')
      return {kind:'unavailable'};
    throw error;
  }
}
function orderedPage<T extends {id:string}>(rows:T[],limit:number):CountReview{
  const ids=rows.map(row=>row.id);
  if(ids.some((id,index)=>id!==id.toLowerCase()||index>0&&ids[index-1]>=id))throw new InvalidSetupResponse();
  return {count:Math.min(limit,rows.length),more:rows.length>limit};
}
const configurationPaths=[
  {grant:FEES_MANAGE,module:'fees',path:'/fee-plans',limit:FEE_PAGE_SIZE},
  {grant:EXAMS_MANAGE,module:'exams',path:'/exam-grading-scales',limit:SCALE_PAGE},
] as const;
function configurationRead(token:string,school:string,index:number):Promise<SetupRead<CountReview>>{
  const config=configurationPaths[index];
  const path=base(school)+config.path+'?limit='+String(config.limit+1);
  if(index===0)return privateReview(token,path,json=>
    orderedPage(z.array(feeSummarySchema.strict()).max(config.limit+1).parse(json),config.limit));
  return privateReview(token,path,json=>{
    const rows=unique(z.array(scaleSummarySchema.strict()).max(config.limit+1).parse(json),row=>row.key);
    return orderedPage(rows,config.limit);
  });
}
export function setupCurrentMembership(token:string,school:ConfigurationSchool):Promise<SetupRead<ConfigurationSchool>>{
  return privateReview(token,'/api/v1/me/schools',json=>{
    const rows=unique(z.array(membershipSchema.strict()).max(400).parse(json),row=>row.id.toLowerCase());
    const exact=rows.find(row=>row.id===school.id&&row.slug===school.slug&&row.displayName===school.displayName);
    if(!exact||new Set(exact.permissions).size!==exact.permissions.length)throw new InvalidSetupResponse();
    return exact;
  });
}

// Fixed private draft only. Project saved revision/count; never return draft text.
export async function setupAcademicPrograms(token:string,school:ConfigurationSchool)
  :Promise<SetupRead<{revision:number;blockCount:number}>>{
  if(!school.permissions.includes(ACADEMIC_PROGRAMS_DRAFT))return {kind:'forbidden'};
  const before=await setupCurrentMembership(token,school);
  if(before.kind!=='available')return {kind:before.kind};
  if(!before.data.permissions.includes(ACADEMIC_PROGRAMS_DRAFT)||token!==await sessionToken())return {kind:'forbidden'};
  return privateReview(token,base(school.id)+'/website/pages/academic-programs/draft',json=>{
    const {revision,draft}=academicProgramsDraft.parse(json);
    return {revision,blockCount:draft?.blocks.length??0};
  },48*1024);
}

export async function setupConfigurationPolicies(token:string,school:ConfigurationSchool,modules:ModuleReview|undefined)
  :Promise<[ConfigurationReview|undefined,ConfigurationReview|undefined]>{
  const selected=configurationPaths.map(config=>{
    const disabled=school.permissions.includes('schools.modules.manage')&&modules?.kind==='available'&&
      modules.data.some(row=>row.key===config.module&&!row.enabled);
    return {config,disabled,allowed:school.permissions.includes(config.grant)};
  });
  if(!selected.some(row=>row.disabled||row.allowed))return [undefined,undefined];
  const before=await setupCurrentMembership(token,school);
  const pending=selected.map(async({config,disabled,allowed},index):Promise<ConfigurationReview|undefined>=>{
    if(!disabled&&!allowed)return undefined;
    if(before.kind!=='available')return {kind:before.kind};
    if(disabled&&before.data.permissions.includes('schools.modules.manage')){
      const current=await privateReview(token,base(school.id)+'/modules',json=>
        unique(z.array(moduleSettingSchema.strict()).max(100).parse(json),row=>row.key));
      if(current.kind!=='available')return {kind:current.kind};
      return current.data.some(row=>row.key===config.module&&!row.enabled)?{kind:'disabled'}:{kind:'unavailable'};
    }
    if(!allowed||!before.data.permissions.includes(config.grant))return {kind:'forbidden'};
    return configurationRead(token,school.id,index);
  });
  const reviews=await Promise.all(pending);
  const after=await setupCurrentMembership(token,school);
  return reviews.map((review,index)=>{
    if(!review)return undefined;
    if(after.kind!=='available')return {kind:after.kind};
    const required=review.kind==='disabled'?'schools.modules.manage':selected[index].config.grant;
    return after.data.permissions.includes(required)?review:{kind:'forbidden'};
  }) as [ConfigurationReview|undefined,ConfigurationReview|undefined];
}

export const SETUP_ADMISSIONS_CONFIGURE='admissions.configure';
const ADMISSION_CONFIGURATION_LIMIT=100;
type AdmissionsConfigurationCount={pipelines:number;forms:number;enabledForms:number};

// The existing catalogue GETs are bounded to 100. Use the private envelope
// and discard all definition content, not applicant or submission records.
const setupFormSchema=managedFormSchema.strict().extend({
  questions:z.array(managedFormSchema.shape.questions.element.strict()).max(8)
    .refine(questions=>new Set(questions.map(question=>question.key)).size===questions.length),
});
function configurationIds<T extends {id:string}>(rows:T[]){
  if(rows.some(row=>row.id!==row.id.toLowerCase()))throw new InvalidSetupResponse();
  return unique(rows,row=>row.id);
}
export async function setupAdmissionsConfiguration(token:string,school:ConfigurationSchool)
  :Promise<SetupRead<AdmissionsConfigurationCount>>{
  if(!school.permissions.includes(SETUP_ADMISSIONS_CONFIGURE)||token!==await sessionToken())return {kind:'forbidden'};
  const before=await setupCurrentMembership(token,school);
  if(before.kind!=='available')return {kind:before.kind};
  if(!before.data.permissions.includes(SETUP_ADMISSIONS_CONFIGURE)||token!==await sessionToken())return {kind:'forbidden'};
  const [pipelines,forms]=await Promise.all([
    privateReview(token,base(school.id)+'/admission-pipelines',json=>
      configurationIds(z.array(pipelineSummary.strict()).max(ADMISSION_CONFIGURATION_LIMIT).parse(json)).length),
    privateReview(token,base(school.id)+'/admission-forms',json=>{
      const rows=unique(configurationIds(z.array(setupFormSchema).max(ADMISSION_CONFIGURATION_LIMIT).parse(json)),row=>row.formKey);
      if(rows.some(row=>row.pipelineId!==row.pipelineId.toLowerCase()))throw new InvalidSetupResponse();
      return {forms:rows.length,enabledForms:rows.filter(row=>row.enabled).length};
    }),
  ]);
  if(token!==await sessionToken())return {kind:'forbidden'};
  if(pipelines.kind==='forbidden'||forms.kind==='forbidden')return {kind:'forbidden'};
  if(pipelines.kind!=='available'||forms.kind!=='available')return {kind:'unavailable'};
  // A form can reference a valid pipeline outside the capped list. Do not
  // infer absence or cross-record integrity from the two independently read pages.
  return {kind:'available',data:{pipelines:pipelines.data,...forms.data}};
}
