import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {
  announcementScope,matchesAnnouncementScope,newsId,STAFF_ANNOUNCEMENT_PAGE,staffAnnouncementCapabilitySchema,staffAnnouncementParams,staffAnnouncementSchema,
  type AnnouncementScope,type StaffAnnouncement,type announcementDraftInput,type announcementEditInput,type announcementPublicationInput,
} from './staff-announcement-contracts';

const base=(school:string)=>'/api/v1/schools/'+newsId.parse(school)+'/announcements';
const item=(scope:AnnouncementScope,id:string)=>base(scope.school)+'/'+newsId.parse(id);
const exactParams=(scope:AnnouncementScope)=>{
  const params=staffAnnouncementParams(scope);
  return params.size?'?'+params:'';
};
export async function staffAnnouncementCapability(token:string,school:string){
  return staffAnnouncementCapabilitySchema.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function schoolStaffAnnouncements(token:string,scope:AnnouncementScope,after?:string){
  const exact=announcementScope.parse(scope);
  const query=staffAnnouncementParams(exact,after);
  query.set('limit',String(STAFF_ANNOUNCEMENT_PAGE+1));
  const rows=z.array(staffAnnouncementSchema).max(STAFF_ANNOUNCEMENT_PAGE+1)
    .parse(await(await response(base(exact.school)+'?'+query,token)).json());
  if(rows.some((row,i)=>!matchesAnnouncementScope(exact,row)||row.id<=(i?rows[i-1].id:after??'')))
    throw new Error('Unexpected announcement scope or order');
  return rows;
}
export class IncompleteStaffAnnouncement extends Error {
  constructor() { super('Incomplete exact announcement response'); }
}
export async function exactStaffAnnouncement(token:string,scope:AnnouncementScope,id:string){
  const result=await response(item(scope,id)+exactParams(scope),token);
  // A partial or nonfinal read cannot establish an exact revision for review.
  if(result.status!==200||result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteStaffAnnouncement();
  }
  const row=staffAnnouncementSchema.parse(await result.json());
  if(row.id!==id||!matchesAnnouncementScope(scope,row))throw new Error('Unexpected announcement');
  return row;
}
async function draftReceipt(result:Response,status:200|201){
  const media=result.headers.get('Content-Type');
  // Do not present a partial, pending, or ambiguous receipt as a saved draft.
  if(result.status!==status||result.headers.has('Content-Range')||!media||media.includes(',')||
    media.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    await result.body?.cancel().catch(()=>{});
    throw new Error('Announcement draft not confirmed');
  }
  return staffAnnouncementSchema.parse(await result.json());
}
export async function createStaffAnnouncement(token:string,scope:AnnouncementScope,input:z.output<typeof announcementDraftInput>){
  const result=await response(base(scope.school),token,{...input,yearId:scope.year,classId:scope.schoolClass},'POST');
  const row=await draftReceipt(result,201);
  if(row.state!=='DRAFT'||row.revision!==0||!matchesAnnouncementScope(scope,row)||row.title!==input.title||row.body!==input.body)
    throw new Error('Announcement creation not confirmed');
  return row;
}
export async function editStaffAnnouncement(token:string,scope:AnnouncementScope,id:string,input:z.output<typeof announcementEditInput>){
  const result=await response(item(scope,id)+'/draft'+exactParams(scope),token,input,'PUT');
  const row=await draftReceipt(result,200);
  if(row.state!=='DRAFT'||row.id!==id||row.revision!==input.expectedRevision+1||!matchesAnnouncementScope(scope,row)||
    row.title!==input.title||row.body!==input.body)throw new Error('Announcement edit not confirmed');
  return row;
}
export async function changeStaffAnnouncement(token:string,scope:AnnouncementScope,before:StaffAnnouncement,input:z.output<typeof announcementPublicationInput>){
  const result=await response(item(scope,before.id)+'/publication'+exactParams(scope),token,input,'PUT');
  const mediaType=result.headers.get('Content-Type')?.split(';',1)[0].trim().toLowerCase();
  // An incomplete acknowledgment leaves the outcome unknown. The form requires an exact read, not a second write.
  if(result.status!==200||result.headers.has('Content-Range')||mediaType!=='application/json'){
    await result.body?.cancel().catch(()=>{});
    throw new Error('Announcement status not confirmed');
  }
  const row=staffAnnouncementSchema.parse(await result.json());
  // A publication transition preserves the exact reviewed text; withdrawal also preserves its original publication time.
  if(row.state!==input.state||row.id!==before.id||row.revision!==input.expectedRevision+1||!matchesAnnouncementScope(scope,row)||
    row.title!==before.title||row.body!==before.body||(input.state==='WITHDRAWN'&&row.publishedAt!==before.publishedAt))
    throw new Error('Announcement status not confirmed');
  return row;
}
