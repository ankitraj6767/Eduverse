// TEST ONLY: synthetic room roll call helper for the ephemeral browser API fixture.
const reader='22a7ce29-d884-42ed-ba14-bbb8afe46d9e';
const writer='725df820-3368-45f1-9f51-a6695d5f5aff';
const active='52450623-0fb7-4ddd-a35f-d0bf455a243b';
const transferred='a9284d17-a455-4a11-ab15-b9945303abd5';
const other='b0d612fb-f4d9-4368-ad69-9b3a85900fa4';
const old='0c0c926d-f04e-4f6e-8abe-710352592d59';
const today='2026-11-27',earliest='2026-10-28',oldDay='2026-11-01';

export function createHostelAttendanceFixture({manager,building,room}){
  const tenants=[manager,reader,writer];
  const requests=[],rosters=new Map(),marks=new Map(),operations=new Map();
  let mode='normal';
  for(const tenant of tenants){
    rosters.set(tenant,[
      {allocationId:active,bedCode:'NAMEDLESS-01',status:'UNMARKED'},
      {allocationId:transferred,bedCode:'NAMEDLESS-02',status:'MARKED_ELSEWHERE'},
      {allocationId:other,bedCode:'NAMEDLESS-03',status:'UNMARKED'},
    ]);
    marks.set(tenant,[{id:'7f466285-b4d7-456c-bc19-1db0722d5987',allocationId:old,
      bedCode:'HISTORICAL-01',attendanceDay:oldDay,status:'ABSENT',recordedAt:'2026-11-01T10:00:00Z'}]);
  }
  const memberSchools=[
    {id:reader,slug:'fictional-roll-call-reader',displayName:'Fictional Roll Call Reader School',permissions:['hostel.attendance.read']},
    {id:writer,slug:'fictional-roll-call-writer',displayName:'Fictional Roll Call Writer School',permissions:['hostel.attendance.manage']},
  ];
  const extraPermissions=(tenant)=>tenant===manager?['hostel.attendance.read','hostel.attendance.manage']:[];
  async function health(request,read,json){
    if(request.method==='POST'){
      const input=JSON.parse(await read(request));
      if(['normal','lost','clock','verify-partial','verify-missing'].includes(input.mode))mode=input.mode;
    }
    return json(200,requests);
  }
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/hostel\/buildings\/([0-9a-f-]+)\/rooms\/([0-9a-f-]+)\/attendance(?:\/(capabilities|roster|allocations\/([0-9a-f-]+)(\/recorded-operation)?))?$/);
    if(!match)return false;
    const [,tenant,selectedBuilding,selectedRoom,operation,allocation,recovery]=match;
    const answer=(status,body)=>{json(status,body);return true;};
    if(!tenants.includes(tenant))return answer(403,{});
    if(selectedBuilding!==building||selectedRoom!==room)return answer(404,{});
    const method=request.method,event={tenant,operation:recovery?'verify-original':operation??'history',method};
    requests.push(event);
    const canRead=tenant!==writer,canManage=tenant!==reader;
    response.setHeader('Cache-Control','no-store');
    if(operation==='capabilities'&&method==='GET')
      return answer(200,{canRead,canManage,schoolToday:today,earliestDay:earliest,timezone:'Asia/Kolkata'});
    const roster=rosters.get(tenant),history=marks.get(tenant);
    const page=rows=>{
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??20);
      return rows.filter(row=>row.allocationId>after).sort((a,b)=>a.allocationId.localeCompare(b.allocationId)).slice(0,limit);
    };
    if(recovery){
      if(!canManage||method!=='POST'||path.search)return answer(403,{});
      const input=JSON.parse(await read(request));
      Object.assign(event,{allocation,input});
      const committed=operations.get([tenant,allocation,input.operationId].join('/'));
      if(!committed||mode==='verify-missing'||committed.status!==input.status||committed.attendanceDay!==input.expectedDay)
        return answer(404,{});
      return answer(mode==='verify-partial'?206:200,{id:committed.id,attendanceDay:committed.attendanceDay});
    }
    if(method==='GET'){
      if(!canRead)return answer(403,{});
      if(operation==='roster')return answer(200,page(roster));
      const day=path.searchParams.get('day');
      if(day<earliest||day>today)return answer(400,{});
      return answer(200,page(history.filter(row=>row.attendanceDay===day)));
    }
    if(!canManage||method!=='PUT'||!allocation)return answer(403,{});
    const input=JSON.parse(await read(request));
    Object.assign(event,{allocation,input});
    if(input.expectedDay!==today||mode==='clock')return answer(409,{});
    const entry=roster.find(row=>row.allocationId===allocation);
    if(!entry)return answer(404,{});
    if(entry.status!=='UNMARKED')return answer(409,{});
    entry.status=input.status;
    const id=crypto.randomUUID(),attendanceDay=today;
    history.push({id,allocationId:allocation,bedCode:entry.bedCode,attendanceDay,status:input.status,recordedAt:'2026-11-27T10:00:00Z'});
    operations.set([tenant,allocation,input.operationId].join('/'),{id,attendanceDay,status:input.status});
    return mode==='lost'?answer(503,{}):answer(201,{id,attendanceDay});
  }
  return {memberSchools,extraPermissions,health,api};
}
