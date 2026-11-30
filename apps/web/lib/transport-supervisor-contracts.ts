import {z} from 'zod';
import {transportId,transportStaffPath,type TransportReadScope} from './transport-staff-contracts.ts';

export const TRANSPORT_SUPERVISORS_MANAGE='transport.supervisors.manage';
export const TRANSPORT_SUPERVISOR_PAGE=24;

export function canOpenTransportSupervisorGrants(permissions:readonly string[],scope?:TransportReadScope) {
  return scope!=='assigned'&&permissions.includes(TRANSPORT_SUPERVISORS_MANAGE);
}

const transportSupervisorLocator=z.string().min(1).max(4096).regex(/^[A-Za-z0-9_.-]+$/);
export const transportSupervisorQuery=z.strictObject({after:transportId.optional(),review:transportSupervisorLocator.optional()});
export const transportSupervisorSubject=z.string().min(1).max(255).regex(/^[^\p{Cc}]+$/u);
const activeGrant=z.strictObject({
  id:transportId,
  subject:transportSupervisorSubject,
  active:z.literal(true),
});
const activeGrants=z.array(activeGrant).max(TRANSPORT_SUPERVISOR_PAGE+1);
export function verifyActiveTransportGrants(raw:unknown,after?:string) {
  const grants=activeGrants.parse(raw);
  if(grants.some((grant,index)=>grant.id<=(index?grants[index-1].id:after??'')))
    throw new Error('Unexpected transport supervisor grant order');
  const shown=grants.slice(0,TRANSPORT_SUPERVISOR_PAGE);
  const next=grants.length>TRANSPORT_SUPERVISOR_PAGE?shown.at(-1)?.id:undefined;
  return {shown,next};
}

export const revokedTransportSupervisorGrant=activeGrant.extend({active:z.literal(false)});

export function transportSupervisorPath(school:string,route:string,after?:string,review?:string) {
  const path=transportStaffPath(transportId.parse(school),transportId.parse(route))+'/supervisors';
  const query=new URLSearchParams();
  if(after)query.set('after',transportId.parse(after));
  if(review)query.set('review',transportSupervisorLocator.parse(review));
  return query.size?path+'?'+query:path;
}
