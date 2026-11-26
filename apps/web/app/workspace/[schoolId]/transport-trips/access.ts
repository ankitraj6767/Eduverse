import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {staffOperableTripRoutes,staffTripCapability} from '../../../../lib/transport-trip-api';
import {TRANSPORT_TRIP_GRANTS,TRANSPORT_TRIP_MANAGE,TRIP_PAGE,type TripScope} from '../../../../lib/transport-trip-contracts';
export async function staffTripAccess(school:string,plan=false){
  const access=await signedSchool(school);
  const hasManage=access.school.permissions.includes(TRANSPORT_TRIP_MANAGE);
  if(!TRANSPORT_TRIP_GRANTS.some((key)=>access.school.permissions.includes(key))||(plan&&!hasManage))notFound();
  const caps=await academicView(staffTripCapability(access.token,access.school.id));
  if(!caps.canRead||(plan&&!caps.canPlan))notFound();
  return {...access,canPlan:hasManage&&caps.canPlan,schoolToday:caps.schoolToday,timezone:caps.timezone};
}
export async function exactTripRouteAccess(scope:TripScope,plan=false){
  const access=await staffTripAccess(scope.school,plan);
  const routes=await academicView(staffOperableTripRoutes(access.token,access.school.id,scope.routeAfter));
  const route=routes.slice(0,TRIP_PAGE).find((item)=>item.id===scope.route);
  if(!route)notFound();
  return {...access,route};
}
