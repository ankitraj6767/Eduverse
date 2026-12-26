'use client';

import {useState,useSyncExternalStore,useTransition} from 'react';
import type {Mode} from '../../../../lib/custom-page-private-contracts';
import {chooseKnownCustomPage} from './actions';

const subscribe=()=>()=>{},hydrated=()=>true,server=()=>false;
export function KnownCustomPageForm({school,modes}:{school:string;modes:readonly Mode[]}){
  const ready=useSyncExternalStore(subscribe,hydrated,server);
  const [busy,start]=useTransition(),[unavailable,setUnavailable]=useState(false);
  return <form method="post" onSubmit={event=>{
    event.preventDefault();
    if(!ready||busy)return;
    const data=new FormData(event.currentTarget);
    setUnavailable(false);
    start(async()=>{
      try{
        const result=await chooseKnownCustomPage({school,page:data.get('page'),mode:data.get('mode')});
        if(result?.kind==='unavailable')setUnavailable(true);
      }catch{setUnavailable(true);}
    });
  }}>
    <fieldset disabled={!ready||busy}>
      <label>Exact page key<input name="page" required maxLength={40} autoCapitalize="none" autoComplete="off" spellCheck={false}/></label>
      <p className="hint">Use the existing lower-case page key. Reserved page names and invalid keys cannot be opened here.</p>
      <label>Action<select name="mode" required>
        {modes.map(mode=><option key={mode} value={mode}>{mode==='draft'?'Edit exact draft':'Independent publication review'}</option>)}
      </select></label>
      <button className="button" type="submit">{busy?'Checking access…':'Open exact page'}</button>
    </fieldset>
    {unavailable&&<p role="alert">This selection or current access could not be verified. No page was checked or changed.</p>}
  </form>;
}
