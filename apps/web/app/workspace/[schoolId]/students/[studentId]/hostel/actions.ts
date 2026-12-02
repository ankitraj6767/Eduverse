'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin} from '../../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {availableHostelBeds,createHostelAllocation,currentHostelAllocation,hostelStudentEligibility,releaseHostelAllocation}
  from '../../../../../../lib/hostel-allocation-staff-api';
import {HOSTEL_BED_PAGE,hostelAllocationCheckPath,hostelAvailableBed,hostelReviewedStudent,hostelStaffAllocation,matchesHostelBed,matchesReviewedStudent}
  from '../../../../../../lib/hostel-allocation-staff-contracts';
import {exactHostelStudent} from './access';

export type HostelAllocationSave={
  kind:'idle'|'saved'|'error'|'stale'|'unconfirmed';message?:string;checkHref?:string;
};
const stale:HostelAllocationSave={kind:'stale',message:'The student, placement, or bed availability changed. Reload and review the exact details before trying again.'};
const denied:HostelAllocationSave={kind:'error',message:'You cannot change this exact student’s hostel allocation.'};
const confirm=async(form:FormData)=>(await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
function failed(error:unknown,checkHref?:string):HostelAllocationSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before changing a hostel allocation.'};
    if(error.status===403)return denied;
    if(error.status===400||error.status===404||(!checkHref&&error.status===409))return stale;
  }
  return checkHref?{kind:'unconfirmed',checkHref,message:'The response did not confirm this change. Check the current allocation before taking another action.'}:
    {kind:'stale',message:'The review could not be refreshed. Reload the exact student’s hostel allocation before trying again.'};
}
export async function allocateReviewedBed(rawSchool:string,rawStudent:string,rawLearner:unknown,rawBed:unknown,rawAfter:string|undefined,form:FormData):Promise<HostelAllocationSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm the exact student and bed before allocating.'};
  const learner=hostelReviewedStudent.safeParse(rawLearner),bed=hostelAvailableBed.safeParse(rawBed),after=schoolIdSchema.optional().safeParse(rawAfter);
  if(!learner.success||!bed.success||!after.success)return denied;
  const {school,student,token,base}=await exactHostelStudent(rawSchool,rawStudent);
  if(!matchesReviewedStudent(learner.data,student))return stale;
  let checkHref:string|undefined;
  try{
    const [eligibility,current]=await Promise.all([hostelStudentEligibility(token,school.id,student.id),currentHostelAllocation(token,school.id,student.id)]);
    if(!eligibility.eligible||current)return stale;
    const options=await availableHostelBeds(token,school.id,after.data);
    const exact=options.slice(0,HOSTEL_BED_PAGE).find(row=>matchesHostelBed(bed.data,row));
    if(!exact)return stale;
    const {buildingId,roomId,bedId}=exact;
    checkHref=hostelAllocationCheckPath(school.id,student.id,{operation:'allocate',buildingId,roomId,bedId});
    const saved=await createHostelAllocation(token,school.id,student.id,{buildingId,roomId,bedId});
    revalidatePath(base);
    if(!matchesHostelBed(saved,exact))return {kind:'unconfirmed',checkHref,
      message:'This bed was recorded, but its inventory labels changed. Check the current allocation before taking another action.'};
    return {kind:'saved',message:'This exact bed was allocated. No notification was sent.'};
  }catch(error){return failed(error,checkHref);}
}
export async function releaseReviewedBed(rawSchool:string,rawStudent:string,rawLearner:unknown,rawAllocation:unknown,form:FormData):Promise<HostelAllocationSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm release of this exact student’s bed.'};
  const learner=hostelReviewedStudent.safeParse(rawLearner),review=hostelStaffAllocation.safeParse(rawAllocation);
  if(!learner.success||!review.success||!review.data.active)return denied;
  const {school,student,token,base}=await exactHostelStudent(rawSchool,rawStudent);
  if(!matchesReviewedStudent(learner.data,student))return stale;
  let checkHref:string|undefined;
  try{
    const current=await currentHostelAllocation(token,school.id,student.id);
    if(current&&(current.id!==review.data.id||current.allocatedOn!==review.data.allocatedOn||!matchesHostelBed(current,review.data)))return stale;
    checkHref=hostelAllocationCheckPath(school.id,student.id,{operation:'release',allocationId:review.data.id});
    const released=await releaseHostelAllocation(token,school.id,student.id,review.data.id);
    revalidatePath(base);
    if(released.bedId!==review.data.bedId||released.buildingId!==review.data.buildingId||
      released.roomId!==review.data.roomId||released.allocatedOn!==review.data.allocatedOn)
      return {kind:'unconfirmed',checkHref,message:'The response did not match the reviewed allocation. Check the current allocation before taking another action.'};
    return {kind:'saved',message:'This exact bed allocation was released. No other allocation was changed.'};
  }catch(error){return failed(error,checkHref);}
}
