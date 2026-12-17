import 'server-only';
import {z} from 'zod';
import {academicClassSchema,academicYearSchema,brandConfigurationSchema,schoolIdSchema} from './contracts';
import {subjectSchema,termSchema} from './curriculum-contracts';
import {CAMPUS_PAGE_SIZE,parseCampusPage} from './campus-directory-contracts';
import {homepageCmsWorkspace} from './homepage-cms-contracts';
import {moduleSettingSchema} from './school-module-contracts';
import {staffTerminologyView} from './staff-terminology-contracts';
import {ApiError,response} from './api';

type SetupRead<T>={kind:'available';data:T}|{kind:'unavailable'|'forbidden'};
class InvalidSetupResponse extends Error {}
const base=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school);
function unique<T>(rows:T[],by:(item:T)=>string){
  if(new Set(rows.map(by)).size!==rows.length)throw new InvalidSetupResponse();
  return rows;
}
async function evidence<T>(token:string,path:string,read:(json:unknown)=>T):Promise<SetupRead<T>>{
  try{
    const result=await response(path,token);
    if(result.status!==200||result.headers.has('Content-Range')){
      await result.body?.cancel().catch(()=>{});
      return {kind:'unavailable'};
    }
    const json:unknown=await result.json().catch(()=>{throw new InvalidSetupResponse();});
    return {kind:'available',data:read(json)};
  }catch(error){
    if(error instanceof ApiError&&[403,404].includes(error.status))return {kind:'forbidden'};
    if(error instanceof ApiError&&(error.status===429||error.status>=500)||error instanceof InvalidSetupResponse||
      error instanceof z.ZodError||error instanceof TypeError||error instanceof DOMException&&error.name==='TimeoutError')
      return {kind:'unavailable'};
    throw error;
  }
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

export const setupStaffTerminology=(token:string,school:string)=>evidence(token,base(school)+'/staff-terminology',json=>{
  const value=staffTerminologyView.parse(json);
  return {classLabel:value.labels.classSingular,sectionLabel:value.labels.sectionSingular,
    revision:value.revision,schoolLocale:value.schoolLocale,appliesToLocale:value.appliesToLocale};
});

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
