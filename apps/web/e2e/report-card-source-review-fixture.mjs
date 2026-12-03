// TEST ONLY: exact released staff source signals, no real learner or mark data.
export function createReportCardSourceReviewFixture(){
  const id=(n)=>'f92a0000-0000-4000-8000-'+String(n).padStart(12,'0');
  const school=id(1),year=id(2),term=id(3),student=id(4),classId=id(8);
  const schoolPath='/api/v1/schools/'+school;
  const cohortPath=schoolPath+'/report-card-cohorts';
  const rosterPath=schoolPath+'/academic-years/'+year+'/terms/'+term+'/classes/'+classId+'/report-card-roster';
  const earlierId=(n)=>id(n).replace(/^f/,'e');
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
  const canReadAttendance=()=>['captured-match','captured-match-roster','captured-differ','comparison-unavailable','legacy-attendance','attendance-not-included','passive-pending','passive-partial'].includes(mode);
  return {
    get memberSchools(){return mode==='off'?[]:[{id:school,slug:'synthetic-released-source-review',displayName:'Synthetic Reporting School',
      permissions:[canPublish()?'reports.cards.publish':'reports.cards.draft',canManageAcademic()?'academics.manage':'academics.read',
        ...(mode==='unavailable'?[]:['exams.manage','exams.marks.publish']),...(canReadAttendance()?['attendance.read']:[])]}];},
    async health(request,read,json){
      if(request.method==='POST'){
        const body=JSON.parse(await read(request));
        if(body.mode&&!['off','newer','withdrawn','unavailable','academic-read-only','draft-only','no-release','captured-match','captured-match-roster','captured-differ','comparison-unavailable','legacy-attendance','attendance-not-included','passive-pending','passive-partial'].includes(body.mode))return json(400,{});
        if(body.mode)mode=body.mode;
        if(body.reset){released=2;events=[];}
        if(body.advance)released=3;
      }
      return json(200,{events,released,mode});
    },
    async handle({path,request,json,accessToken}){
      if(mode==='captured-match-roster' && [cohortPath,rosterPath].includes(path.pathname)){
        if(request.headers.authorization!=='Bearer '+accessToken){json(403,{});return true;}
        if(request.method!=='GET'){events.push({resource:'write'});json(405,{});return true;}
        const filler=Array.from({length:24},(_,i)=>earlierId(i+100));
        const after=path.searchParams.get('after')||'',limit=Number(path.searchParams.get('limit')||'50');
        if(path.pathname===cohortPath){
          const rows=[...filler,classId].map((key,i)=>({cursor:term+'~'+key,yearId:year,yearLabel:'Synthetic report year',
            termId:term,termLabel:content.termLabel,classId:key,classLabel:key===classId?content.classLabel:'Synthetic cohort '+(i+1),section:content.section}));
          json(200,rows.filter(({cursor})=>cursor>after).slice(0,limit));return true;
        }
        const rows=[...filler,student].map((key,i)=>({studentId:key,studentName:key===student?content.studentName:'Synthetic roster learner '+(i+1)}));
        json(200,rows.filter(({studentId})=>studentId>after).slice(0,limit));return true;
      }
      if(!path.pathname.startsWith(base+'/'))return false;
      if(request.headers.authorization!=='Bearer '+accessToken||mode==='off'){json(403,{});return true;}
      if(request.method!=='GET'){if(mode==='captured-match-roster')events.push({resource:'write'});json(405,{});return true;}
      const suffix=path.pathname.slice(base.length);
      if(suffix==='/schedule/availability'){json(200,{enabled:false});return true;}
      if(suffix==='/review'){
        events.push({resource:'review'});
        json(200,{review:{reviewRevision:7,approvedVersion:4,releasedVersion:mode==='no-release'?null:released},
          current:{id:id(5),templateId:id(6),cardRevision:4,version:4,content}});return true;
      }
      if(suffix!=='/source-review'){json(404,{});return true;}
      const version=path.searchParams.get('version'), flags=path.searchParams.getAll('compareAttendance');
      if(flags.length>1||(flags.length===1&&!['true','false'].includes(flags[0]))){json(400,{});return true;}
      const compareAttendance=flags[0]==='true';
      if(mode==='captured-match-roster'){
        const expected=compareAttendance?['compareAttendance','version']:['version'];
        const actual=[...path.searchParams.keys()].sort();
        if(actual.length!==expected.length||actual.some((key,i)=>key!==expected[i])){json(400,{});return true;}
      }
      events.push({resource:'sources',version,...(compareAttendance?{compareAttendance:true}:{})});
      if(!canPublish()||!canManageAcademic()){json(403,{});return true;}
      if(mode==='no-release'||version!==String(released)){json(404,{});return true;}
      const examSources=mode==='withdrawn'?'WITHDRAWN_REFERENCE':mode==='unavailable'?'UNAVAILABLE':'NEWER_RELEASED_REFERENCE';
      const attendanceSources=mode==='attendance-not-included'?'NOT_INCLUDED':!compareAttendance?'NOT_VERSIONED':
        mode==='legacy-attendance'?'NOT_VERSIONED':['captured-match','captured-match-roster'].includes(mode)?'CAPTURED_ROWS_MATCH':
        mode==='captured-differ'?'CAPTURED_ROWS_DIFFER':'UNAVAILABLE';
      const status=!compareAttendance&&mode==='passive-pending'?202:!compareAttendance&&mode==='passive-partial'?206:200;
      json(status,{version:released,examSources,attendanceSources});return true;
    },
  };
}
