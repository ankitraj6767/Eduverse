'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {changeHomepageCmsPublication,saveHomepageCmsDraft} from '../../../../lib/homepage-cms-api';
import {homepageCmsChange,homepageDraftUpdate,homepageId,homepagePublicationUpdate,sameHomepageBlocks,type HomepageCmsReceipt}
  from '../../../../lib/homepage-cms-contracts';
import {staffHomepageAccess} from './access';

export type HomepageCmsSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:HomepageCmsReceipt};
const invalid:HomepageCmsSave={kind:'invalid',message:'Check and confirm the reviewed homepage content and revision.'};
const stale:HomepageCmsSave={kind:'stale',message:'This homepage snapshot, revision or publication eligibility changed. Reload and review the current exact homepage before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function failed(cause:unknown):HomepageCmsSave{
  if(cause instanceof ApiError){
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This homepage action is no longer available to this signed-in account.'};
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing homepage content.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return {kind:'invalid',message:'Check the exact sections. Use bounded plain text only, no links, contact addresses, markup or media.'};
  }
  return {kind:'uncertain',message:'The action was not confirmed. Verify the current homepage before trying again. No automatic retry was made.'};
}
export async function saveReviewedHomepage(rawSchool:unknown,rawDraftId:unknown,rawDraft:unknown,form:FormData):Promise<HomepageCmsSave>{
  if(!await confirmed(form))return invalid;
  const school=homepageId.safeParse(rawSchool),before=homepageId.nullable().safeParse(rawDraftId),draft=homepageDraftUpdate.safeParse(rawDraft);
  if(!school.success||!before.success||!draft.success)return invalid;
  const access=await staffHomepageAccess(school.data);
  if(!access.grants.canDraft)return invalid;
  if(draft.data.expectedRevision!==access.workspace.revision||before.data!==(access.workspace.draft?.id??null))return stale;
  if(sameHomepageBlocks(draft.data.blocks,access.workspace.draft?.blocks??[]))return invalid;
  try{
    const receipt=await saveHomepageCmsDraft(access.token,school.data,draft.data);
    if(receipt.snapshotId===before.data)throw Error('Expected a new homepage draft snapshot');
    return {kind:'saved',receipt,message:'Private draft saved. It was not published and the public homepage did not change.'};
  }catch(cause){return failed(cause);}
}
export async function updateReviewedHomepagePointer(rawSchool:unknown,rawChange:unknown,rawReview:unknown,form:FormData):Promise<HomepageCmsSave>{
  if(!await confirmed(form))return invalid;
  const school=homepageId.safeParse(rawSchool),change=homepageCmsChange.safeParse(rawChange),review=homepagePublicationUpdate.safeParse(rawReview);
  if(!school.success||!change.success||!review.success)return invalid;
  const access=await staffHomepageAccess(school.data),publish=change.data==='publish';
  const current=publish?access.workspace.draft:access.workspace.published;
  if(!(publish?access.grants.canPublish:access.grants.canWithdraw)||
    access.workspace.revision!==review.data.expectedRevision||current?.id!==review.data.snapshotId)return stale;
  try{
    const receipt=await changeHomepageCmsPublication(access.token,school.data,change.data,review.data);
    return {kind:'saved',receipt,message:publish?'Reviewed homepage sections published. The private draft and branding settings did not change.':
      'Reviewed homepage sections withdrawn from the public school page. Branding settings and the private draft did not change.'};
  }catch(cause){return failed(cause);}
}
