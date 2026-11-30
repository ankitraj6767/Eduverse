'use client';

import {useActionState,useSyncExternalStore} from 'react';
import type {ReportAvailabilityState} from '../../../../lib/family-report-availability-contracts';
import {viewReportAvailability} from './availability-action';

const subscribe=()=>()=>{};
const messages={
  available:'Report availability was found for this selection. Open Released reports to check access to the report.',
  none:'No availability was found for this selection. Released reports may still be listed.',
  unavailable:'Report availability could not be checked. The released reports list is separate.',
} as const;

export function ReportAvailabilityCheck({ticket,selectionDescriptionId}:{ticket:string;selectionDescriptionId:string}){
  const ready=useSyncExternalStore(subscribe,()=>true,()=>false);
  const [state,action,pending]=useActionState<ReportAvailabilityState,FormData>(async(previous,fields)=>{
    try{return await viewReportAvailability(ticket,previous,fields);}
    catch{return {kind:'unavailable'};}
  },{kind:'idle'});
  return <form action={action}>
    <button type="submit" className="button secondary" aria-describedby={selectionDescriptionId} disabled={!ready||pending}>
      {pending?'Checking report availability…':'Check report availability'}
    </button>
    <p className="hint">This check does not send a notification or mark a report as read.</p>
    <p className="hint" role="status">{pending?'Checking…':state.kind==='idle'?'':messages[state.kind]}</p>
  </form>;
}
