import {z} from 'zod';
import {schoolHomepageBlocks,type SchoolHomepageBlock} from './school-homepage-contracts.ts';

export const HOMEPAGE_DRAFT='website.homepage.draft';
export const HOMEPAGE_PUBLISH='website.homepage.publish';
export const HOMEPAGE_CMS_GRANTS=[HOMEPAGE_DRAFT,HOMEPAGE_PUBLISH];
export const homepageId=z.uuid().transform(value=>value.toLowerCase());
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
export const homepageCmsDiscovery=z.object({enabled:z.literal(true)});
export const homepageSnapshot=z.object({id:homepageId,blocks:schoolHomepageBlocks});
export const homepageCmsWorkspace=z.object({
  revision,draft:homepageSnapshot.nullable(),published:homepageSnapshot.nullable(),
  canDraft:z.boolean(),canPublish:z.boolean(),canWithdraw:z.boolean(),
}).refine(row=>{
  if(row.revision===0)return row.draft===null&&row.published===null&&!row.canPublish&&!row.canWithdraw;
  if(!row.draft)return false;
  if(row.published?.blocks.length===0||row.canWithdraw&&!row.published)return false;
  if(row.published?.id===row.draft.id&&!sameHomepageBlocks(row.published.blocks,row.draft.blocks))return false;
  return !row.canPublish||(row.draft.blocks.length>0&&row.draft.id!==row.published?.id);
});
export const homepageDraftUpdate=z.object({blocks:schoolHomepageBlocks,expectedRevision});
export const homepagePublicationUpdate=z.object({snapshotId:homepageId,expectedRevision});
export const homepageCmsReceipt=z.object({revision,snapshotId:homepageId.nullable()});
export const homepageCmsChange=z.enum(['publish','withdraw']);
export type HomepageCmsWorkspace=z.output<typeof homepageCmsWorkspace>;
export type HomepageSnapshot=z.output<typeof homepageSnapshot>;
export type HomepageDraftUpdate=z.output<typeof homepageDraftUpdate>;
export type HomepagePublicationUpdate=z.output<typeof homepagePublicationUpdate>;
export type HomepageCmsReceipt=z.output<typeof homepageCmsReceipt>;
export type HomepageCmsChange=z.output<typeof homepageCmsChange>;

export const HOMEPAGE_BLOCK_LABELS={ABOUT:'About',ADMISSIONS:'Admissions',FAQ:'Frequently asked questions'};
export function sameHomepageBlocks(a:SchoolHomepageBlock[],b:SchoolHomepageBlock[]){
  return a.length===b.length&&a.every((block,i)=>{
    const prior=b[i];
    if(block.kind!==prior.kind||block.heading!==prior.heading)return false;
    if(block.kind==='FAQ'&&prior.kind==='FAQ')return block.entries.length===prior.entries.length&&
      block.entries.every((entry,j)=>entry.question===prior.entries[j].question&&entry.answer===prior.entries[j].answer);
    return block.kind!=='FAQ'&&prior.kind!=='FAQ'&&block.body===prior.body;
  });
}
export function canHomepageManage(permissions:string[]){
  return HOMEPAGE_CMS_GRANTS.some(grant=>permissions.includes(grant));
}
export function homepageCmsGrants(permissions:string[],workspace:HomepageCmsWorkspace){
  return {canDraft:workspace.canDraft&&permissions.includes(HOMEPAGE_DRAFT),
    canPublish:workspace.canPublish&&permissions.includes(HOMEPAGE_PUBLISH),
    canWithdraw:workspace.canWithdraw&&permissions.includes(HOMEPAGE_PUBLISH)};
}
export function homepageCmsPath(school:string){
  return '/workspace/'+homepageId.parse(school)+'/homepage-content';
}
