// TEST ONLY: separate staff survey administration fixture, not personal ballots.
const both='0a30c4a2-9d34-4df3-9c46-d34b2e50a024';
const author='dcc79de1-a566-49ab-a240-0f85fb51eb6a';
const reader='62bbcc9f-c994-4075-a395-142af9d65c4d';
const disabled='79925e7f-458c-4d2c-8f97-04899fb26a98';
const closedId='df62e984-fa6c-4982-b3e2-77385dae6ac7';
const openId='514a62ad-6a00-4038-9ec1-b0cc7d3d0a70';
const newId='6c5c549f-b9df-40ba-a0f9-e7ad1fadb1a6';
const campuses=[both,author,reader,disabled];
const authorGuidance='Ask about school work only. Do not include student or staff names, contact details, health information, or other sensitive personal information.';
const privacyNotice='Confidential, not anonymous. Your staff account is used to prevent duplicate responses. Only sufficiently large combined results are available to authorized staff.';
const questions=[{prompt:'Fictional meeting cadence?',choices:['Daily','Weekly','Monthly']},
  {prompt:'Fictional room timing?',choices:['Morning','Evening']}];

export function createStaffSurveyAdminFixture(){
  const trace=[];
  const memberSchools=campuses.map((id,i)=>({id,displayName:'Fictional Survey School '+i,slug:'fictional-survey-'+i,
    permissions:[...(id!==reader?['surveys.manage']:[]),...(id!==author?['surveys.results.read']:[])],
  }));
  const bySchool=new Map(campuses.map(school=>[school,new Map([
    [closedId,{id:closedId,title:'Fictional <b>survey</b>',state:'CLOSED',revision:2,questions}],
    [openId,{id:openId,title:'Fictional open survey',state:'OPEN',revision:1,questions}],
  ])]));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/staff-surveys(?:\/(capabilities|[0-9a-f-]+)(?:\/(results|state))?)?$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,id,op]=match,method=request.method,event={school,id,op,method};
    trace.push(event);
    const result=(status,body)=>{json(status,body);return true;};
    const receipt=({id,state,revision})=>({id,state,revision});
    response.setHeader('Cache-Control','no-store');
    if(school===disabled)return result(403,{});
    const canManage=school!==reader,canReadResults=school!==author;
    if(id==='capabilities'&&!op&&method==='GET')return result(200,{canManage,canRespond:false,canReadResults,privacyNotice,authorGuidance});
    const rows=bySchool.get(school),row=rows.get(id);
    if(op==='results'&&method==='GET'){
      if(!canReadResults)return result(403,{});
      if(!row||row.state!=='CLOSED')return result(404,{});
      return result(200,{id,title:row.title,privacyNotice,questions:row.questions.map((q,questionIndex)=>({
        questionIndex,prompt:q.prompt,status:id===closedId&&questionIndex===0?'AVAILABLE':'SUPPRESSED',
        counts:id===closedId&&questionIndex===0?q.choices.map((label,choiceIndex)=>({choiceIndex,label,count:[6,5,0][choiceIndex]})):null,
      }))});
    }
    if(!canManage)return result(403,{});
    if(method==='GET'&&!op){
      if(id)return row?result(200,row):result(404,{});
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return result(200,[...rows.values()].filter(r=>r.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit)
        .map(({questions:_questions,...summary})=>summary));
    }
    if(method==='POST'&&!id){
      if(rows.has(newId))return result(409,{});
      const input=JSON.parse(await read(request));event.body=input;
      const saved={id:newId,state:'DRAFT',revision:0,title:input.title,questions:input.questions};
      rows.set(newId,saved);
      return result(201,receipt(saved));
    }
    if(method==='PUT'&&id&&(!op||op==='state')){
      if(!row)return result(404,{});
      const input=JSON.parse(await read(request));event.body=input;
      if(row.revision!==input.expectedRevision||
        (!op&&row.state!=='DRAFT')||(op==='state'&&!(row.state==='DRAFT'&&input.state==='OPEN'||row.state==='OPEN'&&input.state==='CLOSED')))return result(409,{});
      const saved={...row,revision:row.revision+1,...(op?{state:input.state}:{title:input.title,questions:input.questions})};
      rows.set(id,saved);return result(200,receipt(saved));
    }
    return result(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
