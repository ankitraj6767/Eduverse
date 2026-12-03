import {z} from 'zod';

export const ANNOUNCEMENTS_READ='announcements.read';
export const ANNOUNCEMENTS_MANAGE='announcements.manage';
export const STAFF_ANNOUNCEMENT_PAGE=24;
export const newsId=z.uuid().transform((v)=>v.toLowerCase());
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
const title=z.string().trim().min(1).max(160).regex(/^[^\p{Cc}]+$/u);
const body=z.string().trim().min(1).max(8000).refine((v)=>!/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]/u.test(v));
export const staffAnnouncementCapabilitySchema=z.object({canRead:z.boolean(),canManage:z.boolean(),schoolWideManage:z.boolean()})
  .refine((v)=>(!v.canManage||v.canRead)&&(!v.schoolWideManage||v.canManage));
export const announcementScope=z.union([
  z.strictObject({school:newsId,year:z.null(),schoolClass:z.null()}),
  z.strictObject({school:newsId,year:newsId,schoolClass:newsId}),
]);
const fields=z.object({id:newsId,yearId:newsId.nullable(),classId:newsId.nullable(),title,body,revision})
  .refine(({yearId,classId})=>(yearId===null)===(classId===null));
export const staffAnnouncementSchema=z.intersection(fields,z.discriminatedUnion('state',[
  z.object({state:z.literal('DRAFT'),publishedAt:z.null()}),
  z.object({state:z.enum(['PUBLISHED','WITHDRAWN']),publishedAt:z.iso.datetime({offset:true})}),
]));
export const staffAnnouncementQuery=z.strictObject({year:newsId.optional(),schoolClass:newsId.optional(),after:newsId.optional()})
  .refine(({year,schoolClass,after})=>(!schoolClass||!!year)&&(!after||!year||!!schoolClass));
const editDraft=z.literal('draft').optional();
export const exactAnnouncementQuery=z.union([
  z.strictObject({listAfter:newsId.optional(),edit:editDraft}),
  z.strictObject({year:newsId,schoolClass:newsId,listAfter:newsId.optional(),edit:editDraft}),
]);
export const announcementDraftInput=z.strictObject({title,body});
export const announcementEditInput=z.strictObject({title,body,expectedRevision});
export const announcementPublicationInput=z.strictObject({state:z.enum(['PUBLISHED','WITHDRAWN']),expectedRevision});
export type AnnouncementScope=z.output<typeof announcementScope>;
export type StaffAnnouncement=z.output<typeof staffAnnouncementSchema>;

export function nextAnnouncementState(state:StaffAnnouncement['state']){
  return state==='DRAFT'?'PUBLISHED':state==='PUBLISHED'?'WITHDRAWN':null;
}
export function matchesAnnouncementScope(scope:AnnouncementScope,row:Pick<StaffAnnouncement,'yearId'|'classId'>){
  return row.yearId===scope.year&&row.classId===scope.schoolClass;
}
export function staffAnnouncementParams(scope:AnnouncementScope,after?:string){
  return new URLSearchParams({...(scope.year?{year:scope.year}:{}),...(scope.schoolClass?{schoolClass:scope.schoolClass}:{}),...(after?{after}:{})});
}
export function staffAnnouncementPath(school:string,id?:string){
  return '/workspace/'+school+'/announcements'+(id?'/'+id:'');
}
export function scopedAnnouncementPath(scope:AnnouncementScope,id?:string,after?:string){
  const params=staffAnnouncementParams(scope,id?undefined:after);
  // The detail route only carries the list cursor for returning, never for reading the notice.
  if(id&&after)params.set('listAfter',after);
  return staffAnnouncementPath(scope.school,id)+(params.size?'?'+params:'');
}

export function announcementDraftEditPath(scope:AnnouncementScope,id:string,after?:string){
  const saved=scopedAnnouncementPath(scope,id,after);
  return saved+(saved.includes('?')?'&':'?')+'edit=draft';
}
