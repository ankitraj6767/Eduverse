import 'server-only';
import {response} from './api';
import {operationalChecklistApiBase} from './operational-checklist-capability-api';
import {checklistAdminConfiguration,checklistAdminDayScope,checklistAdminRevision,checklistAdminTemplateScope,
  type ChecklistAdminConfiguration,type ChecklistAdminDayScope,type ChecklistAdminRevision,type ChecklistAdminTemplateScope}
  from './operational-checklist-admin-contracts';
import {operationalChecklistReceipt} from './operational-checklist-day-contracts';
const template=(raw:ChecklistAdminTemplateScope)=>{
  const {school,kind}=checklistAdminTemplateScope.parse(raw);
  return operationalChecklistApiBase(school)+'/templates/'+kind;
};
export async function writeChecklistTemplate(token:string,scope:ChecklistAdminTemplateScope,raw:ChecklistAdminConfiguration){
  const input=checklistAdminConfiguration.parse(raw),res=await response(template(scope),token,input,'PUT');
  const receipt=operationalChecklistReceipt.parse(await res.json());
  if(res.status!==200||receipt.state!=='ACTIVE'||!(receipt.revision===input.expectedRevision+1||
    (input.expectedRevision>0&&receipt.revision===input.expectedRevision)))throw Error('Exact checklist template was not confirmed');
  return receipt;
}
export async function retireChecklistTemplate(token:string,scope:ChecklistAdminTemplateScope,raw:ChecklistAdminRevision){
  const input=checklistAdminRevision.parse(raw),res=await response(template(scope)+'/retire',token,input,'POST');
  const receipt=operationalChecklistReceipt.parse(await res.json());
  if(res.status!==200||receipt.state!=='RETIRED'||receipt.revision!==input.expectedRevision+1)throw Error('Exact checklist retirement was not confirmed');
  return receipt;
}
export async function closeChecklistDay(token:string,rawScope:ChecklistAdminDayScope,raw:ChecklistAdminRevision){
  const scope=checklistAdminDayScope.parse(rawScope),input=checklistAdminRevision.parse(raw);
  const res=await response(template(scope)+'/days/'+scope.day+'/close',token,input,'POST');
  const receipt=operationalChecklistReceipt.parse(await res.json());
  if(res.status!==200||receipt.state!=='CLOSED'||receipt.revision!==input.expectedRevision+1)throw Error('Exact checklist closure was not confirmed');
  return receipt;
}
