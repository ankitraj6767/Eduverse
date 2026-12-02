import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {transportId,transportReadSearch,transportStaffPath,type TransportReadScope} from './transport-staff-contracts';
import {exactTrip,TRANSPORT_TRIP_ASSIGNED,TRANSPORT_TRIP_MANAGE,type TripScope} from './transport-trip-contracts';
import {permitsRouteDayHandoff,readServiceDayBody,serviceDayRecords} from './transport-service-day-policy';

export function mayOpenRouteServiceDay(permissions:readonly string[],scope:TransportReadScope) {
  return permitsRouteDayHandoff(scope,permissions.includes(TRANSPORT_TRIP_ASSIGNED),permissions.includes(TRANSPORT_TRIP_MANAGE));
}

export function routeServiceDayPath(school:string,route:string,scope:TransportReadScope) {
  return transportStaffPath(school,route)+'/service-day'+transportReadSearch(scope);
}

export async function readRouteServiceDay(token:string,scope:TripScope,day:string){
  const school=transportId.parse(scope.school),route=transportId.parse(scope.route);
  const localDay=exactTrip.shape.serviceOn.parse(day);
  // Native trip reads use the existing unique exact route/date/direction
  // key. Request three so an inconsistent third row cannot be truncated away.
  const qs=new URLSearchParams({from:localDay,to:localDay,limit:'3'});
  const res=await response('/api/v1/schools/'+school+'/transport/routes/'+route+'/trips?'+qs,token);
  return readServiceDayBody(res,(raw)=>serviceDayRecords(z.array(exactTrip).max(2).parse(raw),localDay));
}
