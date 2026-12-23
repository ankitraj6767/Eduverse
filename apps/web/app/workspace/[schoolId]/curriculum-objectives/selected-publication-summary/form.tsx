'use client';
import {useActionState,useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {checkSelectedCurriculumPublications,type PublicationSummaryAction} from './actions';
import type {SelectedPublicationCatalogue} from '../../../../../lib/selected-curriculum-publication-summary';

const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
type LocalResult={epoch:number;value:PublicationSummaryAction};
const idle=(epoch=0):LocalResult=>({epoch,value:{kind:'idle'}});
export function SelectedPublicationForm({school,ticket,catalogue}:{school:string;ticket:string;catalogue:SelectedPublicationCatalogue}){
 const ready=useSyncExternalStore(subscribe,hydrated,server),epoch=useRef(0);
 const accepted=useRef<{epoch:number}|null>(null),region=useRef<HTMLElement|null>(null),listenersBound=useRef(false),yearChanged=useRef(false);
 const [term,setTerm]=useState(''),[cls,setClass]=useState(''),[selected,setSelected]=useState<string[]>([]),
  [confirmed,setConfirmed]=useState(false),[visibleEpoch,setVisibleEpoch]=useState<number|null>(null),[yearStale,setYearStale]=useState(false);
 const conceal=()=>{if(region.current){region.current.hidden=true;region.current.inert=true;}};
 const invalidate=()=>{epoch.current++;conceal();setVisibleEpoch(null);setConfirmed(false);};
 const [result,submit,busy]=useActionState<LocalResult,FormData>(async(_previous,form)=>{
  const submission=accepted.current;if(!submission)return idle();
  try{
   if(yearChanged.current||submission.epoch!==epoch.current||document.visibilityState!=='visible')return idle(submission.epoch);
   let next:PublicationSummaryAction;
   try{next=await checkSelectedCurriculumPublications(school,ticket,form);}catch{next={kind:'unavailable'};}
   if(yearChanged.current||submission.epoch!==epoch.current||document.visibilityState!=='visible')return idle(submission.epoch);
   setConfirmed(false);setVisibleEpoch(submission.epoch);return {epoch:submission.epoch,value:next};
  }finally{if(accepted.current===submission)accepted.current=null;}
 },idle());
 useEffect(()=>{
  const clear=()=>{
   epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}
   setTerm('');setClass('');setSelected([]);setConfirmed(false);setVisibleEpoch(null);
  };
  const visibility=()=>{if(document.visibilityState!=='visible')clear();};
  const picker=document.getElementById('selected-publication-year-picker');
  const changeYear=()=>{yearChanged.current=true;clear();setYearStale(true);};
  picker?.addEventListener('change',changeYear);
  const yearPicker=picker?.querySelector<HTMLSelectElement>('select[name="yearId"]');
  if(!yearPicker||yearPicker.value!==catalogue.year.id)changeYear();
  window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);
  listenersBound.current=picker!==null;
  return ()=>{listenersBound.current=false;epoch.current++;if(region.current){region.current.hidden=true;region.current.inert=true;}
   picker?.removeEventListener('change',changeYear);window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);};
 },[]);
 const blocked=yearStale||!ready||busy||!confirmed||!catalogue.terms.some(v=>v.id===term)||!catalogue.classes.some(v=>v.id===cls)||
  selected.length<1||selected.length>50;
 const shown=!yearStale&&visibleEpoch===result.epoch&&!busy?result.value:null;
 return <section className="panel" aria-labelledby="selected-curriculum-choices">
  <h2 id="selected-curriculum-choices">Choose exact configured term, class and catalogue subjects</h2>
  <p>Nothing is selected automatically. Select one to fifty distinct subjects explicitly. This list contains only the configured choices returned for this year; it is not a subject allocation or a curriculum coverage report.</p>
  <form action={submit} aria-label="Check selected curriculum publications" onSubmit={event=>{
   if(yearChanged.current||blocked||!listenersBound.current||accepted.current!==null||document.visibilityState!=='visible'){event.preventDefault();return;}
   conceal();setVisibleEpoch(null);accepted.current={epoch:++epoch.current};
  }}>
   <fieldset disabled={yearStale||!ready||busy}>
    <label>Configured term<select name="termId" value={term} required onChange={e=>{setTerm(e.target.value);invalidate();}}>
     <option value="">Choose a term</option>{catalogue.terms.map(v=><option key={v.id} value={v.id}>{v.label} · {v.startsOn} to {v.endsOn}</option>)}
    </select></label>
    <label>Configured class<select name="classId" value={cls} required onChange={e=>{setClass(e.target.value);invalidate();}}>
     <option value="">Choose a class</option>{catalogue.classes.map(v=><option key={v.id} value={v.id}>{v.label} · {v.section}</option>)}
    </select></label>
    <fieldset><legend>Selected catalogue subjects</legend>
     {catalogue.subjects.map(v=><p key={v.id}><label><input type="checkbox" name="subjectId" value={v.id}
      checked={selected.includes(v.id)} disabled={!selected.includes(v.id)&&selected.length>=50}
      onChange={e=>{const checked=e.target.checked;setSelected(old=>checked?[...old,v.id]:old.filter(id=>id!==v.id));invalidate();}}/> {v.code} · {v.label}</label></p>)}
    </fieldset>
    <p aria-live="polite">{selected.length} selected; maximum 50 per check.</p>
    <label><input type="checkbox" name="confirmed" value="yes" checked={confirmed} required onChange={e=>{const checked=e.target.checked;invalidate();setConfirmed(checked);}}/>
     Check the current publication counts for precisely these selected subjects and scope.</label>
    <button type="submit" className="button secondary" disabled={blocked}>{busy?'Checking…':'Check selected publication counts (read only)'}</button>
   </fieldset>
  </form>
  {yearStale?<p role="status">Academic year changed. Load configured choices to continue.</p>:busy?<p role="status">Checking the complete exact selection…</p>:shown?.kind==='unavailable'?
   <p role="status">The exact complete selected observation could not be verified. No partial results are shown. Check current authority and reload the configured choices.</p>:null}
  {shown?.kind==='shown'&&<section key={result.epoch} ref={region} aria-labelledby="selected-curriculum-result">
   <h3 id="selected-curriculum-result">Recorded published objective counts for only these selected subjects</h3>
   <p>No current published pointer may mean never drafted, unpublished or withdrawn; this check cannot tell which. No draft text, progress, subject allocation, teaching or delivery conclusion is included. Nothing was changed.</p>
   <div className="table-scroll" role="region" aria-label="Selected publication counts" tabIndex={0}>
    <table><thead><tr><th scope="col">Catalogue subject</th><th scope="col">Current published objective count</th></tr></thead>
     <tbody>{shown.rows.map(row=><tr key={row.subjectId}><th scope="row">{row.code} · {row.label}</th>
      <td>{row.publishedObjectiveCount===null?'No current published pointer':row.publishedObjectiveCount}</td></tr>)}</tbody>
    </table>
   </div>
  </section>}
 </section>;
}
