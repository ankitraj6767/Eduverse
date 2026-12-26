'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin,key} from '../../../../lib/auth';
import {createSchoolCampus,getSchoolCampus,renameSchoolCampus,retireSchoolCampus,observeInitialSchoolCampus} from '../../../../lib/campus-directory-api';
import {campusCreateInput,campusLabelInput,campusPath,canEditCampus,canRetireCampus,sameCampusSnapshot,type CampusReceipt}
  from '../../../../lib/campus-directory-contracts';
import {openCampusReview,makeCampusCreationObservation,openCampusCreationObservation,matchesCampusObservationBearer} from '../../../../lib/campus-directory-review';
import {campusMutationAccess,campusReviewSession} from './access';

type Change='create'|'rename'|'retire';
export type CampusResult={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved'|'observed';message?:string;receipt?:CampusReceipt;createdCampusPath?:string;observationTicket?:string;observedCampus?:CampusReceipt;observedCampusPath?:string};
const invalid:CampusResult={kind:'invalid',message:'Choose valid campus details and confirm the exact review.'};
const stale:CampusResult={kind:'stale',message:'The exact school or campus review changed. Reload before making another decision. No change was confirmed.'};
const field=(form:FormData,name:string)=>form.getAll(name).length===1?form.get(name):null;

export async function saveReviewedCampus(operation:Change,ticket:string,form:FormData):Promise<CampusResult>{
  if(!['create','rename','retire'].includes(operation)||(await headers()).get('origin')!==appOrigin()||field(form,'confirm')!=='yes')return invalid;
  const reviewSession=await campusReviewSession();
  const review=await openCampusReview(key(),reviewSession,ticket);
  if(!review||(operation==='create')!==(review.prior===null))return stale;
  const creation=operation==='create'?campusCreateInput.safeParse({code:field(form,'code'),label:field(form,'label')}):null;
  const rename=operation==='rename'?campusLabelInput.safeParse(field(form,'label')):null;
  if(creation?.success===false||rename?.success===false)return invalid;
  // Reauthorize and re-prove the exact context; never rebase a reviewed revision.
  let pendingObservation:{token:string;school:string;schoolLabel:string;proposal:ReturnType<typeof campusCreateInput.parse>}|null=null;
  try{
    const access=await campusMutationAccess(review.school,operation==='create'?'create':'edit');
    if(access.school.displayName!==review.schoolLabel)return stale;
    if(creation?.success){
      // Retain only the exact reviewed proposal for an uncertain invocation, never a create retry.
      if(access.canRead)pendingObservation={token:access.token,school:review.school,schoolLabel:review.schoolLabel,proposal:creation.data};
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
    let observationTicket:string|undefined;
    if(pendingObservation)try{
      if(await campusReviewSession()===reviewSession){
        const {token,...scope}=pendingObservation;
        observationTicket=await makeCampusCreationObservation(key(),reviewSession,token,scope);
      }
    }catch{/* A ticket is optional; never weaken the uncertain result. */}
    return {kind:'uncertain',message:'The result could not be confirmed. Do not resubmit blindly. Check the exact directory state, or ask an authorized directory reader. No automatic retry was made.',
      ...(observationTicket?{observationTicket}:{})};
  }
}

const unconfirmedObservation:CampusResult={kind:'uncertain',message:'The exact initial campus could not be confirmed. This does not establish whether the earlier request created anything. Do not resend; consult an authorized directory reader.'};
/** Explicit same-origin, read-only native observation. No path to a create call. */
export async function checkReviewedCampusCreation(ticket:string):Promise<CampusResult>{
  if((await headers()).get('origin')!==appOrigin())return unconfirmedObservation;
  const reviewSession=await campusReviewSession();
  const review=await openCampusCreationObservation(key(),reviewSession,ticket);
  if(!review)return unconfirmedObservation;
  try{
    const access=await campusMutationAccess(review.school,'edit',true);
    if(!matchesCampusObservationBearer(access.token,review.bearer)||access.school.displayName!==review.schoolLabel||
      await campusReviewSession()!==reviewSession)return unconfirmedObservation;
    const observation=await observeInitialSchoolCampus(access.token,review.school,review.proposal);
    const current=await campusMutationAccess(review.school,'edit',true);
    if(current.token!==access.token||current.school.displayName!==review.schoolLabel||
      await campusReviewSession()!==reviewSession)return unconfirmedObservation;
    return {kind:'observed',message:'An exact matching initial campus entry is currently recorded. This does not establish which request created it. No create request was sent by this check.',
      observedCampus:observation,observedCampusPath:campusPath(review.school,observation.id)};
  }catch{return unconfirmedObservation;}
}
