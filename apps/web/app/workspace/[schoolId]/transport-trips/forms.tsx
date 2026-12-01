'use client';

import {useActionState,useState,useSyncExternalStore} from 'react';
import styles from '../homework/homework.module.css';
import {
  staffTripPath,tripCalendarShift,tripDirectionLabel,tripMarkLabel,tripPlanCheckPath,tripPlanningDay,
  type TripMark,type TripRecord,type TripRider,type TripRoute,type TripScope,type TripTransition,
} from '../../../../lib/transport-trip-contracts';
import {createReviewedTrip,saveReviewedRider,saveReviewedTripState,type TripSave} from './actions';

const idle:TripSave={kind:'idle'};
const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
function Feedback({state,url}:{state:TripSave;url:string}){
  return <>{state.message&&<p role={state.kind==='success'?'status':'alert'}>{state.message}</p>}
    {state.checkPlanHref?<p><a href={state.checkPlanHref}>Check the exact trip plan</a></p>:
      state.kind==='stale'&&<p><a href={url}>Reload exact trip information</a></p>}</>;
}
export function PlanTripForm({scope,route,today,url}:{scope:TripScope;route:TripRoute;today:string;url:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [day,setDay]=useState(today);
  const [direction,setDirection]=useState<keyof typeof tripDirectionLabel|''>('');
  const [confirmed,setConfirmed]=useState(false);
  const [state,send,busy]=useActionState<TripSave,FormData>((_prior,form)=>createReviewedTrip(scope,form),idle);
  const picked=direction!==''&&tripPlanningDay(day,today);
  return <form action={send} className={styles.form} aria-label="Plan reviewed route trip">
    <fieldset className={styles.form} disabled={!ready||busy||state.kind==='success'||state.kind==='stale'}>
      <label>Service date (school local)<input name="serviceOn" type="date" min={today} max={tripCalendarShift(today,90)}
        value={day} required onChange={(e)=>{setDay(e.target.value);setConfirmed(false);}}/></label>
      <label>Trip direction<select name="direction" value={direction} required onChange={(e)=>{
        setDirection(e.target.value as typeof direction);setConfirmed(false);
      }}><option value="">Choose a direction</option><option value="PICKUP">Pickup</option><option value="DROP_OFF">Drop-off</option></select></label>
      {picked&&<>
        <p><strong>Review:</strong> {route.label} · {day} · {tripDirectionLabel[direction]}</p>
        {state.kind!=='stale'&&state.kind!=='success'&&<p><a href={tripPlanCheckPath(scope,day,direction)}>Check existing trip for this date and direction</a></p>}
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={confirmed} required
          onChange={(e)=>setConfirmed(e.target.checked)}/> I confirm this exact route, date, and direction.</label>
      </>}
      <div><button type="submit" className="button primary" disabled={!picked||!confirmed}>{busy?'Planning…':'Plan reviewed trip'}</button></div>
    </fieldset>
    <Feedback state={state} url={url}/>
    {state.tripId&&state.day&&<p><a href={staffTripPath(scope.school,scope.route,state.tripId,{routeAfter:scope.routeAfter,from:state.day,to:state.day})}>Open planned trip</a></p>}
  </form>;
}
const actions={STARTED:'Start trip',ENDED:'End trip',CANCELLED:'Cancel trip'} as const;
const warning={
  STARTED:'Start this exact trip and freeze the eligible rider roster.',
  ENDED:'End this exact trip and close rider marking.',
  CANCELLED:'Cancel this exact trip permanently. It cannot be resumed.',
};
export function TripStateForm({scope,trip,route,available,url}:{scope:TripScope;trip:TripRecord;route:TripRoute;available:TripTransition[];url:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [chosen,setChosen]=useState<TripTransition|''>('');
  const [confirmed,setConfirmed]=useState(false);
  const [state,send,busy]=useActionState<TripSave,FormData>((_prior,form)=>saveReviewedTripState(scope,trip.id,form),idle);
  return <form action={send} className={styles.form} aria-label="Review exact trip action">
    <fieldset className={styles.form} disabled={!ready||busy||state.kind==='stale'||state.kind==='success'}>
      <p><strong>Exact trip:</strong> {route.label} · {trip.serviceOn} · {tripDirectionLabel[trip.direction]}</p>
      <label>Trip action<select name="state" value={chosen} required onChange={(e)=>{
        setChosen(e.target.value as typeof chosen);setConfirmed(false);
      }}><option value="">Choose an action</option>{available.map((key)=><option key={key} value={key}>{actions[key]}</option>)}</select></label>
      <input type="hidden" name="expectedRevision" value={trip.revision}/>
      {chosen&&<label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={confirmed}
        required onChange={(e)=>setConfirmed(e.target.checked)}/> I confirm: {warning[chosen]}</label>}
      <div><button type="submit" className="button secondary" disabled={!chosen||!confirmed}>{busy?'Applying…':chosen?actions[chosen]:'Apply trip action'}</button></div>
    </fieldset>
    <Feedback state={state} url={url}/>
  </form>;
}
export function RiderMarkForm({scope,trip,rider,available,after,url}:{scope:TripScope;trip:TripRecord;rider:TripRider;
  available:TripMark[];after?:string;url:string}){
  const [shown,setShown]=useState(false);
  const [chosen,setChosen]=useState<TripMark|''>('');
  const [confirmed,setConfirmed]=useState(false);
  const [state,send,busy]=useActionState<TripSave,FormData>((_prior,form)=>saveReviewedRider(scope,trip.id,rider.studentId,after,form),idle);
  return <details className="attendance-roster" onToggle={(e)=>setShown(e.currentTarget.open)}>
    <summary>Review rider mark</summary>
    {shown&&<form action={send} className={styles.form} aria-label={'Review mark for '+rider.studentName}>
      <fieldset className={styles.form} disabled={busy||state.kind==='stale'||state.kind==='success'}>
        <label>Mark for {rider.studentName}<select name="mark" value={chosen} required onChange={(e)=>{
          setChosen(e.target.value as typeof chosen);setConfirmed(false);
        }}><option value="">Choose a mark</option>{available.filter((key)=>key!==rider.mark).map((key)=>
          <option key={key} value={key}>{tripMarkLabel[key]}</option>)}</select></label>
        <input type="hidden" name="expectedRevision" value={rider.revision}/>
        {chosen&&<label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={confirmed}
          required onChange={(e)=>setConfirmed(e.target.checked)}/> I confirm {rider.studentName} · {rider.stopLabel} · {tripMarkLabel[chosen]}.</label>}
        <div><button className="button secondary" type="submit" disabled={!chosen||!confirmed}>{busy?'Saving mark…':'Save reviewed mark'}</button></div>
      </fieldset>
      <Feedback state={state} url={url}/>
    </form>}
  </details>;
}
