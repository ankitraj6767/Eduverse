// TEST ONLY: an exact visible synthetic placement and mock receipt facts, no real people.
export function createPlacementProvenanceFixture() {
  const school='f86a0000-0000-4000-8000-000000000001',year='f86a0000-0000-4000-8000-000000000002';
  const cls='f86a0000-0000-4000-8000-000000000003',student='f86a0000-0000-4000-8000-000000000004';
  const startsOn='2026-10-01',endsOn='2026-12-31',base='/api/v1/schools/'+school;
  const classPath='/academic-years/'+year+'/classes/'+cls;
  const roster={id:student,studentNumber:'FIXTURE-ROW-1',displayName:'SYNTHETIC KNOWN ROSTER ROW'};
  const view={schoolToday:'2026-11-27',timezone:'Asia/Kolkata',academicYearStartsOn:startsOn,academicYearEndsOn:endsOn,
    placementRecordedAt:'2026-09-27T13:05:02.123456+05:30',outgoingPromotionRecordedAt:null};
  let mode='off',events=[];
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-placement-provenance',displayName:'Synthetic Placement Provenance School',
      permissions:['academics.read','academics.manage','students.read',...(mode==='revoked'?[]:['placement_provenance.read'])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','enabled','promoted','revoked','denied','missing'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset)events=[];
      }
      return json(200,{events,mode});
    },
    async handle({path,request,json,accessToken}){
      if(!path.pathname.startsWith(base+'/'))return false;
      const route=path.pathname.slice(base.length);
      if(route!=='/students'&&!route.startsWith('/academic-years'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(request.method!=='GET'){json(405,{});return true;}
      if(route==='/students'){
        events.push({resource:'candidates'});json(200,[]);return true;
      }
      if(route==='/academic-years'){json(200,[{id:year,label:'Synthetic placement year',startsOn,endsOn}]);return true;}
      if(route==='/academic-years/'+year+'/classes'){json(200,[{id:cls,yearId:year,label:'Synthetic placement class',section:'A'}]);return true;}
      if(route===classPath+'/students'){events.push({resource:'roster'});json(200,[roster]);return true;}
      if(route===classPath+'/students/'+student+'/placement-provenance'){
        events.push({resource:'provenance',method:request.method});
        if(mode==='denied'||mode==='revoked'){json(403,{});return true;}
        if(mode==='missing'){json(404,{});return true;}
        json(200,mode==='promoted'?{...view,outgoingPromotionRecordedAt:'2026-11-27T08:29:01.001-03:30'}:view);
        return true;
      }
      json(404,{});return true;
    },
  };
}
