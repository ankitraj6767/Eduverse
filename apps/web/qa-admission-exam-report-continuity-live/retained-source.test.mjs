import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {dirname, resolve} from 'node:path';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const ipv4 = '127.0.0.1';
const apiPort = 8080;
const maxReply = 64 * 1024;
const cedar = '/schools/ab100000-0000-4000-8000-000000000001';
const willow = '/schools/ab100000-0000-4000-8000-000000000002';
const form = '/public/schools/cedar-school/admission-forms/qa-admission-invoice';
const slots = {registrar:'registrar', teacher:'reviewer', finance:'publisher', guardian:'guardian', wrong:'student'};
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const year = 'ae010000-0000-4000-8001-000000000001';
const cls = 'ae010000-0000-4000-8002-000000000001';
const sibling = 'ae010000-0000-4000-8003-000000000001';
const siblingInvoice = 'ae010000-0000-4000-8005-000000000001';
const willowInvoice = 'ae010000-0000-4000-8005-000000000002';
const studentNumber = 'QA-V101-NEW-LEARNER';
const targetYear = 'ae020000-0000-4000-8001-000000000001';
const targetClass = 'ae020000-0000-4000-8002-000000000001';
const day = '2026-11-20';
const term = 'ae040000-0000-4000-8001-000000000001';
const subject = 'ae030000-0000-4000-8002-000000000001';
const title = 'Synthetic V104 retrospective assessment';
const examOn = '2026-11-24';
const templateLabel = 'Synthetic V104 captured report';
const sections = [{kind:'EXAM_RESULTS',heading:'Exam results'},{kind:'ATTENDANCE_SUMMARY',heading:'Attendance'}];
const results = {version:1,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
const attendanceSummary = [{status:'PRESENT',recordedDays:1}];

// Same disposable stack, after frozen V101/V102/V103 and each owner audit. Use
// the same direct transport without importing or editing a prior proof.
// An explicit non-global agent never inherits Node's ambient proxy dispatcher.
// Even socket creation fixes the numeric peer, rather than accepting client options.
class DirectLoopbackAgent extends Agent {
  #port;
  constructor(port) {
    super({keepAlive:false});
    this.#port=port;
  }
  createConnection() {
    return connect({host:ipv4,port:this.#port,family:4,autoSelectFamily:false});
  }
}

async function directHttp(port, method, path, headers, payload, timeout=8_000) {
  if (!Number.isInteger(port) || port<1 || port>65_535 || !/^\/(?!\/)/.test(path))
    throw new Error('Invalid direct loopback request.');
  const agent = new DirectLoopbackAgent(port);
  try {
    return await new Promise((resolve,reject) => {
      const fail=()=>reject(new Error('Direct loopback operation failed.'));
      const req=request({protocol:'http:',hostname:ipv4,port,method,path,headers,agent,
        setHost:true,maxHeaderSize:8192,signal:AbortSignal.timeout(timeout)}, res=>{
        let length=0;
        const chunks=[];
        res.on('error',fail);
        res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if (length>maxReply) {
            fail();
            res.destroy();
            return;
          }
          chunks.push(chunk);
        });
        res.on('end',()=>{
          if (!res.complete) { fail(); return; }
          resolve({status:res.statusCode,cache:res.headers['cache-control'],
            text:Buffer.concat(chunks,length).toString('utf8')});
        });
      });
      req.on('error',fail);
      // No redirect support, even on a 3xx response with a Location header.
      req.end(payload);
    });
  } finally { agent.destroy(); }
}

async function loadPrivateSigners(filename, requested) {
  const limit=65_536;
  try {
    const full=resolve(filename);
    const owner=process.getuid();
    const directory=dirname(full);
    const dir=await lstat(directory);
    if (!dir.isDirectory() || dir.uid!==owner || (dir.mode & 0o077) || await realpath(directory)!==directory)
      throw new Error();
    const file=await open(full,constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const info=await file.stat();
      if (!info.isFile() || info.uid!==owner || (info.mode & 0o077) || info.size<1 || info.size>=limit)
        throw new Error();
      const bytes=Buffer.alloc(limit);
      const {bytesRead}=await file.read(bytes,0,bytes.length,0);
      if (bytesRead!==info.size || (await file.stat()).size!==info.size) throw new Error();
      const parsed=JSON.parse(bytes.subarray(0,bytesRead).toString('utf8'));
      if (!parsed?.tokens || typeof parsed.tokens!=='object' || Array.isArray(parsed.tokens)) throw new Error();
      return Object.fromEntries(requested.map(slot=>[slot,parsed.tokens[slot]]));
    } finally { await file.close(); }
  } catch { throw new Error('A private disposable signed fixture is required.'); }
}

function syntheticClaims(token, now) {
  try {
    if (typeof token!=='string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token)) throw new Error();
    const claim=JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString('utf8'));
    const allowedIssuer=['http://127.0.0.1:8081/realms/eduverse','http://localhost:8081/realms/eduverse'];
    const audience=Array.isArray(claim?.aud)?claim.aud:[claim?.aud];
    if (typeof claim?.sub!=='string' || !uuid.test(claim.sub) || !allowedIssuer.includes(claim.iss) ||
        !audience.includes('eduverse-api') || !Number.isSafeInteger(claim.iat) || !Number.isSafeInteger(claim.exp) ||
        claim.exp<=now+5 || claim.iat>now+5 || claim.exp<=claim.iat || claim.exp-claim.iat>300 ||
        claim.email_verified!==true || typeof claim.email!=='string' || !claim.email.endsWith('@example.test'))
      throw new Error();
    return claim;
  } catch { throw new Error('Fresh, verified disposable eduverse-api signer required.'); }
}

test('retrospective signed exam and report release preserve the same admitted and promoted learner’s prior history', {timeout:75_000}, async () => {
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE || process.env.NODE_OPTIONS)
    throw new Error('Disable Node debug logging, coverage and injected options before the signed fixture.');
  const baseline=process.env.EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_PRIOR_FIXTURE;
  const learnerFile=process.env.EDUVERSE_SMOKE_ADMISSION_EXAM_REPORT_LEARNER_FIXTURE;
  if (!baseline || !learnerFile || resolve(baseline)===resolve(learnerFile))
    throw new Error('Both distinct disposable signer fixtures are required.');
  const prior=await loadPrivateSigners(baseline,Object.values(slots));
  const fresh=await loadPrivateSigners(learnerFile,['learner']);
  const tokenByActor={learner:fresh.learner};
  for (const [actor,slot] of Object.entries(slots)) tokenByActor[actor]=prior[slot];
  const now=Math.floor(Date.now()/1000);
  const claims=Object.fromEntries(Object.entries(tokenByActor).map(([actor,token])=>[actor,syntheticClaims(token,now)]));
  assert.equal(new Set(Object.values(claims).map(claim=>claim.sub)).size,6,'six distinct genuine signers required');
  assert.ok(/^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(claims.learner.email) &&
    Object.entries(claims).filter(([actor])=>actor!=='learner').every(([,claim])=>claim.email!==claims.learner.email),
    'new verified learner must be a distinct disposable recipient');

  const same=(actual,expected,message)=>assert.ok(isDeepStrictEqual(actual,expected),message);
  // No paths with IDs, bodies, raw replies, signatures, invite material, or subjects are attached to failures.
  async function req(actor, method, path, status, body, {noStore=false, step='exact scope'} = {}) {
    if (!path.startsWith('/')||path.startsWith('//')) throw new Error('Invalid internal acceptance path.');
    const headers={};
    if (actor) headers.Authorization='Bearer '+tokenByActor[actor];
    let payload;
    if (body!==undefined) {
      payload=Buffer.from(JSON.stringify(body),'utf8');
      assert.ok(payload.length<=8192,'bounded synthetic request required');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let response;
    try{ response=await directHttp(apiPort,method,'/api/v1'+path,headers,payload); }
    catch { throw new Error(step+': local request failed'); }
    assert.equal(response.status,status,step);
    if(noStore) assert.ok(typeof response.cache==='string'&&response.cache.split(',')
      .some(d=>d.trim().toLowerCase()==='no-store'),step+': private receipt requires no-store');
    if(status===204||status>=400) return null;
    try{return JSON.parse(response.text);}catch{throw new Error(step+': invalid JSON receipt');}
  }
  const get=(actor,path,status=200,options)=>req(actor,'GET',path,status,undefined,options);
  const post=(actor,path,body,status=200,options)=>req(actor,'POST',path,status,body,options);
  const put=(actor,path,body,status=200,options)=>req(actor,'PUT',path,status,body,options);
  const issuedFor=(school,id)=>school+'/my-fee-invoices/'+id;
  const attendanceFor=(school,child)=>school+'/my-attendance/children/'+child+'?from='+day+'&to='+day;
  function exactUUID(value,reason){assert.ok(typeof value==='string'&&uuid.test(value),reason);return value;}

  const receipt=await get('guardian',form+'/my-application',200,{step:'prior own application'});
  assert.ok(receipt?.outcome==='ADMITTED'&&/^APP-[A-F0-9]{32}$/.test(receipt.reference),'V101 private receipt required');
  const cases=await get('registrar',cedar+'/admission-cases?limit=5');
  assert.equal(cases.length,1,'one previous V101 case');
  const priorCase=cases.find(c=>c.reference===receipt.reference);
  assert.ok(priorCase?.outcome==='ADMITTED'&&priorCase.revision===2,'exact previously admitted case required');
  const caseId=exactUUID(priorCase.id,'persisted fixture case missing');
  const enrollment=await get('registrar',cedar+'/admission-cases/'+caseId+'/enrollment',200,{step:'prior exact enrollment'});
  const learner=exactUUID(enrollment.studentId,'existing enrolled learner missing');
  assert.ok(learner!==sibling&&enrollment.caseId===caseId&&enrollment.studentNumber===studentNumber,
    'V101 enrollment could not be established');
  const placements=cedar+'/students/'+learner+'/placements';
  const priorPlacements=await get('registrar',placements);
  same(priorPlacements.map(p=>[p.yearId,p.classId]),[[targetYear,targetClass],[year,cls]],'existing V102 promotion required');
  const priorAttendance=await get('guardian',attendanceFor(cedar,learner),200,{noStore:true,step:'prior attendance'});
  assert.ok(priorAttendance.length===1&&priorAttendance[0].date===day&&priorAttendance[0].status==='PRESENT',
    'V102 source attendance required');
  const invoices=await get('guardian',cedar+'/my-fee-invoices');
  assert.equal(invoices.length,1,'one existing target invoice');
  const bill=exactUUID(invoices[0].id,'prior issued invoice missing');
  assert.ok(bill!==siblingInvoice&&bill!==willowInvoice,'wrong invoice selected');
  const priorInvoice=await get('guardian',issuedFor(cedar,bill));
  const staffInvoice=await get('finance',cedar+'/fee-invoices/'+bill);
  assert.ok(staffInvoice.invoice.studentId===learner&&staffInvoice.invoice.state==='ISSUED','same exact issued invoice expected');
  const priorSibling=await get('wrong',issuedFor(cedar,siblingInvoice));
  const priorWillow=await get('guardian',issuedFor(willow,willowInvoice));

  const learnerProfile=await get('learner',cedar+'/my-student');
  assert.ok(learnerProfile.displayName===priorCase.applicantName,'same prior verified learner account required');
  const workRoot=cedar+'/my-student-homework';
  const priorHomework=await get('learner',workRoot);
  assert.ok(priorHomework.length===1&&priorHomework[0].title==='Synthetic V103 retained-source homework'&&
      priorHomework[0].submissionRevision===1,'exact existing V103 homework + recorded submission required');
  const homeworkId=exactUUID(priorHomework[0].id,'missing historical homework');
  const answerPath=workRoot+'/'+homeworkId+'/submission';
  const priorAnswer=await get('learner',answerPath);
  assert.ok(priorAnswer.revision===1&&priorAnswer.answer==='Synthetic linked learner answer.',
    'same prior V103 answer required');

  const examRoot=cedar+'/exam-sessions';
  const classTerm=cedar+'/academic-years/'+year+'/terms/'+term;
  const card=classTerm+'/students/'+learner+'/report-card';
  const review=card+'/review';
  const ownCard=classTerm+'/my-report-card';
  const childCard=ownCard+'/children/'+learner;
  const childCardList=cedar+'/my-report-cards/children/'+learner;
  await get('learner',ownCard,404,{step:'family cannot read absent historical card'});
  same(await get('guardian',childCardList,200,{noStore:true}),[],'no prior report release');
  await get('teacher',card,404,{step:'no prior draft'});
  const sessionInput={yearId:year,termId:term,classId:cls,subjectId:subject,title,examOn,
    startsAt:'09:00',endsAt:'10:00'};
  await post('teacher',examRoot,sessionInput,403,{step:'assigned mark author is not exam scheduler'});
  const created=await post('registrar',examRoot,sessionInput,201,{step:'exact source-term exam created'});
  const examId=exactUUID(created.id,'exam id missing');
  assert.ok(created.revision===0&&created.state==='DRAFT'&&created.examOn===examOn&&created.termId===term&&
    created.classId===cls&&created.yearId===year,'historical exam exact scope required');
  const exam=examRoot+'/'+examId;
  const published=await put('registrar',exam+'/state',{state:'PUBLISHED',expectedRevision:0},200,
    {step:'exact exam schedule published'});
  assert.ok(published.revision===1&&published.state==='PUBLISHED','calendar publication must be exact');
  await post('finance',exam+'/mark-policy',{maximumPoints:100},403,{step:'release actor cannot configure exam marks'});
  const policy=await post('registrar',exam+'/mark-policy',{maximumPoints:100},201,{step:'exact score policy'});
  assert.equal(policy.maximumPoints,100);

  const mark=exam+'/students/'+learner+'/mark';
  const ownResult=cedar+'/my-exams/'+examId+'/result';
  const childResult=cedar+'/my-exams/'+examId+'/children/'+learner+'/result';
  const draftMark={status:'SCORED',points:77.5,expectedRevision:0};
  const markInput=(action,expectedRevision)=>({action,expectedRevision,version:1});
  const markChange=(actor,action,revision,status=200)=>put(actor,mark+'/state',markInput(action,revision),status,
    {step:actor+' exact mark '+action});
  await get('learner',ownResult,404,{step:'calendar publication does not reveal marks'});
  await put('guardian',mark,draftMark,403,{step:'guardian cannot enter marks'});
  await put('teacher',exam+'/students/'+sibling+'/mark',draftMark,404,{step:'peer from unassigned class denied'});
  const written=await put('teacher',mark,draftMark,200,{step:'assigned teacher enters exact source mark'});
  assert.ok(written.version===1&&written.revision===1&&written.points===77.5&&written.approvedVersion===null,
    'review cannot be implied by mark entry');
  await markChange('teacher','APPROVE',1,403);
  await markChange('finance','RELEASE',1,409);
  const approved=await markChange('registrar','APPROVE',1);
  assert.ok(approved.approvedVersion===1&&approved.releasedVersion===null&&approved.revision===2,
    'approval cannot release mark');
  await get('learner',ownResult,404);
  await get('guardian',childResult,404);
  await markChange('registrar','RELEASE',2,403);
  await markChange('finance','RELEASE',1,409);
  const released=await markChange('finance','RELEASE',2);
  assert.ok(released.releasedVersion===1&&released.revision===3,'exact first mark release required');
  same(await get('learner',ownResult,200,{noStore:true,step:'same verified learner reads exact mark'}),results,
    'exact own result is minimal');
  same(await get('guardian',childResult,200,{noStore:true,step:'same verified guardian reads exact mark'}),results,
    'exact linked result is minimal');
  await get('wrong',ownResult,404,{step:'other linked learner cannot read result'});
  await get('guardian',childResult.replace(learner,sibling),404,{step:'other guardian child id denied'});
  await get('guardian',childResult.replace(cedar,willow),404,{step:'active Willow member cannot swap tenant'});
  await get('guardian',mark,403,{step:'family result does not open staff marking record'});
  await get(null,childResult,401);

  const template=await post('registrar',cedar+'/report-card-templates',
    {key:'qa-v104-historical',label:templateLabel,expectedVersion:0,sections},201,{step:'exact versioned report template'});
  assert.ok(template.version===1&&template.label===templateLabel,'exact template version required');
  const templateId=exactUUID(template.id,'template id missing');
  const cardInput={templateId,expectedRevision:0};
  await put('registrar',card,cardInput,403,{step:'approver does not have report draft authority'});
  const drafted=await put('teacher',card,cardInput,200,{noStore:true,step:'teacher captures exact historical card'});
  const cardId=exactUUID(drafted.id,'draft report id missing');
  assert.ok(drafted.version===1&&drafted.cardRevision===1&&drafted.templateId===templateId,'only first exact draft');
  const expectedExam={examTitle:title,subjectLabel:'Synthetic retained-source subject',
    status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
  same(drafted.content.exams,[{...expectedExam,examId,markVersion:1}],'draft must pin exact released exam version');
  same(drafted.content.attendance,attendanceSummary,'draft must capture the actual 2026 source attendance');
  same(drafted.content.sections,sections,'exact approved template sections only');
  await get('guardian',childCard,404);
  await get('learner',ownCard,404);
  const cardChange=(actor,action,expectedReviewRevision,status=200)=>put(actor,review,
    {action,expectedReviewRevision,version:1},status,{noStore:status===200,step:actor+' exact card '+action});
  await cardChange('teacher','APPROVE',0,403);
  await cardChange('finance','RELEASE',0,409);
  const reportApproved=await cardChange('registrar','APPROVE',0);
  same(reportApproved.review,{reviewRevision:1,approvedVersion:1,releasedVersion:null},'approval is not report release');
  await get('guardian',childCard,404);
  await get('learner',ownCard,404);
  same(await get('guardian',childCardList,200,{noStore:true}),[],'approved card is not discoverable');
  await cardChange('registrar','RELEASE',1,403);
  await cardChange('finance','RELEASE',0,409);
  const reportReleased=await cardChange('finance','RELEASE',1);
  same(reportReleased.review,{reviewRevision:2,approvedVersion:1,releasedVersion:1},'explicit release pointer required');
  const privateRelease={
    version:1,studentName:learnerProfile.displayName,classLabel:'QA V101 Receiving Class',section:'A',
    termLabel:'Synthetic V104 historical source term',templateLabel,sections,exams:[expectedExam],
    attendance:attendanceSummary,teacherRemarks:null,principalRemarks:null,
  };
  same(await get('learner',ownCard,200,{noStore:true,step:'own private exact report'}),privateRelease,
    'own report excludes staff resource, history and source identifiers');
  same(await get('guardian',childCard,200,{noStore:true,step:'linked private exact report'}),privateRelease,
    'guardian report excludes staff resource, history and source identifiers');
  same(await get('guardian',childCardList,200,{noStore:true}),
    [{cursor:cardId,yearId:year,termId:term,termLabel:privateRelease.termLabel,templateLabel,version:1}],
    'only exact released card is discoverable');
  await get('wrong',ownCard,404,{step:'other linked learner cannot read report'});
  await get('guardian',childCard.replace(learner,sibling),404);
  await get('guardian',childCard.replace(cedar,willow),404);
  await get('guardian',review,403);
  await get(null,childCard,401);
  same(await get('registrar',placements),priorPlacements,'retained source/target placements unchanged');
  same(await get('guardian',attendanceFor(cedar,learner),200,{noStore:true}),priorAttendance,'historic attendance unchanged');
  same(await get('learner',workRoot),priorHomework,'existing V103 homework unchanged');
  same(await get('learner',answerPath),priorAnswer,'own prior answer unchanged');
  same(await get('guardian',issuedFor(cedar,bill)),priorInvoice,'prior issued invoice unchanged');
  same(await get('finance',cedar+'/fee-invoices/'+bill),staffInvoice,'staff issue and ordered invoice lines unchanged');
  same(await get('wrong',issuedFor(cedar,siblingInvoice)),priorSibling,'peer invoice unchanged');
  same(await get('guardian',issuedFor(willow,willowInvoice)),priorWillow,'foreign invoice unchanged');
});
