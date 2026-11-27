'use server';

import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {changeTransportPublication,createTransportDraft,renameTransportDraft,saveTransportStop,staffTransportDetail} from '../../../../lib/transport-staff-api';
import {createTransportRouteInput,nextTransportState,renameTransportInput,saveTransportInput,transportId,
  transportPublicationInput,transportStaffPath,TRANSPORT_STOP_LIMIT} from '../../../../lib/transport-staff-contracts';
import {transportStaffAccess} from './access';

export type RouteSave={kind:'idle'|'success'|'error'|'stale';message?:string;id?:string};
const denied:RouteSave={kind:'error',message:'This change is not permitted for the selected transport route.'};
const stale:RouteSave={kind:'stale',message:'This route changed or is no longer editable. Copy any unsaved fields before reloading.'};
const originAllowed=async()=> (await headers()).get('origin')===appOrigin();
function errorResult(error:unknown,onConflict:RouteSave=stale):RouteSave {
  if(error instanceof ApiError) {
    if(error.status===401)return {kind:'error',message:'Sign in again before making changes.'};
    if(error.status===403||error.status===404)return denied;
    if(error.status===400)return {kind:'error',message:'Check the route label, code, or school-local times and try again.'};
    if(error.status===409)return onConflict;
  }
  return {kind:'stale',message:'The change could not be confirmed. Review the current route before trying again.'};
}
function refresh(school:string,route?:string){
  revalidatePath(transportStaffPath(school));
  if(route)revalidatePath(transportStaffPath(school,route));
}
export async function createRoute(rawSchool:string,form:FormData):Promise<RouteSave>{
  if(!await originAllowed())return denied;
  const input=createTransportRouteInput.safeParse({code:form.get('code'),label:form.get('label')});
  if(!input.success)return {kind:'error',message:'Enter a route label and a code with up to 30 letters, digits, underscores, or hyphens.'};
  const {token,school}=await transportStaffAccess(rawSchool,true);
  try {
    const route=await createTransportDraft(token,school.id,input.data);
    refresh(school.id);
    return {kind:'success',message:'Private route draft created. It is not published.',id:route.id};
  }catch(error){return errorResult(error,{kind:'error',message:'This route code is already in use. Check the current route list.'});}
}
export async function renameRoute(rawSchool:string,rawRoute:string,form:FormData):Promise<RouteSave>{
  if(!await originAllowed())return denied;
  const id=transportId.safeParse(rawRoute);
  const input=renameTransportInput.safeParse({label:form.get('label'),expectedRevision:form.get('expectedRevision')});
  if(!id.success||!input.success)return {kind:'error',message:'Enter a route label of up to 120 characters.'};
  const {token,school}=await transportStaffAccess(rawSchool,true);
  try {
    const {route}=await staffTransportDetail(token,school.id,id.data,'ordinary');
    if(route.state!=='DRAFT'||route.revision!==input.data.expectedRevision)return stale;
    if(route.label===input.data.label)return {kind:'error',message:'There are no changes to save.'};
    await renameTransportDraft(token,school.id,route.id,route.code,input.data);
    refresh(school.id,route.id);
    return {kind:'success',message:'Route label updated in the private draft.'};
  }catch(error){return errorResult(error);}
}
export async function updateRouteStop(rawSchool:string,rawRoute:string,rawStop:string|undefined,form:FormData):Promise<RouteSave>{
  if(!await originAllowed())return denied;
  const id=transportId.safeParse(rawRoute),stop=transportId.optional().safeParse(rawStop);
  const input=saveTransportInput.safeParse({label:form.get('label'),pickup:form.get('pickup')||null,
    dropOff:form.get('dropOff')||null,expectedRevision:form.get('expectedRevision')});
  if(!id.success||!stop.success||!input.success)return {kind:'error',message:'Enter a stop label and at least one valid school-local pickup or drop-off time.'};
  const {token,school}=await transportStaffAccess(rawSchool,true);
  try {
    const {route,stops}=await staffTransportDetail(token,school.id,id.data,'ordinary');
    if(route.state!=='DRAFT'||route.revision!==input.data.expectedRevision)return stale;
    const selected=stop.data?stops.find(({id})=>id===stop.data):undefined;
    if(stop.data&&!selected)return denied;
    if(!selected&&stops.length>=TRANSPORT_STOP_LIMIT)return {kind:'error',message:'This route reached its 80-stop limit.'};
    if(selected&&selected.label===input.data.label&&selected.pickup===input.data.pickup&&selected.dropOff===input.data.dropOff)
      return {kind:'error',message:'There are no changes to save.'};
    const saved=await saveTransportStop(token,school.id,route.id,selected?.id,selected?.position??stops.length+1,input.data);
    refresh(school.id,route.id);
    return {kind:'success',message:selected?'Stop updated without changing its position.':'Stop '+saved.position+' appended to the route draft.'};
  }catch(error){return errorResult(error);}
}
export async function publishTransportRoute(rawSchool:string,rawRoute:string,form:FormData):Promise<RouteSave>{
  if(!await originAllowed()||form.get('confirmed')!=='yes')return {kind:'error',message:'Review and confirm this exact route action.'};
  const id=transportId.safeParse(rawRoute);
  const input=transportPublicationInput.safeParse({state:form.get('state'),expectedRevision:form.get('expectedRevision')});
  if(!id.success||!input.success)return denied;
  const {token,school}=await transportStaffAccess(rawSchool,true);
  try {
    const detail=await staffTransportDetail(token,school.id,id.data,'ordinary');
    if(detail.route.revision!==input.data.expectedRevision||nextTransportState(detail)!==input.data.state)return stale;
    await changeTransportPublication(token,school.id,id.data,input.data);
    refresh(school.id,id.data);
    return {kind:'success',message:input.data.state==='PUBLISHED'?'Route published. Its ordered stops and times are now frozen.':'Route archived permanently.'};
  }catch(error){return errorResult(error,input.data.state==='ARCHIVED'?{kind:'stale',
    message:'Archiving was blocked. The route may have changed or may still have active assignments or open trips. Reload and review; no assignments or trips were changed.'}:stale);}
}
