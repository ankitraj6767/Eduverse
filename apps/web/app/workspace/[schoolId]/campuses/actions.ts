'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin,key} from '../../../../lib/auth';
import {createSchoolCampus,getSchoolCampus,renameSchoolCampus,retireSchoolCampus} from '../../../../lib/campus-directory-api';
import {campusCreateInput,campusLabelInput,campusPath,canEditCampus,canRetireCampus,sameCampusSnapshot,type CampusReceipt}
  from '../../../../lib/campus-directory-contracts';
import {openCampusReview} from '../../../../lib/campus-directory-review';
import {campusMutationAccess,campusReviewSession} from './access';

type Change='create'|'rename'|'retire';
export type CampusResult={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:CampusReceipt;createdCampusPath?:string};
const invalid:CampusResult={kind:'invalid',message:'Choose valid campus details and confirm the exact review.'};
const stale:CampusResult={kind:'stale',message:'The exact school or campus review changed. Reload before making another decision. No change was confirmed.'};
const field=(form:FormData,name:string)=>form.getAll(name).length===1?form.get(name):null;

export async function saveReviewedCampus(operation:Change,ticket:string,form:FormData):Promise<CampusResult>{
  if(!['create','rename','retire'].includes(operation)||(await headers()).get('origin')!==appOrigin()||field(form,'confirm')!=='yes')return invalid;
  const review=await openCampusReview(key(),await campusReviewSession(),ticket);
  if(!review||(operation==='create')!==(review.prior===null))return stale;
  const creation=operation==='create'?campusCreateInput.safeParse({code:field(form,'code'),label:field(form,'label')}):null;
  const rename=operation==='rename'?campusLabelInput.safeParse(field(form,'label')):null;
  if(creation?.success===false||rename?.success===false)return invalid;
  // Reauthorize and re-prove the exact context; never rebase a reviewed revision.
  try{
    const access=await campusMutationAccess(review.school,operation==='create'?'create':'edit');
    if(access.school.displayName!==review.schoolLabel)return stale;
    if(creation?.success){
      const receipt=await createSchoolCampus(access.token,review.school,creation.data);
      return {kind:'saved',message:'Campus directory entry created.',receipt,
        ...(access.canRead?{createdCampusPath:campusPath(review.school,receipt.id)}:{})};
    }
    const prior=review.prior!;
    if(!canEditCampus(prior)||(operation==='retire'&&!canRetireCampus(prior)))return stale;
    const live=await getSchoolCampus(access.token,review.school,prior.id);
    if(!sameCampusSnapshot(prior,live))return stale;
    if(rename?.success){
      if(!canRetireCampus(live)&&rename.data!==live.label)return {kind:'invalid',message:'This campus has reached its revision limit.'};
      const {receipt,unchanged}=await renameSchoolCampus(access.token,review.school,live,rename.data);
      return {kind:'saved',message:unchanged?'No change. The current label and revision were confirmed.':'Campus label updated.',receipt};
    }
    const receipt=await retireSchoolCampus(access.token,review.school,live);
    return {kind:'saved',message:'Campus retired. Its code remains reserved.',receipt};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===400)return invalid;
      if(cause.status===401||cause.status===403||cause.status===404)
        return {kind:'stale',message:'This exact campus operation is no longer available. Reload and confirm your access.'};
      if(cause.status===409)return operation==='create'
        ?{kind:'stale',message:'The code is unavailable and may already be reserved. Nothing was created by this request. Reload before deciding what to do.'}:stale;
    }
    return {kind:'uncertain',message:'The result could not be confirmed. Do not resubmit blindly. Check the exact directory state, or ask an authorized directory reader. No automatic retry was made.'};
  }
}
