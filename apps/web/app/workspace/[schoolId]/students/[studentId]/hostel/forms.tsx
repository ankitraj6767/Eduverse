'use client';

import {useActionState,useState} from 'react';
import type {HostelAvailableBed,HostelReviewedStudent,HostelStaffAllocation} from '../../../../../../lib/hostel-allocation-staff-contracts';
import styles from '../../../homework/homework.module.css';
import {allocateReviewedBed,releaseReviewedBed,type HostelAllocationSave} from './actions';

const idle:HostelAllocationSave={kind:'idle'};
const needsFreshReview=(state:HostelAllocationSave)=>state.kind==='stale'||state.kind==='saved'||state.kind==='unconfirmed';
type ReviewContext={school:string;student:string;learner:HostelReviewedStudent;url:string};
type ReviewFormProps=ReviewContext&({mode:'allocate';bed:HostelAvailableBed;after?:string}|{mode:'release';bed:HostelStaffAllocation});
export function ReviewedHostelBed(props:ReviewFormProps){
  const {school,student,learner,url,bed}=props;
  const release=props.mode==='release';
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<HostelAllocationSave,FormData>((previous,data)=>{
    // A submission queued before the fieldset was disabled is not a fresh staff review.
    if(needsFreshReview(previous))return previous;
    return props.mode==='release'?releaseReviewedBed(school,student,learner,props.bed,data):
      allocateReviewedBed(school,student,learner,props.bed,props.after,data);
  },idle);
  return <form action={submit} className={styles.form} aria-label={release?'Release exact hostel allocation':'Allocate exact hostel bed'}>
    <p><strong>Student:</strong> {learner.displayName} ({learner.studentNumber})</p>
    <p><strong>Bed:</strong> {bed.buildingLabel} · {bed.roomLabel} · {bed.bedCode}</p>
    <p style={{overflowWrap:'anywhere'}}><strong>Inventory reference:</strong> {bed.bedId}</p>
    {release&&<p>This releases only the selected student’s bed. It does not close inventory or change any other allocation.</p>}
    <fieldset disabled={busy||needsFreshReview(state)} className={styles.form}>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/>
        {release?' I confirm release of this exact student’s bed.':' I confirm this exact student and bed.'}</label>
      <button className={release?'button secondary':'button primary'} type="submit" disabled={!checked}>
        {busy?'Checking…':release?'Release reviewed bed':'Allocate reviewed bed'}
      </button>
    </fieldset>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url}>Reload exact hostel allocation</a></p>}
    {state.kind==='unconfirmed'&&state.checkHref&&<p><a href={state.checkHref}>Check the current allocation without resending</a></p>}
  </form>;
}
