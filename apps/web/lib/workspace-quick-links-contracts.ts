import {z} from 'zod';

export const WORKSPACE_QUICK_LINKS_READ='workspace_quick_links.read';
export const WORKSPACE_QUICK_LINKS_CONFIGURE='workspace_quick_links.configure';
export const quickLinkSchool=z.uuid();
export const quickLinkCode=z.enum(['ACADEMIC_SETUP','CURRICULUM','EXAM_CALENDAR','SCHOOL_CALENDAR']);
export type QuickLinkCode=z.output<typeof quickLinkCode>;

const fixedLinks={
  ACADEMIC_SETUP:{label:'Academic setup',path:'/academics',grants:['academics.read','academics.manage']},
  CURRICULUM:{label:'Curriculum',path:'/curriculum',grants:['academics.read']},
  EXAM_CALENDAR:{label:'School exam calendar',path:'/exams',grants:['exams.read','exams.manage']},
  SCHOOL_CALENDAR:{label:'School calendar events',path:'/calendar-events',grants:['calendar.read','calendar.manage']},
} as const satisfies Record<QuickLinkCode,{label:string;path:string;grants:readonly string[]}>;

const max=Number.MAX_SAFE_INTEGER;
export const quickLinkCodes=z.array(quickLinkCode).max(4).refine((links)=>new Set(links).size===links.length,'No duplicate tool.');
export const visibleQuickLinks=z.strictObject({links:quickLinkCodes});
export const quickLinkConfiguration=z.strictObject({revision:z.number().int().min(0).max(max),links:quickLinkCodes})
  .refine(({revision,links})=>revision!==0||links.length===0);
export const quickLinkInput=z.strictObject({expectedRevision:z.number().int().min(0).max(max-1),links:quickLinkCodes});
export const quickLinkReview=quickLinkInput.pick({expectedRevision:true}).extend({school:quickLinkSchool});
export type QuickLinkConfiguration=z.output<typeof quickLinkConfiguration>;
export type QuickLinkInput=z.output<typeof quickLinkInput>;
export type QuickLinkReview=z.output<typeof quickLinkReview>;

export function quickLinkLabel(code:QuickLinkCode){
  return fixedLinks[quickLinkCode.parse(code)].label;
}
export function quickLinkConfigPath(school:string){
  return '/workspace/'+quickLinkSchool.parse(school)+'/workspace-quick-links';
}
export function effectiveQuickLinkHrefs(school:string,links:readonly QuickLinkCode[],permissions:readonly string[]){
  const root='/workspace/'+quickLinkSchool.parse(school);
  if(!permissions.includes(WORKSPACE_QUICK_LINKS_READ))return [];
  return quickLinkCodes.parse(links).flatMap((code)=>{
    const link=fixedLinks[code];
    return link.grants.some((grant)=>permissions.includes(grant))?[{code,label:link.label,href:root+link.path}]:[];
  });
}
export function sameQuickLinkOrder(left:readonly QuickLinkCode[],right:readonly QuickLinkCode[]){
  return left.length===right.length&&left.every((code,i)=>code===right[i]);
}
export function matchesQuickLinkSave(before:QuickLinkConfiguration,input:QuickLinkInput,after:QuickLinkConfiguration){
  return before.revision===input.expectedRevision&&sameQuickLinkOrder(input.links,after.links)&&
    after.revision===before.revision+(sameQuickLinkOrder(before.links,input.links)?0:1);
}
