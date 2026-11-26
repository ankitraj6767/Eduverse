'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {changeStaffAnnouncement,createStaffAnnouncement,editStaffAnnouncement,exactStaffAnnouncement} from '../../../../lib/staff-announcement-api';
import {announcementDraftInput,announcementEditInput,announcementPublicationInput,announcementScope,nextAnnouncementState,
  newsId,staffAnnouncementPath,type AnnouncementScope} from '../../../../lib/staff-announcement-contracts';
import {exactAnnouncementAccess} from './access';

export type AnnouncementSave={kind:'idle'|'error'|'stale'|'success';message?:string;id?:string};
const stale:AnnouncementSave={kind:'stale',message:'This announcement changed or is no longer editable. Copy any unsaved text before reloading.'};
const denied:AnnouncementSave={kind:'error',message:'This action is not allowed for the selected announcement audience.'};
const origin=async()=> (await headers()).get('origin')===appOrigin();
function fault(error:unknown):AnnouncementSave{
  if(error instanceof ApiError){
    if(error.status===401)return {kind:'error',message:'Sign in again before continuing.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===409)return stale;
    if(error.status===400)return {kind:'error',message:'Check the title, plain text and exact audience before trying again.'};
  }
  return {kind:'stale',message:'The change could not be confirmed. Reload the exact announcement before trying again.'};
}
function refresh(scope:AnnouncementScope,id?:string){
  revalidatePath(staffAnnouncementPath(scope.school));
  if(id)revalidatePath(staffAnnouncementPath(scope.school,id));
}
export async function makeAnnouncementDraft(rawScope:unknown,form:FormData):Promise<AnnouncementSave>{
  if(!await origin())return denied;
  const scope=announcementScope.safeParse(rawScope);
  const input=announcementDraftInput.safeParse({title:form.get('title'),body:form.get('body')});
  if(!scope.success||!input.success)return {kind:'error',message:'Enter a title and a plain-text announcement.'};
  const access=await exactAnnouncementAccess(scope.data,true);
  try{
    const saved=await createStaffAnnouncement(access.token,scope.data,input.data);
    refresh(scope.data);
    return {kind:'success',id:saved.id,message:'Private draft saved. This is not published and no message was sent.'};
  }catch(error){return fault(error);}
}
export async function reviseAnnouncementDraft(rawScope:unknown,rawId:string,form:FormData):Promise<AnnouncementSave>{
  if(!await origin())return denied;
  const scope=announcementScope.safeParse(rawScope), id=newsId.safeParse(rawId);
  const input=announcementEditInput.safeParse({title:form.get('title'),body:form.get('body'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return {kind:'error',message:'Enter a title and plain text in the allowed limits.'};
  const access=await exactAnnouncementAccess(scope.data,true);
  try{
    const current=await exactStaffAnnouncement(access.token,scope.data,id.data);
    if(current.state!=='DRAFT'||current.revision!==input.data.expectedRevision)return stale;
    if(current.title===input.data.title&&current.body===input.data.body)return {kind:'error',message:'There are no changes to save.'};
    await editStaffAnnouncement(access.token,scope.data,id.data,input.data);
    refresh(scope.data,id.data);
    return {kind:'success',message:'Draft text updated. The audience did not change.'};
  }catch(error){return fault(error);}
}
export async function reviewAnnouncementPublication(rawScope:unknown,rawId:string,form:FormData):Promise<AnnouncementSave>{
  if(!await origin()||form.get('confirm')!=='yes')return {kind:'error',message:'Review and confirm this exact announcement and audience.'};
  const scope=announcementScope.safeParse(rawScope), id=newsId.safeParse(rawId);
  const input=announcementPublicationInput.safeParse({state:form.get('state'),expectedRevision:form.get('expectedRevision')});
  if(!scope.success||!id.success||!input.success)return denied;
  const access=await exactAnnouncementAccess(scope.data,true);
  try{
    const current=await exactStaffAnnouncement(access.token,scope.data,id.data);
    if(current.revision!==input.data.expectedRevision||nextAnnouncementState(current.state)!==input.data.state)return stale;
    await changeStaffAnnouncement(access.token,scope.data,id.data,input.data);
    refresh(scope.data,id.data);
    return {kind:'success',message:input.data.state==='PUBLISHED'?'Published in Eduverse only. No notification was sent.':'Announcement withdrawn permanently from the in-app audience.'};
  }catch(error){return fault(error);}
}
