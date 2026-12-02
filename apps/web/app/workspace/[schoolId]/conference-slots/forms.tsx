'use client';

import {useActionState,useState,useSyncExternalStore} from 'react';
import {conferencePlanForm,conferencePlanForSchool,conferenceSlotCheckPath,type StaffConferenceOperation,type StaffConferenceScope,type StaffConferenceSlot} from '../../../../lib/staff-conference-contracts';
import styles from '../homework/homework.module.css';
import {changeReviewedConference,planReviewedConference,type ConferenceSave} from './actions';
import {ConferenceTimes} from './times';

const idle:ConferenceSave={kind:'idle'};
function Result({state,url}:{state:ConferenceSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {(state.kind==='stale'||state.kind==='saved')&&<p><a href={url}>{state.kind==='stale'?'Reload exact class slots':'Refresh exact class slots'}</a></p>}
  </>;
}
type Context={scope:StaffConferenceScope;timezone:string;audience:string;url:string};
const empty={label:'',facilitatorLabel:'',day:'',start:'',end:'',startOffset:'',endOffset:''};
export function PlanOwnConferenceForm({scope,timezone,audience,url,year,now}:{year:{startsOn:string;endsOn:string};now:number}&Context){
  const [values,setValues]=useState(empty);
  const [checked,setChecked]=useState(false);
  const update=(name:keyof typeof empty,value:string)=>{setValues(prior=>({...prior,[name]:value}));setChecked(false);};
  const [state,submit,busy]=useActionState<ConferenceSave,FormData>((_state,data)=>planReviewedConference(scope,timezone,data),idle);
  const parsed=conferencePlanForm.safeParse(values);
  const preview=parsed.success?conferencePlanForSchool(parsed.data,timezone,year,now):null;
  return <form action={submit} className={styles.form} aria-label="Plan your own exact class conference slot">
    <fieldset className={styles.form} disabled={busy||state.kind==='stale'||state.kind==='saved'}>
      <label>Slot title<input autoComplete="off" name="label" maxLength={120} required value={values.label} onChange={e=>update('label',e.target.value)}/></label>
      <label>Your facilitator display name<input autoComplete="off" name="facilitatorLabel" maxLength={120} required value={values.facilitatorLabel} onChange={e=>update('facilitatorLabel',e.target.value)}/></label>
      <p>The slot title and your display name are shown to eligible guardians. Do not enter student names, notes, or contact details.</p>
      <label>School-local date<input name="day" type="date" min={year.startsOn} max={year.endsOn} required value={values.day} onChange={e=>update('day',e.target.value)}/></label>
      <label>Start time at school<input name="start" type="time" step={60} required value={values.start} onChange={e=>update('start',e.target.value)}/></label>
      <label>End time at school<input name="end" type="time" step={60} required value={values.end} onChange={e=>update('end',e.target.value)}/></label>
      <label>Start UTC offset<input name="startOffset" autoComplete="off" maxLength={6} required placeholder="+05:30" value={values.startOffset} onChange={e=>update('startOffset',e.target.value)}/></label>
      <label>End UTC offset (optional)<input name="endOffset" autoComplete="off" maxLength={6} value={values.endOffset} onChange={e=>update('endOffset',e.target.value)}/></label>
      <p>Times are for {timezone}. Enter the UTC offset on that school date (for example, +05:30). Leave end offset blank if it matches the start. If clocks change, enter each offset explicitly.</p>
      {parsed.success&&!preview&&<p role="status">These times do not make a valid upcoming 10–60-minute slot in this school’s timezone and academic year.</p>}
      {preview&&<section aria-label="Review exact school-local conference times">
        <h3>Review this class slot</h3>
        <p><strong>{audience}</strong> · {preview.label} · Facilitated by {preview.facilitatorLabel}</p>
        <ConferenceTimes start={preview.startsAt} end={preview.endsAt} timezone={timezone}/>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact class, school-local times, and facilitator display name.</label>
      </section>}
      <button type="submit" className="button primary" disabled={!preview||!checked}>{busy?'Checking slot…':'Plan reviewed slot'}</button>
    </fieldset>
    <Result state={state} url={url}/>
  </form>;
}
const subscribeToHydration=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
export function ChangeConferenceForm({scope,audience,url,slot,after,operation}:
  Omit<Context,'timezone'>&{slot:StaffConferenceSlot;after?:string;operation:StaffConferenceOperation}){
  // The native disclosure can open before React can handle checkbox changes.
  const ready=useSyncExternalStore(subscribeToHydration,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const release=operation==='release-reservation';
  const [state,submit,busy]=useActionState<ConferenceSave,FormData>(
    (_state,data)=>changeReviewedConference(scope,operation,slot,after,data),idle);
  return <details className="attendance-roster">
    <summary>{release?'Review reservation release':'Review cancellation'}</summary>
    <form action={submit} className={styles.form} aria-label={(release?'Release reservation on ':'Cancel exact slot ')+slot.label}>
      <p><strong>{audience}</strong> · {slot.label} · {slot.facilitatorLabel}</p>
      <ConferenceTimes start={slot.startsAt} end={slot.endsAt} timezone={slot.timezone}/>
      <p>{release?'This releases the current reservation for this exact slot and makes the slot available again. It does not send a notice.':
        'This closes only the selected unreserved slot. It sends no notice and cannot be undone.'}</p>
      <fieldset className={styles.form} disabled={!ready||busy||state.kind==='stale'||state.kind==='saved'}>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setChecked(e.target.checked)}/>
          {release?' I confirm release of this exact slot’s current reservation.':' I confirm cancellation of this exact unreserved slot.'}</label>
        <button type="submit" className="button secondary" disabled={!checked}>
          {busy?'Checking slot…':release?'Release reviewed reservation':'Cancel reviewed slot'}
        </button>
      </fieldset>
      <Result state={state} url={url}/>
      {state.kind==='stale'&&<p><a href={conferenceSlotCheckPath(scope,slot.id,after)}>Check this exact slot before doing anything else</a></p>}
    </form>
  </details>;
}
