// Ordinary Clients browser QA only. This in-memory persona and fixed draft
// do not use a real school, account, role setup, issuer or database.
import { randomUUID } from 'node:crypto';

const school={id:'044cc0f1-3614-486a-9085-a8dd7f303001',slug:'fictional-programs-editor',
  displayName:'Fictional Programs Editor School',permissions:['website.pages.draft']};
const path='/api/v1/schools/'+school.id+'/website/pages/academic-programs/draft';
const expected={
  title:'Fictional Academic Programs',blocks:[
    {kind:'OVERVIEW',heading:'Overview of learning',body:'Project-based study in this fictional school.'},
    {kind:'PROGRAMS',heading:'Programmes',items:[{title:'Fictional applied arts',summary:'A fictional studio course.'}]},
  ],
};
const fields=(object,...keys)=>object&&typeof object==='object'&&!Array.isArray(object)&&
  Object.keys(object).length===keys.length&&keys.every(key=>Object.hasOwn(object,key));
function matches(body){
  if(!fields(body,'expectedRevision','title','blocks')||body.title!==expected.title||
      !Array.isArray(body.blocks)||body.blocks.length!==2)return false;
  const [overview,programs]=body.blocks,[expectedOverview,expectedPrograms]=expected.blocks;
  return fields(overview,'kind','heading','body')&&overview.kind==='OVERVIEW'&&
    overview.heading===expectedOverview.heading&&overview.body===expectedOverview.body&&
    fields(programs,'kind','heading','items')&&programs.kind==='PROGRAMS'&&programs.heading===expectedPrograms.heading&&
    Array.isArray(programs.items)&&programs.items.length===1&&fields(programs.items[0],'title','summary')&&
    programs.items[0].title===expectedPrograms.items[0].title&&programs.items[0].summary===expectedPrograms.items[0].summary;
}

export function createAcademicProgramsDraftFixture(){
  const accessToken='synthetic-programs-editor-'+randomUUID();
  const subject='synthetic-programs-editor';
  let record={revision:0,draft:null};
  const selected=(request)=>(request.headers.cookie||'').split(/;\s*/).includes('fixture-programs-editor=enabled');
  async function api(url,request,response,read,json){
    const author=request.headers.authorization==='Bearer '+accessToken;
    if(url.pathname!==path&&(!author||!url.pathname.startsWith('/api/v1/')))return false;
    const reply=(status,data)=>{response.setHeader('Cache-Control','no-store');json(status,data);return true;};
    if(!author)return reply(403,{});
    if(url.search)return reply(404,{});
    if(url.pathname==='/api/v1/me/schools')return request.method==='GET'?reply(200,[school]):reply(405,{});
    if(url.pathname!==path)return reply(404,{});
    if(request.method==='GET')return reply(200,record);
    if(request.method!=='PUT')return reply(405,{});
    if(request.headers['content-type']!=='application/json')return reply(415,{});
    let body;
    try{
      const text=await read(request);
      if(Buffer.byteLength(text)>2048)return reply(413,{});
      body=JSON.parse(text);
    }catch{return reply(400,{});}
    if(!fields(body,'expectedRevision','title','blocks')||!Number.isSafeInteger(body.expectedRevision))return reply(400,{});
    if(body.expectedRevision!==record.revision||record.revision!==0)return reply(409,{});
    if(!matches(body))return reply(400,{});
    record={revision:1,draft:expected};
    return reply(200,{revision:1});
  }
  return {selected,accessToken,subject,api};
}
