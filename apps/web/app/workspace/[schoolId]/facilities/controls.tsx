'use client';

import { useEffect, useRef, useState, useSyncExternalStore, useTransition, type FormEvent, type ReactNode } from 'react';
import { facilityName, facilityNumber, facilityStateText, type FacilityCaps, type FacilityDraft, type KnownFacility } from '../../../../lib/facility-contracts';
import { facilityScheduleBounds, facilityTimeText, shiftFacilityDay } from '../../../../lib/facility-time';
import { chooseFacilitySchedule, confirmFacilityChange, listSchoolOffsets, prepareFacilityChange, type FacilityOutcome, type FacilityPrepared } from './actions';
import styles from './facilities.module.css';

const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const useHydration = () => useSyncExternalStore(subscribe, client, server);
const asString = (data: FormData, key: string) => String(data.get(key) ?? '');
const ref = (data: FormData, key: string) => asString(data, key).trim().toLowerCase();
function References({ exact }: { exact?: KnownFacility }) {
  return <>
    <p><label>Category reference <input name="category" required maxLength={36} defaultValue={exact?.category} readOnly={!!exact} /></label></p>
    <p><label>Facility reference <input name="facility" required maxLength={36} defaultValue={exact?.facility} readOnly={!!exact} /></label></p>
  </>;
}
const schedulePreviewText = {
  overlap: 'An active reservation overlapped this time when the schedule was checked. Consider changing your time.',
  'none-returned': 'The schedule check returned no active overlap for the reviewed time.',
  unverified: 'The schedule check could not rule out an overlap for the reviewed time.',
} as const;

function DraftReview({ school, ready, restart }: {
  school: string; ready: Extract<FacilityPrepared, { kind: 'ready' }>; restart: () => void;
}) {
  const hydrated = useHydration();
  const [checked, setChecked] = useState(false);
  const [outcome, setOutcome] = useState<FacilityOutcome>();
  const [pending, start] = useTransition();
  const busy = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => { heading.current?.focus(); }, []);
  const draft = ready.draft;
  return <section aria-labelledby="facility-review-heading">
    <h3 id="facility-review-heading" ref={heading} tabIndex={-1}>{facilityName[draft.kind]}</h3>
    <dl>
      {'category' in draft && <><dt>Category reference</dt><dd><code>{draft.category}</code></dd></>}
      {'facility' in draft && <><dt>Facility reference</dt><dd><code>{draft.facility}</code></dd></>}
      {'reservation' in draft && <><dt>Reservation reference</dt><dd><code>{draft.reservation}</code></dd></>}
      {'expectedRevision' in draft && <><dt>Expected revision</dt><dd>{draft.expectedRevision}</dd></>}
      {'label' in draft && <><dt>Label</dt><dd>{draft.label}</dd></>}
      {'code' in draft && <><dt>Code</dt><dd>{draft.code}</dd></>}
      {'capacity' in draft && <><dt>Capacity</dt><dd>{draft.capacity}</dd></>}
      {'enabled' in draft && <><dt>New facilities</dt><dd>{draft.enabled ? 'Enabled' : 'Disabled'}</dd></>}
      {'state' in draft && <><dt>Requested state</dt><dd>{facilityStateText[draft.state]}</dd></>}
      {draft.kind === 'book' && <><dt>Starts</dt><dd>{facilityTimeText(draft.startsAt, ready.timezone)}</dd>
        <dt>Ends</dt><dd>{facilityTimeText(draft.endsAt, ready.timezone)}</dd></>}
    </dl>
    {draft.kind === 'facility-state' && draft.state === 'RETIRED' && <p>Retirement is permanent. This does not dispose of or repurpose the room.</p>}
    {draft.kind === 'book' && ready.schedulePreview && !outcome && <section aria-label="Schedule check">
      <p role="status">{schedulePreviewText[ready.schedulePreview]} This is not a hold or confirmation of availability.</p>
    </section>}
    {draft.kind === 'book' && <p>This reserves only the selected facility. It sends no invitations or notifications.</p>}
    <form onSubmit={(event) => {
      event.preventDefault();
      if (!hydrated || !checked || busy.current || (outcome && outcome.kind !== 'error')) return;
      busy.current = true;
      start(async () => {
        try { setOutcome(await confirmFacilityChange({ school, selection: ready.selection, confirmed: true })); }
        catch { setOutcome(draft.kind === 'book'
          ? { kind: 'error', message: 'We could not verify the booking. Retry this same review, not a duplicate.' }
          : { kind: 'denied', message: 'We could not verify the change. Verify the current record before attempting another.' }); }
        finally { busy.current = false; }
      });
    }}>
      {(!outcome || outcome.kind === 'error') && <fieldset disabled={!hydrated || pending}>
        <legend>Confirm this exact change</legend>
        <label><input type="checkbox" checked={checked} onChange={(event) => setChecked(event.target.checked)} /> I confirm the reviewed change.</label>
        <p className={styles.actions}><button className="button" disabled={!checked} type="submit">{pending ? 'Recording…' : outcome
          ? 'Retry same booking' : 'Confirm change'}</button>
          {!outcome && <button className="button secondary" type="button" onClick={restart}>Edit selection</button>}</p>
      </fieldset>}
      {outcome && (outcome.kind === 'saved' ? <div role="status" className="success">
        <p>{outcome.message}</p><dl><dt>{draft.kind === 'book' || draft.kind === 'cancel' ? 'Reservation reference' : 'Record reference'}</dt>
          <dd><code>{outcome.id}</code></dd><dt>Receipt revision</dt><dd>{outcome.revision}</dd></dl>
        {outcome.reservationUrl&&<p><a href={outcome.reservationUrl}>Check this reservation’s current status</a></p>}
      </div> : <p role="alert" className="alert">{outcome.message}</p>)}
    </form>
  </section>;
}
function MutationForm({ school, label, createDraft, children, row }: {
  school: string; label: string; createDraft: (data: FormData) => unknown; children: ReactNode; row?: string;
}) {
  const hydrated = useHydration();
  const [prepared, setPrepared] = useState<FacilityPrepared>();
  const [pending, start] = useTransition();
  const busy = useRef(false);
  if (prepared?.kind === 'ready') return <DraftReview school={school} ready={prepared} restart={() => setPrepared(undefined)} />;
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!hydrated || busy.current || prepared?.kind === 'denied') return;
    const draft = createDraft(new FormData(event.currentTarget));
    busy.current = true;
    start(async () => {
      try { setPrepared(await prepareFacilityChange({ school, draft, row })); }
      catch { setPrepared({ kind: 'error', message: 'We could not prepare a review. No change was submitted.' }); }
      finally { busy.current = false; }
    });
  }
  return <form onSubmit={submit} aria-label={label}>
    <fieldset disabled={!hydrated || pending || prepared?.kind === 'denied'}>
      <legend>{label}</legend>{children}
      <button className="button" type="submit">{pending ? 'Preparing…' : 'Review change'}</button>
    </fieldset>
    {prepared && <p role="alert" className="alert">{prepared.message}</p>}
  </form>;
}

const catalogueKinds = ['category-new','category-edit','facility-new','facility-details','facility-state'] as const;
export function CatalogueControls({ school }: { school: string }) {
  const [kind, select] = useState<typeof catalogueKinds[number] | ''>('');
  const categoryOnly = kind === 'category-edit' || kind === 'facility-new';
  const exactRoom = kind === 'facility-details' || kind === 'facility-state';
  const editing = kind === 'category-edit' || exactRoom;
  return <MutationForm school={school} label="Draft a catalogue change" createDraft={(data) => {
    const category = ref(data, 'category'), facility = ref(data, 'facility'), label = asString(data, 'label'), code = asString(data, 'code');
    const capacity = facilityNumber(asString(data, 'capacity'), 1, 10000);
    const expectedRevision = facilityNumber(asString(data, 'revision'), 0, Number.MAX_SAFE_INTEGER - 1);
    if (kind === 'category-new') return { kind, code, label };
    if (kind === 'category-edit') return { kind, category, label, expectedRevision,
      enabled: ['yes','no'].includes(asString(data, 'enabled')) ? asString(data, 'enabled') === 'yes' : undefined };
    if (kind === 'facility-new') return { kind, category, code, label, capacity };
    if (kind === 'facility-details') return { kind, category, facility, label, capacity, expectedRevision };
    return { kind, category, facility, expectedRevision, state: asString(data, 'state') };
  }}>
    <p>Use known references and revisions from a receipt or an authorized catalogue reader. This form does not browse the catalogue.</p>
    <p><label>Change to review <select required value={kind} onChange={(event) => select(catalogueKinds.find((name) => name === event.target.value) ?? '')}>
      <option value="">Choose a change</option>{catalogueKinds.map((name) => <option value={name} key={name}>{facilityName[name]}</option>)}
    </select></label></p>
    <div key={kind}>
      {categoryOnly && <p><label>Category reference <input name="category" required maxLength={36} /></label></p>}
      {exactRoom && <References />}
      {editing && <p><label>Expected revision <input name="revision" inputMode="numeric" required maxLength={16} pattern="(0|[1-9][0-9]{0,15})" /></label></p>}
      {(kind === 'category-new' || kind === 'facility-new') && <p><label>Code <input name="code" required maxLength={kind === 'category-new' ? 32 : 40} /></label></p>}
      {kind && kind !== 'facility-state' && <p><label>Label <input name="label" required maxLength={120} /></label></p>}
      {(kind === 'facility-new' || kind === 'facility-details') && <p><label>Capacity <input name="capacity" required inputMode="numeric" maxLength={5} /></label></p>}
      {kind === 'category-edit' && <p><label>New facilities <select name="enabled" required defaultValue="">
        <option value="">Choose eligibility</option><option value="yes">Enabled</option><option value="no">Disabled</option></select></label></p>}
      {kind === 'facility-state' && <p><label>Requested state <select name="state" required defaultValue="">
        <option value="">Choose a state</option>{Object.entries(facilityStateText).map(([value, text]) => <option value={value} key={value}>{text}</option>)}
      </select></label></p>}
    </div>
  </MutationForm>;
}
export function ScheduleControls({ school, caps, exact }: { school: string; caps: FacilityCaps; exact?: KnownFacility }) {
  const hydrated = useHydration();
  const [pending, start] = useTransition();
  const [message, reply] = useState('');
  const { min, max } = facilityScheduleBounds(caps.schoolToday);
  return <form aria-label="Choose exact facility schedule" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || pending) return;
    const data = new FormData(event.currentTarget);
    start(async () => {
      try {
        const result = await chooseFacilitySchedule({ school, window: { category: ref(data,'category'), facility: ref(data,'facility'),
          from: asString(data, 'from'), to: asString(data, 'to') } });
        if (result.kind === 'ready') window.location.assign(result.url);
        else reply(result.message);
      } catch { reply('The private schedule could not be opened. Try again.'); }
    });
  }}>
    <p>School-local schedule dates use {caps.timezone}. Choose up to 31 inclusive calendar days.</p>
    <fieldset disabled={!hydrated || pending}><legend>Facility and date range</legend>
      <References exact={exact} />
      <p><label>First day <input name="from" type="date" required min={min} max={max} /></label></p>
      <p><label>Last day <input name="to" type="date" required min={min} max={max} /></label></p>
      <button type="submit" className="button">{pending ? 'Opening…' : 'Show schedule'}</button>
    </fieldset>
    {message && <p role="alert" className="alert">{message}</p>}
  </form>;
}
export function CancellationControls({ school, exact, reservation, row }: { school: string; exact?: KnownFacility; reservation?: string; row?: string }) {
  return <MutationForm school={school} label="Draft a cancellation" row={row} createDraft={(data) => ({
    kind:'cancel', category: ref(data,'category'), facility: ref(data,'facility'), reservation: ref(data,'reservation'), expectedRevision: 0,
  })}>
    <p>Use the exact reservation reference. Only an upcoming reservation can be cancelled. Access is checked by the school.</p>
    <References exact={exact} />
    <p><label>Reservation reference <input name="reservation" required maxLength={36} defaultValue={reservation} readOnly={!!reservation} /></label></p>
  </MutationForm>;
}
export function BookingControls({ school, caps, exact }: { school: string; caps: FacilityCaps; exact?: KnownFacility }) {
  const hydrated = useHydration();
  const [pending, start] = useTransition();
  const [resolved, setResolved] = useState<Awaited<ReturnType<typeof listSchoolOffsets>>>();
  const [prepared, setPrepared] = useState<FacilityPrepared>();
  const [floor, setFloor] = useState('');
  const [found, setFound] = useState<{ startDay: string; startTime: string; endDay: string; endTime: string }>();
  const [startOffset, chooseStart] = useState('');
  const [endOffset, chooseEnd] = useState('');
  const busy = useRef(false);
  const { max } = facilityScheduleBounds(caps.schoolToday);
  const invalidate = () => { setResolved(undefined); setFound(undefined); chooseStart(''); chooseEnd(''); };
  if (prepared?.kind === 'ready') return <DraftReview school={school} ready={prepared} restart={() => {
    setPrepared(undefined); invalidate(); setFloor('');
  }} />;
  const ready = resolved?.kind === 'ready';
  return <form aria-label="Prepare a facility booking" onSubmit={(event) => {
    event.preventDefault();
    if (!hydrated || busy.current || prepared?.kind === 'denied') return;
    const data = new FormData(event.currentTarget);
    const times = { startDay: asString(data,'startDay'), startTime: asString(data,'startTime'),
      endDay: asString(data,'endDay'), endTime: asString(data,'endTime') };
    busy.current = true;
    start(async () => {
      try {
        if (!ready || !found || Object.keys(times).some((key) => times[key as keyof typeof times] !== found[key as keyof typeof times])) {
          setPrepared(undefined);
          setResolved(await listSchoolOffsets({ school, ...times }));
          setFound(times); chooseStart(''); chooseEnd('');
        } else if (startOffset && endOffset) {
          setPrepared(await prepareFacilityChange({ school, draft: {
            kind: 'book', category: ref(data,'category'), facility: ref(data,'facility'),
            startsAt: times.startDay + 'T' + times.startTime + ':00' + startOffset,
            endsAt: times.endDay + 'T' + times.endTime + ':00' + endOffset,
          } }));
        }
      } catch { setPrepared({ kind:'error', message:'We could not verify the input. No booking was submitted.' }); }
      finally { busy.current = false; }
    });
  }}>
    <p>Choose school-local dates and times in {caps.timezone}. Reservations are 15 minutes to 8 hours of elapsed time and end the same day or at next midnight.</p>
    <fieldset disabled={!hydrated || pending || prepared?.kind === 'denied'}><legend>Exact facility and school-local times</legend>
      <References exact={exact} />
      <p><label>Start day <input name="startDay" type="date" min={caps.schoolToday} max={max} required onChange={(event) => { setFloor(event.target.value); invalidate(); }} /></label></p>
      <p><label>Start time <input name="startTime" type="time" step={60} required onChange={invalidate} /></label></p>
      <p><label>End day <input name="endDay" type="date" min={floor || caps.schoolToday} max={shiftFacilityDay(floor || max, 1)} required onChange={invalidate} /></label></p>
      <p><label>End time <input name="endTime" type="time" step={60} required onChange={invalidate} /></label></p>
      {ready && <>
        {(resolved.startOffsets.length > 1 || resolved.endOffsets.length > 1) && <p>This school-local hour occurs more than once. Choose the exact UTC offset for each endpoint.</p>}
        {!resolved.startOffsets.length && <p role="alert" className="alert">The start time does not exist in the school timezone. Choose another time.</p>}
        {!resolved.endOffsets.length && <p role="alert" className="alert">The end time does not exist in the school timezone. Choose another time.</p>}
        {!!resolved.startOffsets.length && <p><label>Start UTC offset <select required value={startOffset} onChange={(event) => chooseStart(event.target.value)}>
          <option value="">Choose offset</option>{resolved.startOffsets.map((option) => <option value={option} key={option}>UTC{option}</option>)}
        </select></label></p>}
        {!!resolved.endOffsets.length && <p><label>End UTC offset <select required value={endOffset} onChange={(event) => chooseEnd(event.target.value)}>
          <option value="">Choose offset</option>{resolved.endOffsets.map((option) => <option value={option} key={option}>UTC{option}</option>)}
        </select></label></p>}
      </>}
      <button type="submit" className="button" disabled={ready && (!startOffset || !endOffset)}>
        {pending ? 'Checking…' : ready ? 'Review booking' : 'Verify school offsets'}
      </button>
    </fieldset>
    {resolved && resolved.kind !== 'ready' && <p role="alert" className="alert">{resolved.message}</p>}
    {prepared && <p role="alert" className="alert">{prepared.message}</p>}
  </form>;
}
