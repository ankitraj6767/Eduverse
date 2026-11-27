// TEST ONLY: independent synthetic workspace read/config grants and revisioned closed codes.
export function createWorkspaceQuickLinksFixture() {
  const school='f88a0000-0000-4000-8000-000000000001';
  const base='/api/v1/schools/'+school+'/workspace-quick-links';
  const choices=['ACADEMIC_SETUP','CURRICULUM','EXAM_CALENDAR','SCHOOL_CALENDAR'];
  const seed=['CURRICULUM','ACADEMIC_SETUP','EXAM_CALENDAR','SCHOOL_CALENDAR'];
  let mode='off',revision=1,links=[...seed],events=[];
  const canRead=()=>['reader','malformed','denied','overbroad'].includes(mode);
  const canConfigure=()=>mode==='configure';
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-workspace-pins',displayName:'Synthetic Workspace Pins School',
      permissions:['academics.manage',...(canRead()?['workspace_quick_links.read']:[]),
        ...(canConfigure()?['workspace_quick_links.configure']:[])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','reader','malformed','denied','overbroad','configure'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){revision=1;links=[...seed];events=[];}
        if(body.external){revision++;links=['ACADEMIC_SETUP'];}
      }
      return json(200,{revision,links,events,mode});
    },
    async handle({path,request,read,json,accessToken}){
      if(path.pathname!==base&&path.pathname!==base+'/configuration')return false;
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      const resource=path.pathname===base?'effective':'configuration';
      const event={resource,method:request.method};
      events.push(event);
      if(resource==='effective'){
        if(!canRead()||mode==='denied'){json(403,{});return true;}
        if(request.method!=='GET'){json(405,{});return true;}
        if(mode==='malformed'){json(200,{links:['ACADEMIC_SETUP'],url:'https://example.test/unsafe'});return true;}
        json(200,{links:mode==='overbroad'?links:links.filter((code)=>code==='ACADEMIC_SETUP')});
        return true;
      }
      if(!canConfigure()){json(403,{});return true;}
      if(request.method==='GET'){json(200,{revision,links});return true;}
      if(request.method!=='PUT'){json(405,{});return true;}
      const body=JSON.parse(await read(request));
      event.body=body;
      if(!Number.isSafeInteger(body.expectedRevision)||!Array.isArray(body.links)||Object.keys(body).length!==2||
        body.links.length>4||new Set(body.links).size!==body.links.length||body.links.some((code)=>!choices.includes(code))){
        json(400,{});return true;
      }
      if(body.expectedRevision!==revision){json(409,{});return true;}
      if(JSON.stringify(body.links)!==JSON.stringify(links)){revision++;links=[...body.links];}
      json(200,{revision,links});return true;
    },
  };
}
