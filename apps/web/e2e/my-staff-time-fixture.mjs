// TEST ONLY: fixed synthetic own staff-time records, never connected to a real school.
export function createOwnStaffTimeFixture() {
  const school='f410e65c-ac9c-47a8-b6b2-000000000001';
  const initialDay='2026-11-27',prior='2026-11-26';
  const dayId='f410e65c-ac9c-47a8-b6b2-000000000002';
  const priorId='f410e65c-ac9c-47a8-b6b2-000000000003';
  const zone='Asia/Kolkata';
  const records=new Map(), operations=new Map();
  let mode='off', today=initialDay, timezone=zone, events=[];
  const reset=()=>{
    today=initialDay;timezone=zone;events=[];records.clear();operations.clear();
    records.set(prior,{id:priorId,day:prior,timezone:zone,state:'OPEN',checkedInAt:prior+'T03:00:00Z',checkedOutAt:null});
  };
  reset();
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'fictional-own-staff-time',displayName:'Fictional Own Staff Time School',permissions:['staff_time.self']}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','enabled','disabled','commit-uncertain'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset)reset();
        if(body.rollover)today='2026-11-28';
        if(body.changeZone)timezone='Asia/Singapore';
      }
      return json(200,{events,records:[...records.values()],today,timezone});
    },
    async handle({path,request,read,json,accessToken}){
      const base='/api/v1/schools/'+school+'/my-staff-time';
      if(!path.pathname.startsWith(base+'/'))return false;
      const route=path.pathname.slice(base.length);
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'||mode==='disabled'){json(403,{});return true;}
      if(route==='/capabilities'){
        json(request.method==='GET'?200:405,{enabled:true,schoolToday:today,timezone});return true;
      }
      const matched=route.match(/^\/days\/(\d{4}-\d{2}-\d{2})(?:\/(check-in|check-out))?$/);
      if(!matched){json(404,{});return true;}
      const [,day,command]=matched;
      if(!command){
        events.push({method:request.method,day});
        const row=records.get(day);
        json(request.method!=='GET'?405:row?200:404,row??{});return true;
      }
      if(request.method!=='PUT'){json(405,{});return true;}
      const body=JSON.parse(await read(request));
      if(!body.operationId||Object.keys(body).length!==1){json(400,{});return true;}
      const action=command==='check-in'?'CHECK_IN':'CHECK_OUT';
      events.push({method:'PUT',day,action,operationId:body.operationId});
      if(today!==day){json(409,{});return true;}
      const replay=operations.get(body.operationId);
      if(replay){
        if(replay.day!==day||replay.action!==action){json(409,{});return true;}
        json(200,replay);return true;
      }
      const previous=records.get(day);
      if((action==='CHECK_IN'&&previous)||(action==='CHECK_OUT'&&(!previous||previous.state!=='OPEN'||previous.timezone!==timezone))){
        json(409,{});return true;
      }
      const occurredAt=day+(action==='CHECK_IN'?'T03:15:00Z':'T10:30:00Z');
      const id=previous?.id??dayId;
      const receipt={id,operationId:body.operationId,day,action,occurredAt};
      records.set(day,action==='CHECK_IN'
        ? {id,day,timezone,state:'OPEN',checkedInAt:occurredAt,checkedOutAt:null}
        : {...previous,state:'CLOSED',checkedOutAt:occurredAt});
      operations.set(body.operationId,receipt);
      json(mode==='commit-uncertain'?503:201, mode==='commit-uncertain'?{}:receipt);
      return true;
    },
  };
}
