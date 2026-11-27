// TEST ONLY: exact synthetic staff event capacity. Does not handle personal calendars.
const full='71024975-3b52-4dd4-b0ef-7fcf90798418';
const reader='f241d0b9-dd76-451d-887c-dd9c44ba6305';
const manager='87e19138-a550-4b0e-9915-4e897222feb5';
const off='02cc3cbb-0cd8-4d74-84cb-643755e8f00c';
const eventId='086b5ff5-5e28-4b4b-9653-22654ef07a67';
const closure='08e22f23-e343-490c-bfc6-a7ad647b4233';
const draft='6f1b5d2b-fdcb-426d-9a01-f3e01b833e90';
const yearId='957f48ae-611d-44c8-8d2b-ef85f39931f4';
const schoolToday='2090-01-10';
const startsOn='2090-02-10';
const title='Fictional <b>Science Fair</b>';
const campuses=[full,reader,manager,off];
const configuration={enabled:true,capacity:10,reserved:3,opensOn:schoolToday,closesOn:'2090-02-09',revision:1,schoolToday};

export function createStaffEventCapacityFixture(){
  const trace=[],bySchool=new Map(campuses.map(school=>[school,school===manager?null:{...configuration}]));
  const memberSchools=campuses.map((id,index)=>({id,slug:'fictional-event-capacity-'+index,displayName:'Fictional Event School '+index,
    permissions:[...(id!==manager?['event_registration.capacity.read','calendar.read']:[]),
      ...(id!==reader?['event_registration.capacity.manage']:[])],
  }));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(calendar-event-registration\/capabilities|calendar-events(?:\/([0-9a-f-]+)\/registration-capacity(\/context)?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,event,context]=match,method=request.method,call={school,op,event,method};
    trace.push(call);
    const respond=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    const canReadCapacity=school!==manager,canManageCapacity=school!==reader;
    if(op==='calendar-event-registration/capabilities')return school===off?respond(404,{}):
      respond(200,{canReadCapacity,canManageCapacity,canRegisterSelf:false,canReadLinkedChildren:false,schoolToday});
    if(op==='calendar-events'&&method==='GET')return canReadCapacity?respond(200,[
      {id:eventId,yearId,classId:null,title,kind:'EVENT',startsOn,endsOn:startsOn,state:'PUBLISHED',revision:1},
      {id:closure,yearId,classId:null,title:'Fictional closure',kind:'CLOSURE',startsOn,endsOn:startsOn,state:'PUBLISHED',revision:1},
      {id:draft,yearId,classId:null,title:'Fictional draft',kind:'EVENT',startsOn,endsOn:startsOn,state:'DRAFT',revision:0},
    ]):respond(403,{});
    if(school===off)return respond(403,{});
    if(event!==eventId)return respond(404,{});
    if(context&&method==='GET')return respond(200,{eventId,title,startsOn});
    if(method==='GET')return canReadCapacity?respond(200,bySchool.get(school)??{
      enabled:false,capacity:null,reserved:0,opensOn:null,closesOn:null,revision:0,schoolToday,
    }):respond(403,{});
    if(method!=='PUT'||context)return respond(405,{});
    if(!canManageCapacity)return respond(403,{});
    const body=JSON.parse(await read(request));call.body=body;
    const original=bySchool.get(school);
    if(body.expectedRevision!==(original?.revision??0)||body.capacity<(original?.reserved??0))return respond(409,{});
    if(!Number.isInteger(body.capacity)||body.capacity<=0||body.capacity>1000||body.opensOn>body.closesOn||body.closesOn>=startsOn)return respond(400,{});
    const revision=(original?.revision??0)+1;
    bySchool.set(school,{enabled:body.enabled,capacity:body.capacity,reserved:original?.reserved??0,opensOn:body.opensOn,
      closesOn:body.closesOn,revision,schoolToday});
    return respond(200,{eventId,revision});
  }
  return {api,memberSchools,health:json=>json(200,trace)};
}
