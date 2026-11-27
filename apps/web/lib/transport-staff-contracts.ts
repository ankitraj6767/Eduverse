import {z} from 'zod';

export const TRANSPORT_ROUTE_READ='transport.routes.read';
export const TRANSPORT_ROUTE_MANAGE='transport.routes.manage';
export const TRANSPORT_ROUTE_ASSIGNED='transport.routes.assigned';
export const TRANSPORT_ROUTE_READ_GRANTS=[TRANSPORT_ROUTE_MANAGE,TRANSPORT_ROUTE_READ,TRANSPORT_ROUTE_ASSIGNED] as const;
export type TransportStaffMode='manage'|'read'|'assigned';
export type TransportReadScope='ordinary'|'assigned';

export function staffTransportMode(grants:readonly string[],assignedOnly=false):TransportStaffMode|null {
  if(assignedOnly)return grants.includes(TRANSPORT_ROUTE_ASSIGNED)?'assigned':null;
  if(grants.includes(TRANSPORT_ROUTE_MANAGE))return 'manage';
  if(grants.includes(TRANSPORT_ROUTE_READ))return 'read';
  return grants.includes(TRANSPORT_ROUTE_ASSIGNED)?'assigned':null;
}
export const TRANSPORT_PAGE=24;
export const TRANSPORT_STOP_LIMIT=80;
export const transportId=z.uuid().transform((value)=>value.toLowerCase());
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const label=z.string().trim().min(1).max(120).regex(/^[^\p{Cc}]+$/u);
const canonicalCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,29}$/);
const state=z.enum(['DRAFT','PUBLISHED','ARCHIVED']);
const clock=z.string().regex(/^(?:[01]\d|2[0-3]):[0-5]\d$/);
const timePair={pickup:clock.nullable(),dropOff:clock.nullable()};
const needsTime=({pickup,dropOff}:{pickup:string|null;dropOff:string|null})=>!!pickup||!!dropOff;
export const transportCapability=z.object({canRead:z.boolean(),canManage:z.boolean(),
  timezone:z.string().min(1).max(80).regex(/^[A-Za-z0-9_+.\/:-]+$/),
}).refine((value)=>!value.canManage||value.canRead);
export const transportRoute=z.object({id:transportId,code:canonicalCode,label,state,revision});
export const transportStop=z.object({id:transportId,position:z.number().int().min(1).max(TRANSPORT_STOP_LIMIT),label,...timePair}).refine(needsTime);
export const transportDetail=z.object({route:transportRoute,stops:z.array(transportStop).max(TRANSPORT_STOP_LIMIT)})
  .refine(({stops})=>stops.every((stop,index)=>stop.position===index+1)&&new Set(stops.map(({id})=>id)).size===stops.length);
const assignedOnlyMarker=z.literal('true').optional();
export const transportQuery=z.strictObject({after:transportId.optional(),assignedOnly:assignedOnlyMarker});
export const transportDetailQuery=z.object({assignedOnly:assignedOnlyMarker});
export function transportReadSearch(scope:TransportReadScope,parameters:Record<string,string>={}) {
  const query=new URLSearchParams(parameters);
  // The verified scope is authoritative, not a caller-supplied query value.
  query.delete('assignedOnly');
  if(scope==='assigned')query.set('assignedOnly','true');
  return query.size?'?'+query.toString():'';
}
export function transportCapabilityMatchesScope(value:z.output<typeof transportCapability>,scope:TransportReadScope) {
  return value.canRead&&(scope!=='assigned'||!value.canManage);
}
export function transportRoutesMatchScope(rows:readonly TransportRoute[],scope:TransportReadScope) {
  return scope!=='assigned'||rows.every(({state})=>state==='PUBLISHED');
}
export const createTransportRouteInput=z.strictObject({code:z.string().trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,29}$/)
  .transform((value)=>value.toUpperCase()).pipe(canonicalCode),label});
export const renameTransportInput=z.strictObject({label,expectedRevision});
export const saveTransportInput=z.strictObject({label,...timePair,expectedRevision}).refine(needsTime);
export const transportPublicationInput=z.strictObject({state:z.enum(['PUBLISHED','ARCHIVED']),expectedRevision});

export type TransportRoute=z.output<typeof transportRoute>;
export type TransportStop=z.output<typeof transportStop>;
export type TransportDetail=z.output<typeof transportDetail>;
export function nextTransportState({route,stops}:TransportDetail){
  return route.state==='DRAFT'&&stops.length?'PUBLISHED':route.state==='PUBLISHED'?'ARCHIVED':null;
}
export function transportStaffPath(school:string,route?:string){
  return '/workspace/'+school+'/transport-routes'+(route?'/'+route:'');
}
export function transportStaffReadPath(school:string,scope:TransportReadScope,route?:string,after?:string) {
  return transportStaffPath(school,route)+transportReadSearch(scope,after?{after}:{});
}
