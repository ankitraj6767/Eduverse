'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {capacityIsUnchanged,capacityIssue,eventCapacityFieldInput,eventCapacityPath,
  type CapacityContext,type CapacityScope,type CapacityView} from '../../../../lib/event-capacity-contracts';
import styles from '../homework/homework.module.css';
import {saveReviewedCapacity,type CapacitySave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

export function CapacityForm({event,scope,config,schoolToday}:{event:CapacityContext;scope:CapacityScope;config:CapacityView|null;schoolToday:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [capacity,setCapacity]=useState(config?.capacity==null?'':String(config.capacity));
  const [opensOn,setOpen]=useState(config?.opensOn??'');
  const [closesOn,setClose]=useState(config?.closesOn??'');
  const [enabled,setEnabled]=useState(config?.enabled?'enabled':'disabled');
  const [expectedRevision,setRevision]=useState(config?String(config.revision):'');
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<CapacitySave,FormData>(async(_prior,form)=>{
    const result=await saveReviewedCapacity(scope,{event,capacity:config},form);setChecked(false);return result;
  },{kind:'idle'});
  const input=eventCapacityFieldInput.safeParse({capacity,opensOn,closesOn,enabled,expectedRevision});
  const issue=input.success&&capacityIssue(input.data,event.startsOn,schoolToday,config?.reserved);
  const unchanged=input.success&&config&&capacityIsUnchanged(config,input.data);
  const valid=input.success&&!issue&&!unchanged;
  const settled=['saved','stale','uncertain'].includes(result.kind);
  return <form className={styles.form} action={submit} aria-label="Review exact seat capacity">
    <fieldset className={styles.form} disabled={!ready||busy||settled}>
      {!config&&<>
        <p>You can configure seats for this event but cannot see current capacity or counts. Enter only an independently verified revision. Revision 0 means no existing configuration.</p>
        <label>Known capacity revision<input name="expectedRevision" maxLength={16} inputMode="numeric" required value={expectedRevision}
          onChange={change=>{setRevision(change.target.value);setChecked(false);}}/></label>
      </>}
      <label>Seat capacity<input name="capacity" maxLength={4} inputMode="numeric" required value={capacity}
        onChange={change=>{setCapacity(change.target.value);setChecked(false);}}/></label>
      <label>Opens on<input name="opensOn" type="date" min="1900-01-01" max="9999-12-31" required value={opensOn}
        onChange={change=>{setOpen(change.target.value);setChecked(false);}}/></label>
      <label>Closes on<input name="closesOn" type="date" min="1900-01-01" max="9999-12-31" required value={closesOn}
        onChange={change=>{setClose(change.target.value);setChecked(false);}}/></label>
      <p className="hint">Dates are inclusive, based on the school calendar, and may span no more than 90 days. Close intake before the event starts.</p>
      <label>New seat intake<select name="enabled" value={enabled} onChange={change=>{setEnabled(change.target.value);setChecked(false);}}>
        <option value="disabled">Disabled</option><option value="enabled">Enabled during the window</option>
      </select></label>
      {issue&&<p role="alert">{issue}</p>}
      {valid&&<>
        <p className={styles.instructions}><strong>Review:</strong> {event.title} ({event.eventId}), capacity {capacity},
          {' '}{opensOn} to {closesOn}, intake {enabled}, current revision {expectedRevision}.</p>
        <p>Changing the window or disabling intake does not cancel any existing seats.</p>
        <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
          onChange={change=>setChecked(change.target.checked)}/> I confirm this exact event, capacity, dates and revision.</label>
      </>}
      <button type="submit" className="button primary" disabled={!valid||!checked}>{busy?'Checking…':'Save reviewed registration settings'}</button>
    </fieldset>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className={styles.instructions}>Event receipt: {result.receipt.eventId} · revision {result.receipt.revision}.</p>}
    {settled&&<p><a href={eventCapacityPath(scope.school,scope.event)}>Reload exact event capacity</a></p>}
  </form>;
}
