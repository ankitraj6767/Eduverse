// TEST ONLY: exact released staff source signals, no real learner or mark data.
export function createReportCardSourceReviewFixture(){
  const id=(n)=>'f92a0000-0000-4000-8000-'+String(n).padStart(12,'0');
  const school=id(1),year=id(2),term=id(3),student=id(4);
  const base='/api/v1/schools/'+school+'/academic-years/'+year+'/terms/'+term+'/students/'+student+'/report-card';
  const content={studentName:'DO NOT REPEAT SYNTHETIC LEARNER',classLabel:'Synthetic report class',section:'A',
    termLabel:'Synthetic report term',templateLabel:'Synthetic report template',sections:[
      {kind:'EXAM_RESULTS',heading:'Private draft exams'},{kind:'ATTENDANCE_SUMMARY',heading:'Private draft attendance'},
    ],exams:[{examId:id(7),markVersion:9,examTitle:'DO NOT REPEAT DRAFT EXAM',subjectLabel:'Private subject',
      status:'SCORED',points:76,maximumPoints:100,gradeLabel:null}],
    attendance:[{status:'PRESENT',recordedDays:25}],teacherRemarks:null,principalRemarks:null};
  let mode='off',released=2,events=[];
  const canPublish=()=>mode!=='draft-only';
  const canManageAcademic=()=>mode!=='academic-read-only';
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-released-source-review',displayName:'Synthetic Reporting School',
      permissions:[canPublish()?'reports.cards.publish':'reports.cards.draft',canManageAcademic()?'academics.manage':'academics.read',
        ...(mode==='unavailable'?[]:['exams.manage','exams.marks.publish'])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','newer','withdrawn','unavailable','academic-read-only','draft-only','no-release'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){released=2;events=[];}
        if(body.advance)released=3;
      }
      return json(200,{events,released,mode});
    },
    async handle({path,request,json,accessToken}){
      if(!path.pathname.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(request.method!=='GET'){json(405,{});return true;}
      const suffix=path.pathname.slice(base.length);
      if(suffix==='/schedule/availability'){json(200,{enabled:false});return true;}
      if(suffix==='/review'){
        events.push({resource:'review'});
        json(200,{review:{reviewRevision:7,approvedVersion:4,releasedVersion:mode==='no-release'?null:released},
          current:{id:id(5),templateId:id(6),cardRevision:4,version:4,content}});return true;
      }
      if(suffix!=='/source-review'){json(404,{});return true;}
      const version=path.searchParams.get('version');
      events.push({resource:'sources',version});
      if(!canPublish()||!canManageAcademic()){json(403,{});return true;}
      if(mode==='no-release'||version!==String(released)){json(404,{});return true;}
      const examSources=mode==='withdrawn'?'WITHDRAWN_REFERENCE':mode==='unavailable'?'UNAVAILABLE':'NEWER_RELEASED_REFERENCE';
      json(200,{version:released,examSources,attendanceSources:'NOT_VERSIONED'});return true;
    },
  };
}
