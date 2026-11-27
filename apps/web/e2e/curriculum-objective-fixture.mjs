// TEST ONLY: isolated exact academic scope and synthetic objective snapshots.
const author='f741cc80-cf39-4fbb-a5d5-fd90df2c6500',publisher='62eebe08-918e-4240-bdab-faf7cdf9f9de',
  reader='d9d38886-3415-49bc-94ba-1263787a1e2e',publishOnly='37ee08a0-e3da-45d8-87b1-ded0ec528f5a',
  off='9da69572-bee8-44bf-a37b-dc8130ae92da';
const yearId='f49f67e7-b314-4f7f-9347-8797a95d4b7a',classId='77142b64-3ebf-4202-a417-fc4c5e00d9fa',termId='41663625-d43c-4505-88dd-7e70bfc70a21',
  subjectId='84a7c6f6-6774-41eb-a33f-0de9c92e1d21',snapshotId='e036b35f-b070-44ef-974c-ff774849110c',
  published='991b4f33-91e5-4419-860a-e5f6bed6bedc',created='ff63519c-44b3-4f47-985e-64d8377fbceb';
const campuses=[author,publisher,reader,publishOnly,off];
const scope={academicYearLabel:'2090',termLabel:'Fictional term',classLabel:'Fictional class',section:'A',subjectCode:'MATH',subjectLabel:'Fictional mathematics'};
const oldPublished={snapshotId:published,objectives:['Compare two fictional calculations.']};
const initialDraft={snapshotId,objectives:['Explain a fictional pattern in order.','Compare two fictional shapes.']};
const capabilities=school=>({canRead:[publisher,reader,off].includes(school),canDraft:[author,off].includes(school),
  canPublish:[publisher,publishOnly,off].includes(school)});
export function createCurriculumObjectiveFixture(){
  const trace=[];
  const rows=new Map(campuses.map(school=>[school,{draft:initialDraft,published:oldPublished,revision:3}]));
  const memberSchools=campuses.map((id,i)=>{
    const {canRead,canDraft,canPublish}=capabilities(id);
    return {id,slug:'fictional-objectives-'+i,displayName:'Fictional Objectives School '+i,permissions:['academics.read',
      ...(canRead?['curriculum_objectives.read']:[]),...(canDraft?['curriculum_objectives.draft']:[]),...(canPublish?['curriculum_objectives.publish']:[])]};
  });
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/(curriculum-objectives\/capabilities|academic-years(?:\/([0-9a-f-]+)\/(classes|terms(?:\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/subjects\/([0-9a-f-]+)\/curriculum-objectives\/(context|draft|published|publish|withdraw))?|subjects))?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,op,year,catalog,term,cls,subject,action]=match,method=request.method,call={school,op,action,method};
    trace.push(call);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(school===off)return reply(403,{});
    const caps=capabilities(school),row=rows.get(school);
    if(op==='curriculum-objectives/capabilities')return reply(200,caps);
    if(!action&&method==='GET'){
      if(op==='academic-years')return reply(200,[{id:yearId,label:'2090',startsOn:'2090-01-01',endsOn:'2090-12-31'}]);
      if(year!==yearId)return reply(404,{});
      if(catalog==='terms')return reply(200,[{id:termId,label:scope.termLabel,startsOn:'2090-02-01',endsOn:'2090-10-31'}]);
      if(catalog==='classes')return reply(200,[{id:classId,yearId,label:scope.classLabel,section:scope.section}]);
      if(catalog==='subjects')return reply(200,[{id:subjectId,code:scope.subjectCode,label:scope.subjectLabel}]);
    }
    if(year!==yearId||term!==termId||cls!==classId||subject!==subjectId)return reply(404,{});
    if(action==='context'&&method==='GET')return reply(200,scope);
    if(action==='draft'&&method==='GET'){
      if(!caps.canDraft&&!caps.canPublish)return reply(403,{});
      const publishedId=row.published?.snapshotId??null;
      return reply(200,{...row.draft,revision:row.revision,publishedId,
        canPublish:caps.canPublish&&publishedId!==row.draft.snapshotId,canWithdraw:caps.canPublish&&publishedId!==null});
    }
    if(action==='published'&&method==='GET')return !caps.canRead?reply(403,{}):row.published?reply(200,row.published):reply(404,{});
    const body=JSON.parse(await read(request));call.body=body;
    if(body.expectedRevision!==row.revision)return reply(409,{});
    if(action==='draft'&&method==='PUT'){
      if(!caps.canDraft)return reply(403,{});
      row.draft={snapshotId:created,objectives:body.objectives};
      return reply(200,{snapshotId:created,revision:++row.revision});
    }
    if(action==='publish'&&method==='POST'){
      if(!caps.canPublish||row.draft.snapshotId!==body.snapshotId||row.published?.snapshotId===body.snapshotId)return reply(409,{});
      row.published=row.draft;
      return reply(200,{snapshotId:row.draft.snapshotId,revision:++row.revision});
    }
    if(action==='withdraw'&&method==='POST'){
      if(!caps.canPublish||row.published?.snapshotId!==body.snapshotId)return reply(409,{});
      row.published=null;
      return reply(200,{snapshotId:body.snapshotId,revision:++row.revision});
    }
    return reply(405,{});
  }
  return {api,memberSchools,health:json=>json(200,trace)};
}
