import 'server-only';
import {response} from './api';
import {schoolIdSchema} from './contracts';
import {operationsCapability,operationsDay,operationsOverview} from './school-operations-contracts';

const base=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school)+'/operations';
export async function schoolOperationsCapability(token:string,school:string){
  return operationsCapability.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function schoolOperationsEnabled(token:string,school:string){
  return (await schoolOperationsCapability(token,school)).enabled;
}
export async function schoolOperationsDashboardOverview(token:string,school:string,rawDay?:string){
  const day=operationsDay.optional().parse(rawDay);
  const reply=await response(base(school)+'/overview'+(day?'?'+new URLSearchParams({day}):''),token);
  const cache=(reply.headers.get('Cache-Control')??'').split(',').map(value=>value.trim().toLowerCase());
  const privateNoStore=cache.length===1&&cache[0]==='no-store'||
    cache.length===2&&cache.includes('no-store')&&cache.includes('private');
  const completePrivateOverview=reply.status===200&&!reply.headers.has('Content-Range')&&privateNoStore&&
    /^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(reply.headers.get('Content-Type')?.trim()??'');
  const result=operationsOverview.parse(await reply.json());
  if(result.attendanceDay!==(day??result.schoolToday))throw new Error('Unexpected school operations day');
  return {result,verifiedLibraryInventory:completePrivateOverview&&result.libraryInventory!==null};
}
export async function schoolOperationsOverview(token:string,school:string,rawDay?:string){
  return (await schoolOperationsDashboardOverview(token,school,rawDay)).result;
}
