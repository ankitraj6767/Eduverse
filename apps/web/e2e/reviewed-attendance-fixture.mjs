// TEST ONLY: synthetic reviewed attendance and receipt verification on exact class-day fixtures.
export function createReviewedAttendanceFixture() {
  let mode='off';
  let events=[];
  const receipts=new Map();
  const canonical=(marks)=>JSON.stringify([...marks].sort((a,b)=>a.studentId.localeCompare(b.studentId)));
  return {
    async health(request,read,json) {
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(!['off','on','committed-uncertain','unobserved','malformed-capability'].includes(body.mode))return json(400,{});
        mode=body.mode;
        if(body.reset){events=[];receipts.clear();}
      }
      return json(200,{events});
    },
    async handle({path,request,read,json,accessToken,school,seedYear,seedGrade,instructorSchool,instructorYear,instructorClass,
      day,adminRows,assignedRow,adminMarks,assignedMarks,closed,approval}){
      const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/attendance\/(\d{4}-\d{2}-\d{2})\/batch\/reviewed(?:\/(capabilities|verify))?$/);
      if(!match)return false;
      const [,tenant,year,cls,date,action]=match;
      const admin=tenant===school&&year===seedYear&&cls===seedGrade;
      const assigned=tenant===instructorSchool&&year===instructorYear&&cls===instructorClass;
      if(request.headers.authorization!=='Bearer '+accessToken||(!admin&&!assigned)){json(403,{});return true;}
      if(date!==day||mode==='off'){json(404,{});return true;}
      if(action==='capabilities'){
        json(request.method!=='GET'?405:200,mode==='malformed-capability'?{enabled:'yes'}:{enabled:true});
        return true;
      }
      if(request.method!==(action==='verify'?'POST':'PUT')){json(405,{});return true;}
      const {operationId,marks}=JSON.parse(await read(request));
      events.push({type:action==='verify'?'verify':'save',operationId,marks});
      if(!Array.isArray(marks)||!marks.length||marks.length>50||new Set(marks.map(({studentId})=>studentId)).size!==marks.length){
        json(400,{});return true;
      }
      if(admin&&closed){json(423,{});return true;}
      if(admin&&approval&&marks.some((mark)=>mark.expectedRevision!==0)){json(422,{});return true;}
      const source=admin?adminRows:[assignedRow];
      const records=admin?adminMarks:assignedMarks;
      if(marks.some((mark)=>!source.some((row)=>row.studentId===mark.studentId))){json(404,{});return true;}
      const operation=receipts.get(operationId);
      const identity=tenant+':'+year+':'+cls+':'+date+':'+canonical(marks);
      const prior=operation?.identity===identity?operation.receipt:null;
      if(action==='verify'){json(200,{receipt:prior});return true;}
      if(prior){json(200,prior);return true;}
      if(operation||marks.some((mark)=>(records.get(mark.studentId)?.revision??0)!==mark.expectedRevision)){json(409,{});return true;}
      if(mode==='unobserved'){json(503,{});return true;}
      const receipt={operationId,appliedCount:marks.length};
      for(const {studentId,status,expectedRevision} of marks)records.set(studentId,{studentId,status,revision:expectedRevision+1});
      receipts.set(operationId,{identity,receipt});
      json(mode==='committed-uncertain'?503:201,mode==='committed-uncertain'?{}:receipt);
      return true;
    },
  };
}
