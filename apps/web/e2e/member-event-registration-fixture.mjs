// TEST ONLY: synthetic own event seat and verified-child read-only status.
const event='b88ac8bf-6223-4fcf-87ce-000000000001';
const seat='aac69c93-dcc6-4463-83eb-000000000001';
const schoolToday='2025-09-01', opensOn='2025-09-01', closesOn='2025-09-03';
const registered={id:seat,state:'REGISTERED',revision:0};
export function createMemberEventRegistrationFixture({school,studentToken,familyToken,child,studentActive,guardianActive}){
  const tracePath='/health/member-event-registration';
  const calls=[];
  let mode=null,current=null,operations=new Map();
  async function health(request,read,json){
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const input=JSON.parse(await read(request));
    if(![null,'ambiguous','intake-off','guardian','revoked','off','own-ready','own-partial'].includes(input.mode))return json(400,{});
    mode=input.mode;
    if(input.reset){calls.length=0;operations=new Map();current=mode==='guardian'?{...registered}:null;}
    return json(200,{mode});
  }
  async function api(path,request,read,json,response){
    if(mode===null)return false;
    const cap=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/calendar-event-registration\/capabilities$/);
    const exact=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-calendar\/events\/([0-9a-f-]+)\/registration(?:\/children\/([0-9a-f-]+)|\/([0-9a-f-]+)\/(cancellation))?$/);
    if((cap??exact)?.[1]!==school)return false;
    const respond=(status,body={})=>{json(status,body);return true;};
    const isStudent=request.headers.authorization==='Bearer '+studentToken();
    const isGuardian=request.headers.authorization==='Bearer '+familyToken();
    const self=isStudent&&studentActive()&&mode!=='off';
    const linked=isGuardian&&guardianActive()&&!['off','revoked'].includes(mode);
    if(cap)return respond(200,{canReadCapacity:false,canManageCapacity:false,canRegisterSelf:self,canReadLinkedChildren:linked,schoolToday});
    if(exact[2]!==event)return respond(404);
    if(request.method==='GET'){
      const linkedChild=exact[3];
      if(linkedChild?(!linked||linkedChild!==child):!self)return respond(404);
      calls.push({action:'read',linked:!!linkedChild});
      const enabled=mode!=='intake-off';
      const active=current?.state==='REGISTERED';
      const status={enabled,accepting:enabled,seatAvailable:enabled,canRegister:!linkedChild&&enabled&&!active,
        canCancel:!linkedChild&&active,opensOn,closesOn,schoolToday,registration:current,
        attendee:'fixture-seat-private-attendee',reserved:11};
      if(linkedChild)return respond(200,status);
      response.writeHead(200,{'Content-Type':'application/json','Cache-Control':'no-store',
        ...(mode==='own-partial'?{'Content-Range':'bytes 0-19/120'}:{})});
      response.end(JSON.stringify(status));
      return true;
    }
    if(!self)return respond(404);
    const input=JSON.parse(await read(request));
    if(!exact[3]&&!exact[4]&&request.method==='POST'){
      calls.push({action:'register',input});
      if(!/^[0-9a-f-]{36}$/.test(input.operationId??''))return respond(400);
      if(operations.has(input.operationId))return respond(200,registered);
      if(current?.state==='REGISTERED'||mode==='intake-off')return respond(409);
      current={...registered};operations.set(input.operationId,true);
      return mode==='ambiguous'?respond(503):respond(201,registered);
    }
    if(exact[5]&&request.method==='PUT'){
      calls.push({action:'cancel',input});
      if(exact[4]!==seat||current?.state!=='REGISTERED'||input.expectedRevision!==0)return respond(409);
      current={id:seat,state:'CANCELLED',revision:1};
      return respond(200,current);
    }
    return respond(405);
  }
  return {tracePath,health,api};
}
