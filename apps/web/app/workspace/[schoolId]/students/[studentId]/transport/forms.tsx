'use client';

import {useActionState,useState} from 'react';
import type {AssignmentRoute,StaffAssignment} from '../../../../../../lib/transport-assignment-contracts';
import type {TransportStop} from '../../../../../../lib/transport-staff-contracts';
import styles from '../../../homework/homework.module.css';
import {assignStudentTransport,revokeStudentTransport,type TransportAssignmentSave} from './actions';
import {StopTimes} from './times';

const idle:TransportAssignmentSave={kind:'idle'};
function Result({state,url}:{state:TransportAssignmentSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='success'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url}>Reload exact student assignment</a></p>}
  </>;
}
type Context={school:string;student:string;studentName:string;url:string};
export function AssignTransportForm({school,student,studentName,route,stops,after,url}:Context&{
  route:AssignmentRoute;stops:TransportStop[];after?:string;
}){
  const [stopId,setStop]=useState('');
  const [confirmed,setConfirmed]=useState(false);
  const stop=stops.find(({id})=>id===stopId);
  const [state,submit,busy]=useActionState<TransportAssignmentSave,FormData>(
    (_prior,form)=>assignStudentTransport(school,student,route.id,after,form),idle);
  return <form action={submit} className={styles.form} aria-label="Review exact stop assignment">
    <fieldset disabled={busy||state.kind==='success'||state.kind==='stale'} className={styles.form}>
      <label>Select ordered stop<select name="stopId" value={stopId} required onChange={(event)=>{setStop(event.target.value);setConfirmed(false);}}>
        <option value="">Choose a published stop</option>
        {stops.map((row)=><option key={row.id} value={row.id}>{row.position}. {row.label}</option>)}
      </select></label>
      {stop&&<section aria-labelledby="assignment-review-exact">
        <h3 id="assignment-review-exact">Review this exact assignment</h3>
        <p><strong>Student:</strong> {studentName}</p>
        <p><strong>Published route:</strong> {route.label} ({route.code})</p>
        <p><strong>Ordered stop:</strong> {stop.position}. {stop.label}</p>
        <StopTimes pickup={stop.pickup} dropOff={stop.dropOff}/>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required
          checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> I confirm this exact student, published route, and stop.</label>
      </section>}
      <div><button className="button primary" type="submit" disabled={!stop||!confirmed}>{busy?'Checking assignment…':'Assign reviewed stop'}</button></div>
    </fieldset>
    <Result state={state} url={url}/>
  </form>;
}
export function RevokeTransportForm({school,student,studentName,assignment,url}:Context&{assignment:StaffAssignment}){
  const [confirmed,setConfirmed]=useState(false);
  const [state,submit,busy]=useActionState<TransportAssignmentSave,FormData>(
    (_prior,form)=>revokeStudentTransport(school,student,assignment.id,form),idle);
  return <details className="attendance-roster">
    <summary>Review revocation</summary>
    <form action={submit} className={styles.form} aria-label="Revoke exact stop assignment">
      <p>Revoke {studentName}’s assignment to {assignment.routeLabel} · {assignment.stopLabel}. This does not change the route, stop, or anyone else’s assignment.</p>
      <fieldset disabled={busy||state.kind==='success'||state.kind==='stale'} className={styles.form}>
        <label className="role-checkbox"><input name="confirmed" value="yes" type="checkbox" required checked={confirmed}
          onChange={(event)=>setConfirmed(event.target.checked)}/> I confirm revocation of this exact student’s stop assignment.</label>
        <div><button type="submit" className="button secondary" disabled={!confirmed}>{busy?'Checking revocation…':'Revoke reviewed assignment'}</button></div>
      </fieldset>
      <Result state={state} url={url}/>
    </form>
  </details>;
}
