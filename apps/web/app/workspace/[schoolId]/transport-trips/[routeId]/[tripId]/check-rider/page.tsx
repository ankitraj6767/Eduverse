import type { Metadata } from 'next';
import { notFound, redirect } from 'next/navigation';
import { academicView } from '../../../../../../../lib/academic-view';
import { ApiError } from '../../../../../../../lib/api';
import { key } from '../../../../../../../lib/auth';
import { currentStaffRiderObservation, openStaffRiderObservation, staffRiderObservationSession } from '../../../../../../../lib/transport-rider-readback';
import { UnverifiedServiceDay } from '../../../../../../../lib/transport-service-day-policy';
import { transportId } from '../../../../../../../lib/transport-staff-contracts';
import { staffExactTrip } from '../../../../../../../lib/transport-trip-api';
import { staffTripPath, tripDirectionLabel, tripMarkLabel } from '../../../../../../../lib/transport-trip-contracts';
import { HomeworkFrame } from '../../../../homework/frame';
import { exactTripRouteAccess } from '../../../access';

export const metadata: Metadata = { title: 'Check one recorded rider mark', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

export default async function CheckRider({ params, searchParams }: {
  params: Promise<{ schoolId: string; routeId: string; tripId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ids = await params;
  const schoolId = transportId.safeParse(ids.schoolId);
  const routeId = transportId.safeParse(ids.routeId);
  const tripId = transportId.safeParse(ids.tripId);
  const query = await searchParams;
  if (!schoolId.success || !routeId.success || !tripId.success ||
      Object.keys(query).some((name) => name !== 'selection') ||
      typeof query.selection !== 'string') notFound();
  const session = await staffRiderObservationSession();
  if (!session) redirect('/workspace');
  const choice = await openStaffRiderObservation(key(), session.binding, query.selection, {
    school: schoolId.data, route: routeId.data, trip: tripId.data,
  });
  if (!choice) notFound();
  const scope = { school: choice.school, route: choice.route, routeAfter: choice.context.routeAfter };
  const access = await exactTripRouteAccess(scope);
  if (access.token !== session.token) notFound();
  const back = staffTripPath(choice.school, choice.route, choice.trip, choice.context);
  let rider: Awaited<ReturnType<typeof currentStaffRiderObservation>> = null;
  try {
    const trip = await academicView(staffExactTrip(access.token, scope, choice.trip, true));
    if (trip.state === 'READY' || trip.serviceOn !== choice.day ||
        trip.direction !== choice.direction || trip.revision < choice.tripRevision) notFound();
    rider = await academicView(currentStaffRiderObservation(access.token, choice));
  } catch (cause) {
    if (!(cause instanceof UnverifiedServiceDay ||
          (cause instanceof ApiError && (cause.status === 429 || cause.status >= 500)) ||
          (cause instanceof DOMException && cause.name === 'TimeoutError'))) throw cause;
  }
  return <HomeworkFrame schoolId={access.school.id} schoolName={access.school.displayName}
    title="Check one recorded rider mark" caption="Private staff transport record">
    <p><a href={back}>Back to this frozen rider page</a></p>
    <section className="panel" aria-labelledby="one-recorded-rider">
      <h2 id="one-recorded-rider">Current recorded rider mark</h2>
      <p>{access.route.label} · <time dateTime={choice.day}>{choice.day}</time> · {tripDirectionLabel[choice.direction]}</p>
      {rider ? <>
        <p>{rider.studentName} · <strong>{tripMarkLabel[rider.mark]}</strong></p>
        <p>This is what the register shows for this trip. It does not confirm a previous save, boarding, arrival or location.</p>
      </> : <p role="status">The exact recorded rider mark could not be verified. No mark is shown.</p>}
    </section>
  </HomeworkFrame>;
}
