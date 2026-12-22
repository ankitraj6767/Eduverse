// Disposable second identity and in-memory records, used only by Clients QA.
import {randomUUID} from 'node:crypto';
const school={id:'044cc0f1-3614-486a-9085-a8dd7f303002',slug:'fictional-programs-publisher',
  displayName:'Fictional Programs Publisher School',permissions:['website.pages.publish']};
const path='/api/v1/schools/'+school.id+'/website/pages/academic-programs/publication';
const draft={title:'Fictional review draft',blocks:[{kind:'PROGRAMS',heading:'Fictional offerings',
  items:[{title:'Synthetic sciences',summary:'A fictional school programme.'}]}]};
export function createAcademicProgramsPublicationFixture(){
  const accessToken='synthetic-programs-publisher-'+randomUUID(),subject='synthetic-programs-publisher';
  let mode='baseline',records=[],publicationRevision=2,publishedDraftRevision=3,draftRevision=5;
  const view=()=>({publicationRevision,publishedDraftRevision,draftRevision,draft,
    canPublish:mode!=='private-brand'&&publishedDraftRevision!==draftRevision,canWithdraw:publishedDraftRevision!==null});
  const selected=request=>(request.headers.cookie||'').split(/;\s*/).includes('fixture-programs-publisher=enabled');
  async function api(url,request,response,read,json){
    if(url.pathname==='/health/academic-programs-publication'){
      if(request.method==='GET')return json(200,{records,publicationRevision,publishedDraftRevision});
      const command=await read(request);
      if(command==='stale'){draftRevision++;return json(200,{});}
      if(!['baseline','unknown-readback','private-brand'].includes(command))return json(400,{});
      records=[];publicationRevision=2;publishedDraftRevision=3;draftRevision=5;mode=command;
      return json(200,{});
    }
    const signed=request.headers.authorization==='Bearer '+accessToken;
    if(!url.pathname.startsWith(path)&&(!signed||!url.pathname.startsWith('/api/v1/')))return false;
    const reply=(status,data)=>{response.setHeader('Cache-Control','no-store');json(status,data);return true;};
    if(!signed)return reply(403,{});
    if(url.search)return reply(404,{});
    if(url.pathname==='/api/v1/me/schools')return request.method==='GET'?reply(200,[school]):reply(405,{});
    if(url.pathname===path&&request.method==='GET'){
      records.push({method:'GET'});
      return mode==='unknown-readback'&&publicationRevision>2?reply(403,{}):reply(200,view());
    }
    const action=url.pathname===path+'/publish'?'publish':url.pathname===path+'/withdraw'?'withdraw':null;
    if(!action||request.method!=='PUT')return reply(404,{});
    if(request.headers['content-type']!=='application/json')return reply(415,{});
    let body;try{body=JSON.parse(await read(request));}catch{return reply(400,{});}
    records.push({method:'PUT',action,body});
    if(!body||Object.keys(body).length!==2||body.expectedPublicationRevision!==publicationRevision||
      (action==='publish'?(!view().canPublish||body.expectedDraftRevision!==draftRevision)
        :(!view().canWithdraw||body.expectedDraftRevision!==publishedDraftRevision)))return reply(409,{});
    publicationRevision++;
    publishedDraftRevision=action==='publish'?draftRevision:null;
    return reply(200,{publicationRevision,publishedDraftRevision});
  }
  return {selected,accessToken,subject,api};
}
