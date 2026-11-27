// TEST ONLY: minimal report notice projection; never returns real school data.
export function createFamilyReportAvailabilityFixture(){
  const signal={yearId:'fd070001-0000-4000-8000-000000000001',termId:'fd070001-0000-4000-8000-000000000002',version:91};
  let mode='none',calls=[];
  return {
    async health(request,read,json){
      if(request.method==='POST'){
        const value=JSON.parse(await read(request));
        if(!['none','available','malformed','duplicate','missing-cache','oversize','revoked','offline'].includes(value.mode))return json(400,{});
        mode=value.mode;
        if(value.reset)calls=[];
      }
      return json(200,{calls});
    },
    handle({path,request,response,json,school,childId,student,family,linked,isActive}){
      const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-report-card-availability(?:\/children\/([0-9a-f-]+))?$/);
      if(!match)return false;
      const [,tenant,child]=match;
      calls.push({scope:child?'child':'self',method:request.method});
      if(request.method!=='GET'||path.search){json(405,{});return true;}
      if(tenant!==school||mode==='revoked'||(child?(!family||!linked||child!==childId):(!student||!isActive))){
        json(404,{});return true;
      }
      if(mode==='offline'){json(503,{});return true;}
      if(mode!=='missing-cache')response.setHeader('Cache-Control','no-store');
      if(mode==='duplicate'){
        response.setHeader('Content-Type','application/json');
        response.end(JSON.stringify([signal]).replace('"version":91',String.raw`"\u0076ersion":1,"version":91`));
        return true;
      }
      json(200,mode==='none'?[]:mode==='malformed'?[{...signal,learnerName:'MUST NOT SHOW PRIVATE FIXTURE MARKER'}]:
        mode==='oversize'?Array.from({length:90},()=>signal):[signal]);
      return true;
    },
  };
}
