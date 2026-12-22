'use server';
import {randomUUID} from 'node:crypto';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../../lib/api';
import {appOrigin,key} from '../../../../../../../lib/auth';
import {canIssueTransportSupervisor,canReadTransportSupervisorOperation,issueCanonicalId,issueOperationId,knownIssueSubject,matchesReviewedIssue,sameIssueRoute,
  type RecordedIssueReceipt} from '../../../../../../../lib/transport-supervisor-issue';
import {openIssueReview,sealIssueReview} from '../../../../../../../lib/transport-supervisor-issue-review';
import {createReviewedIssueGrant,currentPublishedIssueRoute,readRecordedIssueGrant,currentIssueSchool} from '../../../../../../../lib/transport-supervisor-issue-api';

type Failure={kind:'invalid'|'stale'|'uncertain';message:string};
export type ReviewResult={kind:'idle'}|Failure|{kind:'review';subject:string;label:string;code:string;operationId:string;ticket:string};
export type IssueResult={kind:'idle'}|Failure|{kind:'recorded';receipt:RecordedIssueReceipt};
const invalid:Failure={kind:'invalid',message:'Enter one exact account or operation identifier and explicitly confirm your action.'};
const stale:Failure={kind:'stale',message:'The route, account eligibility or your access could not be verified. Check the recorded operation before starting a new review.'};
const uncertain:Failure={kind:'uncertain',message:'The recorded operation could not be confirmed. Check the exact operation without resending the issuance request.'};
const rejected=(cause:unknown)=>cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status);

export async function reviewRouteSupervisorIssue(rawSchool:string,rawRoute:string,form:FormData):Promise<ReviewResult>{
  if((await headers()).get('origin')!==appOrigin()||form.getAll('subject').length!==1)return invalid;
  const route=issueCanonicalId.safeParse(rawRoute),subject=knownIssueSubject.safeParse(form.get('subject'));
  if(!issueCanonicalId.safeParse(rawSchool).success||!route.success||!subject.success)return invalid;
  const {school,token}=await currentIssueSchool(rawSchool);
  if(!canIssueTransportSupervisor(school.permissions))return stale;
  try{
    const selected=await currentPublishedIssueRoute(token,school.id,route.data);
    const fresh=await currentIssueSchool(school.id);
    if(fresh.token!==token||fresh.school.id!==school.id||!canIssueTransportSupervisor(fresh.school.permissions))return stale;
    const operationId=randomUUID();
    const ticket=await sealIssueReview(key(),token,{school:school.id,route:selected,subject:subject.data,operationId});
    return {kind:'review',subject:subject.data,label:selected.label,code:selected.code,operationId,ticket};
  }catch{return stale;}
}

// For historical receipt delivery use the actual issuer-bound endpoint.
// A current route detail or target entitlement is not required to read
// this recorded operation after its grant has been revoked or archived.
async function observeCurrentIssue(schoolId:string,route:string,operationId:string,token:string):Promise<RecordedIssueReceipt>{
  const access=await currentIssueSchool(schoolId);
  if(access.token!==token||access.school.id!==schoolId||!canReadTransportSupervisorOperation(access.school.permissions))
    throw new Error('Current receipt authority changed');
  const receipt=await readRecordedIssueGrant(token,schoolId,route,operationId);
  const after=await currentIssueSchool(schoolId);
  if(after.token!==token||after.school.id!==schoolId||!canReadTransportSupervisorOperation(after.school.permissions))
    throw new Error('Current receipt authority changed');
  return receipt;
}

export async function issueReviewedSupervisorGrant(rawSchool:string,rawRoute:string,ticket:string,form:FormData):Promise<IssueResult>{
  if((await headers()).get('origin')!==appOrigin()||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes')
    return invalid;
  const route=issueCanonicalId.safeParse(rawRoute);
  if(!issueCanonicalId.safeParse(rawSchool).success||!route.success||typeof ticket!=='string'||ticket.length>4096)return stale;
  const {school,token}=await currentIssueSchool(rawSchool);
  if(!canIssueTransportSupervisor(school.permissions))return stale;
  const review=await openIssueReview(key(),token,ticket,school.id,route.data);
  if(!review)return stale;
  try{
    if(!sameIssueRoute(review.route,await currentPublishedIssueRoute(token,school.id,route.data)))return stale;
    const fresh=await currentIssueSchool(school.id);
    if(fresh.token!==token||fresh.school.id!==school.id||!canIssueTransportSupervisor(fresh.school.permissions))return stale;
  }catch{return stale;}
  let receipt:RecordedIssueReceipt;
  try{
    // One explicitly confirmed attempt; a committed operation never creates
    // another grant on replay. A denied or rolled-back attempt is not a
    // durable terminal receipt. No automatic resend on any outcome.
    receipt=await createReviewedIssueGrant(token,school.id,route.data,review.operationId,review.subject,review.route.revision);
  }catch(cause){return rejected(cause)?stale:uncertain;}
  try{
    const recorded=await observeCurrentIssue(school.id,route.data,review.operationId,token);
    if(!matchesReviewedIssue(recorded,review)||recorded.grantId!==receipt.grantId||(receipt.revoked&&!recorded.revoked))
      return uncertain;
    return {kind:'recorded',receipt:recorded};
  }catch{return uncertain;}
}

// Explicit read-only recovery of the same review. Never resend POST.
export async function checkReviewedSupervisorIssue(rawSchool:string,rawRoute:string,ticket:string):Promise<IssueResult>{
  if((await headers()).get('origin')!==appOrigin())return invalid;
  const route=issueCanonicalId.safeParse(rawRoute);
  if(!issueCanonicalId.safeParse(rawSchool).success||!route.success||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const {school,token}=await currentIssueSchool(rawSchool);
  if(!canReadTransportSupervisorOperation(school.permissions))return stale;
  const review=await openIssueReview(key(),token,ticket,school.id,route.data);
  if(!review)return stale;
  try{
    const receipt=await observeCurrentIssue(school.id,route.data,review.operationId,token);
    return matchesReviewedIssue(receipt,review)?{kind:'recorded',receipt}:uncertain;
  }catch{return uncertain;}
}

// Known operation recovery after refresh or review-ticket expiry. The
// native exact GET verifies the original issuer's current manager authority.
export async function checkKnownSupervisorIssue(rawSchool:string,rawRoute:string,form:FormData):Promise<IssueResult>{
  if((await headers()).get('origin')!==appOrigin()||form.getAll('operation').length!==1)return invalid;
  const route=issueCanonicalId.safeParse(rawRoute),operation=issueOperationId.safeParse(form.get('operation'));
  if(!issueCanonicalId.safeParse(rawSchool).success||!route.success||!operation.success)return invalid;
  const {school,token}=await currentIssueSchool(rawSchool);
  if(!canReadTransportSupervisorOperation(school.permissions))return stale;
  try{
    return {kind:'recorded',receipt:await observeCurrentIssue(school.id,route.data,operation.data,token)};
  }catch{return uncertain;}
}
