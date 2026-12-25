// TEST ONLY. Opt-in disposable memberships behind the local fixture OIDC flow.
const actorCookie='fixture-transport-service-day=';
const school='932d9be1-a825-492b-a583-3c25cd620b8b';
const route='11c59e30-74b4-4c47-8eb2-049ef8a59cd0';
const day='2026-11-26',timezone='Pacific/Auckland';
const root='/api/v1/schools/'+school+'/transport';
const traces='/health/transport-route-service-day';

export function createTransportRouteServiceDayFixture(){
  const roles=new Map(['joint','route-only','joint-late-revoke'].map(label=>[label,{
    token:'synthetic-route-service-day-'+crypto.randomUUID(),subject:'synthetic-route-service-day-'+label,
    permissions:['transport.routes.assigned',...(label!=='route-only'?['transport.trips.assigned']:[])],
  }]));
  const trace=[];
  // Separate synthetic peer grant keeps generic capability current when the selected route is revoked.
  const peerRoute='11c59e30-74b4-4c47-8eb2-049ef8a59cd1';
  const lateGrants=new Set([route,peerRoute]);
  let revokeAfterPoint=true,lateGrantEpoch=0;
  const published={route:{id:route,code:'DAY-QA',label:'Fixture exact service-day route',state:'PUBLISHED',revision:4},
    stops:[{id:'8385a350-62d8-44bb-841e-0a68599ac5ee',label:'Fictional timing point',position:1,pickup:'08:15',dropOff:'16:15'}]};
  const records=[
    {id:'032d9fc4-70a1-4c09-a28d-f32fd8c5603d',serviceOn:day,state:'STARTED',direction:'PICKUP',revision:1},
    {id:'7b55fb87-7378-470d-a88c-66bc834e1fdd',serviceOn:day,state:'CANCELLED',direction:'DROP_OFF',revision:2},
    {id:'9eea85a3-5162-4993-a2e1-40b30f19d70b',serviceOn:'2026-11-27',state:'READY',direction:'DROP_OFF',revision:0},
  ];
  function selected(request){
    const variant=(request.headers.cookie??'').split(/;\s*/).filter(part=>part.startsWith(actorCookie));
    if(!variant.length)return undefined;
    if(variant.length!==1)return null;
    const name=variant[0].slice(actorCookie.length);
    return roles.has(name)?name:null;
  }
  function api(path,request,response,json){
    const caller=[...roles].find(([,actor])=>request.headers.authorization==='Bearer '+actor.token);
    const result=(status,value)=>{response.setHeader('Cache-Control','no-store');json(status,value);return true;};
    const method=request.method;
    if(path.pathname===traces){
      if(method==='GET')return result(200,trace);
      if(method==='POST'&&path.search==='?reset=true'){
        lateGrants.add(route);lateGrants.add(peerRoute);revokeAfterPoint=true;lateGrantEpoch=0;return result(200,{});
      }
      if(method==='POST'&&path.search==='?regrant=true'){
        lateGrants.add(route);revokeAfterPoint=false;lateGrantEpoch++;return result(200,{});
      }
      return result(405,{});
    }
    if(!caller){
      if(path.pathname===root||path.pathname.startsWith(root+'/'))return result(401,{});
      return false;
    }
    const [actor,identity]=caller;
    if(!path.pathname.startsWith('/api/v1/'))return false;
    if(path.pathname==='/api/v1/me/schools')return method==='GET'
      ?result(200,[{id:school,slug:'fixture-route-service-day',displayName:'Fixture Route Service Day School',permissions:identity.permissions}])
      :result(405,{});
    if(!path.pathname.startsWith(root+'/'))return result(404,{});
    const operation=path.pathname.slice(root.length);
    trace.push({actor,method,operation,query:path.search.slice(1)});
    if(method!=='GET')return result(405,{});
    if(operation==='/route-capabilities'&&path.search==='?assignedOnly=true')
      return result(200,{canRead:true,canManage:false,timezone});
    if(operation==='/routes/'+route&&path.search==='?assignedOnly=true')return result(200,published);
    if(operation==='/trip-capabilities'||operation==='/assigned-trip-capabilities')
      return actor!=='route-only'&&(actor!=='joint-late-revoke'||lateGrants.size>0)?result(200,{canRead:true,canPlan:false,schoolToday:day,timezone}):result(403,{});
    if(operation.startsWith('/assigned-routes/'+route+'/trips/')){
      if(actor==='route-only'||path.search)return result(403,{});
      if(actor==='joint-late-revoke'&&!lateGrants.has(route))return result(404,{});
      const id=operation.split('/').at(-1);
      // Old STARTED/CANCELLED fixture trips precede the new grant epoch. The
      // native assigned lane does not reopen them after regrant.
      const row=records.find(row=>row.id===id&&row.serviceOn===day&&
        (actor!=='joint-late-revoke'||lateGrantEpoch===0||row.state==='READY'));
      if(row&&actor==='joint-late-revoke'&&revokeAfterPoint){lateGrants.delete(route);revokeAfterPoint=false;}
      return row?result(200,row):result(404,{});
    }
    if(operation==='/routes/'+route+'/trips'){
      if(actor==='route-only'||(actor==='joint-late-revoke'&&!lateGrants.has(route)))return result(403,{});
      const {from,to,limit}=Object.fromEntries(path.searchParams);
      if(from!==day||to!==day||limit!=='3'||[...path.searchParams].length!==3)return result(400,{});
      return result(200,records.filter(row=>row.serviceOn>=from&&row.serviceOn<=to&&
        (actor!=='joint-late-revoke'||lateGrantEpoch===0||row.state==='READY')));
    }
    return result(404,{});
  }
  return {selected,identity:name=>roles.get(name),api};
}
