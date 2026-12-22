'use server';
import {randomUUID} from 'node:crypto';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin,key} from '../../../../lib/auth';
import {campusGrantId,knownCampusGrantSubject,type CampusGrantFlag,type CampusIssueReview} from '../../../../lib/campus-grant-operation-contracts';
import {sealCampusIssue,openCampusIssue,sealCampusRevoke,openCampusRevoke} from '../../../../lib/campus-grant-operation-ticket';
import {currentCampusManager,reviewKnownCampusGrant,issueReviewedCampusGrant,readReviewedCampusIssue,readKnownCampusGrant,
  revokeReviewedCampusGrant} from '../../../../lib/campus-grant-operation-api';

type Failure={kind:'invalid'|'unavailable'|'uncertain';message:string};
export type CampusIssueReviewResult={kind:'idle'}|Failure|{kind:'reviewed';campus:string;subject:string;operationId:string;ticket:string};
export type CampusGrantResult={kind:'idle'}|Failure|{kind:'recorded';campus:string;flag:CampusGrantFlag;intentVerified:boolean};
export type CampusRevokeReviewResult=CampusGrantResult|{kind:'reviewed';campus:string;grant:string;ticket:string};
const invalid:Failure={kind:'invalid',message:'Enter exact known canonical identifiers and explicitly confirm the reviewed action.'};
const unavailable:Failure={kind:'unavailable',message:'The exact review, current access or eligibility could not be verified. No grant change is confirmed.'};
const uncertain:Failure={kind:'uncertain',message:'The recorded result could not be verified. Check the exact reference without resending the change.'};
const validOrigin=async()=>(await headers()).get('origin')===appOrigin();
const rejected=(cause:unknown)=>cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status);
const single=(form:FormData,name:string)=>form.getAll(name).length===1;
const confirmed=(form:FormData)=>single(form,'confirmed')&&form.get('confirmed')==='yes';

async function ensureCurrent(school:string,token:string){
  const after=await currentCampusManager(school);
  if(!after||after.token!==token)throw new Error('Current manager changed');
}
async function knownFlag(token:string,school:string,campus:string,grant:string){
  await ensureCurrent(school,token);
  const flag=await readKnownCampusGrant(token,school,campus,grant);
  await ensureCurrent(school,token);
  return flag;
}
async function intentFlag(token:string,review:CampusIssueReview){
  await ensureCurrent(review.school,token);
  const exact=await readReviewedCampusIssue(token,review);
  const observed=await readKnownCampusGrant(token,review.school,review.campus,review.operationId);
  await ensureCurrent(review.school,token);
  if(exact.revoked&&!observed.revoked)throw new Error('Terminal flag regressed');
  return observed;
}

export async function reviewCampusIssue(rawSchool:string,form:FormData):Promise<CampusIssueReviewResult>{
  const school=campusGrantId.safeParse(rawSchool),campus=campusGrantId.safeParse(form.get('campus')),
    subject=knownCampusGrantSubject.safeParse(form.get('subject'));
  if(!await validOrigin()||!school.success||!campus.success||!subject.success||!single(form,'campus')||!single(form,'subject'))return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  try{
    const operationId=randomUUID();
    const {reviewFingerprint}=await reviewKnownCampusGrant(current.token,school.data,campus.data,subject.data,operationId);
    await ensureCurrent(school.data,current.token);
    const ticket=await sealCampusIssue(key(),current.token,{school:school.data,campus:campus.data,subject:subject.data,operationId,reviewFingerprint});
    return {kind:'reviewed',campus:campus.data,subject:subject.data,operationId,ticket};
  }catch{return unavailable;}
}
export async function confirmCampusIssue(rawSchool:string,ticket:string,form:FormData):Promise<CampusGrantResult>{
  const school=campusGrantId.safeParse(rawSchool);
  if(!await validOrigin()||!school.success||!confirmed(form)||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  const review=await openCampusIssue(key(),current.token,school.data,ticket);
  if(!review)return unavailable;
  try{
    const fresh=await reviewKnownCampusGrant(current.token,school.data,review.campus,review.subject,review.operationId);
    if(fresh.reviewFingerprint!==review.reviewFingerprint)return unavailable;
    await ensureCurrent(school.data,current.token);
  }catch{return unavailable;}
  let receipt:CampusGrantFlag;
  try{receipt=await issueReviewedCampusGrant(current.token,review);}
  catch(cause){return rejected(cause)?unavailable:uncertain;}
  try{
    const flag=await intentFlag(current.token,review);
    if(receipt.revoked&&!flag.revoked)return uncertain;
    return {kind:'recorded',campus:review.campus,flag,intentVerified:true};
  }catch{return uncertain;}
}
export async function checkCampusIssueIntent(rawSchool:string,ticket:string):Promise<CampusGrantResult>{
  const school=campusGrantId.safeParse(rawSchool);
  if(!await validOrigin()||!school.success||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  const review=await openCampusIssue(key(),current.token,school.data,ticket);
  if(!review)return unavailable;
  try{return {kind:'recorded',campus:review.campus,flag:await intentFlag(current.token,review),intentVerified:true};}
  catch{return uncertain;}
}
export async function checkCampusGrantFlag(rawSchool:string,form:FormData):Promise<CampusGrantResult>{
  const school=campusGrantId.safeParse(rawSchool),campus=campusGrantId.safeParse(form.get('campus')),grant=campusGrantId.safeParse(form.get('grant'));
  if(!await validOrigin()||!school.success||!campus.success||!grant.success||!single(form,'campus')||!single(form,'grant'))return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  try{return {kind:'recorded',campus:campus.data,flag:await knownFlag(current.token,school.data,campus.data,grant.data),intentVerified:false};}
  catch{return uncertain;}
}
export async function reviewCampusRevoke(rawSchool:string,form:FormData):Promise<CampusRevokeReviewResult>{
  const school=campusGrantId.safeParse(rawSchool),campus=campusGrantId.safeParse(form.get('campus')),grant=campusGrantId.safeParse(form.get('grant'));
  if(!await validOrigin()||!school.success||!campus.success||!grant.success||!single(form,'campus')||!single(form,'grant'))return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  try{
    const flag=await knownFlag(current.token,school.data,campus.data,grant.data);
    if(flag.revoked)return {kind:'recorded',campus:campus.data,flag,intentVerified:false};
    const ticket=await sealCampusRevoke(key(),current.token,{school:school.data,campus:campus.data,grant:grant.data,revoked:false});
    return {kind:'reviewed',campus:campus.data,grant:grant.data,ticket};
  }catch{return unavailable;}
}
export async function confirmCampusRevoke(rawSchool:string,ticket:string,form:FormData):Promise<CampusGrantResult>{
  const school=campusGrantId.safeParse(rawSchool);
  if(!await validOrigin()||!school.success||!confirmed(form)||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  const reviewed=await openCampusRevoke(key(),current.token,school.data,ticket);
  if(!reviewed)return unavailable;
  try{
    const fresh=await knownFlag(current.token,school.data,reviewed.campus,reviewed.grant);
    if(fresh.revoked)return {kind:'recorded',campus:reviewed.campus,flag:fresh,intentVerified:false};
  }catch{return unavailable;}
  try{await revokeReviewedCampusGrant(current.token,reviewed);}
  catch(cause){return rejected(cause)?unavailable:uncertain;}
  try{
    const flag=await knownFlag(current.token,school.data,reviewed.campus,reviewed.grant);
    return flag.revoked?{kind:'recorded',campus:reviewed.campus,flag,intentVerified:false}:uncertain;
  }catch{return uncertain;}
}
export async function checkCampusRevokeReview(rawSchool:string,ticket:string):Promise<CampusGrantResult>{
  const school=campusGrantId.safeParse(rawSchool);
  if(!await validOrigin()||!school.success||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const current=await currentCampusManager(school.data);
  if(!current)return unavailable;
  const review=await openCampusRevoke(key(),current.token,school.data,ticket);
  if(!review)return unavailable;
  try{return {kind:'recorded',campus:review.campus,flag:await knownFlag(current.token,review.school,review.campus,review.grant),intentVerified:false};}
  catch{return uncertain;}
}
