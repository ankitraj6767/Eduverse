'use client';

import {useActionState,useSyncExternalStore} from 'react';
import {prepareCurriculum,saveCurriculum,type CurriculumState} from './actions';

const subscribe=()=>()=>{},serverSnapshot=()=>false,clientSnapshot=()=>true;

export function CurriculumForm({kind,schoolId,year}:{
  kind:'term'|'subject';schoolId:string;year:{id:string;startsOn:string;endsOn:string};
}){
  const ready=useSyncExternalStore(subscribe,clientSnapshot,serverSnapshot);
  const [state,action,pending]=useActionState<CurriculumState,FormData>(async(previous,form)=>{
    const step=form.get('step');
    if(step==='reset'&&(previous.kind==='success'||previous.kind==='review'||previous.kind==='error'))return {kind:'idle'};
    if(step==='review'&&(previous.kind==='idle'||previous.kind==='error'))return prepareCurriculum(schoolId,year.id,kind,form);
    if(step==='confirm'&&previous.kind==='review'&&form.get('review')===previous.selection){
      try{return await saveCurriculum(schoolId,year.id,kind,form);}
      catch{return {kind:'unconfirmed',message:'We could not confirm the save. Reload the list before trying again. Do not resend this review.'};}
    }
    // Queued old submissions can neither send a second mutation nor replace
    // a settled result. A new creation always requires a new explicit review.
    return previous;
  },{kind:'idle'});
  const term=kind==='term',title=term?'New term':'New subject';
  return <form className="panel academic-form" action={action} onReset={event=>event.preventDefault()} aria-label={title}>
    <h2>{title}</h2>
    {state.kind==='review'?<>
      <p>Review the exact record for {state.yearLabel}. No record has been created yet.</p>
      <dl><dt>{term?'Term name':'Subject name'}</dt><dd style={{whiteSpace:'pre-wrap'}}>{state.fields.label}</dd>
        {state.fields.kind==='term'?<><dt>Start date</dt><dd>{state.fields.startsOn}</dd><dt>End date</dt><dd>{state.fields.endsOn}</dd></>:
          <><dt>Subject code</dt><dd>{state.fields.code}</dd></>}</dl>
      <input type="hidden" name="review" value={state.selection}/>
      <fieldset disabled={!ready||pending}><legend>Confirm exact creation</legend>
        <label><input type="checkbox" name="confirmed" value="yes"/> I confirm this exact record.</label></fieldset>
      <button className="button" type="submit" name="step" value="confirm" disabled={!ready||pending}>{pending?'Saving…':term?'Confirm create term':'Confirm create subject'}</button>
      <button className="button secondary" type="submit" name="step" value="reset" disabled={pending}>Cancel review</button>
    </>:state.kind==='success'?<button className="button secondary" type="submit" name="step" value="reset" disabled={pending}>{term?'Add another term':'Add another subject'}</button>:
      state.kind==='unconfirmed'?<button className="button secondary" type="button" onClick={()=>window.location.reload()}>Check recorded curriculum</button>:<>
      <fieldset className="academic-fields" disabled={!ready||pending}>
        <div><label htmlFor={kind+'-label'}>{term?'Term name':'Subject name'}</label><input id={kind+'-label'} name="label" maxLength={100} required/></div>
        {term?<><div><label htmlFor="term-start">Start date</label><input id="term-start" type="date" name="startsOn" min={year.startsOn} max={year.endsOn} required/></div>
          <div><label htmlFor="term-end">End date</label><input id="term-end" type="date" name="endsOn" min={year.startsOn} max={year.endsOn} required/></div></>:
          <div><label htmlFor="subject-code">Subject code</label><input id="subject-code" name="code" maxLength={24} required autoCapitalize="characters" aria-describedby="subject-code-hint"/>
            <p id="subject-code-hint" className="hint">Start with a letter or number. Hyphens and underscores are allowed. Codes are saved in uppercase.</p></div>}
      </fieldset>
      <button className="button" type="submit" name="step" value="review" disabled={!ready||pending}>{pending?'Checking…':term?'Review term':'Review subject'}</button>
    </>}
    {'message' in state&&state.message&&<p role={state.kind==='success'?'status':'alert'} className={state.kind==='success'?'success':'alert'}>{state.message}</p>}
  </form>;
}
