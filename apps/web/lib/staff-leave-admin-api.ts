import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {LEAVE_ADMIN_PAGE,leaveAdminCapability,leaveAdminId,sameStaffLeaveSnapshot,staffLeaveAdminCategory,staffLeaveReviewItem,
  type createStaffLeaveCategory,type editStaffLeaveCategory,type LeaveAdminDecision,type StaffLeaveAdminCategory,type StaffLeaveReviewItem}
  from './staff-leave-admin-contracts';

const root=(school:string)=>'/api/v1/schools/'+leaveAdminId.parse(school)+'/staff-leave';
const categories=(school:string)=>root(school)+'/categories';
const review=(school:string)=>root(school)+'/review';
const item=(school:string,id:string)=>review(school)+'/'+leaveAdminId.parse(id);
const page=(after?:string)=>'?'+new URLSearchParams({limit:String(LEAVE_ADMIN_PAGE+1),...(after?{after:leaveAdminId.parse(after)}:{})});
function ordered<T extends {id:string}>(rows:T[],after?:string){
  if(rows.some((row,index)=>row.id<=(index?rows[index-1].id:after??'')))throw new Error('Unexpected staff leave page');
  return rows;
}
export async function staffLeaveAdminCapabilities(token:string,school:string){
  return leaveAdminCapability.parse(await(await response(root(school)+'/capabilities',token)).json());
}
export async function listStaffLeaveAdminCategories(token:string,school:string,after?:string){
  const rows=z.array(staffLeaveAdminCategory).max(LEAVE_ADMIN_PAGE+1)
    .parse(await(await response(categories(school)+page(after),token)).json());
  return ordered(rows,after);
}
export async function createStaffLeaveAdminCategory(token:string,school:string,input:z.output<typeof createStaffLeaveCategory>){
  const res=await response(categories(school),token,input,'POST');
  const row=staffLeaveAdminCategory.parse(await res.json());
  if(res.status!==201||row.code!==input.code||row.label!==input.label||!row.enabled||row.revision!==0)
    throw new Error('Leave category creation not confirmed');
  return row;
}
export async function saveStaffLeaveAdminCategory(token:string,school:string,before:StaffLeaveAdminCategory,input:z.output<typeof editStaffLeaveCategory>){
  const res=await response(categories(school)+'/'+leaveAdminId.parse(before.id),token,input,'PUT');
  const row=staffLeaveAdminCategory.parse(await res.json());
  if(res.status!==200||row.id!==before.id||row.code!==before.code||row.label!==input.label||row.enabled!==input.enabled||
    row.revision!==input.expectedRevision+1)throw new Error('Exact leave category change not confirmed');
  return row;
}
export class IncompleteStaffLeaveQueue extends Error {
  constructor(){super('Incomplete staff leave review queue');}
}
export async function listStaffLeaveReview(token:string,school:string,after?:string){
  const res=await response(review(school)+page(after),token);
  if(res.status!==200||res.headers.has('Content-Range')){
    void res.body?.cancel().catch(()=>{});
    throw new IncompleteStaffLeaveQueue();
  }
  const rows=z.array(staffLeaveReviewItem).max(LEAVE_ADMIN_PAGE+1).parse(await res.json());
  if(rows.some(row=>row.state!=='PENDING'))throw new Error('Staff leave review must be pending only');
  return ordered(rows,after);
}
export async function exactStaffLeaveReview(token:string,school:string,id:string){
  const res=await response(item(school,id),token);
  if(res.status!==200||res.headers.has('Content-Range')){
    void res.body?.cancel().catch(()=>{});
    throw new Error('Incomplete exact staff leave request');
  }
  const row=staffLeaveReviewItem.parse(await res.json());
  if(row.id!==id)throw new Error('Unexpected exact staff leave request');
  return row;
}
export async function decideStaffLeaveReview(token:string,school:string,before:StaffLeaveReviewItem,decision:LeaveAdminDecision){
  const res=await response(item(school,before.id)+'/decision',token,{decision,expectedRevision:before.revision},'PUT');
  const row=staffLeaveReviewItem.parse(await res.json());
  if(res.status!==200||!sameStaffLeaveSnapshot(before,row)||row.revision!==before.revision+1||
    row.state!==(decision==='APPROVE'?'APPROVED':'REJECTED'))throw new Error('Exact leave decision not confirmed');
  return row;
}
