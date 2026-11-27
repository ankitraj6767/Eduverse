'use client';
import { useRef,useState,useSyncExternalStore,useTransition } from 'react';
import { applyOwnCoverPreference,type CoverPreferenceOutcome } from './actions';

const subscribe=()=>()=>{},client=()=>true,server=()=>false;
export function CoverPreferenceConfirmation({school,selection,desired,home}:{school:string;selection:string;desired:boolean;home:string}){
  const ready=useSyncExternalStore(subscribe,client,server);
  const [pending,start]=useTransition();
  const [checked,check]=useState(false);
  const [outcome,reply]=useState<CoverPreferenceOutcome>();
  const busy=useRef(false);
  return <form onSubmit={(event)=>{
    event.preventDefault();
    if(!ready||!checked||busy.current||outcome)return;
    busy.current=true;
    start(async()=>{
      try{reply(await applyOwnCoverPreference({school,selection,confirmed:true}));}
      catch{reply({kind:'denied',message:'We could not verify the change. Check your current preference before attempting it again.'});}
      finally{busy.current=false;}
    });
  }}>
    {!outcome&&<fieldset disabled={!ready||pending}><legend>Confirm your choice for this school</legend>
      <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
        {desired?'I agree to be considered for eligible coverage at this school.':'I confirm opting out of consideration for future coverage.'}</label>
      <p><button className="button" type="submit" disabled={!checked}>{pending?'Updating…':desired?'Confirm opt-in':'Confirm opt-out'}</button></p>
    </fieldset>}
    {outcome&&<>
      <p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>
        {outcome.kind==='saved'?(outcome.enabled?'Your cover preference is on.':'Your cover preference is off.'):outcome.message}</p>
      <p><a href={home}>View current preference</a></p>
    </>}
  </form>;
}
