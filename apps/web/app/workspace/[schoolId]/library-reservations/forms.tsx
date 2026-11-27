'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {reservationId,reservationRevisionInput,staffReservationPath,type StaffQueueReservation,type StaffReservationScope}
  from '../../../../lib/staff-library-reservation-contracts';
import styles from '../homework/homework.module.css';
import {cancelReviewedStaffReservation,type StaffCancellation} from './actions';

type Guide={row:StaffQueueReservation;after?:number};
const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

export function StaffReservationCancelForm({scope,guide}:{scope:StaffReservationScope;guide:Guide|null}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [id,setId]=useState('');
  const [revision,setRevision]=useState('');
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<StaffCancellation,FormData>(async(_prior,form)=>{
    const result=await cancelReviewedStaffReservation(scope,guide,form);setChecked(false);return result;
  },{kind:'idle'});
  const valid=!!guide||reservationId.safeParse(id).success&&reservationRevisionInput.safeParse(revision).success;
  const settled=['saved','stale','uncertain'].includes(state.kind);
  const path=staffReservationPath(scope.school,scope.book,guide?.after);
  return <form className={styles.form} action={submit} aria-label={guide?'Cancel exact reservation at position '+guide.row.position:'Cancel a known exact reservation'}>
    <fieldset className={styles.form} disabled={!ready||busy||settled}>
      {!guide&&<>
        <label>Known reservation ID<input name="reservationId" required maxLength={36} autoComplete="off" value={id}
          onChange={event=>{setId(event.target.value);setChecked(false);}}/></label>
        <label>Reviewed revision<input name="expectedRevision" required inputMode="numeric" maxLength={16} value={revision}
          onChange={event=>{setRevision(event.target.value);setChecked(false);}}/></label>
      </>}
      {valid&&<>
        <p className={styles.instructions}><strong>Review:</strong> Cancel reservation {guide?guide.row.id:id.toLowerCase()} at revision{' '}
          {guide?guide.row.revision:revision} for book {scope.book}.</p>
        {guide&&<p>Current queue position {guide.row.position} · {guide.row.state==='READY'?'Ready':'Waiting'} · expires at the start of {guide.row.expiresOn}.</p>}
        <p>This removes the exact reservation. It does not check out a book, assign a copy, or send a notice.</p>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm cancellation of this exact book, reservation and revision.</label>
      </>}
      <button type="submit" className="button primary" disabled={!valid||!checked}>{busy?'Checking…':'Cancel reviewed reservation'}</button>
    </fieldset>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {state.receipt&&<p className={styles.instructions}>Receipt: {state.receipt.id} · Revision {state.receipt.revision}.</p>}
    {settled&&<p><a href={path}>{guide?'Reload exact book queue':'Reopen this exact book scope'}</a></p>}
  </form>;
}
