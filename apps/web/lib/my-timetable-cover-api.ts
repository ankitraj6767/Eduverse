import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { teacherSubstitutionCapabilities } from './teacher-substitution-capability-contracts';
import { readWholePrivateCoverJson } from './my-timetable-cover-point-wire';
import { MY_COVER_PAGE,confirmedOwnCoverProjection,coverProfile,coverRangeAllowed,exactOwnCoveredPeriod,exactOwnCoverPath,ownCoverLocatorFrom,ownCoveredPeriod,validOwnCoverPage,type CoverRange,type OwnCoverLocator } from './my-timetable-cover-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school)+'/my-timetable-substitutions';
export async function getOwnCoverProfile(token:string,school:string){
  return coverProfile.parse(await(await response(base(school)+'/profile',token)).json());
}
export async function setOwnCoverProfile(token:string,school:string,enabled:boolean,expectedId:string|null){
  const result=await response(base(school)+'/profile',token,{enabled},'PUT');
  const receipt=coverProfile.parse(await result.json());
  if(result.status!==200||receipt.enabled!==enabled||!receipt.id||(expectedId!==null&&receipt.id!==expectedId))
    throw new Error('Unexpected own preference receipt');
  return receipt.enabled;
}
export class UnverifiedOwnCoverPage extends Error {
  constructor(){super('Own cover page not verified');}
}
export async function getOwnCoverPeriodSelections(token:string,school:string,range:CoverRange,after?:string){
  const query=new URLSearchParams({from:range.from,to:range.to,limit:String(MY_COVER_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const reply=await response(base(school)+'?'+query,token);
  const whole=await readWholePrivateCoverJson(reply,65536);
  if(whole===null)throw new UnverifiedOwnCoverPage();
  const raw=z.array(z.unknown()).max(MY_COVER_PAGE+1).parse(whole);
  const rows=raw.map((item)=>ownCoveredPeriod.parse(item));
  if(!validOwnCoverPage(rows,range,after))throw new Error('Unexpected own assigned cover page');
  return rows.map((row,index)=>{
    const exact=exactOwnCoveredPeriod.safeParse(raw[index]);
    return {row,locator:exact.success?ownCoverLocatorFrom(exact.data):null};
  });
}
export async function getOwnCoverPeriods(token:string,school:string,range:CoverRange,after?:string){
  return (await getOwnCoverPeriodSelections(token,school,range,after)).map(({row})=>row);
}
export async function getExactOwnConfirmedCover(token:string,school:string,selected:OwnCoverLocator){
  const capabilities=teacherSubstitutionCapabilities.safeParse(await readWholePrivateCoverJson(
    await response('/api/v1/schools/'+z.uuid().parse(school)+'/timetable-substitutions/capabilities',token)));
  if(!capabilities.success||!capabilities.data.canCover||
    !coverRangeAllowed({from:selected.coverOn,to:selected.coverOn},capabilities.data.schoolToday))return null;
  const profile=coverProfile.safeParse(await readWholePrivateCoverJson(await response(base(school)+'/profile',token)));
  if(!profile.success||!profile.data.enabled)return null;
  const reply=await response(exactOwnCoverPath(school,selected),token);
  return confirmedOwnCoverProjection(await readWholePrivateCoverJson(reply),selected);
}
