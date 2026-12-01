import {z} from 'zod';

const id=z.uuid();
export const placementTransitionScope=z.strictObject({school:id,year:id,cls:id,student:id});
export type PlacementTransitionScope=z.output<typeof placementTransitionScope>;
export const placementTransitionQuery=z.strictObject({selection:z.string().min(30).max(1800)});
export const canReadPlacementTransitionContext=(permissions:readonly string[])=>
  ['placement_lifecycle.preview','academics.manage','students.read'].every(grant=>permissions.includes(grant));
export const placementTransitionContext=z.strictObject({
  schoolToday:z.iso.date().refine(day=>day>='0001-01-01'),
  timezone:z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/),
  sourceYearContainsSchoolToday:z.boolean(),
  hasExactOutgoingPromotion:z.boolean(),
  otherPlacementYearIncludesSchoolToday:z.boolean(),
  hasLaterDatedPlacementYear:z.boolean(),
});
export function placementTransitionPath(school:string,selection:string){
  return '/workspace/'+id.parse(school)+'/academics/placement-transition-context?'+
    new URLSearchParams(placementTransitionQuery.parse({selection}));
}
