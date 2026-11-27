// TEST ONLY: synthetic admin roles, frozen documents and exact current closure.
const full='8cf3f079-16e8-4ea3-a7e8-15aa87f6551f';
const config='991c5371-2f7c-42c1-bf3a-af3bc2742ade';
const closer='c5836778-24cc-47b1-824e-9fb4071d5309';
const incomplete='1734d20a-5dc6-4306-8a66-75e4899475ad';
const off='c1c16c50-23b7-4df7-8a02-500a730019a3';
const templateId='a8617d8e-72c2-48b3-a9a6-b2116913a656';
const runId='d02d9926-6007-477a-adec-8200556aeb08';
const newId='7ed61f4c-39ba-4e12-a449-620cec3d56c9';
const campuses=[full,config,closer,incomplete,off];
const schoolToday='2090-01-10',templateKind='CLOSING';
const items=['WORKSPACE_TIDIED','NEXT_DAY_SETUP_READY'];
const permissions=school=>({canRead:[full,incomplete,off].includes(school),canConfigure:[full,config,off].includes(school),
  canComplete:false,canClose:school!==config});
export function createChecklistAdminFixture(){
  const trace=[];
  const memberSchools=campuses.map((id,i)=>{
    const {canRead,canConfigure,canClose}=permissions(id);
    return {id,slug:'fictional-operational-admin-'+i,displayName:'Fictional Routine School '+i,permissions:[
      ...(canRead?['operational_checklists.read']:[]),...(canConfigure?['operational_checklists.configure']:[]),...(canClose?['operational_checklists.close']:[]),
    ]};
  });
  const templates=new Map(campuses.map(school=>[school,new Map([[templateKind,{id:templateId,kind:templateKind,
    revision:2,version:2,state:'ACTIVE',itemCodes:items}]])]));
  const runs=new Map(campuses.map(school=>[school,{id:runId,kind:templateKind,day:schoolToday,templateVersion:1,state:'OPEN',revision:4,
    items:items.map((code,i)=>({code,checked:school!==incomplete||i===0}))}]));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/operational-checklists\/(capabilities|templates(?:\/([A-Z_]+)(?:\/(retire|days\/(\d{4}-\d{2}-\d{2})(?:\/(close))?))?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,kind,action,day,close]=match,method=request.method,call={school,op,kind,action,day,method};
    trace.push(call);
    const respond=(status,body)=>{json(status,body);return true;};
    const receipt=({id,revision,state})=>({id,revision,state});
    response.setHeader('Cache-Control','no-store');
    if(school===off)return respond(403,{});
    const caps=permissions(school),rows=templates.get(school),template=rows.get(kind),run=runs.get(school);
    if(op==='capabilities'&&method==='GET')return respond(200,{...caps,schoolToday});
    if(method==='GET'){
      if(!caps.canRead)return respond(403,{});
      if(op==='templates')return respond(200,[...rows.values()].sort((a,b)=>a.kind.localeCompare(b.kind)));
      if(day===schoolToday&&kind===templateKind&&!close)return respond(200,run);
      return respond(404,{});
    }
    const body=JSON.parse(await read(request));call.body=body;
    if(method==='PUT'&&!action&&kind){
      if(!caps.canConfigure)return respond(403,{});
      if((template?.revision??0)!==body.expectedRevision||template?.state==='RETIRED')return respond(409,{});
      if(template&&JSON.stringify(template.itemCodes)===JSON.stringify(body.itemCodes))return respond(200,receipt(template));
      const revision=(template?.revision??0)+1;
      const updated={id:template?.id??newId,kind,revision,version:revision,state:'ACTIVE',itemCodes:body.itemCodes};
      rows.set(kind,updated);return respond(200,receipt(updated));
    }
    if(method==='POST'&&action==='retire'){
      if(!caps.canConfigure)return respond(403,{});
      if(!template||template.revision!==body.expectedRevision||template.state!=='ACTIVE')return respond(409,{});
      const retired={...template,state:'RETIRED',revision:template.revision+1};
      rows.set(kind,retired);return respond(200,receipt(retired));
    }
    if(method==='POST'&&close==='close'){
      if(!caps.canClose)return respond(403,{});
      if(kind!==templateKind||day!==schoolToday||run.revision!==body.expectedRevision||run.state!=='OPEN'||run.items.some(row=>!row.checked))
        return respond(409,{});
      const closed={...run,state:'CLOSED',revision:run.revision+1};runs.set(school,closed);
      return respond(200,receipt(closed));
    }
    return respond(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
