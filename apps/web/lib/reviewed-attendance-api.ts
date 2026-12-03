import 'server-only';

import {response} from './api';
import {attendanceBatchContext,type AttendanceBatchContext} from './attendance-batch-contracts';
import {
  matchingReviewedReceipt,reviewedAttendanceCapability,reviewedAttendanceInput,reviewedAttendanceReceipt,reviewedAttendanceVerification,
  type ReviewedAttendanceInput,
} from './reviewed-attendance-contracts';

function endpoint(context:AttendanceBatchContext) {
  const {schoolId,yearId,classId,date}=attendanceBatchContext.parse(context);
  return '/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId+'/attendance/'+date+'/batch/reviewed';
}
export async function requireReviewedAttendance(token:string,context:AttendanceBatchContext) {
  const res=await response(endpoint(context)+'/capabilities',token);
  if(res.status!==200||res.headers.has('content-range')){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete reviewed attendance capability response.');
  }
  return reviewedAttendanceCapability.parse(await res.json());
}
export async function saveReviewedAttendance(token:string,context:AttendanceBatchContext,input:ReviewedAttendanceInput) {
  const body=reviewedAttendanceInput.parse(input);
  const res=await response(endpoint(context),token,body,'PUT');
  if(res.status!==200&&res.status!==201)throw new Error('Unexpected reviewed attendance response status.');
  const receipt=reviewedAttendanceReceipt.parse(await res.json());
  if(!matchingReviewedReceipt(body,receipt))throw new Error('Unexpected reviewed attendance receipt.');
  return {receipt, observedEarlier:res.status===200};
}
export async function verifyReviewedAttendance(token:string,context:AttendanceBatchContext,input:ReviewedAttendanceInput) {
  const body=reviewedAttendanceInput.parse(input);
  const res=await response(endpoint(context)+'/verify',token,body,'POST');
  if(res.status!==200||res.headers.has('content-range'))throw new Error('Unexpected reviewed attendance verification response.');
  const {receipt}=reviewedAttendanceVerification.parse(await res.json());
  if(receipt&&!matchingReviewedReceipt(body,receipt))throw new Error('Unexpected reviewed attendance verification.');
  return receipt;
}
