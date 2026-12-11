'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {MAINTENANCE_STATE_LABELS,maintenanceId,maintenanceMatchesRevision,maintenanceReviewedRevision,maintenanceState,maintenanceTarget,nextMaintenanceStates,
  staffMaintenancePath,type StaffMaintenanceRequest,type StaffMaintenanceScope} from '../../../../lib/staff-maintenance-contracts';
import styles from '../homework/homework.module.css';
import {changeReviewedMaintenance,type MaintenanceSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

export function MaintenanceTriageForm({scope,review,reloadUrl}:{scope:StaffMaintenanceScope;review:StaffMaintenanceRequest|null;reloadUrl?:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [request,setRequest]=useState('');
  const [revision,setRevision]=useState('');
  const [knownState,setKnown]=useState('');
  const [target,setTarget]=useState('');
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<MaintenanceSave,FormData>(async(_prior,form)=>{
    const result=await changeReviewedMaintenance(scope,review,form);setChecked(false);return result;
  },{kind:'idle'});
  const current=maintenanceState.safeParse(review?.state??knownState),desired=maintenanceTarget.safeParse(target);
  const choices=current.success?nextMaintenanceStates(current.data):[];
  const rev=maintenanceReviewedRevision.safeParse(review?String(review.revision):revision);
  const valid=(!!review||maintenanceId.safeParse(request).success)&&rev.success&&rev.data<3&&current.success&&maintenanceMatchesRevision(current.data,rev.data)&&desired.success&&choices.includes(desired.data);
  const settled=['saved','stale','uncertain'].includes(result.kind);
  return <form className={styles.form} action={submit} aria-label={review?'Review exact maintenance transition':'Triage a known maintenance request'}>
    <fieldset className={styles.form} disabled={!ready||busy||settled}>
      {!review&&<>
        <label>Known request ID<input name="requestId" required maxLength={36} autoComplete="off" value={request}
          onChange={event=>{setRequest(event.target.value);setChecked(false);}}/></label>
        <label>Known revision<input name="expectedRevision" required inputMode="numeric" maxLength={1} value={revision}
          onChange={event=>{setRevision(event.target.value);setChecked(false);}}/></label>
        <label>Known current status<select name="knownState" required value={knownState} onChange={event=>{
          setKnown(event.target.value);setTarget('');setChecked(false);
        }}>
          <option value="">Choose the known status</option><option value="OPEN">Open</option>
          <option value="TRIAGED">Triaged</option><option value="IN_PROGRESS">In progress</option>
        </select></label>
      </>}
      {!review&&rev.success&&current.success&&!maintenanceMatchesRevision(current.data,rev.data)&&<p>The supplied status and revision do not match. Check the known request details.</p>}
      <label>Next maintenance status<select name="state" required value={target} onChange={event=>{setTarget(event.target.value);setChecked(false);}}>
        <option value="">Choose next status</option>
        {choices.map(state=><option value={state} key={state}>{MAINTENANCE_STATE_LABELS[state]}</option>)}
      </select></label>
      {valid&&current.success&&desired.success&&<>
        <p className={styles.instructions}><strong>Review:</strong> Request {review?.id??request.toLowerCase()} · revision {review?.revision??revision} ·{' '}
          {MAINTENANCE_STATE_LABELS[current.data]} to {MAINTENANCE_STATE_LABELS[desired.data]}.</p>
        <p>This updates the report only. It does not close the room, change bookings or send a notice.</p>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact request, revision and transition.</label>
      </>}
      <button type="submit" className="button primary" disabled={!valid||!checked}>{busy?'Checking…':'Save reviewed maintenance status'}</button>
    </fieldset>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className={styles.instructions}>Receipt: {result.receipt.id} · {MAINTENANCE_STATE_LABELS[result.receipt.state]} · Revision {result.receipt.revision}.</p>}
    {settled&&<p><a href={reloadUrl??staffMaintenancePath(scope,review?.id)}>Reload exact maintenance workspace</a></p>}
  </form>;
}
