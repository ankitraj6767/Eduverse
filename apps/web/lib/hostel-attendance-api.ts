import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {HOSTEL_ATTENDANCE_PAGE,hostelAttendanceMark,hostelAttendanceReceipt,hostelMarkInstruction,hostelRollCallBed,rollCallCapability,
  rollCallDay,rollCallId,roomRollCallScope,type HostelMarkInstruction,type RoomRollCallScope} from './hostel-attendance-contracts';

function root(raw:RoomRollCallScope){
  const {school,building,room}=roomRollCallScope.parse(raw);
  return '/api/v1/schools/'+school+'/hostel/buildings/'+building+'/rooms/'+room+'/attendance';
}
const query=(after?:string,day?:string)=>'?'+new URLSearchParams({limit:String(HOSTEL_ATTENDANCE_PAGE+1),
  ...(after?{after:rollCallId.parse(after)}:{}),...(day?{day:rollCallDay.parse(day)}:{})});
function ordered<T extends {allocationId:string}>(rows:T[],after?:string){
  if(rows.some((row,index)=>row.allocationId<=(index?rows[index-1].allocationId:after??'')))throw new Error('Unexpected private roll call order');
  return rows;
}
export async function roomRollCallCapability(token:string,scope:RoomRollCallScope){
  return rollCallCapability.parse(await(await response(root(scope)+'/capabilities',token)).json());
}
export async function exactRoomRollCall(token:string,scope:RoomRollCallScope,after?:string){
  const rows=z.array(hostelRollCallBed).max(HOSTEL_ATTENDANCE_PAGE+1)
    .parse(await(await response(root(scope)+'/roster'+query(after),token)).json());
  return ordered(rows,after);
}
export class UnverifiedRoomRollCallHistory extends Error {}
export async function exactRoomRollCallHistory(token:string,scope:RoomRollCallScope,day:string,after?:string){
  const reply=await response(root(scope)+query(after,day),token);
  if(reply.status!==200||reply.headers.has('Content-Range')||
    !reply.headers.get('Cache-Control')?.toLowerCase().split(',').some(value=>value.trim()==='no-store')){
    void reply.body?.cancel().catch(()=>{});
    throw new UnverifiedRoomRollCallHistory();
  }
  try{
    const rows=z.array(hostelAttendanceMark).max(HOSTEL_ATTENDANCE_PAGE+1).parse(await reply.json());
    if(rows.some(row=>row.attendanceDay!==day)||new Set(rows.map(row=>row.id)).size!==rows.length)
      throw new UnverifiedRoomRollCallHistory();
    return ordered(rows,after);
  }catch{
    throw new UnverifiedRoomRollCallHistory();
  }
}
export async function recordRoomRollCall(token:string,scope:RoomRollCallScope,allocation:string,raw:HostelMarkInstruction){
  const input=hostelMarkInstruction.parse(raw);
  const result=await response(root(scope)+'/allocations/'+rollCallId.parse(allocation),token,input,'PUT');
  const row=hostelAttendanceReceipt.parse(await result.json());
  if(![200,201].includes(result.status)||row.attendanceDay!==input.expectedDay)throw new Error('Exact hostel attendance mark not confirmed');
  return row;
}
