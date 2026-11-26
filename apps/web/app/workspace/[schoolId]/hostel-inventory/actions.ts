'use server';
import {revalidatePath} from 'next/cache';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {exactHostelInventory,writeHostelInventory} from '../../../../lib/hostel-inventory-api';
import {hostelCreate,hostelId,hostelInventoryPath,hostelKinds,hostelPathParts,hostelUpdate} from '../../../../lib/hostel-inventory-contracts';
import {staffHostelAccess} from './access';

export type HostelSave={kind:'idle'|'error'|'reload'|'saved';message?:string};
const denied:HostelSave={kind:'error',message:'This inventory action is not available in the selected school and location.'};
const changed:HostelSave={kind:'reload',message:'The inventory changed or has a capacity or occupancy restriction. Reload this location and review before trying again.'};
export async function saveReviewedHostelInventory(rawSchool:string,rawParts:string[],mode:'create'|'update',reviewInactive:boolean,form:FormData):Promise<HostelSave>{
  if((await headers()).get('origin')!==appOrigin()||form.get('confirmed')!=='yes')
    return {kind:'error',message:'Review and confirm the exact inventory details first.'};
  const school=hostelId.safeParse(rawSchool),parts=hostelPathParts.safeParse(rawParts);
  if(!school.success||!parts.success||(mode!=='create'&&mode!=='update'))return denied;
  const creating=mode==='create',kind=hostelKinds[parts.data.length-(creating?0:1)];
  if(!kind)return denied;
  const fields=Object.fromEntries(['code','label','floorLabel','capacity','active','expectedRevision'].map(field=>[field,form.get(field)]));
  const input=(creating?hostelCreate[kind]:hostelUpdate[kind]).safeParse(fields);
  if(!input.success)return {kind:'error',message:'Check the code, labels, room capacity or selected status.'};
  const access=await staffHostelAccess(school.data);
  if(!access.canManage||(parts.data.length>0&&!access.canRead))return denied;
  try{
    const ancestors=creating?parts.data:parts.data.slice(0,-1);
    for(let length=1;length<=ancestors.length;length++){
      const ancestor=await exactHostelInventory(access.token,school.data,ancestors.slice(0,length),true);
      if(!ancestor.active)return changed;
    }
    if(!creating){
      const current=await exactHostelInventory(access.token,school.data,parts.data,true);
      if(!('expectedRevision' in input.data)||current.revision!==input.data.expectedRevision)return changed;
      if(current.active!==input.data.active&&reviewInactive!==true)return denied;
    }
    const saved=await writeHostelInventory(access.token,school.data,parts.data,mode,input.data);
    revalidatePath(hostelInventoryPath(school.data,parts.data));
    if(!creating)revalidatePath(hostelInventoryPath(school.data,ancestors));
    return {kind:'saved',message:creating?'Active '+kind+' created.':'Inventory details saved for '+saved.code+'.'};
  }catch(error){
    if(error instanceof ApiError){
      if(error.status===401)return {kind:'error',message:'Sign in again to make an inventory change.'};
      if(error.status===403||error.status===404)return denied;
      if(error.status===409)return creating?{kind:'reload',message:'This code may already exist, or the parent or capacity no longer allows creation. Reload and review before trying again.'}:changed;
      if(error.status===400)return {kind:'error',message:'Check the code, labels, room capacity or selected status.'};
    }
    return {kind:'reload',message:'The change was not confirmed. Reload this inventory location before trying again.'};
  }
}
