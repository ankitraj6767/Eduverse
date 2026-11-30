// TEST ONLY: exact synthetic original applicant receipt. Never handles real accounts or applications.
export function createApplicantCancellationFixture(){
  const base='/api/v1/public/schools/synthetic-cancellation/admission-forms/synthetic-cycle';
  let mode='off',outcome='OPEN',revision=2,events=[],changeAfterReceipt=false;
  const reference='APP-ABCDEF0123456789ABCDEF0123456789';
  return {
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','closed','disabled','race','unknown'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(mode!=='closed')changeAfterReceipt=false;
        if(body.reset){outcome='OPEN';revision=2;events=[];changeAfterReceipt=false;}
        if(body.advance)revision++;
        if(body.changeAfterReceipt===true){
          if(mode!=='closed'||outcome!=='OPEN')return json(400,{});
          changeAfterReceipt=true;
        }
      }
      return json(200,{events,outcome,revision});
    },
    async handle({path,request,json,read,accessToken}){
      if(![base,base+'/my-application',base+'/my-application/cancellation'].includes(path.pathname))return false;
      if(path.pathname===base){json(404,{});return true;}
      const cancellation=path.pathname.endsWith('/cancellation');
      const original=request.headers.authorization==='Bearer '+accessToken;
      events.push({resource:cancellation?'cancellation':'receipt',method:request.method,original});
      if(!request.headers.authorization){json(401,{});return true;}
      if(!original||mode==='off'){json(404,{});return true;}
      if(!cancellation&&request.method==='GET'){
        const snapshot=outcome;
        if(changeAfterReceipt){
          // Mimic another actor's change between the already-authorized
          // receipt snapshot and the following cancellation-context GET.
          changeAfterReceipt=false;
          outcome='WITHDRAWN';
          revision++;
        }
        json(200,{reference,outcome:snapshot,submittedAt:'2026-11-27T08:15:00Z'});return true;
      }
      if(mode==='disabled'){json(403,{});return true;}
      if(cancellation&&request.method==='GET'){
        json(200,{outcome,revision,canCancel:outcome==='OPEN'});return true;
      }
      if(!cancellation||request.method!=='PUT'){json(405,{});return true;}
      const input=JSON.parse(await read(request));
      events.at(-1).input=input;
      if(mode==='race')revision++;
      if(Object.keys(input).length!==1||input.expectedRevision!==revision||outcome!=='OPEN'){json(409,{});return true;}
      outcome='WITHDRAWN';revision++;
      if(mode==='unknown'){json(503,{});return true;}
      json(200,{outcome,revision});return true;
    },
  };
}
