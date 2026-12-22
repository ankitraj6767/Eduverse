'use server';
import {randomUUID} from 'node:crypto';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../lib/api';
import {appOrigin,key} from '../../../../../lib/auth';
import {classStaffAccount,type ClassStaffScope} from '../../../../../lib/class-staff-inspection-contracts';
import {allowedClassStaffChanges,reviewedClassStaffScope,classStaffOperation,storedClassStaffState,sameClassStaffSnapshot,matchesClassStaffReceipt,
  type ClassStaffChangeReceipt,type ReviewedClassStaffSnapshot,type StoredClassStaffState} from '../../../../../lib/class-staff-reviewed-contracts';
import {sealClassStaffInspection,openClassStaffInspection,sealClassStaffChange,openClassStaffChange} from '../../../../../lib/class-staff-reviewed-ticket';
import {readReviewedClassStaff,submitReviewedClassStaff,readClassStaffOperation,currentReviewedClassStaffSchool} from '../../../../../lib/class-staff-reviewed-api';

type Failure={kind:'invalid'|'unavailable'|'uncertain';message:string};
export type StaffInspectionResult={kind:'idle'}|Failure|{kind:'inspected';subject:string;snapshot:ReviewedClassStaffSnapshot;choices:StoredClassStaffState[];ticket:string};
export type StaffReviewResult={kind:'idle'}|Failure|{kind:'reviewed';subject:string;snapshot:ReviewedClassStaffSnapshot;desiredState:StoredClassStaffState;operationId:string;ticket:string};
export type StaffChangeResult={kind:'idle'}|Failure|{kind:'recorded';receipt:ClassStaffChangeReceipt};
const invalid:Failure={kind:'invalid',message:'Enter one exact identifier and choose a valid reviewed action.'};
const unavailable:Failure={kind:'unavailable',message:'Current reviewed assignment, feature availability, or authority could not be verified. No assignment change is confirmed.'};
const uncertain:Failure={kind:'uncertain',message:'The operation receipt could not be verified. Check the exact recorded operation without sending another change.'};
const validOrigin=async()=>(await headers()).get('origin')===appOrigin();

const current=currentReviewedClassStaffSchool;
async function observed(scope:ClassStaffScope,token:string,operationId:string){
  const before=await current(scope);
  if(!before||before.token!==token)throw new Error('Current manager authority changed');
  const receipt=await readClassStaffOperation(token,scope,operationId);
  const after=await current(scope);
  if(!after||after.token!==token)throw new Error('Current manager authority changed');
  return receipt;
}

export async function probeReviewedClassStaff(raw:ClassStaffScope,form:FormData):Promise<StaffInspectionResult>{
  const scope=reviewedClassStaffScope.safeParse(raw),subject=classStaffAccount.safeParse(form.get('subject'));
  if(!await validOrigin()||!scope.success||!subject.success||form.getAll('subject').length!==1)return invalid;
  const access=await current(scope.data);
  if(!access)return unavailable;
  try{
    // This exact native endpoint is absent when the reviewed feature is disabled.
    // Legacy recorded assignment inspection is not a capability for writing.
    const snapshot=await readReviewedClassStaff(access.token,scope.data,subject.data);
    const after=await current(scope.data);
    if(!after||after.token!==access.token)return unavailable;
    const ticket=await sealClassStaffInspection(key(),access.token,{scope:scope.data,subject:subject.data,snapshot});
    return {kind:'inspected',subject:subject.data,snapshot,choices:allowedClassStaffChanges(after.school.permissions,snapshot),ticket};
  }catch{return unavailable;}
}

export async function reviewClassStaffChange(raw:ClassStaffScope,inspection:string,form:FormData):Promise<StaffReviewResult>{
  const scope=reviewedClassStaffScope.safeParse(raw),desired=storedClassStaffState.safeParse(form.get('desired'));
  if(!await validOrigin()||!scope.success||!desired.success||form.getAll('desired').length!==1||
    typeof inspection!=='string'||inspection.length>4096)return invalid;
  const access=await current(scope.data);
  if(!access)return unavailable;
  const proof=await openClassStaffInspection(key(),access.token,scope.data,inspection);
  if(!proof||!allowedClassStaffChanges(access.school.permissions,proof.snapshot).includes(desired.data))return unavailable;
  try{
    const now=await readReviewedClassStaff(access.token,scope.data,proof.subject);
    const after=await current(scope.data);
    if(!after||after.token!==access.token||!sameClassStaffSnapshot(now,proof.snapshot)||
       !allowedClassStaffChanges(after.school.permissions,now).includes(desired.data))return unavailable;
    const operationId=randomUUID();
    const ticket=await sealClassStaffChange(key(),access.token,{...proof,operationId,desiredState:desired.data});
    return {kind:'reviewed',subject:proof.subject,snapshot:now,desiredState:desired.data,operationId,ticket};
  }catch{return unavailable;}
}

export async function confirmClassStaffChange(raw:ClassStaffScope,ticket:string,form:FormData):Promise<StaffChangeResult>{
  const scope=reviewedClassStaffScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||form.getAll('confirmed').length!==1||form.get('confirmed')!=='yes'||
    typeof ticket!=='string'||ticket.length>4096)return invalid;
  const access=await current(scope.data);
  if(!access)return unavailable;
  const review=await openClassStaffChange(key(),access.token,scope.data,ticket);
  if(!review||!allowedClassStaffChanges(access.school.permissions,review.snapshot).includes(review.desiredState))return unavailable;
  try{
    const now=await readReviewedClassStaff(access.token,scope.data,review.subject);
    const after=await current(scope.data);
    if(!after||after.token!==access.token||!sameClassStaffSnapshot(now,review.snapshot)||
       !allowedClassStaffChanges(after.school.permissions,now).includes(review.desiredState))return unavailable;
  }catch{return unavailable;}
  try{
    // One explicit POST. No retry even if the request is interrupted.
    // Server checks exact state, revision, operation identity, and action grant.
    await submitReviewedClassStaff(access.token,review);
  }catch(cause){
    if(cause instanceof ApiError&&[400,401,403,404,409].includes(cause.status))return unavailable;
    return uncertain;
  }
  try{
    const receipt=await observed(scope.data,access.token,review.operationId);
    return matchesClassStaffReceipt(receipt,review)?{kind:'recorded',receipt}:uncertain;
  }catch{return uncertain;}
}

export async function checkReviewedClassStaff(raw:ClassStaffScope,ticket:string):Promise<StaffChangeResult>{
  const scope=reviewedClassStaffScope.safeParse(raw);
  if(!await validOrigin()||!scope.success||typeof ticket!=='string'||ticket.length>4096)return invalid;
  const access=await current(scope.data);
  if(!access)return unavailable;
  const review=await openClassStaffChange(key(),access.token,scope.data,ticket);
  if(!review)return unavailable;
  try{
    const receipt=await observed(scope.data,access.token,review.operationId);
    return matchesClassStaffReceipt(receipt,review)?{kind:'recorded',receipt}:uncertain;
  }catch{return uncertain;}
}

export async function checkKnownClassStaffOperation(raw:ClassStaffScope,form:FormData):Promise<StaffChangeResult>{
  const scope=reviewedClassStaffScope.safeParse(raw),operation=classStaffOperation.safeParse(form.get('operation'));
  if(!await validOrigin()||!scope.success||!operation.success||form.getAll('operation').length!==1)return invalid;
  const access=await current(scope.data);
  if(!access)return unavailable;
  try{return {kind:'recorded',receipt:await observed(scope.data,access.token,operation.data)};}
  catch{return uncertain;}
}
