'use client';
import {useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {shiftFacilityDay} from '../../../../../lib/facility-time';
import type {FacilityMoveOutcome} from '../../../../../lib/facility-reschedule-contracts';
import {listSchoolOffsets} from '../actions';
import {confirmFacilityMove,prepareFacilityMove} from './actions';

const subscribe=()=>()=>{},client=()=>true,server=()=>false;
type LocalTimes={startDay:string;startTime:string;endDay:string;endTime:string};
export function FacilityMoveTimeForm({school,selection,schoolToday,timezone}:{school:string;selection:string;schoolToday:string;timezone:string}){
  const hydrated=useSyncExternalStore(subscribe,client,server);
  const [pending,start]=useTransition(),busy=useRef(false),[found,setFound]=useState<LocalTimes>();
  const [offsets,setOffsets]=useState<{startOffsets:string[];endOffsets:string[]}>();
  const [startOffset,setStartOffset]=useState(''),[endOffset,setEndOffset]=useState(''),[error,setError]=useState(false);
  const [floor,setFloor]=useState('');
  const max=shiftFacilityDay(schoolToday,90);
  const invalidate=()=>{setFound(undefined);setOffsets(undefined);setStartOffset('');setEndOffset('');setError(false);};
  return <form aria-label="Review replacement room time" onSubmit={event=>{
    event.preventDefault();if(!hydrated||busy.current)return;
    const data=new FormData(event.currentTarget);
    const times={startDay:String(data.get('startDay')??''),startTime:String(data.get('startTime')??''),
      endDay:String(data.get('endDay')??''),endTime:String(data.get('endTime')??'')};
    busy.current=true;setError(false);
    start(async()=>{
      try{
        if(!offsets||!found||Object.keys(times).some(k=>times[k as keyof LocalTimes]!==found[k as keyof LocalTimes])){
          const result=await listSchoolOffsets({school,...times});
          if(result.kind!=='ready'||result.timezone!==timezone){invalidate();setError(true);return;}
          setFound(times);setOffsets(result);setStartOffset('');setEndOffset('');
        }else if(startOffset&&endOffset){
          const result=await prepareFacilityMove({school,selection,timezone,
            startsAt:times.startDay+'T'+times.startTime+':00'+startOffset,endsAt:times.endDay+'T'+times.endTime+':00'+endOffset});
          if(result.kind==='ready')window.location.assign(result.href);
          else setError(true);
        }
      }catch{setError(true);}finally{busy.current=false;}
    });
  }}>
    <p>Choose school-local time in {timezone}. The existing room booking limit is 15 minutes to 8 hours, ending the same day or at next midnight.</p>
    <fieldset disabled={!hydrated||pending}>
      <legend>Replacement interval for the same room</legend>
      <p><label>Start day<input name="startDay" type="date" min={schoolToday} max={max} required onChange={event=>{setFloor(event.target.value);invalidate();}}/></label></p>
      <p><label>Start time<input name="startTime" type="time" step={60} required onChange={invalidate}/></label></p>
      <p><label>End day<input name="endDay" type="date" min={floor||schoolToday} max={shiftFacilityDay(floor||max,1)} required onChange={invalidate}/></label></p>
      <p><label>End time<input name="endTime" type="time" step={60} required onChange={invalidate}/></label></p>
      {offsets&&<>
        {(offsets.startOffsets.length>1||offsets.endOffsets.length>1)&&<p>This local time occurs twice. Choose the exact UTC offset for each endpoint.</p>}
        {!offsets.startOffsets.length&&<p role="alert">The start time does not exist in this school timezone.</p>}
        {!offsets.endOffsets.length&&<p role="alert">The end time does not exist in this school timezone.</p>}
        {!!offsets.startOffsets.length&&<p><label>Start UTC offset<select value={startOffset} required onChange={event=>setStartOffset(event.target.value)}>
          <option value="">Choose offset</option>{offsets.startOffsets.map(v=><option key={v} value={v}>UTC{v}</option>)}</select></label></p>}
        {!!offsets.endOffsets.length&&<p><label>End UTC offset<select value={endOffset} required onChange={event=>setEndOffset(event.target.value)}>
          <option value="">Choose offset</option>{offsets.endOffsets.map(v=><option key={v} value={v}>UTC{v}</option>)}</select></label></p>}
      </>}
      <button className="button" type="submit" disabled={!!offsets&&(!startOffset||!endOffset)}>
        {pending?'Checking…':offsets?'Review replacement time':'Verify school offsets'}</button>
    </fieldset>
    {error&&<p role="alert">The current school timezone, exact own room reservation or replacement interval could not be verified. No change has been sent.</p>}
  </form>;
}
export function FacilityMoveConfirmForm({school,selection,checkHref}:{school:string;selection:string;checkHref:string}){
  const hydrated=useSyncExternalStore(subscribe,client,server);
  const [confirmed,setConfirmed]=useState(false),[pending,start]=useTransition(),[outcome,setOutcome]=useState<FacilityMoveOutcome>();
  const submitted=useRef(false);
  return <form aria-label="Confirm exact own facility reschedule" onSubmit={event=>{
    event.preventDefault();if(!hydrated||!confirmed||pending||submitted.current)return;
    submitted.current=true;
    start(async()=>{try{setOutcome(await confirmFacilityMove({school,selection,confirmed}));}catch{setOutcome({kind:'uncertain'});}});
  }}>
    {!outcome&&<fieldset disabled={!hydrated||pending}>
      <legend>Confirm the exact room replacement</legend>
      <label><input type="checkbox" checked={confirmed} onChange={event=>setConfirmed(event.target.checked)}/>
        {' '}Cancel my original reservation and book this exact replacement interval in the same room together.</label>
      <p><button className="button" disabled={!confirmed} type="submit">{pending?'Checking and rescheduling…':'Confirm reschedule'}</button></p>
    </fieldset>}
    {outcome?.kind==='verified'?<><p role="status" className="success">The exact recorded room reschedule has been verified.</p>
      <p>{outcome.destinationCancelled?'A cancellation of the replacement has since been recorded.':'No cancellation of the replacement was recorded at read-back.'} This is not a guarantee that it is currently upcoming or that the room is available now.</p></>:
      outcome?.kind==='uncertain'?<p role="alert" className="alert">The replacement could not be confirmed. It may already be recorded. Do not submit again; check the exact recorded reschedule.</p>:
      outcome?.kind==='stale'?<p role="alert">The reviewed original or replacement could not be verified. No new reschedule was submitted.</p>:
      outcome?.kind==='unavailable'?<p role="alert">The current booking authority or exact receipt could not be verified. No new reschedule was submitted.</p>:null}
    {outcome&&<p><a className="button secondary" href={checkHref}>Check exact recorded reschedule</a></p>}
  </form>;
}
