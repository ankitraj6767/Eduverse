// TEST ONLY: one independently authenticated read-only school and one frozen routine.
const tenant = 'a8f1c0aa-1000-4000-8000-000000000001';
const runId = 'a8f1c0aa-1000-4000-8000-000000000002';
const templateId = 'a8f1c0aa-1000-4000-8000-000000000003';
const kind = 'OPENING', day = '2026-11-27', code = 'SHARED_AREAS_READY';
const cookie = 'fixture-checklist-history';
const prefix = '/api/v1/schools/' + tenant + '/operational-checklists';
const dated = '/templates/' + kind + '/days/' + day;
const allowedModes = ['normal','cap-partial','history-range','revoked'];

export function createOperationalChecklistHistoryFixture() {
  const member = Object.freeze({token:'synthetic-checklist-history-'+crypto.randomUUID(),subject:'synthetic-ops-history-reader'});
  let mode = 'normal', changes = seed(), trace = [];
  function seed() {
    return Array.from({length:13},(_,i)=>({revision:i+2,code,checked:i%2===0}));
  }
  function selected(request) {
    const values = (request.headers.cookie||'').split(/;\s*/).filter(part=>part.startsWith(cookie+'='));
    return values.length===0 ? false : values.length===1 && values[0]===cookie+'=enabled' ? true : null;
  }
  function identity(wanted) { return wanted===true ? member : null; }
  async function health(request,read,json) {
    if(request.method==='POST') {
      let args;
      try {args=JSON.parse(await read(request));} catch {return json(400,{});}
      if(!args||typeof args!=='object'||Object.keys(args).length!==1) return json(400,{});
      const op=args.operation;
      if(op==='reset') {mode='normal';changes=seed();trace=[];}
      else if(op==='advance') {
        if(mode!=='normal'||changes.length!==13) return json(409,{});
        // A separate fixture owner simulates another worker's actual next change.
        changes=[...changes,{revision:15,code,checked:false}];
      } else if(allowedModes.includes(op)) mode=op;
      else return json(400,{});
    } else if(request.method!=='GET') return json(405,{});
    return json(200,{mode,revision:changes.at(-1).revision,calls:trace});
  }
  async function route({path,request,response,read,json}) {
    if(path.pathname==='/health/operational-checklist-history') {
      await health(request,read,json);
      return true;
    }
    const ownActor = request.headers.authorization==='Bearer '+member.token;
    const scope = path.pathname.startsWith(prefix+'/');
    if(!ownActor) {
      if(!scope) return false;
      // Do not expose this fixture tenant to any ordinary/default fixture actor.
      json(403,{}); return true;
    }
    response.setHeader('Cache-Control','no-store');
    if(path.pathname==='/api/v1/me/schools') {
      json(request.method==='GET'&&!path.search?200:405,
        request.method==='GET'&&!path.search?[{id:tenant,slug:'fixture-checklist-history',displayName:'Fixture Checklist History School',
          permissions:mode==='revoked'?[]:['operational_checklists.read']}]:{});
      return true;
    }
    if(!scope) {json(404,{});return true;}
    const relative=path.pathname.slice(prefix.length);
    const action=relative==='/capabilities'?'capability':relative==='/templates'?'templates':
      relative===dated?'day':relative===dated+'/history'?'history':'unknown';
    const event={action,method:request.method};
    trace.push(event);
    if(request.method!=='GET') {json(405,{});return true;}
    if(action!=='history'&&path.search) {json(400,{});return true;}
    if(action==='capability') {
      json(mode==='cap-partial'?206:200,{canRead:mode!=='revoked',canConfigure:false,canComplete:false,canClose:false,schoolToday:day});
      return true;
    }
    if(mode==='revoked') {json(403,{});return true;}
    if(action==='templates') {
      json(200,[{id:templateId,kind,revision:1,version:1,state:'ACTIVE',itemCodes:[code]}]);return true;
    }
    const last=changes.at(-1);
    const head={id:runId,kind,day,templateVersion:1,state:'OPEN',revision:last.revision};
    if(action==='day') {
      json(200,{...head,items:[{code,checked:last.checked}]});return true;
    }
    if(action!=='history') {json(404,{});return true;}
    const selection=path.searchParams;
    const keys=[...selection.keys()];
    const revision=selection.get('revision'), after=selection.get('after');
    if(keys.length!==(after===null?2:3)||new Set(keys).size!==keys.length||
        keys.some(k=>!['run','revision','after'].includes(k))||
        !revision||!/^[1-9][0-9]*$/.test(revision)||
        (after!==null&&!/^[1-9][0-9]*$/.test(after))) {json(400,{});return true;}
    event.exact=selection.get('run')===runId;
    event.revision=Number(revision);
    event.after=after===null?null:Number(after);
    if(!event.exact) {json(404,{});return true;}
    if(event.revision!==last.revision) {json(409,{});return true;}
    const start=event.after??1;
    if(after!==null&&(start>=last.revision||!changes.some(row=>row.revision===start))) {
      json(404,{});return true;
    }
    const shown=changes.filter(row=>row.revision>start).slice(0,12);
    if(mode==='history-range')response.setHeader('Content-Range','items 0-11/'+changes.length);
    json(200,{...head,changes:shown,nextAfter:last.revision-start>12?shown.at(-1).revision:null});
    return true;
  }
  return {selected,identity,route};
}
