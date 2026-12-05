'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {staffLeaveAdminPath,staffLeaveExactPath,type LeaveAdminDecision,type StaffLeaveAdminCategory,type StaffLeaveReviewItem}
  from '../../../../lib/staff-leave-admin-contracts';
import styles from '../homework/homework.module.css';
import {createReviewedLeaveCategory,decideReviewedStaffLeave,saveReviewedLeaveCategory,type LeaveAdminSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const idle:LeaveAdminSave={kind:'idle'};
const done=(state:LeaveAdminSave)=>state.kind==='saved'||state.kind==='stale'||state.kind==='uncertain';
function Result({state,url}:{state:LeaveAdminSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {done(state)&&<p><a href={url}>{state.kind==='uncertain'?'Check this exact request without resending':state.kind==='stale'?'Reload the exact leave workspace':'Refresh leave workspace'}</a></p>}
  </>;
}
export function LeaveCategoryForm({school,after,row}:{school:string;after?:string;row?:StaffLeaveAdminCategory}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<LeaveAdminSave,FormData>((_old,data)=>row?
    saveReviewedLeaveCategory(school,row.id,after,data):createReviewedLeaveCategory(school,data),idle);
  return <form className={styles.form} action={submit} aria-label={row?'Edit leave category '+row.code:'Create leave category'}>
    <fieldset className={styles.form} disabled={!ready||busy||done(state)} onChange={event=>{
      const target=event.target;
      if(!(target instanceof HTMLInputElement)||target.name!=='confirmed')setChecked(false);
    }}>
      {row?<><input type="hidden" name="expectedRevision" value={row.revision}/><p>Permanent code: {row.code}.</p></>:
        <label>Category code<input name="code" required maxLength={32} autoComplete="off"/></label>}
      <label>Category label<input name="label" required maxLength={120} defaultValue={row?.label}/></label>
      {row?<label>Category availability<select name="enabled" defaultValue={row.enabled?'enabled':'disabled'}>
        <option value="enabled">Enabled for new requests</option>
        <option value="disabled">Disabled for new requests</option>
      </select></label>:<p>This category starts enabled. The code is stored in uppercase and cannot be changed.</p>}
      {row&&<p>Renaming or disabling the category does not rewrite existing requests.</p>}
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={event=>setChecked(event.target.checked)}/> I reviewed and confirm this exact category and change.</label>
      <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':row?'Save reviewed category':'Create reviewed category'}</button>
    </fieldset>
    <Result state={state} url={staffLeaveAdminPath(school,'categories',undefined,after)}/>
  </form>;
}
export function LeaveDecisionForm({school,row,queueAfter}:{school:string;row:StaffLeaveReviewItem;queueAfter?:string}){
  const [decision,setDecision]=useState<LeaveAdminDecision|''>('');
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const [state,submit,busy]=useActionState<LeaveAdminSave,FormData>((_old,data)=>decideReviewedStaffLeave(school,row,data),idle);
  const verb=decision==='APPROVE'?'Approve':decision==='REJECT'?'Reject':'Record';
  return <form action={submit} className={styles.form} aria-label="Decide exact staff leave request">
    <fieldset className={styles.form} disabled={!ready||busy||done(state)}>
      <label>Leave decision<select name="decision" required value={decision} onChange={event=>{
        const selected=event.target.value;
        setDecision(selected==='APPROVE'||selected==='REJECT'?selected:'');setChecked(false);
      }}>
        <option value="">Select a decision</option><option value="APPROVE">Approve</option><option value="REJECT">Reject</option>
      </select></label>
      {decision&&<>
        <p><strong>Review:</strong> {verb} {row.staffLabel}’s {row.categoryLabel} request ({row.startsOn} to {row.endsOn}, school local), revision {row.revision}.</p>
        <p>This decision is final in this workflow. It does not send a message, change payroll or create a calendar entry.</p>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm this selected decision for the exact request and dates.</label>
      </>}
      <button className="button primary" type="submit" disabled={!decision||!checked}>{busy?'Checking…':verb+' reviewed request'}</button>
    </fieldset>
    <Result state={state} url={staffLeaveExactPath(school,row.id,queueAfter,state.kind==='uncertain')}/>
  </form>;
}
