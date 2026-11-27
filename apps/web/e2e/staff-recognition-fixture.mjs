// TEST ONLY: exact positive student recognition, synthetic staff scopes only.
const review='4e9f72f6-2b19-4346-9b74-e4198cc817df';
const author='2ce4b57c-8608-437c-a24b-69fdde0a4012';
const publish='c0ae4572-9a2c-4933-9605-ef9c684b71bf';
const disabled='4b2bf238-7dd5-41cc-85f0-d8026a537c75';
const distinctBlocked='718c699a-5cd3-4ad3-9b97-7157ebbae73b';
const student='d11b970b-945d-4e1d-a3f8-9d3c711418cd';
const academicYearId='621ce0cc-fd87-458f-bf70-066cb7cff097';
const record='d4bc9f77-6dd5-4651-9b98-8a9af892b2eb';
const created='87911849-0354-462d-8d12-ee82d723edfa';
const schools=[review,author,publish,disabled,distinctBlocked];
const schoolToday='2090-01-10';
const titleGuidance='Use one short, positive achievement title. Do not include names, marks, rankings, behavior or discipline, counselling, health information, or other sensitive personal details.';
const placement={academicYearLabel:'2090',classLabel:'Fictional class',section:'B'};
const initial={id:record,state:'DRAFT',revision:0,kind:'SERVICE',title:'Fictional <b>community help</b>',releasedOn:null,recordedOn:schoolToday,...placement};

export function createStaffRecognitionFixture(){
  const trace=[];
  const flags=school=>({canRead:[review,disabled,distinctBlocked].includes(school),canDraft:school===author,
    canReview:[review,distinctBlocked].includes(school),canPublish:school===publish});
  const memberSchools=schools.map((id,index)=>{
    const caps=flags(id);
    return {id,slug:'fictional-recognition-'+index,displayName:'Fictional Recognition School '+index,
      permissions:[...(caps.canRead?['recognition.records.read']:[]),...(caps.canDraft?['recognition.draft']:[]),
        ...(caps.canReview?['recognition.review']:[]),...(caps.canPublish?['recognition.publish']:[])]};
  });
  const bySchool=new Map(schools.map(school=>[school,new Map(school===author?[]:[[record,school===publish?
    {...initial,state:'APPROVED',revision:1}:initial]])]));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(recognition\/capabilities|students\/([0-9a-f-]+)\/recognition(?:\/(draft-context|[0-9a-f-]+)(?:\/(state|actions))?)?)$/);
    if(!match||!schools.includes(match[1]))return false;
    const [,school,op,learner,id,action]=match,method=request.method,event={school,op,learner,id,action,method};
    trace.push(event);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(school===disabled)return reply(403,{});
    const caps=flags(school);
    if(op==='recognition/capabilities'&&method==='GET')return reply(200,{...caps,schoolToday,titleGuidance});
    if(learner!==student)return reply(404,{});
    if(id==='draft-context'&&!action&&method==='GET')return caps.canDraft?reply(200,{placements:[{academicYearId,...placement}]}):reply(403,{});
    const rows=bySchool.get(school),row=rows.get(id),receipt=({id,state,revision})=>({id,state,revision});
    if(method==='GET'){
      if(!caps.canRead)return reply(403,{});
      if(action==='actions'){
        if(!caps.canReview&&!caps.canPublish)return reply(403,{});
        if(!row)return reply(404,{});
        const ok=row.state==='DRAFT'&&school!==distinctBlocked;
        return reply(200,{canApprove:ok,canDecline:ok,canRelease:false,canWithdraw:false});
      }
      if(id)return row?reply(200,row):reply(404,{});
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return reply(200,[...rows.values()].filter(item=>item.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit));
    }
    if(method==='POST'&&!id){
      if(!caps.canDraft)return reply(403,{});
      const input=JSON.parse(await read(request));event.body=input;
      if(input.academicYearId!==academicYearId)return reply(404,{});
      const saved={...initial,id:created,title:input.title,kind:input.kind};rows.set(created,saved);
      return reply(201,receipt(saved));
    }
    if(method==='PUT'&&action==='state'){
      const input=JSON.parse(await read(request));event.body=input;
      const reviewing=input.state==='APPROVED'||input.state==='DECLINED';
      if(reviewing?!caps.canReview:!caps.canPublish)return reply(403,{});
      if(!row)return reply(404,{});
      const expected=reviewing?'DRAFT':input.state==='RELEASED'?'APPROVED':'RELEASED';
      if(school===distinctBlocked||row.state!==expected||row.revision!==input.expectedRevision)return reply(409,{});
      const saved={...row,state:input.state,revision:row.revision+1,
        releasedOn:input.state==='RELEASED'?schoolToday:row.releasedOn};
      rows.set(id,saved);return reply(200,receipt(saved));
    }
    return reply(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
