'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships, response } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { changeMyMaintenance, getMyMaintenanceCaps } from '../../../../lib/my-facility-maintenance-api';
import { chooseMyMaintenance, confirmMyMaintenance, myMaintenanceUrl, prepareMyMaintenance,
  type MyMaintenanceTarget } from '../../../../lib/my-facility-maintenance-contracts';
import { verifyOwnMaintenanceObservation, type MaintenanceObservation } from '../../../../lib/my-facility-maintenance-observation';
import { openMyMaintenance, sealMyMaintenance } from '../../../../lib/my-facility-maintenance-ticket';

type Failure={kind:'denied'|'error';message:string};
export type MaintenanceDraft=Failure|{kind:'ready';selection:string;target:MyMaintenanceTarget;issue:string;summary:string};
export type MaintenanceOutcome=Failure|{kind:'saved';url:string;message:string};
const deny=(message:string):Failure=>({kind:'denied',message});
const fail=(message:string):Failure=>({kind:'error',message});
const unavailable=()=>deny('This facility or request is not available to the current reporter.');
const sameOrigin=async()=>(await headers()).get('origin')===appOrigin();
async function reporter(school:string) {
  const token=await sessionToken();
  if(!token || !(await memberships(token)).some(({id})=>id===school)) return null;
  return (await getMyMaintenanceCaps(token,school)).canReport ? token : null;
}
function accessError(error:unknown) {
  if (!(error instanceof ApiError)) return null;
  if (error.status===401) return deny('Sign in again before continuing.');
  if ([403,404].includes(error.status)) return unavailable();
  return null;
}
export async function selectOwnMaintenanceFacility(raw:unknown):Promise<Failure|{kind:'ready';url:string}> {
  if(!await sameOrigin()) return unavailable();
  const input=chooseMyMaintenance.safeParse(raw);
  if(!input.success) return fail('Enter an exact category reference and facility reference.');
  const {school,target}=input.data;
  try {
    const token=await reporter(school);
    if(!token) return unavailable();
    return {kind:'ready',url:myMaintenanceUrl(school,await sealMyMaintenance(key(),token,school,{kind:'target',...target}))};
  } catch(error) { return accessError(error)??fail('The facility selection could not be opened.'); }
}
export async function prepareOwnMaintenanceReport(raw:unknown):Promise<MaintenanceDraft> {
  if(!await sameOrigin()) return unavailable();
  const input=prepareMyMaintenance.safeParse(raw);
  if(!input.success) return fail('Choose a physical issue type and enter one plain line of up to 120 characters.');
  const {school,selection,kind:issue,summary}=input.data;
  try {
    const token=await reporter(school);
    if(!token) return unavailable();
    const chosen=await openMyMaintenance(key(),token,school,selection);
    if(chosen?.kind!=='report') return unavailable();
    const target={category:chosen.category,facility:chosen.facility};
    return {kind:'ready',target,issue,summary,selection:await sealMyMaintenance(key(),token,school,
      {kind:'review-report',...target,issue,summary,operation:randomUUID()})};
  } catch(error) { return accessError(error)??fail('We could not prepare a review. No report was submitted.'); }
}
export async function confirmOwnMaintenanceChange(raw:unknown):Promise<MaintenanceOutcome> {
  if(!await sameOrigin()) return unavailable();
  const input=confirmMyMaintenance.safeParse(raw);
  if(!input.success) return deny('Open and explicitly confirm the exact change.');
  const {school,selection}=input.data;
  let report=false;
  try {
    const token=await reporter(school);
    if(!token) return unavailable();
    const review=await openMyMaintenance(key(),token,school,selection);
    if(review?.kind!=='review-report' && review?.kind!=='review-cancel') return unavailable();
    report=review.kind==='review-report';
    const receipt=await changeMyMaintenance(token,school,review);
    const url=myMaintenanceUrl(school,await sealMyMaintenance(key(),token,school,
      {kind:'detail',category:review.category,facility:review.facility,request:receipt.id}));
    return {kind:'saved',url,message:report ? receipt.replay
      ? 'Original maintenance receipt confirmed. Check the request for its current status.'
      : 'Maintenance request recorded.' : 'Maintenance request cancelled.'};
  } catch(error) {
    const access=accessError(error);
    if(access) return access;
    if(error instanceof ApiError && error.status===409) return deny(report
      ? 'The facility did not accept this exact report. Check the facility and your own history before submitting another.'
      : 'This report is no longer open at the reviewed revision. Check the current request.');
    if(error instanceof ApiError && error.status===400) return deny('The school did not accept the reviewed values.');
    return report ? fail('We could not verify the result. Do not resend it. You can check the exact original report once without submitting a change.')
      : deny('We could not verify cancellation. Check the current request before trying again.');
  }
}

export async function observeOwnMaintenanceReport(raw:unknown):Promise<MaintenanceObservation> {
  return verifyOwnMaintenanceObservation({
    origin:appOrigin,requestOrigin:async()=>(await headers()).get('origin'),currentToken:sessionToken,key,
    memberships:token=>memberships(token,{requireCompleteResponse:true}),
    read:(path,token,body,method)=>response(path,token,body,method),
  },raw);
}
