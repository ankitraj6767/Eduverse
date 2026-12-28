import {z} from 'zod';
import {readPrivatePageJson} from './custom-page-private-wire.ts';
import {membershipSchema} from './contracts.ts';
import {HELPDESK_READ,HELPDESK_MANAGE,staffHelpdeskCaps,staffHelpdeskTicket} from './staff-helpdesk-contracts.ts';
import {mayPostStaffNote,staffNoteScope} from './staff-helpdesk-messages-contracts.ts';
import {openStaffHelpdeskMessage} from './staff-helpdesk-message-review.ts';

const strictMember=membershipSchema.extend({permissions:z.array(z.string().min(1).max(80)).max(300)}).strict();
const exactId=z.uuid().refine(value=>value===value.toLowerCase());
const observation=z.strictObject({schoolId:exactId,ticketId:exactId,operationId:exactId,messageId:exactId,
  sequence:z.number().int().min(1).max(1000),body:z.string().min(1).max(2400)});
type Dependencies={currentToken:()=>Promise<string|null>;key:()=>Uint8Array;
  read:(path:string,token:string)=>Promise<Response>};

// Return only whether a matching operation was observed. No note text, actor,
// message identifier, sequence or absence detail leaves this private read.
export async function observeStaffHelpdeskNote(deps:Dependencies,rawScope:unknown,sealed:string):Promise<boolean>{
  try{
    const scope=staffNoteScope.parse(rawScope),token=await deps.currentToken();
    if(!token)return false;
    const secret=deps.key(),review=await openStaffHelpdeskMessage(secret,token,scope,sealed);
    if(!review||review.attempt!==1)return false;
    const {operationId,body}=review.selection;
    const live=async()=>token===await deps.currentToken()&&
      (await openStaffHelpdeskMessage(secret,token,scope,sealed))?.attempt===1;
    const read=async(path:string)=>{
      if(!await live())throw Error('Unverified session');
      const value=await readPrivatePageJson(await deps.read(path,token),[200]);
      if(!await live())throw Error('Unverified session');
      return value;
    };
    const root='/api/v1/schools/'+scope.school+'/helpdesk',ticket=root+'/queue/'+scope.ticket;
    const member=async()=>{
      const rows=z.array(strictMember).max(400).parse(await read('/api/v1/me/schools'));
      if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length||
        rows.some(row=>new Set(row.permissions).size!==row.permissions.length))throw Error('Unverified membership');
      const current=rows.find(row=>row.id===scope.school);
      if(!current||!current.permissions.includes(HELPDESK_READ)||!current.permissions.includes(HELPDESK_MANAGE))
        throw Error('Unverified membership');
      return current;
    };
    const same=(a:z.output<typeof strictMember>,b:z.output<typeof strictMember>)=>
      a.id===b.id&&a.slug===b.slug&&a.displayName===b.displayName;
    const fresh=async()=>{
      const before=await member();
      const caps=staffHelpdeskCaps.parse(await read(root+'/capabilities'));
      if(!caps.canRead||!caps.canManage)throw Error('Unverified capability');
      const raw=await read(ticket),row=staffHelpdeskTicket.parse(raw);
      if((raw as {id:string}).id!==scope.ticket||row.id!==scope.ticket||!mayPostStaffNote(row,true))throw Error('Unverified assignment');
      const after=await member();
      if(!same(before,after))throw Error('Unverified membership');
      return after;
    };
    const before=await fresh();
    const observed=observation.parse(await read(ticket+'/messages/operations/'+operationId));
    if(observed.schoolId!==scope.school||observed.ticketId!==scope.ticket||
      observed.operationId!==operationId||observed.body!==body)return false;
    const after=await fresh();
    return same(before,after)&&await live();
  }catch{return false;}
}
