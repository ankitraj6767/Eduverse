import 'server-only';

import {response} from './api';
import {exactFollowUpPage,FOLLOWUPS_PAGE,followUpCapability,followUpCreate,followUpCursor,followUpId,followUpPage,followUpReceipt,
  followUpRow,followUpState,followUpTransition,followUpsSchool,type FollowUpCreate,type FollowUpCursor,type FollowUpState,
  type FollowUpTransition} from './operational-follow-ups-contracts';

const root=(school:string)=>'/api/v1/schools/'+followUpsSchool.parse(school)+'/staff-followups';
const exact=(school:string,id:string)=>root(school)+'/mine/'+followUpId.parse(id);
async function followUpRead(res:Response,complete:boolean){
  if(complete&&(res.status!==200||res.headers.has('Content-Range')||
    res.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'))
    throw Error('Incomplete own follow-up read.');
  return res.json();
}
export async function getOwnFollowUpCapability(token:string,school:string,complete=false){
  return followUpCapability.parse(await followUpRead(await response(root(school)+'/capabilities',token),complete));
}
export async function listOwnFollowUps(token:string,school:string,state:FollowUpState,after?:FollowUpCursor,complete=false){
  const query=new URLSearchParams({state:followUpState.parse(state),limit:String(FOLLOWUPS_PAGE+1),...(after?followUpCursor.parse(after):{})});
  const rows=followUpPage.parse(await followUpRead(await response(root(school)+'/mine?'+query,token),complete));
  if(!exactFollowUpPage(rows,state,after))throw Error('Unexpected own follow-ups cursor scope.');
  return rows;
}
export async function readExactOwnFollowUp(token:string,school:string,id:string){
  const row=followUpRow.parse(await(await response(exact(school,id),token)).json());
  if(row.id!==id)throw Error('Unexpected exact own follow-up.');
  return row;
}
export async function createOwnFollowUp(token:string,school:string,raw:FollowUpCreate){
  const body=followUpCreate.parse(raw);
  const res=await response(root(school)+'/mine',token,body,'POST');
  const row=followUpRow.parse(await res.json());
  if((res.status!==200&&res.status!==201)||row.kind!==body.kind||row.priority!==body.priority||row.dueOn!==body.dueOn||
    row.timezone!==body.expectedTimezone||(res.status===201&&row.state!=='OPEN'))throw Error('Unconfirmed exact follow-up create.');
  return {row,replay:res.status===200};
}
export async function changeOwnFollowUp(token:string,school:string,id:string,raw:FollowUpTransition){
  const change=followUpTransition.parse(raw);
  const res=await response(exact(school,id)+'/state',token,change,'PUT');
  const row=followUpReceipt.parse(await res.json());
  if(res.status!==200||row.id!==id||row.state!==change.state||row.revision!==change.expectedRevision+1)
    throw Error('Unconfirmed exact own follow-up change.');
  return row;
}
