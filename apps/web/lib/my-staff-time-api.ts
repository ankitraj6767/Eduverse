import 'server-only';

import {ApiError,response} from './api';
import {staffTimeAttempt,staffTimeCapability,staffTimeDate,staffTimeReceipt,staffTimeReceiptMatches,staffTimeRecord,
  staffTimeSchool,type StaffTimeAttempt} from './my-staff-time-contracts';

const root=(school:string)=>'/api/v1/schools/'+staffTimeSchool.parse(school)+'/my-staff-time';
export async function ownStaffTimeCapability(token:string,school:string) {
  return staffTimeCapability.parse(await(await response(root(school)+'/capabilities',token)).json());
}
const dayPath=(school:string,day:string)=>root(school)+'/days/'+staffTimeDate.parse(day);

export async function ownStaffTimeDay(token:string,school:string,day:string) {
  try {
    const result=staffTimeRecord.parse(await(await response(dayPath(school,day),token)).json());
    if(result.day!==day)throw Error('Unexpected own time date.');
    return result;
  } catch(cause) {
    if(cause instanceof ApiError&&cause.status===404)return null;
    throw cause;
  }
}
export async function recordOwnStaffTime(token:string,exact:StaffTimeAttempt) {
  const attempt=staffTimeAttempt.parse(exact);
  const action=attempt.action==='CHECK_IN'?'check-in':'check-out';
  const res=await response(dayPath(attempt.school,attempt.day)+'/'+action,token,{operationId:attempt.operationId},'PUT');
  if(res.status!==200&&res.status!==201)throw Error('Unexpected own time receipt status.');
  const receipt=staffTimeReceipt.parse(await res.json());
  if(!staffTimeReceiptMatches(attempt,receipt))throw Error('Unexpected own time receipt.');
  return {receipt,replay:res.status===200};
}
