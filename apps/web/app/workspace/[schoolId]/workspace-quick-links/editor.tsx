'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {quickLinkCode,quickLinkConfigPath,quickLinkLabel,type QuickLinkCode,type QuickLinkConfiguration} from '../../../../lib/workspace-quick-links-contracts';
import {saveReviewedQuickLinks,type QuickLinkSaveState} from './actions';
import styles from './quick-links.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export function WorkspaceQuickLinkEditor({school,initial,ticket}:{
  school:string;initial:QuickLinkConfiguration;ticket:string;
}){
  const ready=useSyncExternalStore(subscribe,yes,no),uid=useId();
  const [links,setLinks]=useState(initial.links);
  const [review,setReview]=useState<QuickLinkCode[]|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [result,setResult]=useState<QuickLinkSaveState|null>(null);
  const [working,start]=useTransition();
  const submitted=useRef(false);
  const locked=!!result&&result.kind!=='invalid';
  const unused=quickLinkCode.options.filter((code)=>!links.includes(code));
  function move(index:number,by:number){
    setLinks((old)=>{
      const next=index+by;
      if(next<0||next>=old.length)return old;
      const out=[...old]; [out[index],out[next]]=[out[next],out[index]];return out;
    });
  }
  function save(){
    if(!ready||submitted.current||!review||!confirmed)return;
    submitted.current=true;
    const ordered=review;
    start(async()=>{
      let outcome:QuickLinkSaveState;
      try{outcome=await saveReviewedQuickLinks(school,ticket,ordered,true);}
      catch{outcome={kind:'uncertain',message:'We couldn’t confirm this save. Reload the configuration before making another change; nothing was retried.'};}
      setConfirmed(false);setResult(outcome);
      if(outcome.kind==='invalid'){submitted.current=false;setReview(null);}
    });
  }
  return <section className="panel" aria-labelledby={uid+'-title'}>
    <h2 id={uid+'-title'}>Ordered school-wide pins</h2>
    <p>Configuration revision {initial.revision}. Only this optional pin order changes. Each staff member still needs permission to use each destination.</p>
    {!review&&!locked&&<form aria-label="Edit school quick link order" onSubmit={(event)=>{
      event.preventDefault(); if(!ready||submitted.current)return; setResult(null);setConfirmed(false);setReview([...links]);
    }}>
      <fieldset className={styles.fields} disabled={!ready||working}>
        <legend className="sr-only">Choose and order up to four school tools</legend>
        {links.length?<ol aria-label="Selected order" className={styles.order}>{links.map((code,index)=>
          <li key={code}><strong>{quickLinkLabel(code)}</strong>
            <div className={styles.buttons}>
              {index>0&&<button className="button secondary" type="button" onClick={()=>move(index,-1)}>Move {quickLinkLabel(code)} up</button>}
              {index<links.length-1&&<button className="button secondary" type="button" onClick={()=>move(index,1)}>Move {quickLinkLabel(code)} down</button>}
              <button className="button secondary" type="button" onClick={()=>setLinks((current)=>current.filter((item)=>item!==code))}>Remove {quickLinkLabel(code)}</button>
            </div>
          </li>)}</ol>:<p>No tools selected.</p>}
        {!!unused.length&&<div className={styles.buttons} aria-label="Available fixed tools">
          {unused.map((code)=><button key={code} className="button secondary" type="button" onClick={()=>{
            setLinks((current)=>current.includes(code)?current:[...current,code]);
          }}>Add {quickLinkLabel(code)}</button>)}
        </div>}
        <button className="button" type="submit">Review pin order</button>
      </fieldset>
    </form>}
    {review&&!locked&&<form aria-label="Confirm school quick link order" onSubmit={(event)=>{event.preventDefault();save();}}>
      <h3>Review the school-wide order</h3>
      {review.length?<ol className={styles.preview} aria-label="Reviewed order">{review.map((code)=><li key={code}>{quickLinkLabel(code)}</li>)}</ol>
        :<p>No tools will be pinned. Existing workspace navigation stays available.</p>}
      <fieldset className={styles.confirm} disabled={!ready||working}>
        <legend className="sr-only">Confirm exact order</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm this school-wide order</label>
        <button type="submit" className="button" disabled={!confirmed}>Save reviewed order</button>
        <button type="button" className="button secondary" onClick={()=>{if(submitted.current)return;setConfirmed(false);setReview(null);}}>Back to editing</button>
      </fieldset>
    </form>}
    {result&&<p role={result.kind==='saved'?'status':'alert'} className={result.kind==='saved'?'success':'alert'}>{result.message}</p>}
    {locked&&<a className="button secondary" href={quickLinkConfigPath(school)}>Reload saved configuration</a>}
    {working&&<p role="status">Working…</p>}
  </section>;
}
