// TEST ONLY: private synthetic follow-ups, no real staff, messages or notifications.
export function createOperationalFollowUpsFixture(){
  const school='f90a0000-0000-4000-8000-000000000001';
  const base='/api/v1/schools/'+school+'/staff-followups';
  const initialDay='2026-11-27',initialLatest='2027-02-25',initialZone='Asia/Kolkata';
  const id=(n)=>'f90a0000-0000-4000-8000-'+String(n).padStart(12,'0');
  const choices=['CHECK_SHARED_EQUIPMENT','PREPARE_SHARED_MATERIALS','REVIEW_ROOM_SETUP','REVIEW_SUPPLY_LEVEL','CHECK_RESOURCE_RETURN'];
  let mode='off',rows=[],events=[],operations=new Map(),schoolToday=initialDay,latestDueOn=initialLatest,timezone=initialZone;
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-operational-follow-ups',displayName:'Synthetic Follow-up School',
      permissions:mode==='revoked'?[]:['staff_followups.own']}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','enabled','paginated','denied','revoked'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){
          rows=mode==='paginated'?Array.from({length:31},(_,i)=>({id:id(i+10),kind:i===30?'CHECK_RESOURCE_RETURN':'REVIEW_ROOM_SETUP',
            priority:'NORMAL',dueOn:initialDay,timezone:initialZone,state:'OPEN',revision:1})):[];
          events=[];operations=new Map();schoolToday=initialDay;latestDueOn=initialLatest;timezone=initialZone;
        }
        if(body.changeZone)timezone='Asia/Singapore';
        if(body.nextDay){schoolToday='2026-11-28';latestDueOn='2027-02-26';}
        if(body.external&&rows.length){
          rows[0]={...rows[0],state:'DISMISSED',revision:2};
        }
      }
      return json(200,{rows,events,schoolToday,latestDueOn,timezone});
    },
    async handle({path,request,read,json,accessToken}){
      if(!path.pathname.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken||!['enabled','paginated'].includes(mode)){json(403,{});return true;}
      const route=path.pathname.slice(base.length);
      if(route==='/capabilities'){
        json(200,{schoolToday,timezone,latestDueOn},{'Cache-Control':'no-store'});return true;
      }
      if(route==='/mine'&&request.method==='GET'){
        const state=path.searchParams.get('state'),limit=Number(path.searchParams.get('limit'));
        const afterDueOn=path.searchParams.get('afterDueOn'),afterId=path.searchParams.get('afterId');
        events.push({method:'GET',target:'list',state,afterDueOn,afterId,limit});
        if(!['OPEN','COMPLETED','DISMISSED'].includes(state)||!limit||Boolean(afterDueOn)!==Boolean(afterId)){json(400,{});return true;}
        const key=(item)=>item.dueOn+'|'+item.id;
        const after=afterDueOn?afterDueOn+'|'+afterId:'';
        json(200,rows.filter((item)=>item.state===state&&key(item)>after).sort((a,b)=>key(a).localeCompare(key(b))).slice(0,limit),{'Cache-Control':'no-store'});
        return true;
      }
      if(route==='/mine'&&request.method==='POST'){
        const body=JSON.parse(await read(request));
        events.push({method:'POST',target:'create',body});
        if(!body.operationId||!choices.includes(body.kind)||!['NORMAL','HIGH'].includes(body.priority)||Object.keys(body).length!==6){
          json(400,{});return true;
        }
        if(operations.has(body.operationId)){json(409,{});return true;}
        if(body.expectedSchoolDay!==schoolToday||body.expectedTimezone!==timezone||body.dueOn<schoolToday||body.dueOn>latestDueOn){
          json(409,{});return true;
        }
        const row={id:id(100+rows.length),kind:body.kind,priority:body.priority,dueOn:body.dueOn,timezone,state:'OPEN',revision:1};
        rows.push(row);operations.set(body.operationId,row.id);
        json(201,row);return true;
      }
      const exact=route.match(/^\/mine\/([0-9a-f-]+)(\/state)?$/);
      if(!exact){json(404,{});return true;}
      const row=rows.find(({id})=>id===exact[1]);
      if(!row){json(404,{});return true;}
      if(!exact[2]&&request.method==='GET'){
        events.push({method:'GET',target:'detail'});json(200,row,{'Cache-Control':'no-store'});return true;
      }
      if(!exact[2]||request.method!=='PUT'){json(405,{});return true;}
      const body=JSON.parse(await read(request));
      events.push({method:'PUT',target:'state',body});
      if(row.state!=='OPEN'||body.expectedRevision!==row.revision||!['COMPLETED','DISMISSED'].includes(body.state)){
        json(409,{});return true;
      }
      row.state=body.state;row.revision=2;
      json(200,{id:row.id,state:row.state,revision:row.revision});return true;
    },
  };
}
