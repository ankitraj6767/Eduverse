'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../../../lib/api';
import {appOrigin} from '../../../../../../lib/auth';
import {changeStaffCertificate,exactStaffCertificate,newCertificateDraft,staffCertificateActions} from '../../../../../../lib/staff-certificate-api';
import {canChangeCertificate,certDraftInput,certDraftReview,certificatePath,certificateSnapshot,certOperation,certScope,
  sameCertificateSnapshot,staffCertificate,type CertificateScope}
  from '../../../../../../lib/staff-certificate-contracts';
import {exactStudentCertificateAccess} from './access';

export type CertificateSave={kind:'idle'|'stale'|'denied'|'error'|'saved';message?:string;id?:string};
const stale:CertificateSave={kind:'stale',message:'The exact certificate, review revision, or current enrollment changed. Reload and review before trying again.'};
const denied:CertificateSave={kind:'denied',message:'This action is not available to this account. Approval and release require distinct staff accounts.'};
const confirm=async(form:FormData)=>(await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
function refresh(scope:CertificateScope,id?:string){
  revalidatePath(certificatePath(scope));
  if(id)revalidatePath(certificatePath(scope,id));
}
function failure(cause:unknown,drafting=false):CertificateSave{
  if(cause instanceof ApiError){
    if(cause.status===401)return {kind:'denied',message:'Sign in again before changing a certificate.'};
    if(cause.status===403)return denied;
    if(cause.status===404)return stale;
    if(cause.status===400)return {kind:'error',message:'Check the exact current placement, reference code and selected operation.'};
    if(cause.status===409)return drafting?{kind:'stale',message:'This reference may already be used, or the current placement changed. Reload to verify before creating another draft.'}:stale;
  }
  return {kind:'stale',message:'The change was not confirmed. Reload this exact student’s certificates before trying again.'};
}
export async function draftReviewedCertificate(rawScope:unknown,rawReview:unknown,form:FormData):Promise<CertificateSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm the exact student, placement and certificate reference.'};
  const scope=certScope.safeParse(rawScope),review=certDraftReview.safeParse(rawReview),
    input=certDraftInput.safeParse({reference:form.get('reference'),academicYearId:form.get('academicYearId')});
  if(!scope.success||!review.success||!input.success)return {kind:'error',message:'Choose a current placement and enter a valid certificate reference.'};
  const {caps,grants,token}=await exactStudentCertificateAccess(scope.data);
  if(!grants.canDraft)return denied;
  const current=certificateSnapshot(caps,input.data.academicYearId);
  if(!current||!sameCertificateSnapshot(current,review.data))return stale;
  try{
    const row=await newCertificateDraft(token,scope.data,input.data);
    refresh(scope.data);
    if(!sameCertificateSnapshot(row,review.data))
      return {kind:'stale',id:row.id,message:'The draft was created but the captured labels or date changed. Inspect that exact draft before taking any further action.'};
    return {kind:'saved',id:row.id,message:'Private Bonafide certificate metadata drafted. Nothing was released.'};
  }catch(cause){return failure(cause,true);}
}
export async function changeReviewedCertificate(rawScope:unknown,rawCert:unknown,rawOperation:string,form:FormData):Promise<CertificateSave>{
  if(!await confirm(form))return {kind:'error',message:'Confirm the action for this exact certificate and revision.'};
  const scope=certScope.safeParse(rawScope),review=staffCertificate.safeParse(rawCert),operation=certOperation.safeParse(rawOperation);
  if(!scope.success||!review.success||!operation.success)return denied;
  const {token,grants}=await exactStudentCertificateAccess(scope.data);
  if(operation.data==='approval'?!grants.canReview:!grants.canPublish)return denied;
  try{
    const current=await exactStaffCertificate(token,scope.data,review.data.id);
    if(current.state!==review.data.state||current.revision!==review.data.revision||current.reference!==review.data.reference||
      current.issuedOn!==review.data.issuedOn||!sameCertificateSnapshot(current,review.data))return stale;
    const eligibility=await staffCertificateActions(token,scope.data,current.id);
    if(!canChangeCertificate(current,operation.data,grants,eligibility))return denied;
    await changeStaffCertificate(token,scope.data,current,operation.data);
    refresh(scope.data,current.id);
    return {kind:'saved',message:operation.data==='approval'?'Draft approved. It is still private.':
      operation.data==='release'?'Metadata released in Eduverse. Nothing was sent outside the app.':
        'Released metadata withdrawn. Its reference and staff history remain.'};
  }catch(cause){return failure(cause);}
}
