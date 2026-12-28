'use client';
import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {profileCategories,profileFrameworks,profilePair,profilePath,samePair,type ProfileView,type ProfilePrepared,type ProfileOutcome,type ProfilePair,type ProfileObservation} from '../../../../lib/institution-profile-contracts';
import {prepareProfileReview,confirmProfileReview,observeReviewedProfile} from './actions';
const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
function label(value:string|null){return value===null?'Not configured':value.replaceAll('_',' ');}
function Values({value}:{value:ProfilePair}){
  return <dl><dt>Institution category</dt><dd>{label(value.institutionCategory)}</dd><dt>Curriculum framework</dt><dd>{label(value.curriculumFramework)}</dd></dl>;
}
export function ProfileForm({current}:{current:ProfileView}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [category,setCategory]=useState(''),[framework,setFramework]=useState(''),[clear,setClear]=useState(false);
  const [prepared,setPrepared]=useState<ProfilePrepared>(),[outcome,setOutcome]=useState<ProfileOutcome>();
  const [busy,setBusy]=useState(false),[confirmed,setConfirmed]=useState(false);
  const running=useRef(false),attempted=useRef(false),generation=useRef(0);
  const [canObserve,setCanObserve]=useState(false),[observation,setObservation]=useState<ProfileObservation>();
  const reviewClock=useRef<{wall:number;monotonic:number}|undefined>(undefined), recovery=useRef<{school:string;ticket:string}|undefined>(undefined), observationEpoch=useRef(0);
  const expiryTimer=useRef<ReturnType<typeof setTimeout>|undefined>(undefined);
  function remaining(){
    const clock=reviewClock.current;
    return clock?Math.max(0,Math.min(clock.wall-Date.now(),clock.monotonic-performance.now())):0;
  }
  function retireObservation(){
    observationEpoch.current++;reviewClock.current=undefined;recovery.current=undefined;
    if(expiryTimer.current!==undefined)clearTimeout(expiryTimer.current);
    expiryTimer.current=undefined;setCanObserve(false);setObservation(undefined);
  }
  useEffect(()=>{
    const hidden=()=>{if(document.visibilityState!=='visible')retireObservation();};
    document.addEventListener('visibilitychange',hidden);window.addEventListener('pagehide',retireObservation);
    return ()=>{
      generation.current++;observationEpoch.current++;reviewClock.current=undefined;recovery.current=undefined;
      if(expiryTimer.current!==undefined)clearTimeout(expiryTimer.current);
      document.removeEventListener('visibilitychange',hidden);window.removeEventListener('pagehide',retireObservation);
    };
  },[current.schoolId]);
  const candidate=profilePair.safeParse(clear?{institutionCategory:null,curriculumFramework:null}:{institutionCategory:category,curriculumFramework:framework});
  const locked=!ready||busy||prepared!==undefined||outcome!==undefined||current.revision>=Number.MAX_SAFE_INTEGER;
  async function review(){
    if(locked||running.current||!candidate.success||samePair(current,candidate.data))return;
    running.current=true;setBusy(true);const fence=generation.current;
    reviewClock.current={wall:Date.now()+599000,monotonic:performance.now()+599000};
    try{const result=await prepareProfileReview({school:current.schoolId,selection:{before:current,desired:candidate.data}});
      if(fence===generation.current)setPrepared(result);}
    catch{if(fence===generation.current)setPrepared({kind:'unavailable'});}
    finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  async function submit(){
    if(!ready||running.current||attempted.current||!confirmed||prepared?.kind!=='review')return;
    running.current=true;attempted.current=true;setBusy(true);const fence=generation.current;
    const ticket=prepared.ticket;
    // Strip the editable review before this form's one local confirmation.
    // Other tabs can race; native CAS permits at most one recorded change.
    // No automatic resend or rebase even if the response is lost.
    setPrepared(undefined);
    try{
      let result:ProfileOutcome;
      try{result=await confirmProfileReview({school:current.schoolId,ticket,confirmed:true});}
      catch{result={kind:'uncertain'};}
      if(fence===generation.current){
        setOutcome(result);
        if(result.kind==='uncertain'&&remaining()>0&&document.visibilityState==='visible'){
          recovery.current={school:current.schoolId,ticket};setCanObserve(true);
          expiryTimer.current=setTimeout(retireObservation,remaining());
        }
      }
    }finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  async function observe(){
    const original=recovery.current;
    if(!ready||running.current||outcome?.kind!=='uncertain'||!original||original.school!==current.schoolId)return;
    if(!remaining()||document.visibilityState!=='visible'){retireObservation();return;}
    recovery.current=undefined;setCanObserve(false); // consume before any await; no second read or PUT
    const epoch=observationEpoch.current,fence=generation.current;
    running.current=true;setBusy(true);
    try{
      let result:ProfileObservation;
      try{result=await observeReviewedProfile({school:original.school,ticket:original.ticket,confirmed:true});}
      catch{result={kind:'unavailable'};}
      if(epoch===observationEpoch.current&&fence===generation.current&&remaining()>0&&document.visibilityState==='visible'){
        setObservation(result.kind==='matching'&&result.view.schoolId!==original.school?{kind:'unavailable'}:result);
      }
    }finally{running.current=false;if(fence===generation.current)setBusy(false);}
  }
  return <section className="panel" aria-label="Private institution profile">
    {!outcome&&(!prepared||prepared.kind==='review')&&!attempted.current&&<><h2>Current recorded metadata</h2><p>Revision {current.revision}.</p><Values value={current}/></>}
    {!prepared&&!outcome&&!attempted.current&&<>
      <h2>Choose new metadata</h2>
      <fieldset className="academic-fields" disabled={locked}>
        <label className="role-checkbox"><input type="checkbox" checked={clear} onChange={event=>{setClear(event.target.checked);setCategory('');setFramework('');}}/>Clear both recorded choices</label>
        {!clear&&<><label>Primary institution category<select value={category} onChange={event=>setCategory(event.target.value)}><option value="">Choose category</option>
          {profileCategories.map(value=><option key={value} value={value}>{label(value)}</option>)}</select></label>
          <label>Primary curriculum framework<select value={framework} onChange={event=>setFramework(event.target.value)}><option value="">Choose framework</option>
          {profileFrameworks.map(value=><option key={value} value={value}>{label(value)}</option>)}</select></label></>}
      </fieldset>
      <button type="button" className="button secondary" disabled={locked||!candidate.success||samePair(current,candidate.data)} onClick={()=>void review()}>Review exact change</button>
    </>}
    {prepared?.kind==='review'&&<>
      <h2>Confirm exact reviewed metadata</h2>
      <p>Previous revision {prepared.selection.before.revision}:</p><Values value={prepared.selection.before}/>
      <p>Proposed {prepared.selection.desired.institutionCategory===null?'clear of both values':'recorded choices'}:</p><Values value={prepared.selection.desired}/>
      <p>Only this metadata is changed. Prior versions remain recorded.</p>
      <label className="role-checkbox"><input type="checkbox" checked={confirmed} disabled={!ready||busy} onChange={event=>setConfirmed(event.target.checked)}/>
        I confirm the exact previous revision and both proposed values.</label>
      <button type="button" className="button" disabled={!ready||busy||!confirmed} onClick={()=>void submit()}>Confirm reviewed profile change</button>
    </>}
    {busy&&<p role="status">Checking the exact private profile. No automatic retry.</p>}
    {outcome?.kind==='recorded'?<div role="status"><p className="success">Exact current metadata verified at revision {outcome.view.revision}.</p><Values value={outcome.view}/></div>:
      (outcome||prepared&&prepared.kind!=='review')&&<p className="alert" role="alert">The exact review or save is unavailable, stale, or unconfirmed. Do not resubmit. Check current metadata without changing it.</p>}
    {outcome?.kind==='uncertain'&&canObserve&&<button type="button" className="button secondary" disabled={!ready||busy} onClick={()=>void observe()}>Check exact reviewed state (read only)</button>}
    {observation?.kind==='matching'&&observation.view.schoolId===current.schoolId&&<div role="status"><p>Current recorded metadata matches the reviewed next revision {observation.view.revision}. This does not establish which request changed it.</p><Values value={observation.view}/></div>}
    {observation?.kind==='unavailable'&&<p role="alert">The exact reviewed state could not be established. Do not resubmit.</p>}
    <p><a className="button secondary" href={profilePath(current.schoolId)}>Check current recorded metadata only</a></p>
  </section>;
}
