'use client';
import { useRef,useState,useSyncExternalStore,useTransition } from 'react';
import { confirmOwnEventSeat,type EventSeatOutcome } from './actions';
import styles from './registration.module.css';

const subscribe=()=>()=>{}, client=()=>true, server=()=>false;
export function EventSeatConfirmation({school,selection,cancel}:{school:string;selection:string;cancel:boolean}){
  const hydrated=useSyncExternalStore(subscribe,client,server);
  const [pending,start]=useTransition();
  const [checked,check]=useState(false);
  const [outcome,reply]=useState<EventSeatOutcome>();
  const busy=useRef(false);
  return <form onSubmit={(event)=>{
    event.preventDefault();
    if(!hydrated||!checked||busy.current||(outcome&&outcome.kind!=='error'))return;
    busy.current=true;
    start(async()=>{
      try{reply(await confirmOwnEventSeat({school,selection,confirmed:true}));}
      catch{reply(cancel?{kind:'denied',message:'We could not verify cancellation. Check the current seat before trying again.'}
        :{kind:'error',message:'We could not verify registration. Retry this same review, not a duplicate.'});}
      finally{busy.current=false;}
    });
  }}>
    {(!outcome||outcome.kind==='error')&&<fieldset disabled={!hydrated||pending}><legend>Confirm this exact change</legend>
      <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
        {cancel?'I confirm cancelling my seat for this event.':'I confirm registering my seat for this event.'}</label>
      <p className={styles.actions}><button className="button" type="submit" disabled={!checked}>
        {pending?'Updating…':outcome?'Retry same registration':cancel?'Confirm cancellation':'Confirm registration'}</button></p>
    </fieldset>}
    {outcome&&<p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>
      {outcome.message}{outcome.kind==='saved'&&<> <a href={outcome.url}>View current seat status</a></>}
    </p>}
  </form>;
}
