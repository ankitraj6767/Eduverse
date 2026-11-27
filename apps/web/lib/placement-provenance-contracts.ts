import {z} from 'zod';

export const PLACEMENT_PROVENANCE_GRANT='placement_provenance.read';
const required=[PLACEMENT_PROVENANCE_GRANT,'academics.manage','students.read'] as const;
export function canReadPlacementProvenance(permissions:readonly string[]) {
  return required.every((grant)=>permissions.includes(grant));
}
const id=z.uuid();
const day=z.iso.date().refine((value)=>value>='1900-01-01'&&value<='9999-12-31');
const timezone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/);
// Keep the authoritative wire value, including its UTC offset and fractional precision.
const recordedInstant=z.iso.datetime({offset:true});
export const placementProvenanceScope=z.strictObject({school:id,year:id,cls:id,student:id});
export const placementProvenanceQuery=z.strictObject({selection:z.string().min(30).max(1800)});
export const placementProvenance=z.strictObject({
  schoolToday:day,timezone,academicYearStartsOn:day,academicYearEndsOn:day,
  placementRecordedAt:recordedInstant,outgoingPromotionRecordedAt:recordedInstant.nullable(),
}).refine(({academicYearStartsOn,academicYearEndsOn})=>academicYearStartsOn<=academicYearEndsOn);
export type PlacementProvenanceScope=z.output<typeof placementProvenanceScope>;

export function placementProvenancePath(school:string,selection:string) {
  return '/workspace/'+id.parse(school)+'/academics/placement-provenance?'+new URLSearchParams({selection});
}
export function recordedInstantLabel(value:string) {
  return recordedInstant.parse(value).replace('T',' ');
}
