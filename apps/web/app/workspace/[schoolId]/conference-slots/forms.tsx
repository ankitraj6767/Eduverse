'use client';

import {useActionState,useEffect,useState,useSyncExternalStore} from 'react';
import {conferenceOffsetChoicePair,conferenceOffsetChoices,conferencePlanForm,conferencePlanForSchool,conferenceSlotCheckPath,scheduleConferenceOffsetProof,type ConferenceOffsetChoice,type StaffConferenceOperation,type StaffConferenceScope,type StaffConferenceSlot} from '../../../../lib/staff-conference-contracts';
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
type OffsetSuggestions={key:string;choices:ReturnType<typeof conferenceOffsetChoicePair>};
type CheckedEnd={key:string;choices:ConferenceOffsetChoice[]|null};
function OffsetOptions({label,choices,selected,select}:{
  label:'Start'|'End';choices:ConferenceOffsetChoice[]|null;selected:string;select:(offset:string)=>void;
}){
  if(choices===null)return <p role="status">{label}: enter a valid school-local date and time to check its offset.</p>;
  if(choices.length===0)return <p role="status">{label}: this local time does not occur in the school timezone. Choose another time.</p>;
  return <fieldset><legend>{label} time occurrence</legend>
    {choices.map(({offset},index)=><button key={offset} type="button" className="button secondary"
      aria-pressed={selected===offset} onClick={()=>select(offset)}>{label} {offset}
      {choices.length===2?(index===0?' (earlier occurrence)':' (later occurrence)'):choices.length>2?' (occurrence '+(index+1)+')':''}</button>)}
  </fieldset>;
}
export function PlanOwnConferenceForm({scope,timezone,audience,url,year,now}:{year:{startsOn:string;endsOn:string};now:number}&Context){
  const [values,setValues]=useState(empty);
  const [confirmedKey,setConfirmedKey]=useState<string>();
  const [suggestions,setSuggestions]=useState<OffsetSuggestions>();
  const [manualEnd,setManualEnd]=useState<CheckedEnd>();
  const [editEpoch,bumpEdit]=useState(0);
  const update=(name:keyof typeof empty,value:string)=>{
    if(name==='day'||name==='start'||name==='end'){
      setSuggestions(undefined);
      setValues(prior=>({...prior,[name]:value,
        ...(name==='day'||name==='start'?{startOffset:''}:{}),...(name==='day'||name==='end'?{endOffset:''}:{})}));
    }else setValues(prior=>({...prior,[name]:value}));
    if(name==='day'||name==='start'||name==='end'||name==='startOffset'||name==='endOffset')bumpEdit(epoch=>epoch+1);
    setConfirmedKey(undefined);
  };
  const [state,submit,busy]=useActionState<ConferenceSave,FormData>((_state,data)=>planReviewedConference(scope,timezone,data),idle);
  const parsed=conferencePlanForm.safeParse(values);
  const baseline=parsed.success?conferencePlanForSchool(parsed.data,timezone,year,now):null;
  const context=JSON.stringify([scope.school,scope.year,scope.cls,timezone]);
  const choiceKey=JSON.stringify([context,values.day,values.start,values.end]);
  const endKey=JSON.stringify([context,values.day,values.end,editEpoch]);
  const checkedPair=suggestions?.key===choiceKey?suggestions:undefined;
  const possibleEnd=checkedPair?.choices?.end??(manualEnd?.key===endKey?manualEnd.choices:null);
  const proofUnavailable=!!baseline&&!values.endOffset&&manualEnd?.key===endKey&&manualEnd.choices===null;
  const needsEndProof=!!baseline&&!values.endOffset&&possibleEnd===null&&!proofUnavailable;
  useEffect(()=>{
    if(!needsEndProof)return;
    return scheduleConferenceOffsetProof(()=>conferenceOffsetChoices(values.day,values.end,timezone),
      choices=>setManualEnd({key:endKey,choices}));
  },[needsEndProof,endKey,values.day,values.end,timezone]);
  const canCheckOffsets=values.day>=year.startsOn&&values.day<=year.endsOn&&!!values.start&&!!values.end;
  const needsEndOccurrence=!values.endOffset&&(possibleEnd?.length??0)>1;
  const unresolved=checkedPair?.choices?.start.length===0||possibleEnd?.length===0||needsEndOccurrence||needsEndProof||proofUnavailable;
  const preview=unresolved?null:baseline;
  const reviewKey=preview?JSON.stringify([choiceKey,editEpoch,preview.startsAt,preview.endsAt,preview.label,preview.facilitatorLabel]):undefined;
  const checked=reviewKey!==undefined&&confirmedKey===reviewKey;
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
      <p>Times are for {timezone}. Check the offsets for these school-local times or enter them yourself (for example, +05:30). Leave end offset blank only when it matches the start and the end time is not repeated.</p>
      <button type="button" className="button secondary" disabled={!canCheckOffsets} onClick={()=>{
        if(checkedPair)return;
        setConfirmedKey(undefined);
        const checkedEnd=manualEnd?.key===endKey?manualEnd.choices:null;
        const start=checkedEnd===null?null:values.start===values.end?checkedEnd:
          conferenceOffsetChoices(values.day,values.start,timezone);
        const choices=checkedEnd!==null&&start!==null?{start,end:checkedEnd}:
          conferenceOffsetChoicePair(values.day,values.start,values.end,timezone);
        setSuggestions({key:choiceKey,choices});
        setManualEnd({key:endKey,choices:choices?.end??null});
      }}>Check school-time offsets</button>
      {checkedPair&&<section aria-label="School-time offset options">
        <OffsetOptions label="Start" choices={checkedPair.choices?.start??null} selected={values.startOffset} select={value=>update('startOffset',value)}/>
        <OffsetOptions label="End" choices={checkedPair.choices?.end??null} selected={values.endOffset} select={value=>update('endOffset',value)}/>
      </section>}
      {!checkedPair&&possibleEnd?.length===0&&<p role="status">End: this local time does not occur in the school timezone. Choose another time.</p>}
      {needsEndProof&&<p role="status">Checking the exact end occurrence…</p>}
      {proofUnavailable&&<p role="status">Could not check the end occurrence. Enter its exact offset to review.</p>}
      {needsEndOccurrence&&<p role="status">Choose or enter the exact end occurrence before review.</p>}
      {parsed.success&&!baseline&&!unresolved&&<p role="status">These times do not make a valid upcoming 10–60-minute slot in this school’s timezone and academic year.</p>}
      {preview&&<section aria-label="Review exact school-local conference times">
        <h3>Review this class slot</h3>
        <p><strong>{audience}</strong> · {preview.label} · Facilitated by {preview.facilitatorLabel}</p>
        <ConferenceTimes start={preview.startsAt} end={preview.endsAt} timezone={timezone}/>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={e=>setConfirmedKey(e.target.checked?reviewKey:undefined)}/> I confirm this exact class, school-local times, and facilitator display name.</label>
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
