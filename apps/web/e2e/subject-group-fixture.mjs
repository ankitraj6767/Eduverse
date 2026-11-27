// TEST ONLY: synthetic same-year catalog and exact subject groups.
const full='cadb2eeb-4663-4f44-9d25-af497e1ffbf5',reader='3b08e61a-5f44-4bdf-ad76-2ab6b97e3cbe',
  denied='8dd5ca93-d09a-4994-ae18-84a56a463aa7',off='7efbe712-8f73-439d-b455-40f4b92fe2d7';
const year='298a166e-ce4c-49e6-8cfc-68bb545ee94d',nextYear='ebd034a7-3ca9-4bc2-9c49-34f0b08557e9',
  science='086b3fc8-1ff2-4e70-9d98-f5b1c2d2dc4b',art='4233086d-3d80-41b2-a7c8-15973149ff70',
  foreign='ff1c920e-d5ed-4cdd-b531-f3e0737e942b';
const campuses=[full,reader,denied,off];
const catalog=[{id:science,code:'SCIENCE',label:'Fictional science'},{id:art,code:'ART',label:'Fictional art'}];
const outside=[{id:foreign,code:'REMOTE',label:'Fictional next-year subject'}];
const first={code:'ACTIVE_1',label:'Science and design',state:'ACTIVE',revision:1,subjects:catalog};

export function createSubjectGroupFixture(){
  const trace=[];
  const memberSchools=campuses.map((id,i)=>({id,slug:'fictional-subject-groups-'+i,displayName:'Fictional Catalog School '+i,
    permissions:['academics.read',...(id!==denied?['subject_groups.read']:[]),...(id===full?['academics.manage','subject_groups.manage']:[])],
  }));
  const years=[{id:nextYear,label:'Fictional Academic Year 2091',startsOn:'2091-01-01',endsOn:'2091-12-31'},
    {id:year,label:'Fictional Academic Year 2090',startsOn:'2090-01-01',endsOn:'2090-12-31'}];
  const groups=new Map(campuses.map(school=>[school,new Map([[year,new Map([[first.code,first],
    ...Array.from({length:22},(_,index)=>{
      const suffix=String(index+1).padStart(2,'0');
      return ['GROUP_'+suffix,{...first,code:'GROUP_'+suffix,label:'Fictional group '+suffix}];
    })])],[nextYear,new Map()]])]));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years(?:\/([0-9a-f-]+)\/(subjects|terms|subject-groups(?:\/([A-Z0-9_-]+)(?:\/(retire))?)?))?$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,yearId,op,code,retire]=match,method=request.method,event={school,yearId,op,code,method};trace.push(event);
    const reply=(status,body)=>{json(status,body);return true;};
    const header=({subjects:_subjects,...rest})=>rest;
    response.setHeader('Cache-Control','no-store');
    if(!yearId&&method==='GET')return reply(200,years);
    if(!years.some(row=>row.id===yearId))return reply(404,{});
    const possible=yearId===year?catalog:outside;
    if(op==='subjects'&&method==='GET')return reply(200,possible);
    if(op==='terms'&&method==='GET')return reply(200,[]);
    if(school===off||school===denied)return reply(403,{});
    const rows=groups.get(school).get(yearId),row=rows.get(code);
    if(method==='GET'){
      if(code)return row?reply(200,row):reply(404,{});
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return reply(200,[...rows.values()].filter(item=>item.code>after).sort((a,b)=>a.code<b.code?-1:1).slice(0,limit).map(header));
    }
    if(school!==full)return reply(403,{});
    const input=JSON.parse(await read(request));event.body=input;
    if(method==='PUT'&&!retire){
      if((row?.revision??0)!==input.expectedRevision||row?.state==='RETIRED')return reply(409,{});
      const current=Array.isArray(input.subjectIds)&&input.subjectIds.map(id=>possible.find(item=>item.id===id));
      if(!current||current.length===0||current.some(item=>!item))return reply(404,{});
      if(row&&row.label===input.label&&JSON.stringify(row.subjects)===JSON.stringify(current))return reply(200,header(row));
      const saved={code,label:input.label,state:'ACTIVE',revision:(row?.revision??0)+1,subjects:current};
      rows.set(code,saved);return reply(row?200:201,header(saved));
    }
    if(method==='POST'&&retire){
      if(!row)return reply(404,{});
      if(row.revision!==input.expectedRevision||row.state!=='ACTIVE')return reply(409,{});
      const saved={...row,state:'RETIRED',revision:row.revision+1};rows.set(code,saved);
      return reply(200,header(saved));
    }
    return reply(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
