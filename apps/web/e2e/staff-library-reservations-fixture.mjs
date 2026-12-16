// TEST ONLY: synthetic library-reservation staff queue. A separate tenant observes circulation hand-off.
import { createStaffLibraryHoldHandoffFixture } from './staff-library-hold-handoff-fixture.mjs';
const full='ad810dfb-13af-4292-91df-6737e247156e';
const reader='bb132b93-837b-4705-898a-e9634a98b6df';
const writer='d4e0ccbe-3865-4336-8c1d-8dd59c2cbef7';
const libraryOnly='34a95d45-43a7-44ad-bb47-9608771636f2';
const off='0959eacb-be63-483e-9fb3-9b3c679727d5';
const book='46022a8c-f3f7-44e6-a846-430e5447e70a';
const otherBook='b5cc20e1-96a2-43f3-b2d9-21e89b132082';
const first='4ba4fab0-3e36-47fd-9b40-2331cdb61523';
const firstBorrower='5dbb0793-7445-46c5-be6c-384b543352ac';
// Dedicated read-only synthetic book for exactly one full/partial/retry sequence.
const retryBook='b6d1b34c-9078-408b-b259-9bb708a3f9f9';
const receiptBook='506d7d50-e328-4ea3-88e7-0ac5e0b5bb70';
const scopes=[full,reader,writer,libraryOnly,off];

export function createStaffLibraryReservationsFixture(){
  const all=new Map(),events=[];
  const handoff=createStaffLibraryHoldHandoffFixture();
  for(const school of scopes)all.set(school,new Map([
    [book,Array.from({length:23},(_,i)=>({
      id:i===0?first:'e9108801-9476-43fa-967f-'+String(i).padStart(12,'0'),
      studentId:i===0?firstBorrower:'e9108802-9476-43fa-967f-'+String(i).padStart(12,'0'),
      cursor:(i+1)*4,expiresOn:'2026-12-03',revision:0,
    }))],
    [otherBook,[]],
  ]));
  all.get(full).set(retryBook,all.get(full).get(book).map((row)=>({...row})));
  all.get(full).set(receiptBook,[{...all.get(full).get(book)[0]}]);
  let retryQueuePhase=0;
  const memberSchools=scopes.map((id,i)=>({id,slug:'fictional-library-reservations-'+i,displayName:'Fictional Reservation School '+i,
    permissions:id===libraryOnly?['library.read','library.loans.manage']:[
      ...(id!==writer?['library_reservations.staff.read']:[]),...(id!==reader?['library_reservations.staff.manage']:[]),
    ],
  }));
  memberSchools.push(handoff.memberSchool);
  function health(json){return json(200,events);}
  async function api(path,request,response,read,json){
    if(await handoff.api(path,request,response,read,json))return true;
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/(reservation-capabilities|books\/([0-9a-f-]+)\/reservations(?:\/([0-9a-f-]+)\/cancellation)?)$/);
    if(!match||!scopes.includes(match[1]))return false;
    const [,tenant,route,exactBook,reservation]=match,method=request.method,event={tenant,route,method};
    events.push(event);
    const result=(status,body)=>{json(status,body);return true;};
    if([off,libraryOnly].includes(tenant))return result(403,{});
    response.setHeader('Cache-Control','no-store');
    const canRead=tenant!==writer,canManage=tenant!==reader;
    if(route==='reservation-capabilities')return result(200,{canRead,canManage});
    const rows=all.get(tenant).get(exactBook);
    if(method==='GET'){
      if(!canRead)return result(403,{});
      if(!rows)return result(404,{});
      const after=Number(path.searchParams.get('after')??0),limit=Number(path.searchParams.get('limit')??40);
      const page=rows.filter(row=>row.revision===0).map((row,i)=>({...row,position:i+1,state:i<2?'READY':'WAITING'}))
        .filter(row=>row.cursor>after).slice(0,limit);
      if(tenant===full&&exactBook===retryBook&&after===80&&limit===21){
        // Only this isolated test book and exact second page are affected. Other
        // queue fixtures, including the real synthetic cancellation, stay independent.
        const phase=retryQueuePhase++%4,status=phase===1||phase===2?206:200;
        Object.assign(event,{after,limit,status});
        if(status===206)response.setHeader('Content-Range','items 0-0/3');
        return result(status,status===206?page.slice(0,1):page);
      }
      return result(200,page);
    }
    if(method==='PUT'&&reservation){
      if(!canManage)return result(403,{});
      // This browser test is required to send no PUT; record and refuse any attempt.
      if(exactBook===retryBook)return result(409,{});
      const body=JSON.parse(await read(request));Object.assign(event,{reservation,body});
      const row=rows?.find(item=>item.id===reservation);
      if(!row)return result(404,{});
      if(row.revision!==0||body.expectedRevision!==0)return result(409,{});
      row.revision=1;
      if (tenant===full&&exactBook===receiptBook) {
        response.writeHead(200,{'Content-Type':'text/plain'});
        response.end(JSON.stringify({id:row.id,revision:row.revision}));
        return true;
      }
      return result(200,{id:row.id,revision:row.revision});
    }
    return result(405,{});
  }
  return {memberSchools,health,api,handoffTracePath:handoff.tracePath,handoffHealth:handoff.health};
}
