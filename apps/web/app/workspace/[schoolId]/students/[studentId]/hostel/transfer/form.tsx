'use client';
import {useActionState,useEffect,useState} from 'react';
import type {HostelAvailableBed,HostelReviewedStudent,HostelStaffAllocation} from '../../../../../../../lib/hostel-allocation-staff-contracts';
import styles from '../../../../homework/homework.module.css';
import {transferReviewedHostelBed,type HostelTransferSave} from './actions';
type Props={
  school:string;student:string;learner:HostelReviewedStudent;source:HostelStaffAllocation;
  bed:HostelAvailableBed;after?:string;refreshHref:string;
};
const idle:HostelTransferSave={kind:'idle'};
const finished=(state:HostelTransferSave)=>state.kind!=='idle';
export function ReviewedHostelTransfer({school,student,learner,source,bed,after,refreshHref}:Props){
  const [ready,setReady]=useState(false),[checked,setChecked]=useState(false);
  useEffect(()=>{setReady(true);},[]);
  const [state,submit,busy]=useActionState<HostelTransferSave,FormData>((previous,data)=>
    !ready||finished(previous)?previous:transferReviewedHostelBed(school,student,learner,source,bed,after,data),idle);
  return <form action={submit} className={styles.form} aria-label="Confirm exact hostel room transfer">
    <p><strong>Student:</strong> {learner.displayName} ({learner.studentNumber})</p>
    <p><strong>From:</strong> {source.buildingLabel} · {source.roomLabel} · {source.bedCode}</p>
    <p><strong>To:</strong> {bed.buildingLabel} · {bed.roomLabel} · {bed.bedCode}</p>
    <p>The existing assignment is kept if the transfer cannot be saved. Past attendance stays with the room where it was recorded.</p>
    <fieldset disabled={!ready||busy||finished(state)} className={styles.form}>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
        onChange={event=>setChecked(event.target.checked)}/> I confirm these exact current and destination beds.</label>
      <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Transfer to reviewed bed'}</button>
    </fieldset>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {state.kind==='unconfirmed'&&state.checkHref
      ?<p><a href={state.checkHref} referrerPolicy="no-referrer">Check the current allocation without resending</a></p>
      :finished(state)&&<p><a href={refreshHref}>Return to the current allocation</a></p>}
  </form>;
}
