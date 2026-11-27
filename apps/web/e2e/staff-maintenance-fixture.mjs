// TEST ONLY: synthetic exact facility maintenance staff cases. Does not handle member reports.
const full='1a7dbcd4-7b31-46a3-b8ed-c7c8ecf72543';
const reader='95f5cb78-eb75-4847-ac8d-b3dd97066680';
const manager='43c725f2-fe6e-48c4-a841-e3a8055ca086';
const reportOnly='cd1fc680-3df2-4939-bfcd-91c6605a8082';
const off='6ed7c6fe-a255-4349-88d0-7fb38609b3a0';
const category='46022a8c-f3f7-44e6-a846-430e5447e70a';
const facility='b4c7274b-5dea-4239-a878-d646570955dd';
const sibling='79a39c5b-263f-4326-9f31-0b9d90ee050e';
const first='11286635-08ba-45f0-8b7f-3c69369ec6c1';
const campuses=[full,reader,manager,reportOnly,off];

export function createStaffMaintenanceFixture(){
  const events=[],rowsBySchool=new Map();
  for(const school of campuses){
    const rows=new Map([[first,{id:first,summary:'<b>Fictional light is out.</b>',kind:'LIGHTING',state:'OPEN',revision:0,
      reportedAt:'2026-11-27T10:00:00Z',changedAt:'2026-11-27T10:00:00Z'}]]);
    for(let i=1;i<=22;i++){
      const id='f00030fe-02b7-4ed2-8d27-'+String(i).padStart(12,'0');
      rows.set(id,{id,summary:'Fictional fixture '+i,kind:'EQUIPMENT',state:'OPEN',revision:0,
        reportedAt:'2026-11-27T10:00:00Z',changedAt:'2026-11-27T10:00:00Z'});
    }
    rowsBySchool.set(school,rows);
  }
  const memberSchools=campuses.map((id,i)=>({id,slug:'fictional-maintenance-'+i,displayName:'Fictional Maintenance School '+i,
    permissions:id===reportOnly?['facilities.maintenance.report','facilities.read']:[
      ...(id!==manager?['facilities.maintenance.read']:[]),...(id!==reader?['facilities.maintenance.manage']:[]),
    ],
  }));
  function health(json){return json(200,events);}
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/(maintenance\/capabilities|categories\/([0-9a-f-]+)\/items\/([0-9a-f-]+)\/maintenance\/requests(?:\/([0-9a-f-]+)(?:\/(state))?)?)$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,tenant,operation,scopedCategory,scopedRoom,id,action]=match,method=request.method,event={tenant,operation,method};
    events.push(event);
    const result=(status,body)=>{json(status,body);return true;};
    if(tenant===off)return result(403,{});
    const canReport=tenant===reportOnly,canRead=!canReport&&tenant!==manager,canManage=!canReport&&tenant!==reader;
    response.setHeader('Cache-Control','no-store');
    if(operation==='maintenance/capabilities')return result(200,{canReport,canRead,canManage});
    if(scopedCategory!==category||![facility,sibling].includes(scopedRoom))return result(404,{});
    const rows=scopedRoom===facility?rowsBySchool.get(tenant):new Map();
    if(method==='GET'){
      if(!canRead)return result(403,{});
      if(id){const row=rows.get(id);return row?result(200,row):result(404,{});}
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??40);
      return result(200,[...rows.values()].filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit));
    }
    if(method==='PUT'&&action==='state'){
      if(!canManage)return result(403,{});
      const body=JSON.parse(await read(request));Object.assign(event,{id,body});
      const row=rows.get(id);
      if(!row)return result(404,{});
      const allowed=row.state==='OPEN'?['TRIAGED','DECLINED']:row.state==='TRIAGED'?['IN_PROGRESS','DECLINED']:
        row.state==='IN_PROGRESS'?['RESOLVED']:[];
      if(row.revision!==body.expectedRevision||!allowed.includes(body.state))return result(409,{});
      Object.assign(row,{state:body.state,revision:row.revision+1,changedAt:'2026-11-27T10:10:00Z'});
      return result(200,{id:row.id,state:row.state,revision:row.revision});
    }
    return result(405,{});
  }
  return {memberSchools,health,api};
}
