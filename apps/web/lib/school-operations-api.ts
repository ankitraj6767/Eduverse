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
export async function schoolOperationsOverview(token:string,school:string,rawDay?:string){
  const day=operationsDay.optional().parse(rawDay);
  const result=operationsOverview.parse(await(await response(base(school)+'/overview'+(day?'?'+new URLSearchParams({day}):''),token)).json());
  if(result.attendanceDay!==(day??result.schoolToday))throw new Error('Unexpected school operations day');
  return result;
}
