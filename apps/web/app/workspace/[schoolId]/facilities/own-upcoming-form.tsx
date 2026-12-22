'use client';

import { useCallback, useEffect, useRef, useState, useSyncExternalStore, useTransition, type FormEvent } from 'react';
import { facilityTimeText, shiftFacilityDay } from '../../../../lib/facility-time';
import { type OwnUpcomingResult } from '../../../../lib/facility-own-upcoming';
import { ownCancellationStep, type OwnCancellationFence, type OwnCancellationStep } from '../../../../lib/facility-own-cancellation-fence';
import { confirmFacilityChange } from './actions';
import { checkOwnFacilityCancellation } from './own-cancellation-action';
import { checkOwnUpcomingReservations, prepareOwnUpcomingCancellation, prepareOwnUpcomingReschedule, type OwnUpcomingInput } from './own-upcoming-action';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;

export function OwnUpcomingReservations({ school, selection, exact, schoolToday, timezone }: {
  school: string; selection: string; exact?: { category: string; facility: string }; schoolToday: string; timezone: string;
}) {
  const [checked, setChecked] = useState<{result:OwnUpcomingResult; input:OwnUpcomingInput}>();
  const result = checked?.result;
  const [pending, start] = useTransition();
  const busy = useRef(false);
  const epoch = useRef(0);
  const attemptNumber = useRef(0);
  // The list can disappear; this parent-owned synchronous fence cannot disappear with a result row.
  const active = useRef<OwnCancellationFence | undefined>(undefined);
  const [flight,setFlight] = useState<OwnCancellationFence>();
  const [notice,setNotice] = useState<'review-unavailable'|'cancelled'|'move-unavailable'>();
  const [confirmed,setConfirmed] = useState(false);
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const advance=useCallback((step:OwnCancellationStep)=>{
    const next=ownCancellationStep(active.current,step);
    if(next===active.current)return false;
    active.current=next;
    setFlight(next);
    return true;
  },[]);
  useEffect(() => {
    const clear = () => {
      ++epoch.current;
      setChecked(undefined);
      setConfirmed(false);
      setNotice(undefined);
      advance({type:'hide'});
    };
    window.addEventListener('pagehide', clear);
    return () => { ++epoch.current; window.removeEventListener('pagehide', clear); };
  }, [advance]);
  function check(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!hydrated || busy.current || active.current) return;
    const data = new FormData(event.currentTarget);
    const read = (name: string) => String(data.get(name) ?? '').trim();
    const selected = { school, selection, category:exact?.category ?? read('category').toLowerCase(),
      facility:exact?.facility ?? read('facility').toLowerCase(), from:read('from'), to:read('to') };
    busy.current = true;
    const selectedEpoch = ++epoch.current;
    setChecked(undefined);
    setNotice(undefined);
    start(async () => {
      try {
        const verified = await checkOwnUpcomingReservations(selected);
        if (epoch.current === selectedEpoch && !active.current) setChecked({result:verified,input:selected});
      } catch {
        if (epoch.current === selectedEpoch && !active.current) setChecked({result:{kind:'unavailable'},input:selected});
      } finally { busy.current = false; }
    });
  }

  async function review(input:OwnUpcomingInput,reservation:string) {
    if (!hydrated || busy.current || active.current) return;
    const attempt=++attemptNumber.current;
    const target={school,category:input.category,facility:input.facility,reservation};
    if(!advance({type:'review',attempt,target}))return;
    setConfirmed(false);
    setNotice(undefined);
    try{
      const observed=await prepareOwnUpcomingCancellation({...input,reservation});
      if(observed.kind==='ready'&&observed.row.id===reservation){
        const {startsAt,endsAt,timezone}=observed.row;
        advance({type:'review-ready',attempt,review:{selection:observed.selection,startsAt,endsAt,timezone}});
        return;
      }
    }catch{}
    if(advance({type:'review-failed',attempt}))setNotice('review-unavailable');
  }
  function openReschedule(input:OwnUpcomingInput,reservation:string){
    if(!hydrated||busy.current||active.current)return;
    busy.current=true;
    const selectedEpoch=++epoch.current;
    setNotice(undefined);
    start(async()=>{
      try{
        const result=await prepareOwnUpcomingReschedule({...input,reservation});
        if(epoch.current!==selectedEpoch||active.current)return;
        if(result.kind==='ready')window.location.assign(result.href);
        else setNotice('move-unavailable');
      }catch{if(epoch.current===selectedEpoch&&!active.current)setNotice('move-unavailable');}
      finally{busy.current=false;}
    });
  }
  async function cancel() {
    const selected=active.current;
    if (!confirmed || selected?.kind!=='ready' || !advance({type:'submit',attempt:selected.attempt})) return;
    const {attempt,target,review}=selected;
    // Drop the pre-cancellation observation immediately, but keep the exact target in the parent.
    setChecked(undefined);
    setConfirmed(false);
    let verified=false;
    try{
      const outcome=await confirmFacilityChange({school:target.school,selection:review.selection,confirmed:true});
      verified=outcome.kind==='saved'&&outcome.id===target.reservation&&outcome.revision===1;
    }catch{}
    if(advance({type:'write-result',attempt,verified})&&verified)setNotice('cancelled');
  }
  async function checkCancellation() {
    const selected=active.current;
    if(selected?.kind!=='unconfirmed'||!advance({type:'check',attempt:selected.attempt}))return;
    let verified=false;
    try{verified=await checkOwnFacilityCancellation(selected.target)==='recorded';}catch{}
    if(advance({type:'check-result',attempt:selected.attempt,verified})&&verified)setNotice('cancelled');
  }
  const max = shiftFacilityDay(schoolToday, 90);
  return <section className="panel" aria-labelledby="own-upcoming-facility-heading">
    <h2 id="own-upcoming-facility-heading">My upcoming reservations for this facility</h2>
    <p>Choose up to 31 school-local days in {timezone}. Only your bookings that start in this window and were still
      upcoming when checked can appear. This does not show room availability or make or cancel a booking.</p>
    <form method="post" aria-label="Check my upcoming facility reservations" onSubmit={check}
      onChange={() => { if(!active.current){++epoch.current;setChecked(undefined);setNotice(undefined);} }}>
      <fieldset disabled={!hydrated || pending || !!flight}>
        <legend>Exact facility and school-local dates</legend>
        {exact ? <dl><dt>Category ID</dt><dd><code>{exact.category}</code></dd><dt>Room ID</dt><dd><code>{exact.facility}</code></dd></dl>
          : <><p><label>Category ID <input name="category" required minLength={36} maxLength={36} autoComplete="off" /></label></p>
            <p><label>Room ID <input name="facility" required minLength={36} maxLength={36} autoComplete="off" /></label></p></>}
        <p><label>From date <input type="date" name="from" min={schoolToday} max={max} required /></label></p>
        <p><label>Through date <input type="date" name="to" min={schoolToday} max={max} required /></label></p>
        <button type="submit" className="button">{pending ? 'Checking…' : 'Check my upcoming reservations'}</button>
      </fieldset>
    </form>
    {result?.kind === 'overflow' && <p role="alert">The complete result could not fit in this check. Choose a shorter
      date range and check again. No partial list is shown.</p>}
    {result?.kind === 'unavailable' && <p role="alert">Your upcoming reservations could not be verified. Check the
      references and dates, then try again. If the page has been open a while, reopen the booking page.
      This does not establish that you have no bookings.</p>}
    {result?.kind === 'verified' && <div role="status">
      <p>Checked {result.from} through {result.to} in {result.timezone}.</p>
      {result.reservations.length === 0 ? <p>No upcoming bookings of yours start in this room during those dates.</p>
        : <ol>{result.reservations.map(row => <li key={row.id}><dl>
          <dt>Reservation ID</dt><dd><code>{row.id}</code></dd>
          <dt>Starts</dt><dd><time dateTime={row.startsAt}>{facilityTimeText(row.startsAt, row.timezone)}</time></dd>
          <dt>Ends</dt><dd><time dateTime={row.endsAt}>{facilityTimeText(row.endsAt, row.timezone)}</time></dd>
        </dl>{checked && <><button type="button" className="button secondary" disabled={!!flight||pending}
          onClick={()=>void review(checked.input,row.id)}>Review cancellation</button>
          <button type="button" className="button secondary" disabled={!!flight||pending}
            onClick={()=>openReschedule(checked.input,row.id)}>Review reschedule options</button></>}</li>)}</ol>}
    </div>}
    {notice==='cancelled'&&<p role="status">This reservation was cancelled in Eduverse.</p>}
    {notice==='review-unavailable'&&<p role="alert">This exact upcoming reservation could not be verified. No cancellation was sent.</p>}
    {notice==='move-unavailable'&&<p role="alert">This exact own reservation could not be verified for rescheduling. No change was sent.</p>}
    {flight&&<section aria-label="Exact own cancellation">
      {flight.kind==='reviewing'&&<p role="status">Checking this exact upcoming reservation…</p>}
      {flight.kind==='ready'&&<>
        <p>Category <code>{flight.target.category}</code> · Room <code>{flight.target.facility}</code> · Reservation <code>{flight.target.reservation}</code></p>
        <p>Review your reservation from {facilityTimeText(flight.review.startsAt,flight.review.timezone)} to {facilityTimeText(flight.review.endsAt,flight.review.timezone)}.</p>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> I confirm this exact reservation cancellation</label>
        <p><button type="button" className="button secondary" disabled={!confirmed} onClick={()=>void cancel()}>Cancel this reservation</button></p>
        <button type="button" className="button secondary" onClick={()=>advance({type:'close-review',attempt:flight.attempt})}>Close review without cancelling</button>
      </>}
      {flight.kind==='submitting'&&<p role="status">Checking the result. Don’t send another cancellation.</p>}
      {(flight.kind==='unconfirmed'||flight.kind==='checking')&&<>
        <p role="alert">Cancellation is not confirmed. Check the recorded cancellation without sending another one. If it cannot be verified, ask authorized staff to check the reservation.</p>
        <button type="button" className="button secondary" disabled={flight.kind==='checking'} onClick={()=>void checkCancellation()}>
          {flight.kind==='checking'?'Checking…':'Check recorded cancellation'}
        </button>
      </>}
    </section>}
  </section>;
}
