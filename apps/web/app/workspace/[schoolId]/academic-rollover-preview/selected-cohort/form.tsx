'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {parseSelectedLearners,REASON_TEXT,type SelectedCohortScope,type SelectedRosterRow} from '../../../../../lib/selected-cohort-rollover-contracts';
import {reviewSelectedCohort,type SelectedCohortAction} from './actions';

const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type LocalResult={epoch:number;value:SelectedCohortAction};
const idle=(epoch=0):LocalResult=>({epoch,value:{kind:'idle'}});
export function SelectedCohortForm({scope,roster}:{scope:SelectedCohortScope;roster:SelectedRosterRow[]}){
 const ready=useSyncExternalStore(subscribe,hydrated,server),epoch=useRef(0);
 const pending=useRef<{epoch:number}|null>(null),region=useRef<HTMLElement|null>(null),listenersBound=useRef(false);
 const [known,setKnown]=useState(''),[chosen,setChosen]=useState<string[]>([]),[confirmed,setConfirmed]=useState(false),
   [visibleEpoch,setVisibleEpoch]=useState<number|null>(null);
 const conceal=()=>{if(region.current){region.current.hidden=true;region.current.inert=true;}};
 const [result,submit,busy]=useActionState<LocalResult,FormData>(async(_previous,form)=>{
   const accepted=pending.current;
   if(!accepted)return idle();
   try{
     // The accepted object is immutable until this callback consumes it.
     // Hide/edits invalidate its epoch, never let a newer submit reuse it.
     if(accepted.epoch!==epoch.current||document.visibilityState!=='visible')return idle(accepted.epoch);
     let next:SelectedCohortAction;
     try{next=await reviewSelectedCohort(scope,form);}catch{next={kind:'unavailable'};}
     if(accepted.epoch!==epoch.current||document.visibilityState!=='visible')return idle(accepted.epoch);
     setConfirmed(false);setVisibleEpoch(accepted.epoch);return {epoch:accepted.epoch,value:next};
   }finally{if(pending.current===accepted)pending.current=null;}
 },idle());
 useEffect(()=>{
   const clear=()=>{
     epoch.current++;
     if(region.current){region.current.hidden=true;region.current.inert=true;}
     setVisibleEpoch(null);setConfirmed(false);setKnown('');setChosen([]);
   };
   const visibility=()=>{if(document.visibilityState!=='visible')clear();};
   window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);
   listenersBound.current=true;
   return ()=>{
     listenersBound.current=false;epoch.current++;
     if(region.current){region.current.hidden=true;region.current.inert=true;}
     window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);
   };
 },[]);
 const invalidate=()=>{epoch.current++;conceal();setConfirmed(false);setVisibleEpoch(null);};
 const selected=parseSelectedLearners(known,chosen),entered=(known===''?0:known.split(/\r?\n/).length)+chosen.length;
 const blocked=!ready||busy||!selected||!confirmed;
 const shown=visibleEpoch===result.epoch&&!busy?result.value:null;
 const visible=shown?.kind==='shown'?shown.result:null;
 return <section className="panel" aria-labelledby="selected-cohort-title">
  <h2 id="selected-cohort-title">Choose already-known learners</h2>
  <p>Select only the learners you intend to inspect. At most 50 distinct learners from these exact source classes. No learner is selected automatically.</p>
  <form action={submit} aria-label="Check selected learners" onSubmit={event=>{
    if(blocked||!listenersBound.current||pending.current!==null||document.visibilityState!=='visible'){event.preventDefault();return;}
    conceal();setVisibleEpoch(null);pending.current={epoch:++epoch.current};
  }}>
   <fieldset disabled={!ready||busy}>
    {roster.length>0&&<fieldset><legend>First page of the existing source class roster (up to 24 learners)</legend>
      {roster.map(row=><p key={row.id}><label className="role-checkbox"><input type="checkbox" name="rosterSelection" value={row.id}
        checked={chosen.includes(row.id)} onChange={event=>{
          const checked=event.target.checked;
          setChosen(previous=>checked?[...previous,row.id]:previous.filter(id=>id!==row.id));invalidate();
        }}/> {row.displayName} ({row.studentNumber})</label></p>)}
     </fieldset>}
    <label>Other exact known learner UUIDs, one per line
      <textarea name="known" value={known} rows={5} maxLength={1900} autoComplete="off" spellCheck={false}
        onChange={event=>{setKnown(event.target.value);invalidate();}}/>
    </label>
    <p aria-live="polite">{selected?selected.length:entered} selected of 50. {!selected&&entered>0?'Use distinct canonical learner UUIDs, with no spaces or blank lines.':''}</p>
    <p><label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={confirmed}
      onChange={event=>{const checked=event.target.checked;invalidate();setConfirmed(checked);}}/> Check these exact learner IDs in the displayed source and target classes only.</label></p>
    <button type="submit" className="button secondary" disabled={blocked}>{busy?'Checking selected learners…':'Check selected learners (read only)'}</button>
   </fieldset>
  </form>
  {busy?<p role="status">Checking all selected learner IDs…</p>:
    shown&&shown.kind!=='shown'&&shown.kind!=='idle'?<p role="status">The complete exact selection could not be verified. No partial results are shown. Nothing was changed.</p>:null}
  {visible&&<section key={result.epoch} ref={region} aria-labelledby="selected-cohort-result">
   <h3 id="selected-cohort-result">Recorded observations for these selected learners only</h3>
   <p>School date: <time dateTime={visible.schoolDay}>{visible.schoolDay}</time>. {visible.counts.total} explicit learner selections checked.</p>
   <p>{visible.targetIsNextYear?'The target is the next configured year under this calendar rule.':'The target is not the next configured year under this calendar rule.'}</p>
   <p>These are existing manual-next-year-v1 observations only. They do not determine promotion under a configured policy, approve a rollover, reserve placements or establish readiness for this class or school.</p>
   <div className="table-scroll" role="region" aria-label="Selected learner rollover reasons" tabIndex={0}>
    <table><thead><tr><th scope="col">Known learner UUID</th><th scope="col">Recorded reason only</th></tr></thead>
      <tbody>{visible.rows.map(row=><tr key={row.studentId}><td style={{overflowWrap:'anywhere'}}>{row.studentId}</td><td><code>{row.reason}</code> · {REASON_TEXT[row.reason]}</td></tr>)}</tbody>
    </table>
   </div>
  </section>}
 </section>;
}
