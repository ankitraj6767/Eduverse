import 'server-only';

import {ApiError,response} from './api';
import {operationalChecklistPath,operationalChecklistDay,operationalChecklistTemplates,operationalChecklistRevision,operationalChecklistCode,
  operationalChecklistReceipt,operationalChecklistState,type OperationalChecklistKind,type OperationalChecklistPath,type OperationalChecklistState} from './operational-checklist-day-contracts';

function root(school:string) {
  return '/api/v1/schools/'+operationalChecklistPath.shape.school.parse(school)+'/operational-checklists/templates';
}
function exact(school:string,kind:OperationalChecklistKind,day:string) {
  const scope=operationalChecklistPath.parse({school,kind,day});
  return root(scope.school)+'/'+scope.kind+'/days/'+scope.day;
}
export async function getOperationalChecklistTemplates(token:string,school:string) {
  return operationalChecklistTemplates.parse(await(await response(root(school),token)).json());
}
export class ChecklistTemplateListUnverified extends Error {
  constructor(){super('Incomplete operational checklist template list.');}
}

export async function getCompleteOperationalChecklistTemplates(token:string,school:string) {
  const res=await response(root(school),token);
  if(res.status!==200||res.headers.has('content-range')||res.headers.get('cache-control')?.trim().toLowerCase()!=='no-store')
    throw new ChecklistTemplateListUnverified();
  try{return operationalChecklistTemplates.parse(await res.json());}
  catch{throw new ChecklistTemplateListUnverified();}
}

export async function getOperationalChecklistDay(token:string,school:string,kind:OperationalChecklistKind,day:string) {
  const result=operationalChecklistDay.parse(await(await response(exact(school,kind,day),token)).json());
  if(result.kind!==kind||result.day!==day)throw Error('Unexpected operational checklist day.');
  return result;
}
export async function readChecklistDayIfOpened(token:string,scope:OperationalChecklistPath) {
  try{return await getOperationalChecklistDay(token,scope.school,scope.kind,scope.day);}
  catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export async function startOperationalChecklistDay(token:string,scope:OperationalChecklistPath,revision:number) {
  const res=await response(exact(scope.school,scope.kind,scope.day)+'/start',token,{expectedRevision:operationalChecklistRevision.parse(revision)},'PUT');
  const result=operationalChecklistReceipt.parse(await res.json());
  if(res.status!==200||(result.state!=='OPEN'&&result.state!=='CLOSED'))throw Error('Unconfirmed operational checklist start.');
  return result;
}
export async function markOperationalChecklistItem(token:string,scope:OperationalChecklistPath,id:string,code:string,state:OperationalChecklistState,revision:number) {
  const res=await response(exact(scope.school,scope.kind,scope.day)+'/items/'+operationalChecklistCode.parse(code),token,{
    state:operationalChecklistState.parse(state),expectedRevision:operationalChecklistRevision.parse(revision),
  },'PUT');
  const result=operationalChecklistReceipt.parse(await res.json());
  if(res.status!==200||result.state!=='OPEN'||result.id!==id||result.revision!==revision+1)
    throw Error('Unconfirmed operational checklist change.');
  return result;
}
