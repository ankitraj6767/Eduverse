'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {HOSTEL_ATTENDANCE_LABELS,hostelMarkStatus,rollCallId,roomRollCallPath,type HostelRollCallBed,type RoomRollCallScope}
  from '../../../../../../lib/hostel-attendance-contracts';
import styles from '../../../homework/homework.module.css';
import {markReviewedRoomAttendance,verifyReviewedRoomAttendance,type RollCallSave,type RollCallVerification} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

type Target=Pick<HostelRollCallBed,'allocationId'|'bedCode'>&{after?:string};
export function MarkHostelAttendanceForm({scope,guided,schoolDay,operationId}:{
  scope:RoomRollCallScope;guided:Target|null;schoolDay:string;operationId:string;
}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [allocation,setAllocation]=useState('');
  const [status,setStatus]=useState('');
  const [checked,setChecked]=useState(false);
  const [outcome,submit,busy]=useActionState<RollCallSave,FormData>(
    async(_old,data)=>{
      const result=await markReviewedRoomAttendance(scope,guided,operationId,schoolDay,data);
      setChecked(false);
      return result;
    },{kind:'idle'});
  const [verification,check,checking]=useActionState<RollCallVerification,FormData>(
    async()=>outcome.verification?verifyReviewedRoomAttendance(scope,outcome.verification):{kind:'unverified'},
    {kind:'idle'});
  const chosen=hostelMarkStatus.safeParse(status);
  const valid=(!!guided||rollCallId.safeParse(allocation).success)&&chosen.success;
  const settled=['saved','stale','uncertain'].includes(outcome.kind);
  const resume=roomRollCallPath(scope,guided?.after?{after:guided.after}:undefined);
  return <><form className={styles.form} action={submit} aria-label={guided?'Mark attendance for bed '+guided.bedCode:'Mark a known exact allocation'}>
    <fieldset className={styles.form} disabled={!ready||busy||settled}>
      {!guided&&<label>Known allocation ID<input name="allocationId" required maxLength={36} autoComplete="off" value={allocation}
        onChange={event=>{setAllocation(event.target.value);setChecked(false);}}/></label>}
      <label>Attendance status<select name="status" required value={status} onChange={event=>{setStatus(event.target.value);setChecked(false);}}>
        <option value="">Choose attendance</option><option value="PRESENT">Present</option><option value="ABSENT">Absent</option>
      </select></label>
      {valid&&chosen.success&&<>
        <p className={styles.instructions}><strong>Review:</strong> {guided?'Bed '+guided.bedCode:'Exact allocation '+allocation.toLowerCase()}
          {' · '}{schoolDay} (school local) · {HOSTEL_ATTENDANCE_LABELS[chosen.data]}.</p>
        <p>The day’s mark cannot be changed or copied by a transfer.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" checked={checked} required value="yes"
          onChange={event=>setChecked(event.target.checked)}/> I confirm this exact allocation, school date and status.</label>
      </>}
      <button className="button primary" type="submit" disabled={!valid||!checked}>{busy?'Checking…':'Record reviewed mark'}</button>
    </fieldset>
    {outcome.message&&verification.kind==='idle'&&<p role={outcome.kind==='saved'?'status':'alert'}>{outcome.message}</p>}
    {outcome.receipt&&<p className={styles.instructions}>Receipt: {outcome.receipt.id} · {outcome.receipt.attendanceDay}.</p>}
    {settled&&(outcome.kind!=='uncertain'||verification.kind==='verified')&&<p><a href={resume}>{guided?'Refresh exact room roll call':'Return to this exact room'}</a></p>}
  </form>
  {outcome.verification&&<form className={styles.form} action={check} aria-label="Verify the original hostel attendance operation">
    {verification.kind==='unverified'&&<p role="alert">The original operation could not be verified. This does not mean no mark was recorded.</p>}
    {verification.kind==='verified'&&verification.receipt&&<p role="status">Original mark verified.
      {' '}Receipt: {verification.receipt.id} · {verification.receipt.attendanceDay}.</p>}
    {verification.kind!=='verified'&&<button className="button" type="submit" disabled={!ready||checking}>
      {checking?'Verifying original mark…':verification.kind==='unverified'?'Retry only this verification':'Verify original mark'}</button>}
  </form>}
  </>;
}
