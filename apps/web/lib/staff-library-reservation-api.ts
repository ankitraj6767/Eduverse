import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {readLibraryCancellationReceipt} from './library-cancellation-wire';
import {RESERVATIONS_STAFF_PAGE,reservationId,reservationRevisionInput,staffQueueReservation,staffReservationCapability,staffReservationReceipt,
  staffReservationScope,type StaffReservationScope} from './staff-library-reservation-contracts';

const root=(school:string)=>'/api/v1/schools/'+reservationId.parse(school)+'/library';
function bookQueue(raw:StaffReservationScope){
  const {school,book}=staffReservationScope.parse(raw);
  return root(school)+'/books/'+book+'/reservations';
}
export async function staffLibraryReservationCapability(token:string,school:string){
  return staffReservationCapability.parse(await(await response(root(school)+'/reservation-capabilities',token)).json());
}
export class UnverifiedStaffReservationQueue extends Error {
  constructor(){super('Incomplete exact library reservation queue');}
}
export async function readStaffLibraryReservations(token:string,scope:StaffReservationScope,after?:number){
  const cursor=after===undefined?0:reservationRevisionInput.parse(String(after));
  const query=new URLSearchParams({limit:String(RESERVATIONS_STAFF_PAGE+1),...(after===undefined?{}:{after:String(cursor)})});
  const result=await response(bookQueue(scope)+'?'+query,token);
  // The same complete read is required by the reviewed cancellation preflight.
  if(result.status!==200||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedStaffReservationQueue();
  }
  const rows=z.array(staffQueueReservation).max(RESERVATIONS_STAFF_PAGE+1).parse(await result.json());
  if(rows.some((row,index)=>row.cursor<=(index?rows[index-1].cursor:cursor)||index>0&&row.position!==rows[index-1].position+1)||
    new Set(rows.map(row=>row.id)).size!==rows.length||new Set(rows.map(row=>row.studentId)).size!==rows.length)
    throw new Error('Unexpected exact library reservation order');
  return rows;
}
export async function cancelStaffLibraryReservation(token:string,scope:StaffReservationScope,reservation:string,revision:number){
  const id=reservationId.parse(reservation),expectedRevision=reservationRevisionInput.parse(String(revision));
  const result=await response(bookQueue(scope)+'/'+id+'/cancellation',token,{expectedRevision},'PUT');
  const receipt=staffReservationReceipt.parse(await readLibraryCancellationReceipt(result));
  if(receipt.id!==id||receipt.revision!==expectedRevision+1)throw new Error('Exact reservation cancellation not confirmed');
  return receipt;
}
