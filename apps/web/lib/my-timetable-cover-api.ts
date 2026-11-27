import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MY_COVER_PAGE,coverProfile,ownCoveredPeriod,validOwnCoverPage,type CoverRange } from './my-timetable-cover-contracts';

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
export async function getOwnCoverPeriods(token:string,school:string,range:CoverRange,after?:string){
  const query=new URLSearchParams({from:range.from,to:range.to,limit:String(MY_COVER_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const rows=z.array(ownCoveredPeriod).max(MY_COVER_PAGE+1).parse(await(await response(base(school)+'?'+query,token)).json());
  if(!validOwnCoverPage(rows,range,after))throw new Error('Unexpected own assigned cover page');
  return rows;
}
