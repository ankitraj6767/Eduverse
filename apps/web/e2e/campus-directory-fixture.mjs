// TEST ONLY: isolated synthetic campus directory. Never deploy the fixture.
const id=n=>'c07f6910-0c06-44e1-a973-'+String(n).padStart(12,'0');
const both=id(100), reader=id(101), writer=id(102), off=id(103), noGrant=id(104);
const GRANTS=['campuses.directory.read','campuses.directory.manage'];
export function createCampusDirectoryFixture(){
  const trace=[];
  const rights=new Map([
    [both,{canRead:true,canManage:true}],[reader,{canRead:true,canManage:false}],
    [writer,{canRead:false,canManage:true}],[off,{canRead:true,canManage:true}],[noGrant,{canRead:false,canManage:false}],
  ]);
  const rows=new Map([
    [both,Array.from({length:32},(_,i)=>({id:id(i+1),code:'SITE_'+(i+1),label:'Fictional Site '+(i+1),state:'ACTIVE',revision:0}))],
    [reader,[{id:id(40),code:'READ_SITE',label:'Fictional Read Site',state:'RETIRED',revision:2}]],
    [writer,[{id:id(41),code:'UNSEEN',label:'Hidden Existing Writer Site',state:'ACTIVE',revision:0}]],
  ]);
  const memberSchools=[...rights].map(([id,grant],i)=>({id,slug:'fictional-campus-'+i,displayName:'Fictional Campus School '+i,
    permissions:GRANTS.filter((_, index)=>index===0?grant.canRead:grant.canManage)}));
  function health(path,method,json){
    if(path==='/health/campus-directory'&&method==='GET'){json(200,trace);return true;}
    if(path==='/health/campus-directory/advance-stale'&&method==='POST'){
      const row=rows.get(both).find(row=>row.id===id(3));
      row.revision++;row.label='Fictional Concurrent Label';json(200,{});return true;
    }
    if(path==='/health/campus-directory/revoke-manage'&&method==='POST'){
      rights.get(both).canManage=false;json(200,{});return true;
    }
    if(path==='/health/campus-directory/restore-manage'&&method==='POST'){
      rights.get(both).canManage=true;json(200,{});return true;
    }
    return false;
  }
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/campuses(?:\/([a-z0-9-]+)(?:\/(label|retirement))?)?$/);
    if(!match||!rights.has(match[1]))return false;
    const [,school,selected,operation]=match, method=request.method;
    const call={school,selected,operation,method,path:path.pathname,query:path.search};trace.push(call);
    const reply=(status,body)=>{response.setHeader('Cache-Control','no-store');json(status,body);return true;};
    const cap=rights.get(school);
    if(school===off||(!cap.canRead&&!cap.canManage))return reply(403,{});
    if(selected==='capabilities'&&method==='GET'&&!operation)return reply(200,cap);
    const schoolRows=rows.get(school);
    const entry=selected?schoolRows.find(item=>item.id===selected):null;
    if(method==='GET'&&!operation){
      if(!cap.canRead)return reply(403,{});
      if(selected)return entry?reply(200,entry):reply(404,{});
      const after=path.searchParams.get('after')??'';
      return reply(200,schoolRows.filter(row=>row.id>after).sort((a,b)=>a.id.localeCompare(b.id))
        .slice(0,Number(path.searchParams.get('limit')??30)));
    }
    if(!cap.canManage)return reply(403,{});
    if(method==='POST'&&!selected){
      const input=JSON.parse(await read(request));call.body=input;
      if(schoolRows.some(row=>row.code===input.code))return reply(409,{});
      const created={id:id(200+schoolRows.length),...input,state:'ACTIVE',revision:0};
      schoolRows.push(created);return reply(201,{id:created.id,revision:created.revision});
    }
    if(method!=='PUT'||!operation)return reply(405,{});
    const input=JSON.parse(await read(request));call.body=input;
    if(!entry)return reply(404,{});
    if(entry.state!=='ACTIVE'||input.expectedRevision!==entry.revision)return reply(409,{});
    if(operation==='retirement'){entry.state='RETIRED';entry.revision++;}
    else if(input.label!==entry.label){entry.label=input.label;entry.revision++;}
    return reply(200,{id:entry.id,revision:entry.revision});
  }
  return {health,api,memberSchools};
}
