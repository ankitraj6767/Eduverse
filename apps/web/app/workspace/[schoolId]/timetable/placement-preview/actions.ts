'use server';
import {headers} from 'next/headers';
import {appOrigin,key,sessionToken} from '../../../../../lib/auth';
import {placementPreviewScope,openPlacementPreview,parsePlacementPreview,observePlacementPreview,type PlacementPreviewScope} from '../../../../../lib/manual-timetable-placement-preview';
export type PlacementPreviewAction={kind:'idle'|'unavailable'|'CLASH'|'NO_RECORDED_CLASH'};
export async function checkManualPlacement(scope:PlacementPreviewScope,ticket:string,form:FormData):Promise<PlacementPreviewAction>{
 const unavailable:PlacementPreviewAction={kind:'unavailable'};
 try{
  if((await headers()).get('origin')!==appOrigin()||!placementPreviewScope.safeParse(scope).success)return unavailable;
  const token=await sessionToken();if(!token)return unavailable;
  const proposal=parsePlacementPreview(form);if(!proposal)return unavailable;
  const proof=await openPlacementPreview(key(),token,ticket,scope);if(!proof)return unavailable;
  const kind=await observePlacementPreview(token,scope,proposal,proof);
  return await sessionToken()===token?{kind}:unavailable;
 }catch{return unavailable;}
}
