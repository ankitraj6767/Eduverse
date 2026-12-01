import 'server-only';
import {response} from './api';
import {CAMPUS_PAGE_SIZE,campusCapabilities,campusCreateInput,campusId,campusReceipt,campusRow,checkedCampusUpdate,
  parseCampusPage,type CampusRow} from './campus-directory-contracts';

const base=(school:string)=>'/api/v1/schools/'+campusId.parse(school)+'/campuses';
const exact=(school:string,id:string)=>base(school)+'/'+campusId.parse(id);
function requireCampusWire(status:number,result:Response){
  if(result.status!==status||!result.headers.get('cache-control')?.split(',').some(token=>token.trim().toLowerCase()==='no-store'))
    throw Error('Campus directory confirmation unavailable');
}
async function wire(status:number,...args:Parameters<typeof response>){
  const result=await response(...args);
  requireCampusWire(status,result);
  return result.json() as Promise<unknown>;
}
export class IncompleteCampusPage extends Error {
  constructor(){super('Incomplete campus directory page');}
}
export async function getCampusDirectoryCapabilities(token:string,school:string){
  return campusCapabilities.parse(await wire(200,base(school)+'/capabilities',token));
}
export async function listSchoolCampuses(token:string,school:string,after?:string){
  const query=new URLSearchParams({limit:String(CAMPUS_PAGE_SIZE+1)});
  if(after!==undefined)query.set('after',campusId.parse(after));
  const result=await response(base(school)+'?'+query,token);
  requireCampusWire(200,result);
  if(result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteCampusPage();
  }
  return parseCampusPage(await result.json(),after);
}
export async function getSchoolCampus(token:string,school:string,id:string){
  const row=campusRow.parse(await wire(200,exact(school,id),token));
  if(row.id!==id)throw Error('Campus directory response did not match the exact selection');
  return row;
}
export async function createSchoolCampus(token:string,school:string,input:unknown){
  const result=await response(base(school),token,campusCreateInput.parse(input),'POST');
  requireCampusWire(201,result);
  if(result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw Error('Incomplete campus directory creation confirmation');
  }
  const receipt=campusReceipt.parse(await result.json());
  if(receipt.revision!==0)throw Error('Campus directory creation not confirmed');
  return receipt;
}
export async function renameSchoolCampus(token:string,school:string,prior:CampusRow,label:string){
  const receipt=campusReceipt.parse(await wire(200,exact(school,prior.id)+'/label',token,
    {label,expectedRevision:prior.revision},'PUT'));
  return {receipt,unchanged:checkedCampusUpdate(receipt,prior,label)};
}
export async function retireSchoolCampus(token:string,school:string,prior:CampusRow){
  const receipt=campusReceipt.parse(await wire(200,exact(school,prior.id)+'/retirement',token,
    {expectedRevision:prior.revision},'PUT'));
  checkedCampusUpdate(receipt,prior);
  return receipt;
}
