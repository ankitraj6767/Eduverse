import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {STAFF_MESSAGE_PAGE,orderedStaffNotes,staffNote,staffNoteAfter,staffNoteScope,staffNoteSelection,type StaffNoteScope,type StaffNoteSelection}
  from './staff-helpdesk-messages-contracts';

const path=(raw:StaffNoteScope)=>{
  const {school,ticket}=staffNoteScope.parse(raw);
  return '/api/v1/schools/'+school+'/helpdesk/queue/'+ticket+'/messages';
};
export class StaffHelpdeskNotesUnverified extends Error {}
export async function readStaffHelpdeskNotes(token:string,scope:StaffNoteScope,after?:number){
  const query=new URLSearchParams({limit:String(STAFF_MESSAGE_PAGE+1),...(after===undefined?{}:{after:String(staffNoteAfter.parse(String(after)))})});
  const reply=await response(path(scope)+'?'+query,token).catch(error=>{
    if((error instanceof ApiError&&[502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))throw new StaffHelpdeskNotesUnverified();
    throw error;
  });
  if(reply.status!==200||reply.headers.has('Content-Range')||
    !reply.headers.get('Cache-Control')?.toLowerCase().split(',').some(value=>value.trim()==='no-store')){
    void reply.body?.cancel().catch(()=>{});
    throw new StaffHelpdeskNotesUnverified();
  }
  const body:unknown=await reply.json().catch(()=>{throw new StaffHelpdeskNotesUnverified();});
  const rows=z.array(staffNote).max(STAFF_MESSAGE_PAGE+1).safeParse(body);
  if(!rows.success||!orderedStaffNotes(rows.data,after))throw new StaffHelpdeskNotesUnverified();
  return rows.data;
}
export async function appendStaffHelpdeskNote(token:string,scope:StaffNoteScope,raw:StaffNoteSelection){
  const input=staffNoteSelection.parse(raw);
  const result=await response(path(scope),token,input,'POST');
  const saved=staffNote.parse(await result.json());
  if(![200,201].includes(result.status)||saved.authorKind!=='SUPPORT'||saved.body!==input.body)
    throw new Error('Exact private note append not confirmed');
  return saved;
}
