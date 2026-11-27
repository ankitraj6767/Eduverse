// TEST ONLY: private synthetic homepage staff snapshots; no public handlers.
const author='91ec800e-8fc4-403d-a1ab-419ae7e259e8';
const publisher='033040c6-d176-43d6-a81a-e53393913ea1';
const sameActor='07045c4e-bed2-4a25-9fda-68cf4f4ff575';
const off='3d015111-28e2-4595-aaca-70a92dbe1d15';
const unrelated='fe219a6e-9092-404b-a9ce-5171806f9462';
const draftId='d8eb1b4a-cc0c-4553-996c-e9828985c14f';
const publishedId='f33be81e-3294-469d-b49f-098751745c9e';
const savedId='2e89c187-09c7-4bbb-b4a3-3ba41aa408bb';
const campuses=[author,publisher,sameActor,off,unrelated];
const draft={id:draftId,blocks:[{kind:'ABOUT',heading:'Fictional private draft school',body:'Learning together.'},
  {kind:'ADMISSIONS',heading:'Fictional welcome',body:'Application details go here.'}]};
const published={id:publishedId,blocks:[{kind:'ABOUT',heading:'Fictional earlier public section',body:'Learning together.'}]};

export function createHomepageCmsFixture(){
  const trace=[];
  const bySchool=new Map(campuses.map(school=>[school,{revision:3,draft,published}]));
  const memberSchools=campuses.map((id,index)=>({id,slug:'fictional-homepage-editor-'+index,displayName:'Fictional Website School '+index,
    permissions:id===unrelated?[]:[...(id!==publisher?['website.homepage.draft']:[]),...(id!==author?['website.homepage.publish']:[])],
  }));
  async function api(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/website\/homepage(?:\/(capabilities|draft|publish|withdraw))?$/);
    if(!match||!campuses.includes(match[1]))return false;
    const [,school,operation]=match,method=request.method,call={school,operation,method};trace.push(call);
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(school===off||school===unrelated)return reply(403,{});
    const state=bySchool.get(school),canDraft=school!==publisher,canChange=school!==author;
    const canPublish=canChange&&school!==sameActor&&state.draft.blocks.length>0&&state.draft.id!==state.published?.id;
    const canWithdraw=canChange&&state.published!==null;
    if(operation==='capabilities'&&method==='GET')return reply(200,{enabled:true});
    if(!operation&&method==='GET')return reply(200,{...state,canDraft,canPublish,canWithdraw});
    if(method!=='PUT')return reply(405,{});
    const body=JSON.parse(await read(request));call.body=body;
    if(body.expectedRevision!==state.revision)return reply(409,{});
    if(operation==='draft'){
      if(!canDraft)return reply(403,{});
      state.draft={id:savedId,blocks:body.blocks};
      return reply(200,{revision:++state.revision,snapshotId:savedId});
    }
    if(operation==='publish'){
      if(!canPublish||body.snapshotId!==state.draft.id)return reply(409,{});
      state.published=state.draft;
      return reply(200,{revision:++state.revision,snapshotId:state.published.id});
    }
    if(operation==='withdraw'){
      if(!canWithdraw||body.snapshotId!==state.published?.id)return reply(409,{});
      state.published=null;
      return reply(200,{revision:++state.revision,snapshotId:null});
    }
    return reply(405,{});
  }
  return {memberSchools,api,health:json=>json(200,trace)};
}
