'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {appOrigin} from '../../../../../../../lib/auth';
import {ApiError} from '../../../../../../../lib/api';
import {schoolIdSchema} from '../../../../../../../lib/contracts';
import {transferBedPage,transferCurrent,transferEligibility,transferExactBed} from '../../../../../../../lib/hostel-transfer-api';
import {differentHostelRoom,hostelTransferCheckPath,sameActiveHostelAllocation} from '../../../../../../../lib/hostel-transfer-contracts';
import {HOSTEL_BED_PAGE,hostelAvailableBed,hostelReviewedStudent,hostelStaffAllocation,matchesHostelBed,matchesReviewedStudent}
  from '../../../../../../../lib/hostel-allocation-staff-contracts';
import {exactTransferAccess} from './access';

export type HostelTransferSave={
  kind:'idle'|'saved'|'error'|'stale'|'unconfirmed';message?:string;checkHref?:string;
};
const stale:HostelTransferSave={kind:'stale',message:'The student, source allocation, or destination changed. Refresh before reviewing a transfer again.'};
export async function transferReviewedHostelBed(rawSchool:string,rawStudent:string,rawLearner:unknown,rawSource:unknown,rawBed:unknown,
  rawAfter:string|undefined,form:FormData):Promise<HostelTransferSave>{
  const checked=form.getAll('confirmed');
  if((await headers()).get('origin')!==appOrigin()||checked.length!==1||checked[0]!=='yes')
    return {kind:'error',message:'Confirm the exact student, current bed, and destination before transferring.'};
  const learner=hostelReviewedStudent.safeParse(rawLearner),source=hostelStaffAllocation.safeParse(rawSource),
    bed=hostelAvailableBed.safeParse(rawBed),after=schoolIdSchema.optional().safeParse(rawAfter);
  if(!learner.success||!source.success||!source.data.active||!bed.success||!after.success||
    !differentHostelRoom(source.data,bed.data))return stale;
  const {school,student,token,base}=await exactTransferAccess(rawSchool,rawStudent);
  if(!matchesReviewedStudent(learner.data,student))return stale;
  let checkHref:string|undefined;
  try{
    const [eligibility,current,options]=await Promise.all([
      transferEligibility(token,school.id,student.id),transferCurrent(token,school.id,student.id),
      transferBedPage(token,school.id,after.data),
    ]);
    if(!eligibility.eligible||!current||!sameActiveHostelAllocation(current,source.data))return stale;
    const destination=options.slice(0,HOSTEL_BED_PAGE).find(row=>matchesHostelBed(bed.data,row));
    if(!destination||!differentHostelRoom(current,destination))return stale;
    const access=await exactTransferAccess(rawSchool,rawStudent);
    if(access.token!==token||access.school.id!==school.id||access.student.id!==student.id||
      !matchesReviewedStudent(learner.data,access.student))return stale;
    const {buildingId,roomId,bedId}=destination;
    checkHref=hostelTransferCheckPath(school.id,student.id,{source:current.id,buildingId,roomId,bedId});
    const saved=await transferExactBed(token,school.id,student.id,current,destination);
    // No success based solely on seeing a destination. Require the exact mutation
    // receipt, a fresh exact authorized current read, and unchanged session scope.
    const fresh=await exactTransferAccess(rawSchool,rawStudent);
    if(fresh.token===token&&fresh.school.id===school.id&&fresh.student.id===student.id&&
      matchesReviewedStudent(learner.data,fresh.student)){
      const observed=await transferCurrent(token,school.id,student.id);
      const end=await exactTransferAccess(rawSchool,rawStudent);
      if(observed&&sameActiveHostelAllocation(saved,observed)&&end.token===token&&end.school.id===school.id&&
        end.student.id===student.id&&matchesReviewedStudent(learner.data,end.student)){
        revalidatePath(base);
        return {kind:'saved',message:"This student's transfer to the reviewed bed was recorded. This does not confirm a physical move."};
      }
    }
  }catch(error){
    if(!checkHref){
      if(error instanceof ApiError&&[401,403].includes(error.status))return {kind:'error',message:'You cannot review this exact hostel transfer.'};
      return stale;
    }
  }
  return checkHref?{kind:'unconfirmed',checkHref,message:'The transfer is not confirmed. Check the current allocation without resending.'}:stale;
}
