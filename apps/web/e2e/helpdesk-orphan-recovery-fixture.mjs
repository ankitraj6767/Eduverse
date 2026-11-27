// TEST ONLY: synthetic exact ticket and metadata-only eligibility; no real identities or history.
export function createHelpdeskOrphanRecoveryFixture() {
  const school='f89a0000-0000-4000-8000-000000000001',ticket='f89a0000-0000-4000-8000-000000000002';
  const category='f89a0000-0000-4000-8000-000000000003';
  const base='/api/v1/schools/'+school+'/helpdesk';
  let mode='off',revision=5,state='IN_PROGRESS',events=[];
  const readAllowed=()=>mode!=='recover-only';
  const recoveryAllowed=()=>mode!=='read-only'&&mode!=='denied';
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-helpdesk-recovery',displayName:'Synthetic Helpdesk Recovery School',
      permissions:[...(readAllowed()?['helpdesk.queue.read']:[]),...(mode!=='read-only'?['helpdesk.queue.recover']:[])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','eligible','ineligible','read-only','recover-only','denied'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){events=[];revision=5;state='IN_PROGRESS';}
        if(body.external)revision++;
      }
      return json(200,{events,revision,state});
    },
    async handle({path,request,read,json,accessToken}){
      if(!path.pathname.startsWith(base+'/'))return false;
      const suffix=path.pathname.slice(base.length);
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(suffix==='/capabilities'){
        json(200,{canRead:readAllowed(),canManage:false,canConfigure:false});return true;
      }
      const exact='/queue/'+ticket;
      if(suffix===exact){
        events.push({resource:'source',method:request.method});
        if(!readAllowed()){json(403,{});return true;}
        json(200,{id:ticket,state,revision,assignedToMe:false,categoryId:category,categoryLabel:'Synthetic category',
          title:'DO NOT REPEAT TICKET TITLE',body:'DO NOT REPEAT PRIVATE TICKET BODY',resolution:null,createdAt:'2026-11-26T09:00:00Z',closedAt:null});
        return true;
      }
      if(suffix!==exact+'/recovery'){json(404,{});return true;}
      const trace={resource:'recovery',method:request.method};
      events.push(trace);
      if(!recoveryAllowed()){json(403,{});return true;}
      const canReturnToQueue=state==='IN_PROGRESS'&&mode!=='ineligible';
      if(request.method==='GET'){json(200,{revision,canReturnToQueue});return true;}
      if(request.method!=='PUT'){json(405,{});return true;}
      const body=JSON.parse(await read(request));trace.body=body;
      if(Object.keys(body).length!==1||!Number.isSafeInteger(body.expectedRevision)){json(400,{});return true;}
      if(body.expectedRevision!==revision||!canReturnToQueue){json(409,{});return true;}
      revision++;state='OPEN';
      json(200,{id:ticket,state,revision});return true;
    },
  };
}
