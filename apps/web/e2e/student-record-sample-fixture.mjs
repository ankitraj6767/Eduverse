// Test only: a fictional tenant with no learner records or persistent changes.
const id='b14c6f25-732a-4aa0-90a1-cdf19dd047f9';
const readOnlyId='b14c6f25-732a-4aa0-90a1-cdf19dd047fa';

export function createStudentRecordSampleFixture(){
  let canCreate=true;
  return {
    memberships(){
      return [
        {id,slug:'fixture-student-record-sample',displayName:'Fictional Student CSV School',
          permissions:canCreate?['students.create']:[]},
        {id:readOnlyId,slug:'fixture-student-record-read-only',displayName:'Fictional Read-only CSV School',
          permissions:['students.read']},
      ];
    },
    readOnlyRoster(pathname){
      return pathname==='/api/v1/schools/'+readOnlyId+'/students';
    },
    async health(request,read,json){
      if(request.method!=='POST')return json(405,{message:'Use POST to set the synthetic sample grant.'});
      let body;
      try{body=JSON.parse(await read(request));}catch{return json(400,{message:'Invalid fixture control.'});}
      if(!body||Object.keys(body).length!==1||typeof body.canCreate!=='boolean')
        return json(400,{message:'Invalid fixture control.'});
      canCreate=body.canCreate;
      return json(200,{canCreate});
    },
  };
}
