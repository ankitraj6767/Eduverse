// TEST ONLY: synthetic own maintenance scope and exact receipts. Not part of the deployed app.
const category='09cbfc22-552a-4300-9ec3-000000000001';
const facility='cb0670ce-3647-4a76-8cbd-000000000001';
const idFor=(index)=>'45c8dee2-3dc9-47a2-9ae3-'+String(index).padStart(12,'0');
const date='2026-11-27T12:00:00Z';
const issue=(index, fields={})=>({id:idFor(index),kind:index===1?'LIGHTING':'SURFACE',
  summary:'Synthetic physical issue '+index,state:'OPEN',revision:0,reportedAt:date,changedAt:date,
  reporterLabel:'fixture-maintenance-private-reporter',...fields});
export function createMyFacilityMaintenanceFixture({school,accessToken}) {
  const calls=[];
  let mode=null,rows=[],operations=new Map();
  const tracePath='/health/my-facility-maintenance';
  async function health(request,read,json) {
    if(request.method==='GET')return json(200,calls);
    if(request.method!=='POST')return json(405,{});
    const input=JSON.parse(await read(request));
    if(![null,'on','off','ambiguous','stale','status-outage','status-mismatch','cancel-review-partial'].includes(input.mode))return json(400,{});
    mode=input.mode;
    if(input.reset) {calls.length=0;rows=input.seed?Array.from({length:25},(_,index)=>issue(index+1)):[];operations=new Map();}
    if(input.advanceOwnStatus===true&&mode==='on') {
      const current=rows.find((row)=>row.id===idFor(1)&&row.state==='OPEN');
      if(!current)return json(409,{});
      Object.assign(current,{state:'TRIAGED',revision:1,changedAt:'2026-11-27T12:01:00Z'});
    }
    return json(200,{mode});
  }
  async function api(path,request,read,json) {
    if(mode===null)return false;
    const cap=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/maintenance\/capabilities$/);
    const observed=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/categories\/([0-9a-f-]+)\/items\/([0-9a-f-]+)\/maintenance\/my-requests\/recorded-observation$/);
    const exact=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/categories\/([0-9a-f-]+)\/items\/([0-9a-f-]+)\/maintenance\/my-requests(?:\/([0-9a-f-]+)(?:\/(cancellation))?)?$/);
    if((cap??observed??exact)?.[1]!==school)return false;
    const response=(status,body={})=>{json(status,body,{'Cache-Control':'no-store'});return true;};
    if(mode==='off'||request.headers.authorization!=='Bearer '+accessToken())return response(403);
    if(cap)return response(200,{canReport:true,canRead:false,canManage:false});
    const [,,cat,place,id,cancellation]=observed??exact;
    if(cat!==category||place!==facility)return response(404);
    if(observed) {
      if(request.method!=='POST'||path.search||request.headers['content-type']!=='application/json')return response(400);
      const input=JSON.parse(await read(request));
      calls.push({action:'observe',input});
      if(!input||typeof input!=='object'||Object.keys(input).sort().join(',')!=='kind,operationId,summary'||
        !['LIGHTING','PLUMBING','HVAC','EQUIPMENT','FURNISHINGS','SURFACE','OTHER'].includes(input.kind)||
        !/^[0-9a-f-]{36}$/.test(input.operationId??'')||typeof input.summary!=='string')return response(400);
      const prior=operations.get(input.operationId);
      if(!prior||prior.input.kind!==input.kind||prior.input.summary!==input.summary)return response(404);
      const current=rows.find(row=>row.id===prior.receipt.id);
      return current?response(200,{id:current.id,state:current.state,revision:current.revision}):response(404);
    }
    if(request.method==='GET') {
      calls.push({action:id?'read-exact':'read'});
      if(id) {
        const found=rows.find((row)=>row.id===id);
        if(found&&id===idFor(1)&&mode==='cancel-review-partial')return response(206,found);
        if(found&&id===idFor(1)&&mode==='status-outage')return response(503);
        if(found&&id===idFor(1)&&mode==='status-mismatch')return response(200,{...found,id:idFor(2)});
        if(found&&mode==='ambiguous'&&Array.from(operations.values()).some(operation=>operation.receipt.id===found.id)) {
          const {reporterLabel,...record}=found;
          return response(200,record);
        }
        return found?response(200,found):response(404);
      }
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??'30');
      return response(200,rows.filter((row)=>row.id>after).slice(0,limit));
    }
    const input=JSON.parse(await read(request));
    if(!id&&request.method==='POST') {
      calls.push({action:'report',input});
      if(!/^[0-9a-f-]{36}$/.test(input.operationId??'')||typeof input.summary!=='string')return response(400);
      const prior=operations.get(input.operationId);
      if(prior)return JSON.stringify(prior.input)===JSON.stringify(input)?response(200,prior.receipt):response(409);
      const made=issue(40,{kind:input.kind,summary:input.summary});
      rows.push(made);
      const receipt={id:made.id,state:'OPEN',revision:0};
      operations.set(input.operationId,{input,receipt});
      return mode==='ambiguous'?response(503):response(201,receipt);
    }
    if(cancellation&&request.method==='PUT') {
      calls.push({action:'cancel',input});
      const current=rows.find((row)=>row.id===id);
      if(!current)return response(404);
      if(mode==='stale'&&current.state==='OPEN')Object.assign(current,{state:'TRIAGED',revision:1,changedAt:'2026-11-27T12:01:00Z'});
      if(current.state!=='OPEN'||current.revision!==input.expectedRevision)return response(409);
      Object.assign(current,{state:'CANCELLED',revision:1,changedAt:'2026-11-27T12:02:00Z'});
      return response(200,{id:current.id,state:current.state,revision:current.revision});
    }
    return response(405);
  }
  const grants=authorization=>mode==='ambiguous'&&authorization==='Bearer '+accessToken()?['facilities.maintenance.report']:[];
  return {tracePath,health,api,grants};
}
