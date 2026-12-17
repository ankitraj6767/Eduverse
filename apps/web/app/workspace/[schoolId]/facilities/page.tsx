import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { ApiError } from '../../../../lib/api';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { staffFacilityMaintenanceCapability } from '../../../../lib/staff-maintenance-api';
import { MAINTENANCE_READ, MAINTENANCE_STAFF_GRANTS, closedMaintenanceQueuePath, maintenanceStaffGrants, staffMaintenancePath } from '../../../../lib/staff-maintenance-contracts';
import { getFacilityCapabilities, getFacilityCategories, getFacilityItems, getFacilityItem, getFacilityReservations, readExactFacilityReservation, FacilityItemReadUnavailable, FacilityReservationReadUnavailable } from '../../../../lib/facility-api';
import { FACILITY_PAGE, facilityQuery, facilityStateText, hasFacilities, facilityUrl, type FacilityChoice, type FacilityReservation } from '../../../../lib/facility-contracts';
import { openFacility, sealFacility } from '../../../../lib/facility-ticket';
import { facilityTimeText, validFacilitySchedule } from '../../../../lib/facility-time';
import { myMaintenanceUrl } from '../../../../lib/my-facility-maintenance-contracts';
import { sealMyMaintenance } from '../../../../lib/my-facility-maintenance-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { BookingControls, CancellationControls, CatalogueControls, ScheduleControls } from './controls';
import { ProposedStartTime } from './proposed-start-form';
import { OwnCancellationCheck } from './own-cancellation-form';
import { OwnUpcomingReservations } from './own-upcoming-form';
import styles from './facilities.module.css';

export const metadata: Metadata = {
  title: 'School facilities', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';
function BookingTimes({ item }: { item: FacilityReservation }) {
  return <dl><dt>Starts</dt><dd><time dateTime={item.startsAt}>{facilityTimeText(item.startsAt, item.timezone)}</time></dd>
    <dt>Ends</dt><dd><time dateTime={item.endsAt}>{facilityTimeText(item.endsAt, item.timezone)}</time></dd></dl>;
}

export default async function SchoolFacilities({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const input = facilityQuery.safeParse(await searchParams);
  if (!input.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const caps = await academicView(getFacilityCapabilities(token, school.id));
  if (!hasFacilities(caps)) notFound();
  const { selection } = input.data;
  const view = selection ? await openFacility(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'review' || view.kind === 'own-cancellation-review')) notFound();
  if ((view?.kind === 'categories' || view?.kind === 'catalog' || view?.kind === 'detail') && !caps.canReadCatalogue) notFound();
  if (view?.kind === 'manage' && !caps.canManageCatalogue) notFound();
  if ((view?.kind === 'schedule' || view?.kind === 'schedule-form' ||
    view?.kind === 'booked-reservation' || view?.kind === 'schedule-reservation') && !caps.canReadReservations) notFound();
  if (view?.kind === 'cancel-row' && !(caps.canReadReservations && caps.canManageReservations)) notFound();
  if (view?.kind === 'reservation-form' && (view.action === 'book' ? !caps.canBook : !(caps.canBook || caps.canManageReservations))) notFound();

  const sign = (choice: FacilityChoice) => sealFacility(key(), token, school.id, choice);
  const link = async (choice: FacilityChoice) => facilityUrl(school.id, await sign(choice));
  const root = facilityUrl(school.id);
  if(view?.kind==='booked-reservation'||view?.kind==='schedule-reservation'){
    const day=view.startsAt.slice(0,10), {from,to}=view.kind==='schedule-reservation'?view:{from:day,to:day};
    const eligible=validFacilitySchedule(caps.schoolToday,from,to);
    const back=view.kind==='schedule-reservation'&&eligible?await link({
      kind:'schedule',category:view.category,facility:view.facility,from,to,after:view.after,
    }):null;
    const exact=eligible?await academicView(readExactFacilityReservation(token,school.id,view).catch((error:unknown)=>{
      if(error instanceof FacilityReservationReadUnavailable||
        (error instanceof ApiError&&[400,502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError'))return undefined;
      throw error;
    })):undefined;
    // The exact reread establishes room context, not a maintenance or availability fact.
    const maintenanceHref=exact&&school.permissions.includes(MAINTENANCE_READ)
      ? closedMaintenanceQueuePath({school:school.id,category:view.category,facility:view.facility}) : null;
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Reservation status">
      <RevalidatePrivatePage />
      <section className="panel" aria-labelledby="exact-booked-reservation">
        <h2 id="exact-booked-reservation">Current status of this reservation</h2>
        {exact?<><p role="status">{exact.state==='CANCELLED'?'Cancelled in Eduverse':'Booked in Eduverse'}</p><BookingTimes item={exact}/></>
          :!eligible?<p role="status">The booking date is outside the current school schedule window. Its status cannot be checked here.</p>
          :exact===undefined?<p role="alert">The current status could not be checked. No booking or cancellation was sent.</p>
          :<p role="status">This exact reservation was not returned. This does not establish that it was cancelled.</p>}
        {eligible&&<p><a href={facilityUrl(school.id,selection)}>Recheck this exact reservation</a></p>}
        {back&&<p><a href={back}>Back to schedule</a></p>}
        {maintenanceHref&&<p><a href={maintenanceHref} referrerPolicy="no-referrer">View recorded closed maintenance for this facility</a></p>}
        <p><a href={root}>Facilities home</a></p>
      </section>
    </HomeworkFrame>;
  }
  const unverifiedFacility = Symbol('unverified facility details');
  const detail = view?.kind === 'detail' ? await academicView(getFacilityItem(token, school.id, view))
    .catch<typeof unverifiedFacility>((error: unknown) => {
      if (error instanceof FacilityItemReadUnavailable ||
        (error instanceof ApiError && [502,503,504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return unverifiedFacility;
      throw error;
    }) : null;
  if (detail === unverifiedFacility) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
      caption="Private staff workspace" title="Facility details">
    <RevalidatePrivatePage />
    <p role="alert">The details for this facility could not be verified right now.</p>
    <p><a href={facilityUrl(school.id,selection)}>Retry this exact facility</a></p>
    <p><a href={root}>Facilities home</a></p>
  </HomeworkFrame>;
  const [catalogue, manage, schedule, book, cancel] = await Promise.all([
    caps.canReadCatalogue ? link({kind:'categories'}) : null,
    caps.canManageCatalogue ? link({kind:'manage'}) : null,
    caps.canReadReservations ? link({kind:'schedule-form'}) : null,
    caps.canBook ? link({kind:'reservation-form', action:'book'}) : null,
    caps.canBook || caps.canManageReservations ? link({kind:'reservation-form', action:'cancel'}) : null,
  ]);
  const categories = view?.kind === 'categories' ? await academicView(getFacilityCategories(token, school.id, view.after)) : [];
  const category = view?.kind === 'catalog'
    ? (await academicView(getFacilityCategories(token, school.id, view.categoryAfter))).slice(0,FACILITY_PAGE).find(({ id }) => id === view.category)
    : undefined;
  if (view?.kind === 'catalog' && !category) notFound();
  const facilities = view?.kind === 'catalog' && category ? await academicView(getFacilityItems(token, school.id, category.id, view.after)) : [];
  const maintenanceCaps = detail ? await staffFacilityMaintenanceCapability(token, school.id).catch(() => undefined) : undefined;
  const staffMaintenanceHref = detail && maintenanceCaps && MAINTENANCE_STAFF_GRANTS.some((grant) => school.permissions.includes(grant)) &&
    Object.values(maintenanceStaffGrants(school.permissions, maintenanceCaps)).some(Boolean)
    ? staffMaintenancePath({school:school.id,category:detail.categoryId,facility:detail.id}) : null;
  const inScope = (view?.kind === 'schedule' || view?.kind === 'cancel-row') && validFacilitySchedule(caps.schoolToday, view.from, view.to);
  if (view?.kind === 'cancel-row' && !inScope) notFound();
  const rows = inScope ? await academicView(getFacilityReservations(token, school.id, view, view.from, view.to, view.after))
    .catch((cause: unknown) => {
      if (cause instanceof FacilityReservationReadUnavailable) return null;
      throw cause;
    }) : [];
  if (rows === null) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private staff workspace" title="Private facility schedule">
    <RevalidatePrivatePage />
    <p role="alert">This schedule page could not be verified. No reservation or cancellation control is shown.</p>
    <p><a href={facilityUrl(school.id,selection)}>Retry this exact selection</a></p>
    <p><a href={root}>Facilities home</a></p>
  </HomeworkFrame>;
  const pageCategories = categories.slice(0,FACILITY_PAGE);
  const pageFacilities = facilities.slice(0,FACILITY_PAGE);
  const pageRows = rows.slice(0,FACILITY_PAGE);
  const observedTime = Date.now();
  const rowToCancel = view?.kind === 'cancel-row' ? pageRows.find(({ id, state, startsAt }) =>
    id === view.reservation && state === 'BOOKED' && Date.parse(startsAt) > observedTime) : null;
  if (view?.kind === 'cancel-row' && !rowToCancel) notFound();

  const categoryLinks = view?.kind === 'categories' ? await Promise.all(pageCategories.map(async (item) => ({
    ...item, href: await link({ kind:'catalog', category:item.id, categoryAfter:view.after }),
  }))) : [];
  const facilityLinks = view?.kind === 'catalog' ? await Promise.all(pageFacilities.map(async (item) => ({
    ...item, href: await link({kind:'detail', category:item.categoryId, facility:item.id,
      catalogueReturn:{categoryAfter:view.categoryAfter, after:view.after}}),
  }))) : [];
  const scheduleRows = view?.kind === 'schedule' ? await Promise.all([...pageRows]
    .sort((a,b) => Date.parse(a.startsAt) - Date.parse(b.startsAt)).map(async (item) => ({
      ...item, status: await link({
        ...view,kind:'schedule-reservation',reservation:item.id,startsAt:item.startsAt,endsAt:item.endsAt,recordedZone:item.timezone,
      }),
      canCancel: caps.canManageReservations && item.state === 'BOOKED' && Date.parse(item.startsAt) > observedTime
        ? await link({ ...view, kind:'cancel-row', reservation:item.id }) : null,
    }))) : [];
  const [nextCategory, nextFacility, firstFacility, nextRow, firstRow, exactSchedule, exactBook, backToSchedule, backToCatalogue] = await Promise.all([
    categories.length > pageCategories.length ? link({ kind:'categories', after:pageCategories.at(-1)!.id }) : null,
    view?.kind === 'catalog' && facilities.length > pageFacilities.length ? link({...view, after:pageFacilities.at(-1)!.id}) : null,
    view?.kind === 'catalog' && view.after ? link({...view, after:undefined}) : null,
    view?.kind === 'schedule' && rows.length > pageRows.length ? link({...view, after:pageRows.at(-1)!.id}) : null,
    view?.kind === 'schedule' && view.after ? link({...view, after:undefined}) : null,
    view?.kind === 'detail' && caps.canReadReservations
      ? link({kind:'schedule-form', exact:{category:view.category, facility:view.facility}}) : null,
    view?.kind === 'detail' && caps.canBook && detail?.state === 'AVAILABLE'
      ? link({kind:'reservation-form', action:'book', exact:{category:view.category, facility:view.facility}}) : null,
    view?.kind === 'cancel-row' ? link({kind:'schedule', category:view.category, facility:view.facility, from:view.from, to:view.to, after:view.after}) : null,
    // The detail read already rechecked catalogue authority and the exact room.
    detail && view?.kind === 'detail' && view.catalogueReturn
      ? link({kind:'catalog', category:view.category, ...view.catalogueReturn}) : null,
  ]);

  const ownMaintenance = detail && maintenanceCaps?.canReport
    ? myMaintenanceUrl(school.id, await sealMyMaintenance(key(), token, school.id,
      {kind:'target',category:detail.categoryId,facility:detail.id})) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="School facilities">
    <RevalidatePrivatePage />
    <div className={styles.facilities}>
      <p className="lead">Browse or manage facilities and make exact reservations within your permissions. No invitation, notification, or external calendar event is sent.</p>
      <nav className={styles.actions} aria-label="Facility options">
        {view && <a href={root}>Facilities home</a>}
        {catalogue && <a className="button secondary" href={catalogue}>Browse facility categories</a>}
        {manage && <a className="button secondary" href={manage}>Manage facility catalogue</a>}
        {schedule && <a className="button secondary" href={schedule}>View a schedule</a>}
        {book && <a className="button secondary" href={book}>Book a known facility</a>}
        {cancel && <a className="button secondary" href={cancel}>Cancel a known reservation</a>}
      </nav>
      {!view && caps.canBook && <OwnCancellationCheck key={school.id} school={school.id} />}
      {view?.kind === 'categories' && <section className="panel" aria-labelledby="facility-categories">
        <h2 id="facility-categories">Facility categories</h2>
        {categoryLinks.length ? <ul className="academic-list">{categoryLinks.map(({ label, code, href, enabled }) =>
          <li key={href}><div><a href={href}>{label} ({code})</a><p>{enabled ? 'Registration enabled' : 'Registration disabled'}</p></div></li>)}</ul> :
          <p>No categories are listed on this page.</p>}
        {(view.after || nextCategory) && <nav className="pagination" aria-label="Facility category pages">
          {view.after && catalogue && <a href={catalogue}>First page</a>}{nextCategory && <a href={nextCategory}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind === 'catalog' && category && <section className="panel" aria-labelledby="category-catalogue">
        <h2 id="category-catalogue">Facilities in this category</h2>
        <dl><dt>Category</dt><dd>{category.label} ({category.code})</dd><dt>Category reference</dt><dd><code>{category.id}</code></dd>
          <dt>Revision</dt><dd>{category.revision}</dd><dt>Registration</dt><dd>{category.enabled ? 'Enabled' : 'Disabled'}</dd></dl>
        {facilityLinks.length ? <ul className="academic-list">{facilityLinks.map(({ label, code, state, href }) =>
          <li key={href}><div><a href={href}>{label} ({code})</a><p>{facilityStateText[state]}</p></div></li>)}</ul> :
          <p>No facilities are listed on this page.</p>}
        {(firstFacility || nextFacility) && <nav className="pagination" aria-label="Facility catalogue pages">
          {firstFacility && <a href={firstFacility}>First page</a>}{nextFacility && <a href={nextFacility}>Next page</a>}
        </nav>}
      </section>}
      {detail && <section className="panel" aria-labelledby="facility-detail">
        <h2 id="facility-detail">Facility details</h2>
        {backToCatalogue && <p><a className="text-link" href={backToCatalogue}>Back to facility catalogue</a></p>}
        <dl><dt>Facility</dt><dd>{detail.label} ({detail.code})</dd><dt>Capacity</dt><dd>{detail.capacity}</dd>
          <dt>State</dt><dd>{facilityStateText[detail.state]}</dd><dt>Revision</dt><dd>{detail.revision}</dd>
          <dt>Category reference</dt><dd><code>{detail.categoryId}</code></dd><dt>Facility reference</dt><dd><code>{detail.id}</code></dd></dl>
        <p className={styles.actions}>
          {staffMaintenanceHref && <a className="button secondary" href={staffMaintenanceHref}>Maintenance triage queue</a>}
          {ownMaintenance && <a className="button secondary" href={ownMaintenance}>My maintenance requests for this facility</a>}
          {exactSchedule && <a className="button secondary" href={exactSchedule}>Choose dates for this facility</a>}
          {exactBook && <a className="button secondary" href={exactBook}>Book this facility</a>}
        </p>
        {selection && caps.canReadCatalogue && school.permissions.includes('facilities.catalog.read') &&
          <ProposedStartTime key={selection + ':' + detail.revision + ':' + caps.timezone} school={school.id}
            selection={selection} shownRevision={detail.revision} shownZone={caps.timezone} schoolToday={caps.schoolToday} />}
      </section>}
      {view?.kind === 'manage' && <section className="panel" aria-labelledby="manage-facilities"><h2 id="manage-facilities">Manage facility catalogue</h2>
        <CatalogueControls key={selection} school={school.id} />
      </section>}
      {view?.kind === 'schedule-form' && <section className="panel" aria-labelledby="facility-schedule-input"><h2 id="facility-schedule-input">Choose a facility schedule</h2>
        <ScheduleControls key={selection} school={school.id} caps={caps} exact={view.exact} />
      </section>}
      {view?.kind === 'reservation-form' && <section className="panel" aria-labelledby="facility-reservation-input">
        <h2 id="facility-reservation-input">{view.action === 'book' ? 'Prepare a reservation' : 'Prepare a cancellation'}</h2>
        {view.action === 'book' ? <BookingControls key={selection} school={school.id} caps={caps} exact={view.exact} />
          : <CancellationControls key={selection} school={school.id} exact={view.exact} />}
      </section>}
      {view?.kind === 'reservation-form' && view.action === 'book' && selection && caps.canBook &&
        <OwnUpcomingReservations key={selection} school={school.id} selection={selection}
          exact={view.exact} schoolToday={caps.schoolToday} timezone={caps.timezone} />}
      {view?.kind === 'schedule' && <section className="panel" aria-labelledby="schedule-list">
        <h2 id="schedule-list">Private facility schedule</h2>
        <p>Requested school-local dates: {view.from} to {view.to}. Each row keeps its original booked timezone and offsets.</p>
        {!inScope ? <p>This date range no longer fits the school’s schedule window. Choose new dates.</p> :
          scheduleRows.length ? <ol className={styles.schedule}>{scheduleRows.map((item) =>
            <li key={item.id}><strong>{item.state === 'BOOKED' ? 'Booked' : 'Cancelled'}</strong><BookingTimes item={item} />
              <a href={item.status}>View reservation status</a>
              {item.canCancel && <a href={item.canCancel}>Review cancellation</a>}</li>)}</ol> :
            <p>No reservations appear on this page.</p>}
        {(firstRow || nextRow) && <nav className="pagination" aria-label="Facility schedule pages">
          {firstRow && <a href={firstRow}>First page</a>}{nextRow && <a href={nextRow}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind === 'cancel-row' && rowToCancel && selection && <section className="panel" aria-labelledby="cancel-exact-row">
        <h2 id="cancel-exact-row">Review an upcoming reservation</h2>
        <BookingTimes item={rowToCancel} />
        {backToSchedule && <a href={backToSchedule}>Back to schedule</a>}
        <CancellationControls key={selection} school={school.id} exact={{ category:view.category, facility:view.facility }}
          reservation={rowToCancel.id} row={selection} />
      </section>}
    </div>
  </HomeworkFrame>;
}
