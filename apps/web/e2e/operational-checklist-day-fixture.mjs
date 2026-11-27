// TEST ONLY: exact-school operational checklists with no people or freeform data.
export function createOperationalChecklistDayFixture() {
  const today='2026-11-27',prior='2026-11-26';
  const id='e2b560e9-d725-4763-a365-000000000007';
  const rowId='e2b560e9-d725-4763-a365-000000000008';
  const oldId='e2b560e9-d725-4763-a365-000000000009';
  const frozen=['SHARED_AREAS_READY','CLASSROOM_LAYOUT_READY'];
  const historic={id:oldId,kind:'OPENING',day:prior,templateVersion:1,state:'CLOSED',revision:4,
    items:frozen.map((code)=>({code,checked:true}))};
  let mode='off',events=[],templateRevision=1,current=null;
  const canRead=()=>['reader','worker','closer'].includes(mode);
  const canComplete=()=>['worker','writer','closer'].includes(mode);
  const canClose=()=>mode==='closer';
  const templates=()=>[{id,kind:'OPENING',revision:templateRevision,version:templateRevision,state:'ACTIVE',
    itemCodes:templateRevision===1?frozen:['WORKSPACE_TIDIED']}];
  return {
    permissions(){
      return [...(canRead()?['operational_checklists.read']:[]),...(canComplete()?['operational_checklists.complete']:[]),
        ...(canClose()?['operational_checklists.close']:[])];
    },
    async health(request,read,json){
      if(request.method==='POST'){
        const input=JSON.parse(await read(request));
        if(input.mode&&!['off','reader','worker','writer','closer'].includes(input.mode))return json(400,{});
        if(input.mode)mode=input.mode;
        if(input.reset){events=[];templateRevision=1;current=null;}
        if(input.advance)templateRevision++;
        if(input.external&&current)current.revision++;
      }
      return json(200,{events,current,mode});
    },
    async handle({path,request,read,json,school,accessToken}){
      const base='/api/v1/schools/'+school+'/operational-checklists';
      if(!path.pathname.startsWith(base+'/'))return false;
      const route=path.pathname.slice(base.length);
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(route==='/capabilities'){
        json(200,{canRead:canRead(),canConfigure:false,canComplete:canComplete(),canClose:canClose(),schoolToday:today});return true;
      }
      if(route==='/templates'){
        events.push({method:request.method,target:'templates'});
        json(canRead()&&request.method==='GET'?200:403,canRead()?templates():{});return true;
      }
      const matched=route.match(/^\/templates\/(OPENING|CLOSING|FACILITY_READINESS|SUPPLIES_REVIEW)\/days\/(\d{4}-\d{2}-\d{2})(?:\/(start|items\/([A-Z_]+)))?$/);
      if(!matched){json(404,{});return true;}
      const [,kind,day,action,code]=matched;
      if(!action){
        events.push({method:request.method,target:'day',kind,day});
        const data=kind==='OPENING'?(day===prior?historic:day===today?current:null):null;
        json(!canRead()?403:data?200:404,!canRead()?{}:data??{});return true;
      }
      if(!canComplete()||request.method!=='PUT'){json(403,{});return true;}
      const input=JSON.parse(await read(request));
      events.push({method:request.method,target:action,kind,day,input});
      if(kind!=='OPENING'||day!==today){json(409,{});return true;}
      if(action==='start'){
        if(current||input.expectedRevision!==templateRevision){json(409,{});return true;}
        current={id:rowId,kind,day,templateVersion:templateRevision,state:'OPEN',revision:1,
          items:templates()[0].itemCodes.map((code)=>({code,checked:false}))};
      }else{
        const item=current?.items.find((entry)=>entry.code===code);
        if(!item){json(404,{});return true;}
        if(input.expectedRevision!==current.revision){json(409,{});return true;}
        item.checked=input.state==='CHECKED';current.revision++;
      }
      json(200,{id:current.id,revision:current.revision,state:current.state});return true;
    },
  };
}
