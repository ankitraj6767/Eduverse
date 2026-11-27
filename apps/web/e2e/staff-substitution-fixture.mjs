// TEST ONLY: exact dated staff teacher substitution, no own/HR/academic routes.
const publisher='07de2964-dec4-4fdb-aac0-35ba8990de75';
const author='1033d53d-e64a-49a3-bc01-d7e03a143eb5';
const distinctBlocked='62abe564-6c45-4f16-8c04-7cd3846b6ff2';
const off='a88874d8-d65b-4d28-9cda-da55876685ec';
const conflict='d7752b6e-7a39-4d53-9676-56002e785bdc';
const period='4e534e9a-13f7-4258-94cc-8d0c85fe56b5';
const cls='2ef7865d-8a2b-4be3-ac0d-eae1d84bb22b';
const term='7dd0ff1e-c170-4735-adfa-59483ba92974';
const year='9ecaf3ea-a469-450a-90f0-94081b67153d';
const candidate='17ee09e9-5af7-477b-8ea3-e939cc2bcc49';
const record='4bc91ea3-294d-4ca1-8f96-894e4178f7a7';
const created='d0616908-e3ac-46dd-9130-a01f5d240f40';
const campuses=[publisher,author,distinctBlocked,off,conflict];
const timezone='Asia/Kolkata',schoolToday='2090-01-15',coverOn='2090-02-02';
const candidateLabel='Fictional <b>Coverage Teacher</b>';
const permissions=school=>({canRead:school!==author,canDraft:school===author,canPublish:school!==author,canCover:false});
const initial={id:record,candidateId:candidate,candidateLabel,coverOn,timezone,state:'DRAFT',revision:0};

export function createStaffSubstitutionFixture(){
  const trace=[],rowsBySchool=new Map(campuses.map(s=>[s,new Map(s===author?[]:[[record,initial]])]));
  const memberSchools=campuses.map((id,i)=>{
    const {canRead,canDraft,canPublish}=permissions(id);
    return {id,slug:'fictional-staff-substitution-'+i,displayName:'Fictional Cover School '+i,permissions:[
      ...(canRead?['timetable_substitutions.read']:[]),...(canDraft?['timetable_substitutions.draft']:[]),
      ...(canPublish?['timetable_substitutions.publish']:[]),
    ]};
  });
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(timetable-substitutions\/capabilities|academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/timetable\/([0-9a-f-]+)\/substitutions\/(\d{4}-\d{2}-\d{2})(?:\/(context|candidates|[0-9a-f-]+)(?:\/(state|actions))?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,operation,pickedYear,pickedClass,pickedTerm,pickedPeriod,date,id,action]=match,method=request.method;
    const call={school,operation,date,id,action,method};trace.push(call);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(school===off)return reply(403,{});
    const caps=permissions(school);
    if(operation==='timetable-substitutions/capabilities')return reply(200,{...caps,schoolToday,timezone});
    if(pickedYear!==year||pickedClass!==cls||pickedTerm!==term||pickedPeriod!==period||date!==coverOn)return reply(404,{});
    if(id==='context'&&method==='GET')return caps.canRead||caps.canDraft?
      reply(200,{coverOn,startsAt:'12:00',endsAt:'13:00',timezone,classLabel:'Fictional class',subjectLabel:'Fictional algebra',canDraftHere:caps.canDraft}):reply(403,{});
    if(id==='candidates'&&method==='GET')return caps.canDraft?reply(200,[{id:candidate,label:candidateLabel}]):reply(403,{});
    const rows=rowsBySchool.get(school),row=rows.get(id);
    const receipt=({id,state,revision})=>({id,state,revision});
    if(method==='GET'){
      if(!caps.canRead)return reply(403,{});
      if(action==='actions'){
        if(!row)return reply(404,{});
        return reply(200,{canAssign:row.state==='DRAFT'&&caps.canPublish&&school!==distinctBlocked,
          canCancel:row.state==='ASSIGNED'&&caps.canPublish});
      }
      if(id)return row?reply(200,row):reply(404,{});
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return reply(200,[...rows.values()].filter(item=>item.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit));
    }
    const body=JSON.parse(await read(request));call.body=body;
    if(method==='POST'&&!id){
      if(!caps.canDraft)return reply(403,{});
      if(body.candidateId!==candidate)return reply(404,{});
      if(rows.has(created))return reply(409,{});
      const saved={...initial,id:created};rows.set(created,saved);
      return reply(201,receipt(saved));
    }
    if(method==='PUT'&&action==='state'){
      if(!caps.canPublish)return reply(403,{});
      if(!row)return reply(404,{});
      if(row.revision!==body.expectedRevision||row.state==='CANCELLED'||school===conflict||school===distinctBlocked||
        (body.state==='ASSIGNED'&&row.state!=='DRAFT')||(body.state==='CANCELLED'&&row.state!=='ASSIGNED'))return reply(409,{});
      const saved={...row,state:body.state,revision:row.revision+1};rows.set(id,saved);
      return reply(200,receipt(saved));
    }
    return reply(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
