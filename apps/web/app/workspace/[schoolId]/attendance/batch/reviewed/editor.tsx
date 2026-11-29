'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {attendanceStatusLabels,type AttendanceStatus} from '../../../../../../lib/attendance-contracts';
import {eligibleForBatch,prepareBatch,type AttendanceBatchContext,type AttendanceBatchRow,type AttendanceDraft} from '../../../../../../lib/attendance-batch-contracts';
import {correctionsUrl} from '../../../../../../lib/attendance-correction-contracts';
import {reviewedAttendanceUrl} from '../../../../../../lib/reviewed-attendance-contracts';
import {checkReviewedAttendance,prepareReviewedAttendance,submitReviewedAttendance,type ReviewedOutcome} from './actions';
import type {BatchSnapshot} from '../actions';
import styles from '../editor.module.css';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const unavailable='We couldn’t confirm whether this batch saved. Check this exact batch before taking any further action.';
const confirmationCount=(count:number)=>count===1?'1 attendance change':count+' attendance changes';
const appliedCount=(count:number)=>count===1?'1 attendance mark':count+' attendance marks';

type ReviewRow = Pick<AttendanceBatchRow,'studentId'|'displayName'|'studentNumber'|'status'> & {selected:AttendanceStatus};

type Review =
  | {phase:'select';message?:string}
  | {phase:'review';ticket:string;summary:readonly ReviewRow[]}
  | {phase:'uncertain';ticket:string;message:string}
  | {phase:'confirmed';outcome:Extract<ReviewedOutcome,{kind:'confirmed'}>}
  | {phase:'stopped';message:string};

export function ReviewedAttendanceEditor({context,snapshot,canRequestCorrection}:{
  context:AttendanceBatchContext;snapshot:BatchSnapshot;canRequestCorrection:boolean;
}) {
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const uid=useId();
  const [draft,setDraft]=useState<AttendanceDraft>({});
  const [review,setReview]=useState<Review>({phase:'select'});
  const [confirmed,setConfirmed]=useState(false);
  const [pending,start]=useTransition();
  const inFlight=useRef(false);
  const submittedTicket=useRef<string | null>(null);
  const {caps,rows,next}=snapshot;
  const marks=prepareBatch(rows,draft,caps);

  function work(action:()=>Promise<void>) {
    if(!hydrated||inFlight.current)return;
    inFlight.current=true;
    start(async()=>{try{await action();}finally{inFlight.current=false;}});
  }
  function change(studentId:string, status:string) {
    if(review.phase!=='select'||inFlight.current)return;
    setReview({phase:'select'});
    setDraft((old)=>{
      const updated={...old};
      if(Object.hasOwn(attendanceStatusLabels,status))updated[studentId]=status as AttendanceStatus;
      else delete updated[studentId];
      return updated;
    });
  }
  function prepare() {
    if(review.phase!=='select'||caps.closed||!marks.length)return;
    // Keep the human review tied to the same roster selection used to prepare the ticket.
    const selections=new Map(marks.map((mark)=>[mark.studentId,mark.status]));
    const summary=rows.flatMap(({studentId,displayName,studentNumber,status})=>{
      const selected=selections.get(studentId);
      return selected?[{studentId,displayName,studentNumber,status,selected}]:[];
    });
    work(async()=>{
      try{
        const result=await prepareReviewedAttendance(context,{marks});
        setReview(result.kind==='review'?{phase:'review',ticket:result.ticket,summary}:{phase:'stopped',message:result.message});
      }catch{
        setReview({phase:'select',message:'We could not prepare this review. No changes were sent.'});
      }
    });
  }
  function submit() {
    if(!hydrated||review.phase!=='review'||!confirmed||inFlight.current||submittedTicket.current===review.ticket)return;
    const ticket=review.ticket;
    submittedTicket.current=ticket; // An action response cannot reopen the submit window for this review.
    work(async()=>{
      setConfirmed(false);
      try{
        const result=await submitReviewedAttendance(ticket,true);
        if(result.kind==='confirmed')setReview({phase:'confirmed',outcome:result});
        else if(result.kind==='uncertain')setReview({phase:'uncertain',ticket,message:result.message});
        else setReview({phase:'stopped',message:result.message});
      }catch{setReview({phase:'uncertain',ticket,message:unavailable});}
    });
  }
  function check() {
    if(review.phase!=='uncertain')return;
    const ticket=review.ticket;
    work(async()=>{
      try{
        const result=await checkReviewedAttendance(ticket);
        setReview(result.kind==='confirmed' ? {phase:'confirmed',outcome:result} : {phase:'uncertain',ticket,message:result.message});
      }catch{setReview({phase:'uncertain',ticket,message:'The check did not complete. This batch remains unconfirmed; nothing was resent.'});}
    });
  }

  return <section className="panel" aria-labelledby={uid+'-title'}>
    <h2 id={uid+'-title'}>Choose and review marks</h2>
    <p className="hint">Only selected learners on this roster page will be included. This feature can confirm this exact batch during your current session; it never automatically retries a save.</p>
    {caps.closed&&<p className="alert" role="status">Attendance marking is closed for this day. The roster is read-only.</p>}
    {caps.requiresApprovalForExisting&&<p className="hint">Previously recorded marks cannot be edited here without separate approval.{' '}
      {canRequestCorrection?<a href={correctionsUrl(context)}>Attendance corrections</a>:'Ask an administrator for correction access.'}</p>}
    {review.phase==='select'&&<>
      <form aria-label="Select reviewed attendance changes" onSubmit={(event)=>{event.preventDefault();prepare();}}>
        <fieldset className={styles.selection} disabled={!hydrated||pending||caps.closed}>
          <legend className="sr-only">Attendance selections</legend>
          {rows.length?<ul className={styles.roster} role="list">{rows.map((row)=>{
            const field=uid+'-'+row.studentId;
            return <li className={styles.row} key={row.studentId}>
              <div><strong>{row.displayName}</strong><p className="hint">Student number: {row.studentNumber}</p>
                <p className="hint">Current: {row.status?attendanceStatusLabels[row.status]:'Not marked'}</p></div>
              {eligibleForBatch(row,caps)&&<div>
                <label htmlFor={field}>New status<span className="sr-only"> for {row.displayName} ({row.studentNumber})</span></label>
                <select id={field} value={draft[row.studentId]??''} onChange={(event)=>change(row.studentId,event.target.value)}>
                  <option value="">Leave unchanged</option>
                  {Object.entries(attendanceStatusLabels).filter(([value])=>value!==row.status)
                    .map(([value,label])=><option value={value} key={value}>{label}</option>)}
                </select>
              </div>}
            </li>;
          })}</ul>:<p>No learners are listed on this roster page.</p>}
          {!caps.closed&&rows.some((row)=>eligibleForBatch(row,caps))&&
            <div className={styles.confirm}>
              <button type="submit" className="button" disabled={!marks.length}>Review selected marks</button>
              {!!marks.length&&<button type="button" className="button secondary" onClick={()=>{setDraft({});setReview({phase:'select'});}}>Clear selections</button>}
            </div>}
        </fieldset>
      </form>
      <p className="hint" aria-live="polite">{confirmationCount(marks.length)} selected.</p>
      {review.message&&<p className="alert" role="alert">{review.message}</p>}
      {(context.after||next)&&!marks.length&&<nav className="workspace-tools academic-pages" aria-label="Reviewed attendance roster pages">
        {context.after&&<a href={reviewedAttendanceUrl(context,'')} className="button secondary">First roster page</a>}
        {next&&<a href={reviewedAttendanceUrl(context,next)} className="button secondary">Next roster page</a>}
      </nav>}
    </>}
    {review.phase==='review'&&<section aria-labelledby={uid+'-confirm'}>
      <h3 id={uid+'-confirm'}>Review {confirmationCount(review.summary.length)}</h3>
      <p className="hint">These are the before and selected marks from this review, not a live roster.</p>
      <ul className="academic-list">{review.summary.map((row)=><li key={row.studentId}>
        <div><strong>{row.displayName} ({row.studentNumber})</strong>
          <p className="hint">Before: {row.status?attendanceStatusLabels[row.status]:'Not marked'}. Selected: {attendanceStatusLabels[row.selected]}.</p></div>
      </li>)}</ul>
      <form aria-label="Save exact attendance review" onSubmit={(event)=>{event.preventDefault();submit();}}>
        <fieldset className={styles.selection} disabled={!hydrated||pending}>
          <legend className="sr-only">Confirm reviewed attendance</legend>
          <div className={styles.confirm}>
            <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm exactly {confirmationCount(review.summary.length)} for this class and date</label>
            <button type="submit" className="button" disabled={!confirmed}>Save reviewed marks</button>
            <button type="button" className="button secondary" onClick={()=>{if(inFlight.current)return;setConfirmed(false);setReview({phase:'select'});}}>Change selections</button>
          </div>
        </fieldset>
      </form>
    </section>}
    {review.phase==='uncertain'&&<>
      <p className="alert" role="alert">{review.message}</p>
      <p>The check is read-only. Leaving or reloading this page discards this session’s check; do not submit another batch to find out what happened.</p>
      <button type="button" className="button" onClick={check} disabled={!hydrated||pending}>Check this batch</button>
    </>}
    {review.phase==='confirmed'&&<>
      <p className="success" role="status">{review.outcome.historical?'Receipt confirms this batch applied ':'This batch applied '}{appliedCount(review.outcome.count)}. This is not a view of current marks.</p>
      <button type="button" className="button" onClick={()=>window.location.reload()} disabled={!hydrated||pending}>Reload current marks</button>
    </>}
    {review.phase==='stopped'&&<>
      <p className="alert" role="alert">{review.message}</p>
      <button type="button" className="button secondary" onClick={()=>window.location.reload()} disabled={!hydrated||pending}>Reload current marks</button>
    </>}
    {pending&&<p role="status">Working…</p>}
  </section>;
}
