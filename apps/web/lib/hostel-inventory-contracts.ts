import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const HOSTEL_READ='hostel.inventory.read',HOSTEL_MANAGE='hostel.inventory.manage',HOSTEL_PAGE=25;
export const HOSTEL_GRANTS=[HOSTEL_READ,HOSTEL_MANAGE] as const;
export const hostelId=schoolIdSchema;
const code=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
const codeInput=z.string().trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/).transform(value=>value.toUpperCase());
const label=(max:number)=>z.string().trim().min(1).max(max).refine(value=>!/\p{Cc}/u.test(value));
const capacity=z.number().int().min(1).max(30);
const capacityInput=z.string().regex(/^(?:[1-9]|[12][0-9]|30)$/).transform(Number);
const revision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const expectedRevision=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const state=z.enum(['active','inactive']).transform(value=>value==='active');
const identity={id:hostelId,code,active:z.boolean(),revision};
export const hostelCapabilities=z.strictObject({canRead:z.boolean(),canManage:z.boolean()});
export const hostelBuilding=z.strictObject({...identity,label:label(120)});
export const hostelRoom=z.strictObject({...identity,buildingId:hostelId,label:label(120),floorLabel:label(40),capacity});
export const hostelBed=z.strictObject({...identity,buildingId:hostelId,roomId:hostelId});
export const hostelView=z.object({after:hostelId.optional(),includeInactive:z.literal('true').optional(),capacity:z.literal('check').optional()}).transform(value=>({...value,includeInactive:value.includeInactive==='true'}));
export const hostelPathParts=z.array(hostelId).max(3);
export const hostelKinds=['building','room','bed'] as const;
export type HostelKind=typeof hostelKinds[number];
export const hostelRecords={building:hostelBuilding,room:hostelRoom,bed:hostelBed};
export const hostelCreate={
  building:z.object({code:codeInput,label:label(120)}),
  room:z.object({code:codeInput,label:label(120),floorLabel:label(40),capacity:capacityInput}),
  bed:z.object({code:codeInput}),
};
export const hostelUpdate={
  building:z.object({label:label(120),active:state,expectedRevision}),
  room:z.object({label:label(120),floorLabel:label(40),capacity:capacityInput,active:state,expectedRevision}),
  bed:z.object({active:state,expectedRevision}),
};
export type HostelBuilding=z.output<typeof hostelBuilding>;
export type HostelRoom=z.output<typeof hostelRoom>;
export type HostelBed=z.output<typeof hostelBed>;
export type HostelRecord=HostelBuilding|HostelRoom|HostelBed;
export type HostelView=z.output<typeof hostelView>;
export function hostelPermissions(permissions:readonly string[], capabilities:z.output<typeof hostelCapabilities>) {
  return {canRead:permissions.includes(HOSTEL_READ)&&capabilities.canRead,canManage:permissions.includes(HOSTEL_MANAGE)&&capabilities.canManage};
}
export function hostelInventoryPath(school:string,parts:readonly string[]=[],view?:Partial<HostelView>){
  const query=new URLSearchParams();
  if(view?.includeInactive)query.set('includeInactive','true');
  if(view?.after)query.set('after',hostelId.parse(view.after));
  return '/workspace/'+hostelId.parse(school)+'/hostel-inventory'+hostelPathParts.parse(parts).map(id=>'/'+id).join('')+(query.size?'?'+query:'');
}
export function hostelScopeMatches(row:HostelRecord,parts:readonly string[],includeInactive:boolean){
  return (includeInactive||row.active)&&
    (!('buildingId' in row)||row.buildingId===parts[0])&&
    (!('roomId' in row)||row.roomId===parts[1]);
}
