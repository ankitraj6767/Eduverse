'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {z} from 'zod';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {cancelStaffLibraryReservation,readStaffLibraryReservations} from '../../../../lib/staff-library-reservation-api';
import {RESERVATIONS_STAFF_PAGE,reservationId,reservationRevisionInput,sameReviewedReservation,staffQueueReservation,staffReservationPath,
  staffReservationScope,type StaffReservationReceipt} from '../../../../lib/staff-library-reservation-contracts';
import {staffLibraryReservationAccess} from './access';

export type StaffCancellation={kind:'idle'|'saved'|'error'|'stale'|'uncertain';message?:string;receipt?:StaffReservationReceipt};
const denied:StaffCancellation={kind:'error',message:'This reservation is not available for cancellation in this exact book.'};
const stale:StaffCancellation={kind:'stale',message:'The exact reservation, availability or revision changed. Reload and review before trying again.'};
const uncertain:StaffCancellation={kind:'uncertain',message:'The change was not confirmed. Verify the exact reservation’s status before trying again; no automatic retry was made.'};
const reviewedQueueEntry=z.strictObject({row:staffQueueReservation,after:z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER).optional()});
export async function cancelReviewedStaffReservation(rawScope:unknown,rawGuide:unknown,form:FormData):Promise<StaffCancellation>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'error',message:'Review and confirm this exact reservation, book and revision before cancelling.'};
  const scope=staffReservationScope.safeParse(rawScope),guide=reviewedQueueEntry.nullable().safeParse(rawGuide);
  if(!scope.success||!guide.success)return denied;
  const id=reservationId.safeParse(guide.data?.row.id??form.get('reservationId'));
  const revision=reservationRevisionInput.safeParse(guide.data?String(guide.data.row.revision):form.get('expectedRevision'));
  if(!id.success||!revision.success)return {kind:'error',message:'Enter the known reservation ID and exact revision.'};
  const access=await staffLibraryReservationAccess(scope.data.school,'canManage');
  if(access.grants.canRead!==!!guide.data)return denied;
  try{
    if(guide.data){
      const {row,after}=guide.data;
      const visible=await readStaffLibraryReservations(access.token,scope.data,after);
      if(!visible.slice(0,RESERVATIONS_STAFF_PAGE).some(value=>sameReviewedReservation(value,row)))return stale;
    }
  }catch(cause){
    if(cause instanceof ApiError&&(cause.status===403||cause.status===404))return denied;
    return {kind:'error',message:'The exact queue entry could not be rechecked. Nothing was submitted.'};
  }
  try{
    const receipt=await cancelStaffLibraryReservation(access.token,scope.data,id.data,revision.data);
    if(guide.data)revalidatePath(staffReservationPath(scope.data.school,scope.data.book));
    return {kind:'saved',receipt,message:'The exact reservation was cancelled. No copy was assigned and no notice was sent.'};
  }catch(cause){
    if(cause instanceof ApiError){
      if(cause.status===401)return {kind:'error',message:'Sign in again before cancelling a reservation.'};
      if(cause.status===403||cause.status===404)return denied;
      if(cause.status===409)return stale;
      if(cause.status===400)return {kind:'error',message:'Check the exact book, reservation ID and revision.'};
    }
    return uncertain;
  }
}
