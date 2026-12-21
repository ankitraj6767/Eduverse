import 'server-only';
import { ApiError, response } from './api';
import { activityCategory, activityDay, activityDayResult, activityScope, type ActivityScope } from './class-activity-contracts';
import { z } from 'zod';

function apiPath(raw:ActivityScope,day:string) {
  const {schoolId,yearId,classId}=activityScope.parse(raw);
  return '/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId+'/activity-log/'+activityDay.parse(day);
}
export async function readActivityDay(token:string,scope:ActivityScope,day:string) {
  const res=await response(apiPath(scope,day),token);
  if(res.status!==200||res.headers.has('Content-Range')||res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json'){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Unverified activity day');
  }
  const result=activityDayResult.parse(await res.json());
  if(result.day!==day)throw new Error('Wrong activity day');
  return result;
}
export async function putActivityCategory(token:string,scope:ActivityScope,day:string,category:z.output<typeof activityCategory>){
  const res=await response(apiPath(scope,day)+'/'+activityCategory.parse(category),token,{},'PUT');
  if(res.status!==204||res.headers.has('Content-Range')){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Unverified activity write');
  }
}
export function activityAccessDenied(cause:unknown){
  return cause instanceof ApiError && [401,403,404].includes(cause.status);
}
