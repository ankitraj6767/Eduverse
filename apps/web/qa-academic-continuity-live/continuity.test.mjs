import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const student='ad110000-0000-4000-8000-000000000001', unlinked='ad110000-0000-4000-8000-000000000002';
const foreign='ad110000-0000-4000-8000-000000000003';
const year='ad120000-0000-4000-8000-000000000001', next='ad120000-0000-4000-8000-000000000002';
const cls='ad130000-0000-4000-8000-000000000001', newCls='ad130000-0000-4000-8000-000000000002';
const unassigned='ad130000-0000-4000-8000-000000000004';
const term='ad140000-0000-4000-8000-000000000001', subject='ad150000-0000-4000-8000-000000000001';
const day='2025-03-04', yearPath='/academic-years/'+year;
const placement=yearPath+'/students/'+student+'/placement', placements='/students/'+student+'/placements';
const dayPath=(classId)=>yearPath+'/classes/'+classId+'/attendance/'+day;
const attendance=dayPath(cls), corrections=attendance+'/corrections', mark=attendance+'/'+student;
const history='/my-attendance', range='?from='+day+'&to='+day;
const historyFor=(child)=>history+'/children/'+child+range;
const staffTerm=yearPath+'/terms/'+term, report=staffTerm+'/students/'+student+'/report-card', review=report+'/review';
const ownCard=staffTerm+'/my-report-card', linkedCard=ownCard+'/children/'+student;
const examRoot='/exam-sessions';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed attendance, exam revisions, private report and promotion preserve one learner’s history', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_ACADEMIC_CONTINUITY_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed academic continuity fixture first.');
  const {tokens,guardianSubject}=JSON.parse(await readFile(fixture,'ascii'));
  const actors=['registrar','reviewer','publisher','guardian','student'];
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const subjects=actors.map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(value=>uuid.test(value)));
  assert.ok(subjects[3]===guardianSubject);
  async function req(actor,path,status,method='GET',payload,school=cedar){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(payload)headers.set('Content-Type','application/json');
    const response=await fetch(api+school+path,{
      method,headers,body:payload?JSON.stringify(payload):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(response.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400||status===204)return null;
    if(path.startsWith('/my-')||path.includes('/corrections')||path.includes('/report-card')){
      assert.ok(response.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase()).includes('no-store'),
        'Private response must include the no-store directive: '+path);
    }
    return response.json();
  }
  const lookup=async(status)=>{
    const direct=await req('student',history+range,200);
    const linked=await req('guardian',historyFor(student),200);
    assert.deepEqual(direct,linked);
    assert.deepEqual(direct.map(({date,status,classLabel,section,yearLabel})=>({date,status,classLabel,section,yearLabel})),
      [{date:day,status,classLabel:'QA Source Class',section:'A',yearLabel:'QA Historical Year'}]);
    return direct;
  };
  const willowBaseline=await req('guardian',historyFor(foreign),200,'GET',undefined,willow);
  assert.deepEqual(willowBaseline.map(row=>row.status),['EXCUSED']);
  await req('guardian',historyFor(foreign),404);
  await req('guardian',historyFor(student),404,'GET',undefined,willow);
  await req('guardian',historyFor(unlinked),404);
  await req(null,history+range,401);
  assert.deepEqual(await req('registrar',placements,200),[]);
  await req('guardian',placement,403,'PUT',{classId:cls});
  const firstPlacement=await req('registrar',placement,200,'PUT',{classId:cls});
  assert.equal(firstPlacement.classId,cls);
  assert.deepEqual((await req('registrar',placements,200)).map(row=>[row.yearId,row.classId]),[[year,cls]]);
  await req('registrar',placement,409,'PUT',{classId:unassigned});

  await req('registrar','/modules/attendance-corrections-required',200,'PUT',{enabled:true,expectedRevision:0});
  const present={status:'PRESENT',expectedRevision:0};
  assert.deepEqual(await req('registrar',mark,200,'PUT',present),{studentId:student,status:'PRESENT',revision:1});
  await lookup('PRESENT');
  await req('registrar',mark,422,'PUT',{status:'LATE',expectedRevision:1});

  const scheduled=await req('registrar',examRoot,201,'POST',{
    yearId:year,termId:term,classId:cls,subjectId:subject,title:'Synthetic Lifecycle Assessment',
    examOn:'2025-04-15',startsAt:'09:00',endsAt:'10:00',room:'QA Review Room',
  });
  assert.match(scheduled.id,uuid);
  assert.equal(scheduled.state,'DRAFT');
  const exam=examRoot+'/'+scheduled.id, examMark=exam+'/students/'+student+'/mark';
  await req('registrar',exam+'/state',200,'PUT',{state:'PUBLISHED',expectedRevision:0});
  const scale=await req('registrar','/exam-grading-scales',201,'POST',{
    key:'continuity-scale',label:'Synthetic reviewed scale',expectedVersion:0,
    bands:[{minimumPercent:0,gradeLabel:'Foundation'},{minimumPercent:75,gradeLabel:'Merit'},{minimumPercent:82,gradeLabel:'Distinction'}],
  });
  await req('registrar',exam+'/mark-policy',201,'POST',{maximumPoints:100,gradingScaleId:scale.id});
  const result='/my-exams/'+scheduled.id+'/result', linkedResult='/my-exams/'+scheduled.id+'/children/'+student+'/result';
  const score=(points,expectedRevision)=>({status:'SCORED',points,expectedRevision});
  const markDecision=(action,version,expectedRevision)=>({action,version,expectedRevision});
  const m1=await req('registrar',examMark,200,'PUT',score(77.5,0));
  assert.equal(m1.version,1);
  assert.equal(m1.revision,1);
  await req('guardian',examMark,403);
  await req('student',result,404);
  await req('registrar',examMark+'/state',403,'PUT',markDecision('APPROVE',1,1));
  await req('publisher',examMark+'/state',409,'PUT',markDecision('RELEASE',1,1));
  const approvedMark=await req('reviewer',examMark+'/state',200,'PUT',markDecision('APPROVE',1,1));
  assert.equal(approvedMark.approvedVersion,1);
  await req('guardian',linkedResult,404);
  await req('reviewer',examMark+'/state',403,'PUT',markDecision('RELEASE',1,2));
  await req('publisher',examMark+'/state',200,'PUT',markDecision('RELEASE',1,2));
  const originalMark={version:1,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:'Merit'};
  assert.deepEqual(await req('student',result,200),originalMark);
  assert.deepEqual(await req('guardian',linkedResult,200),originalMark);
  await req('guardian',linkedResult.replace(student,unlinked),404);
  await req('guardian',linkedResult,404,'GET',undefined,willow);

  const template=await req('registrar','/report-card-templates',201,'POST',{
    key:'continuity-card',label:'Synthetic Continuity Card',expectedVersion:0,
    sections:[{kind:'EXAM_RESULTS',heading:'Results'},{kind:'ATTENDANCE_SUMMARY',heading:'Attendance'},
      {kind:'TEACHER_REMARKS',heading:'Comments'}],
  });
  const saveCard=(expectedRevision,teacherRemarks)=>({templateId:template.id,expectedRevision,teacherRemarks});
  const cardDecision=(action,expectedReviewRevision,version)=>({action,expectedReviewRevision,version});
  const cardSnapshot=(card,version,points,attendanceStatus,remarks)=>{
    assert.equal(card.version,version);
    assert.deepEqual(card.attendance,[{status:attendanceStatus,recordedDays:1}]);
    assert.equal(card.teacherRemarks,remarks);
    assert.equal(card.classLabel,'QA Source Class');
    assert.equal(card.exams.length,1);
    assert.equal(card.exams[0].points,points);
    assert.equal(card.exams[0].gradeLabel,version===1?'Merit':'Distinction');
    assert.ok(!JSON.stringify(card).includes(student));
    for(const key of ['studentId','cardRevision','examId','markVersion','correctionReason']){
      assert.ok(!JSON.stringify(card).includes('"'+key+'"'));
    }
  };
  const old=await req('registrar',report,200,'PUT',saveCard(0,'Original synthetic term snapshot'));
  assert.equal(old.content.exams[0].markVersion,1);
  assert.equal(old.content.exams[0].examId,scheduled.id);
  await req('registrar',review,403,'PUT',cardDecision('APPROVE',0,1));
  await req('publisher',review,409,'PUT',cardDecision('RELEASE',0,1));
  await req('reviewer',review,200,'PUT',cardDecision('APPROVE',0,1));
  await req('student',ownCard,404);
  await req('guardian',linkedCard,404);
  await req('publisher',review,200,'PUT',cardDecision('RELEASE',1,1));
  const firstCard=await req('student',ownCard,200);
  cardSnapshot(firstCard,1,77.5,'PRESENT','Original synthetic term snapshot');
  const expectFamily=async(expected)=>{
    assert.deepEqual(await req('student',ownCard,200),expected);
    assert.deepEqual(await req('guardian',linkedCard,200),expected);
  };
  await expectFamily(firstCard);
  await req('guardian',report,403);
  await req('guardian',linkedCard.replace(student,unlinked),404);

  const correction={studentId:student,expectedMarkRevision:1,requestedStatus:'LATE',reason:'Synthetic attendance timing'};
  await req('registrar',corrections,409,'POST',{...correction,expectedMarkRevision:2});
  const pending=await req('registrar',corrections,201,'POST',correction);
  assert.equal(pending.state,'PENDING');
  assert.equal(pending.canDecide,false);
  assert.deepEqual(await req('reviewer',corrections,200).then(rows=>rows.map(row=>row.id)),[pending.id]);
  const decide=corrections+'/'+pending.id+'/decision';
  const approval={expectedRevision:0,decision:'APPROVE',reason:'Synthetic reviewed correction'};
  await req('reviewer',dayPath(unassigned)+'/corrections',403);
  await req('registrar',decide,403,'PUT',approval);
  await lookup('PRESENT');
  assert.equal((await req('reviewer',decide,200,'PUT',approval)).state,'APPROVED');
  await req('reviewer',decide,409,'PUT',approval);
  const correctedAttendance=await lookup('LATE');
  await expectFamily(firstCard);
  const m2=await req('registrar',examMark,200,'PUT',score(83,3));
  assert.equal(m2.version,2);
  assert.equal(m2.revision,4);
  assert.deepEqual(await req('student',result,200),originalMark);
  await req('reviewer',examMark+'/state',200,'PUT',markDecision('APPROVE',2,4));
  assert.deepEqual(await req('guardian',linkedResult,200),originalMark);
  await req('publisher',examMark+'/state',409,'PUT',markDecision('RELEASE',2,4));
  await req('publisher',examMark+'/state',200,'PUT',markDecision('RELEASE',2,5));
  const correctedMark={...originalMark,version:2,points:83,gradeLabel:'Distinction'};
  assert.deepEqual(await req('student',result,200),correctedMark);
  await expectFamily(firstCard);
  const later=await req('registrar',report,200,'PUT',saveCard(1,'Corrected synthetic term snapshot'));
  assert.equal(later.content.exams[0].markVersion,2);
  assert.deepEqual(later.content.attendance,[{status:'LATE',recordedDays:1}]);
  await req('reviewer',review,200,'PUT',cardDecision('APPROVE',2,2));
  await expectFamily(firstCard);
  await req('publisher',review,409,'PUT',cardDecision('RELEASE',2,2));
  await req('publisher',review,200,'PUT',cardDecision('RELEASE',3,2));
  const secondCard=await req('student',ownCard,200);
  cardSnapshot(secondCard,2,83,'LATE','Corrected synthetic term snapshot');
  await expectFamily(secondCard);

  const promotion=yearPath+'/students/'+student+'/promotion', target={targetYearId:next,targetClassId:newCls};
  const promoted=await req('registrar',promotion,200,'PUT',target);
  assert.deepEqual(await req('registrar',promotion,200,'PUT',target),promoted);
  await req('registrar',promotion,409,'PUT',{...target,targetClassId:cls});
  assert.deepEqual((await req('registrar',placements,200)).map(row=>[row.yearId,row.classId]),[[next,newCls],[year,cls]]);
  const historical=await req('registrar',report+'?version=1',200);
  assert.equal(historical.version,old.version);
  assert.deepEqual(historical.content,old.content);
  await expectFamily(secondCard);
  const cards=await req('guardian','/my-report-cards/children/'+student,200);
  assert.deepEqual(cards.map(row=>[row.termId,row.version]),[[term,2]]);
  assert.deepEqual(await req('guardian',linkedResult,200),correctedMark);
  assert.deepEqual(await lookup('LATE'),correctedAttendance);
  assert.deepEqual(await req('guardian',historyFor(foreign),200,'GET',undefined,willow),willowBaseline);

  await req('registrar','/modules/attendance',200,'PUT',{enabled:false,expectedRevision:0});
  await req('student',history+range,403);
  await req('guardian',linkedCard,404);
  assert.deepEqual(await req('student',result,200),correctedMark);
  assert.deepEqual(await req('guardian',historyFor(foreign),200,'GET',undefined,willow),willowBaseline);
  await req('registrar','/modules/attendance',200,'PUT',{enabled:true,expectedRevision:1});
  await expectFamily(secondCard);
  assert.deepEqual(await lookup('LATE'),correctedAttendance);

  await req('registrar','/students/'+student+'/guardians',204,'DELETE',{subject:guardianSubject});
  await req('guardian',linkedCard,404);
  await req('guardian',linkedResult,404);
  await req('guardian',historyFor(student),404);
  assert.deepEqual(await req('student',ownCard,200),secondCard);
  assert.deepEqual(await req('guardian',historyFor(foreign),200,'GET',undefined,willow),willowBaseline);
});
