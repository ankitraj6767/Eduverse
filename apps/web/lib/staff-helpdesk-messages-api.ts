import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {STAFF_MESSAGE_PAGE,orderedStaffNotes,staffNote,staffNoteAfter,staffNoteScope,staffNoteSelection,type StaffNoteScope,type StaffNoteSelection}
  from './staff-helpdesk-messages-contracts';

const path=(raw:StaffNoteScope)=>{
  const {school,ticket}=staffNoteScope.parse(raw);
  return '/api/v1/schools/'+school+'/helpdesk/queue/'+ticket+'/messages';
};
export async function readStaffHelpdeskNotes(token:string,scope:StaffNoteScope,after?:number){
  const query=new URLSearchParams({limit:String(STAFF_MESSAGE_PAGE+1),...(after===undefined?{}:{after:String(staffNoteAfter.parse(String(after)))})});
  const rows=z.array(staffNote).max(STAFF_MESSAGE_PAGE+1).parse(await(await response(path(scope)+'?'+query,token)).json());
  if(!orderedStaffNotes(rows,after))throw new Error('Unexpected exact staff note sequence');
  return rows;
}
export async function appendStaffHelpdeskNote(token:string,scope:StaffNoteScope,raw:StaffNoteSelection){
  const input=staffNoteSelection.parse(raw);
  const result=await response(path(scope),token,input,'POST');
  const saved=staffNote.parse(await result.json());
  if(![200,201].includes(result.status)||saved.authorKind!=='SUPPORT'||saved.body!==input.body)
    throw new Error('Exact private note append not confirmed');
  return saved;
}
